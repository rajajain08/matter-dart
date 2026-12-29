import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

/// Records the step number of every collision event of an engine.
class _EventLog {
  _EventLog(Engine engine) {
    engine.onBeforeUpdate(() => step++);
    engine.onCollisionStart((pairs) => starts.addAll(List.filled(pairs.length, step)));
    engine.onCollisionActive((pairs) => actives.addAll(List.filled(pairs.length, step)));
    engine.onCollisionEnd((pairs) => ends.addAll(List.filled(pairs.length, step)));
  }

  int step = 0;
  final List<int> starts = [];
  final List<int> actives = [];
  final List<int> ends = [];
}

void main() {
  group('collision event lifecycle', () {
    // A 20 x 20 box drifts at exactly 2 units per step through a static
    // sensor strip covering x = 90..110. Its centre is at x = 2n after n
    // steps and it overlaps the strip while 80 < x < 120, i.e. steps 41..59.
    late Engine engine;
    late Body box;
    late Body strip;
    late _EventLog log;

    setUp(() {
      engine = Engine.create();
      engine.gravity.y = 0;
      box = Bodies.rectangle(0, 100, 20, 20, BodyOptions(frictionAir: 0));
      box.setVelocity(Vector(2, 0));
      strip = Bodies.rectangle(100, 100, 20, 200, BodyOptions(isStatic: true, isSensor: true));
      engine.world.add([strip, box]);
      log = _EventLog(engine);
    });

    test('collisionStart fires exactly once, on the first step the bodies overlap', () {
      _step(engine, 40);
      expect(box.position.x, 80, reason: 'exactly touching after 40 steps');
      expect(log.starts, isEmpty, reason: 'touching without overlap is not a collision');

      engine.update();
      expect(log.starts, [41]);

      _step(engine, 400);
      expect(log.starts, [41], reason: 'no further collisionStart for this single pass');
    });

    test('collisionActive fires on every following step while the bodies overlap, and never on the start step', () {
      _step(engine, 200);

      expect(log.actives, [for (int step = 42; step <= 59; step++) step]);
    });

    test('collisionEnd fires exactly once when the bodies separate, not on every later step', () {
      _step(engine, 59);
      expect(log.ends, isEmpty);

      engine.update();
      expect(box.position.x, 120);
      expect(log.ends, [60]);

      _step(engine, 500);
      expect(log.ends, [60], reason: 'collisionEnd must not repeat after the bodies have separated');
    });

    test('the engine\'s pair lists mirror the events of the last update', () {
      _step(engine, 41);
      expect(engine.pairs.collisionStart, hasLength(1));
      expect(engine.pairs.collisionActive, isEmpty);
      expect(engine.pairs.collisionEnd, isEmpty);
      final Pair pair = engine.pairs.collisionStart.single;
      expect(pair.isActive, isTrue);
      expect(pair.isSensor, isTrue);
      expect(pair.timeCreated, closeTo(41 * 1000 / 60, 1e-9));

      engine.update();
      expect(engine.pairs.collisionStart, isEmpty);
      expect(engine.pairs.collisionActive, [pair]);

      _step(engine, 18); // step 60
      expect(engine.pairs.collisionActive, isEmpty);
      expect(engine.pairs.collisionEnd, [pair]);
      expect(pair.isActive, isFalse);
      expect(pair.activeContacts, isEmpty);

      engine.update();
      expect(engine.pairs.collisionEnd, isEmpty);
    });

    test(
      'touching again after separating fires collisionStart again, with the same Pair object while it is cached',
      () {
        _step(engine, 70);
        final Pair first = engine.pairs.list.single;

        box.setVelocity(Vector(-2, 0)); // turn round; x is 140 now
        _step(engine, 35);

        // Moving left from 140: overlapping while 80 < x < 120, i.e. 11..29 steps after turning.
        expect(log.starts, [41, 81]);
        expect(log.ends, [60, 100]);
        expect(log.actives.where((step) => step > 60), [for (int step = 82; step <= 99; step++) step]);
        expect(identical(engine.pairs.list.single, first), isTrue);

        _step(engine, 300);
        expect(log.starts, [41, 81]);
        expect(log.ends, [60, 100], reason: 'still exactly one collisionEnd per separation');
      },
    );

    test('an idle pair is dropped after pairMaxIdleLife (1000 ms) and a later contact creates a new one', () {
      _step(engine, 60);
      final Pair first = engine.pairs.list.single;
      expect(engine.pairs.table[first.key], same(first));

      // Last collided at step 59; it is kept while now - timeUpdated <= 1000 ms, i.e. until about step 119.
      _step(engine, 55);
      expect(engine.pairs.list, [first], reason: 'still cached 56 steps (933 ms) after the last contact');
      expect(first.isActive, isFalse);
      _step(engine, 10);
      expect(engine.pairs.list, isEmpty, reason: 'dropped 66 steps (1100 ms) after the last contact');
      expect(engine.pairs.table, isEmpty);
      expect(log.ends, [60], reason: 'dropping an idle pair is not a collisionEnd');

      box.setPosition(Vector(100, 100));
      box.setVelocity(Vector(0, 0));
      engine.update();
      expect(engine.pairs.list, hasLength(1));
      expect(identical(engine.pairs.list.single, first), isFalse);
      expect(log.starts, hasLength(2));
    });
  });

  group('collision events for solid bodies', () {
    test('a bouncing box produces the same event sequence as Matter.js 0.17.1', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(restitution: 0.8));
      engine.world.add([floor, box]);
      final log = _EventLog(engine);

      _step(engine, 300);

      // Matter.js 0.17.1: collisionStart at steps 21 and 32, collisionEnd at
      // step 22, 268 collisionActive events, final y = 260.050000277778.
      expect(log.starts, [21, 32]);
      expect(log.ends, [22]);
      expect(log.actives, hasLength(268));
      expect(box.position.y, closeTo(260.050000277778, 1e-6));
    });

    test('a box at rest keeps firing collisionActive and never collisionEnd', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 255, 40, 40);
      engine.world.add([floor, box]);
      final log = _EventLog(engine);

      _step(engine, 400);

      expect(log.starts, hasLength(1));
      expect(log.ends, isEmpty);
      final int first = log.starts.single;
      expect(log.actives, [for (int step = first + 1; step <= 400; step++) step]);
    });

    test('each pair of bodies gets its own events when several things touch at once', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true, label: 'floor'));
      final left = Bodies.rectangle(100, 255, 40, 40, BodyOptions(label: 'left'));
      final right = Bodies.rectangle(300, 255, 40, 40, BodyOptions(label: 'right'));
      engine.world.add([floor, left, right]);
      final started = <String>[];
      engine.onCollisionStart((pairs) {
        for (final pair in pairs) {
          started.add('${pair.bodyA.label}+${pair.bodyB.label}');
        }
      });

      _step(engine, 100);

      expect(started, unorderedEquals(['floor+left', 'floor+right']));
      expect(engine.pairs.list, hasLength(2));
    });
  });

  group('Pairs.update / removeOld (driven by hand)', () {
    late Body a;
    late Body b;
    late Pairs pairs;

    setUp(() {
      a = Bodies.rectangle(100, 100, 40, 40);
      b = Bodies.rectangle(130, 100, 40, 40);
      pairs = Pairs();
    });

    test('a new collision creates a pair and lists it under collisionStart only', () {
      pairs.update([Detector.collides(a, b)], 10);

      expect(pairs.list, hasLength(1));
      final Pair pair = pairs.list.single;
      expect(pairs.collisionStart, [pair]);
      expect(pairs.collisionActive, isEmpty);
      expect(pairs.collisionEnd, isEmpty);
      expect(pairs.table[Pair.keyOf(a, b)], same(pair));
      expect(pair.timeCreated, 10);
      expect(pair.timeUpdated, 10);
      expect(pair.isActive, isTrue);
      expect(pair.separation, closeTo(10, 1e-12));
    });

    test('the same collision on the next update is collisionActive', () {
      pairs.update([Detector.collides(a, b)], 10);
      pairs.update([Detector.collides(a, b)], 20);

      expect(pairs.collisionStart, isEmpty);
      expect(pairs.collisionActive, [pairs.list.single]);
      expect(pairs.collisionEnd, isEmpty);
      expect(pairs.list.single.timeUpdated, 20);
      expect(pairs.list.single.timeCreated, 10);
    });

    test('a missing collision ends the pair once; later updates report nothing', () {
      pairs.update([Detector.collides(a, b)], 10);
      final Pair pair = pairs.list.single;

      pairs.update([], 20);
      expect(pairs.collisionEnd, [pair]);
      expect(pair.isActive, isFalse);
      expect(pair.activeContacts, isEmpty);

      for (double time = 30; time < 100; time += 10) {
        pairs.update([], time);
        expect(pairs.collisionEnd, isEmpty, reason: 'at t = $time');
        expect(pairs.collisionStart, isEmpty);
        expect(pairs.collisionActive, isEmpty);
      }
    });

    test('a collision that is reported as not collided is ignored', () {
      b.setPosition(Vector(500, 100));
      final Collision miss = Detector.collides(a, b);
      expect(miss.collided, isFalse);

      pairs.update([miss], 10);

      expect(pairs.list, isEmpty);
      expect(pairs.collisionStart, isEmpty);
    });

    test('an ended pair that collides again is reported under collisionStart and reuses the Pair', () {
      pairs.update([Detector.collides(a, b)], 10);
      final Pair pair = pairs.list.single;
      pairs.update([], 20);

      pairs.update([Detector.collides(a, b)], 30);

      expect(pairs.collisionStart, [pair]);
      expect(pairs.collisionActive, isEmpty);
      expect(pair.isActive, isTrue);
      expect(pairs.list, hasLength(1));
    });

    test('removeOld keeps a pair for pairMaxIdleLife after its last contact and then forgets it', () {
      pairs.update([Detector.collides(a, b)], 10);
      pairs.update([], 20);

      pairs.removeOld(10 + 1000);
      expect(pairs.list, hasLength(1), reason: 'exactly at the limit it is kept');

      pairs.removeOld(10 + 1000.001);
      expect(pairs.list, isEmpty);
      expect(pairs.table, isEmpty);
    });

    test('removeOld honours a custom pairMaxIdleLife', () {
      final shortLived = Pairs(pairMaxIdleLife: 50);
      shortLived.update([Detector.collides(a, b)], 0);

      shortLived.removeOld(50);
      expect(shortLived.list, hasLength(1));
      shortLived.removeOld(51);
      expect(shortLived.list, isEmpty);
    });

    test('removeOld never forgets a contact that is on hold because one of its bodies is asleep', () {
      pairs.update([Detector.collides(a, b)], 10);
      Sleeping.set(a, true);
      // The sleeper is not moved, so the pair is no longer reported: it is put on hold, not ended.
      pairs.update([], 20);
      expect(pairs.collisionEnd, isEmpty);
      expect(pairs.list.single.isSuspended, isTrue);

      pairs.removeOld(1e9);

      expect(pairs.list, hasLength(1));
      expect(pairs.list.single.timeUpdated, 1e9);
    });

    test('a contact on hold is taken up again without a new collisionStart, and ends when both bodies are awake', () {
      pairs.update([Detector.collides(a, b)], 10);
      Sleeping.set(a, true);
      pairs.update([], 20);

      pairs.update([Detector.collides(a, b)], 30);
      expect(pairs.collisionStart, isEmpty);
      expect(pairs.collisionActive, hasLength(1));
      expect(pairs.list.single.isSuspended, isFalse);

      pairs.update([], 40);
      expect(pairs.list.single.isSuspended, isTrue, reason: 'a is still asleep');
      Sleeping.set(a, false);
      pairs.update([], 50);
      expect(pairs.collisionEnd, hasLength(1));
      expect(pairs.list.single.isSuspended, isFalse);
    });

    test('removeOld forgets a pair that ended before its body fell asleep', () {
      pairs.update([Detector.collides(a, b)], 10);
      pairs.update([], 20);
      expect(pairs.collisionEnd, hasLength(1));
      Sleeping.set(a, true);

      pairs.removeOld(1e9);

      expect(pairs.list, isEmpty);
    });

    test('clear() empties every collection', () {
      pairs.update([Detector.collides(a, b)], 10);

      pairs.clear();

      expect(pairs.list, isEmpty);
      expect(pairs.table, isEmpty);
      expect(pairs.collisionStart, isEmpty);
      expect(pairs.collisionActive, isEmpty);
      expect(pairs.collisionEnd, isEmpty);
    });
  });

  group('Pair', () {
    test('keyOf and getPairId do not depend on the argument order and differ between pairs', () {
      final a = Bodies.rectangle(0, 0, 10, 10);
      final b = Bodies.rectangle(0, 0, 10, 10);
      final c = Bodies.rectangle(0, 0, 10, 10);

      expect(Pair.keyOf(a, b), Pair.keyOf(b, a));
      expect(Pair.keyOf(a, b), isNot(Pair.keyOf(a, c)));
      expect(Pair.keyOf(a, c), isNot(Pair.keyOf(b, c)));
      expect(Pair.getPairId(a, b), 'A${a.id}B${b.id}');
      expect(Pair.getPairId(b, a), 'A${a.id}B${b.id}');
    });

    test(
      'keyOf stays unique once body ids reach 2^26 (ids are never reused)',
      () {
        final a = Bodies.rectangle(0, 0, 10, 10)..id = 5;
        final b = Bodies.rectangle(0, 0, 10, 10)..id = 0x4000000 + 7;
        final c = Bodies.rectangle(0, 0, 10, 10)..id = 6;
        final d = Bodies.rectangle(0, 0, 10, 10)..id = 7;

        expect(Pair.keyOf(a, b), isNot(Pair.keyOf(c, d)));
      },
      // In JavaScript integers are doubles, so a key can only tell 2^26 ids apart: see Pair.idSpan.
      skip: identical(0, 0.0) ? 'on the web a pair key spans 2^26 body ids' : null,
    );

    test('keyOf is unique for every pair of ids below Pair.idSpan, on every platform', () {
      final a = Bodies.rectangle(0, 0, 10, 10)..id = 5;
      final b = Bodies.rectangle(0, 0, 10, 10)..id = Pair.idSpan - 1;
      final c = Bodies.rectangle(0, 0, 10, 10)..id = 6;
      final d = Bodies.rectangle(0, 0, 10, 10)..id = 0;

      expect(<int>{Pair.keyOf(a, b), Pair.keyOf(c, d), Pair.keyOf(a, c), Pair.keyOf(b, d)}.length, 4);
      expect(Pair.keyOf(a, b), Pair.keyOf(b, a));
    });

    test('bodyA is the lower id and the key / id getters match the static helpers', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 100, 40, 40);

      final pair = Pair(Detector.collides(b, a), 0);

      expect(identical(pair.bodyA, a), isTrue);
      expect(identical(pair.bodyB, b), isTrue);
      expect(pair.key, Pair.keyOf(a, b));
      expect(pair.id, Pair.getPairId(a, b));
    });

    test('combines materials: min friction, max static friction, max restitution, max slop, summed inverse mass', () {
      final a = Bodies.rectangle(
        100,
        100,
        40,
        40,
        BodyOptions(friction: 0.3, frictionStatic: 2, restitution: 0.6, slop: 0.2, mass: 4),
      );
      final b = Bodies.rectangle(
        130,
        100,
        40,
        40,
        BodyOptions(friction: 0.7, frictionStatic: 0.9, restitution: 0.1, slop: 0.01, mass: 2),
      );

      final pair = Pair(Detector.collides(a, b), 0);

      expect(pair.friction, 0.3);
      expect(pair.frictionStatic, 2);
      expect(pair.restitution, 0.6);
      expect(pair.slop, 0.2);
      expect(pair.inverseMass, closeTo(1 / 4 + 1 / 2, 1e-15));
      expect(pair.isSensor, isFalse);
    });

    test(
      'against a plain static body: its friction of 1 and restitution of 0 never win, and it adds no inverse mass',
      () {
        final floor = Bodies.rectangle(100, 130, 400, 40, BodyOptions(isStatic: true));
        final box = Bodies.rectangle(100, 95, 40, 40, BodyOptions(friction: 0.3, restitution: 0.2));

        final pair = Pair(Detector.collides(floor, box), 0);

        expect(pair.friction, 0.3);
        expect(pair.restitution, 0.2);
        expect(pair.inverseMass, closeTo(box.inverseMass, 1e-15));
      },
    );

    test('against a static body that was given a material: its friction and restitution count like any other', () {
      // (Matter.js 0.17.1 discards the material options of a static body; this used to as well.)
      final floor = Bodies.rectangle(100, 130, 400, 40, BodyOptions(isStatic: true, friction: 0.01, restitution: 0.9));
      final box = Bodies.rectangle(100, 95, 40, 40, BodyOptions(friction: 0.3, restitution: 0.2));

      final pair = Pair(Detector.collides(floor, box), 0);

      expect(pair.friction, 0.01);
      expect(pair.restitution, 0.9);
      expect(pair.inverseMass, closeTo(box.inverseMass, 1e-15));
    });

    test('material changes made after the pair was created are picked up on the next update', () {
      final a = Bodies.rectangle(100, 100, 40, 40, BodyOptions(friction: 0.3));
      final b = Bodies.rectangle(130, 100, 40, 40, BodyOptions(friction: 0.7));
      final pair = Pair(Detector.collides(a, b), 0);
      expect(pair.friction, 0.3);

      a.friction = 0.9;
      b.isSensor = true;
      pair.update(Detector.collides(a, b), 16);

      expect(pair.friction, 0.7);
      expect(pair.isSensor, isTrue);
    });

    test('a box lying on a floor has two active contacts at its bottom corners; a ball has one', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(100, 279, 40, 40);
      final ball = Bodies.circle(300, 279, 20);
      engine.world.add([floor, box, ball]);

      _step(engine, 30);

      final Pair boxPair = engine.pairs.list.firstWhere((pair) => pair.involves(box));
      final Pair ballPair = engine.pairs.list.firstWhere((pair) => pair.involves(ball));
      expect(boxPair.activeContacts, hasLength(2));
      final xs = boxPair.activeContacts.map((contact) => contact.vertex.x).toList()..sort();
      expect(xs[0], closeTo(80, 1e-6));
      expect(xs[1], closeTo(120, 1e-6));
      final double bottom = box.vertices.map((vertex) => vertex.y).reduce((p, q) => p > q ? p : q);
      for (final contact in boxPair.activeContacts) {
        expect(contact.vertex.y, closeTo(bottom, 1e-6), reason: 'contacts are the box\'s bottom corners');
      }

      expect(ballPair.activeContacts, hasLength(1));
      expect(ballPair.activeContacts.single.vertex.x, closeTo(ball.position.x, 1e-6));
      expect(ballPair.activeContacts.single.vertex.y, closeTo(300, 1e-6), reason: 'on the floor surface');
    });

    test('a rolling ball keeps a single contact that follows it along the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(2000, 310, 6000, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(0, 260, 40, BodyOptions(frictionAir: 0));
      ball.setVelocity(Vector(5, 0));
      engine.world.add([floor, ball]);

      for (int step = 1; step <= 600; step++) {
        engine.update();
        if (step % 100 != 0) continue;
        final Pair pair = engine.pairs.list.single;
        expect(pair.contacts, hasLength(1), reason: 'step $step: contacts must not pile up as the ball moves');
        expect(
          pair.activeContacts.single.vertex.x,
          closeTo(ball.position.x, 1e-6),
          reason: 'step $step: the contact must be under the ball, not where it first touched',
        );
      }
      expect(ball.position.x, greaterThan(1500));
    });

    test('involves / other for simple bodies', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 100, 40, 40);
      final stranger = Bodies.rectangle(130, 100, 40, 40);

      final pair = Pair(Detector.collides(a, b), 0);

      expect(pair.involves(a), isTrue);
      expect(pair.involves(b), isTrue);
      expect(pair.involves(stranger), isFalse);
      expect(pair.other(a), same(b));
      expect(pair.other(b), same(a));
      expect(pair.other(stranger), isNull);
    });

    test('involves / other for a compound body: the parent and the touching part match, the answer is the parent', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final base = Bodies.rectangle(200, 270, 60, 20);
      final tower = Bodies.rectangle(200, 240, 20, 40);
      final compound = Body.create(BodyOptions(parts: [base, tower]));
      final stranger = Bodies.rectangle(900, 900, 10, 10);
      engine.world.add([floor, compound]);
      final started = <Pair>[];
      engine.onCollisionStart(started.addAll);

      _step(engine, 60);

      expect(started, hasLength(1), reason: 'only the base part touches the floor');
      final Pair pair = started.single;
      // The pair itself is between the floor and the part...
      expect({pair.bodyA, pair.bodyB}, {floor, base});
      expect({pair.parentA, pair.parentB}, {floor, compound});
      // ...but it can be queried with the part or with the compound body.
      expect(pair.involves(compound), isTrue);
      expect(pair.involves(base), isTrue);
      expect(pair.involves(floor), isTrue);
      expect(pair.involves(tower), isFalse, reason: 'the tower part is not touching anything');
      expect(pair.involves(stranger), isFalse);
      expect(pair.other(compound), same(floor));
      expect(pair.other(base), same(floor));
      expect(pair.other(floor), same(compound), reason: 'other() returns the parent, not the part');
      expect(pair.other(tower), isNull);
      expect(pair.other(stranger), isNull);
    });
  });
}
