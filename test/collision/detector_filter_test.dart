import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A 600 x 20 static floor whose top face is at y = 300.
Body _floor([CollisionFilter? filter, bool isSensor = false]) {
  return Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true, collisionFilter: filter, isSensor: isSensor));
}

/// A 40 x 40 box whose bottom face starts 30 units above the floor.
Body _box([CollisionFilter? filter]) {
  return Bodies.rectangle(200, 250, 40, 40, BodyOptions(collisionFilter: filter));
}

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

/// The y a 40 x 40 box settles at on [_floor]: 280 plus the allowed slop
/// (Matter.js 0.17.1 gives 280.0500002777781 for the same scene).
const double _restingY = 280.05;

void main() {
  group('Detector.canCollide', () {
    bool can(CollisionFilter a, CollisionFilter b) => Detector.canCollide(a, b);

    test('default filters collide', () {
      expect(can(CollisionFilter(), CollisionFilter()), isTrue);
    });

    test('the same positive group always collides, even when the masks forbid it', () {
      final a = CollisionFilter(group: 3, category: 0x0002, mask: 0);
      final b = CollisionFilter(group: 3, category: 0x0004, mask: 0);
      expect(can(a, b), isTrue);
      expect(can(b, a), isTrue);
    });

    test('the same negative group never collides, even when the masks allow it', () {
      final a = CollisionFilter(group: -2);
      final b = CollisionFilter(group: -2);
      expect(can(a, b), isFalse);
      expect(can(b, a), isFalse);
    });

    test('different non-zero groups fall back to category / mask', () {
      expect(can(CollisionFilter(group: 1), CollisionFilter(group: 2)), isTrue);
      expect(can(CollisionFilter(group: -1), CollisionFilter(group: -2)), isTrue);
      expect(can(CollisionFilter(group: 1), CollisionFilter(group: -1)), isTrue);
      expect(can(CollisionFilter(group: 1, mask: 0), CollisionFilter(group: 2)), isFalse);
      expect(can(CollisionFilter(group: -1), CollisionFilter(group: -2, mask: 0)), isFalse);
    });

    test('a zero group on either side falls back to category / mask', () {
      expect(can(CollisionFilter(group: 0), CollisionFilter(group: -1)), isTrue);
      expect(can(CollisionFilter(group: 5), CollisionFilter(group: 0)), isTrue);
      expect(can(CollisionFilter(group: 0, mask: 0), CollisionFilter(group: 0)), isFalse);
    });

    test('category / mask: both bodies must accept each other', () {
      const int wall = 0x0001, player = 0x0002, enemy = 0x0004;

      final wallFilter = CollisionFilter(category: wall);
      final playerFilter = CollisionFilter(category: player, mask: wall | enemy);
      final enemyFilter = CollisionFilter(category: enemy, mask: wall); // ignores players
      final ghostFilter = CollisionFilter(category: 0x0008, mask: 0);

      expect(can(playerFilter, wallFilter), isTrue);
      expect(can(wallFilter, playerFilter), isTrue);
      expect(can(playerFilter, playerFilter), isFalse, reason: 'players do not list their own category');
      // One-way exclusion: the player accepts enemies but enemies do not accept players.
      expect(can(playerFilter, enemyFilter), isFalse);
      expect(can(enemyFilter, playerFilter), isFalse);
      expect(can(enemyFilter, wallFilter), isTrue);
      expect(can(ghostFilter, wallFilter), isFalse);
      expect(can(wallFilter, ghostFilter), isFalse);
    });

    test('the highest of the 32 category bits works', () {
      final top = CollisionFilter(category: 0x80000000, mask: 0x80000000);
      expect(can(top, top), isTrue);
      expect(can(top, CollisionFilter()), isFalse, reason: 'top only accepts its own category');
      expect(can(CollisionFilter(category: 0x80000000), CollisionFilter()), isTrue);
    });

    test('CollisionFilter.canCollideWith agrees with Detector.canCollide for every combination', () {
      final filters = <CollisionFilter>[
        for (final group in [0, 1, 2, -1, -2])
          for (final category in [0x0001, 0x0002])
            for (final mask in [0xFFFFFFFF, 0x0001, 0x0002, 0])
              CollisionFilter(group: group, category: category, mask: mask),
      ];

      for (final a in filters) {
        for (final b in filters) {
          expect(a.canCollideWith(b), can(a, b));
          expect(can(a, b), can(b, a), reason: 'canCollide must be symmetric');
        }
      }
    });

    test('Body.nextGroup hands out distinct positive or negative groups, nextCategory distinct single bits', () {
      final int positiveA = Body.nextGroup(), positiveB = Body.nextGroup();
      final int negativeA = Body.nextGroup(true), negativeB = Body.nextGroup(true);
      final int categoryA = Body.nextCategory(), categoryB = Body.nextCategory();

      expect(positiveA, greaterThan(0));
      expect(positiveB, greaterThan(0));
      expect(positiveA, isNot(positiveB));
      expect(negativeA, lessThan(0));
      expect(negativeB, lessThan(0));
      expect(negativeA, isNot(negativeB));
      expect(categoryA, isNot(categoryB));
      for (final category in [categoryA, categoryB]) {
        expect(category, greaterThan(0x0001), reason: '0x0001 is the default category');
        expect(category & (category - 1), 0, reason: 'a category must be a single bit');
      }
    });

    test('bodies copy the filter from their options instead of sharing it', () {
      final options = BodyOptions(collisionFilter: CollisionFilter(group: -7, category: 0x0002, mask: 0x0004));
      final a = Bodies.rectangle(0, 0, 10, 10, options);
      final b = Bodies.circle(0, 0, 10, options);

      expect(a.collisionFilter.group, -7);
      expect(a.collisionFilter.category, 0x0002);
      expect(a.collisionFilter.mask, 0x0004);
      expect(b.collisionFilter.group, -7);
      expect(identical(a.collisionFilter, b.collisionFilter), isFalse);

      a.collisionFilter.group = 9;
      expect(b.collisionFilter.group, -7);
      expect(options.collisionFilter!.group, -7);
    });
  });

  group('collision filters in a running engine', () {
    test('with default filters a box lands on the floor', () {
      final engine = Engine.create();
      final box = _box();
      engine.world.add([_floor(), box]);

      _step(engine, 200);

      expect(box.position.y, closeTo(_restingY, 0.01));
    });

    test('bodies sharing a negative group pass through each other', () {
      final engine = Engine.create();
      final int group = Body.nextGroup(true);
      final box = _box(CollisionFilter(group: group));
      engine.world.add([_floor(CollisionFilter(group: group)), box]);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      _step(engine, 200);

      expect(box.position.y, greaterThan(600), reason: 'the box should have fallen straight through the floor');
      expect(starts, 0);
      expect(engine.pairs.list, isEmpty);
    });

    test('bodies sharing a positive group collide even when their masks would forbid it', () {
      final engine = Engine.create();
      final int group = Body.nextGroup();
      final box = _box(CollisionFilter(group: group, category: 0x0002, mask: 0));
      engine.world.add([_floor(CollisionFilter(group: group, category: 0x0004, mask: 0)), box]);

      _step(engine, 200);

      expect(box.position.y, closeTo(_restingY, 0.01));
    });

    test('bodies in different negative groups collide normally', () {
      final engine = Engine.create();
      final box = _box(CollisionFilter(group: Body.nextGroup(true)));
      engine.world.add([_floor(CollisionFilter(group: Body.nextGroup(true))), box]);

      _step(engine, 200);

      expect(box.position.y, closeTo(_restingY, 0.01));
    });

    test('category / mask: no collision when only one side accepts the other', () {
      const int floorCategory = 0x0002, boxCategory = 0x0004;

      // The floor accepts boxes but the box's mask leaves the floor category out.
      final engine = Engine.create();
      final box = _box(CollisionFilter(category: boxCategory, mask: 0x0001));
      engine.world.add([_floor(CollisionFilter(category: floorCategory, mask: boxCategory)), box]);
      _step(engine, 200);
      expect(box.position.y, greaterThan(600), reason: 'box mask excludes the floor');

      // The other way round: the box accepts the floor but the floor excludes boxes.
      final engine2 = Engine.create();
      final box2 = _box(CollisionFilter(category: boxCategory, mask: floorCategory));
      engine2.world.add([_floor(CollisionFilter(category: floorCategory, mask: 0x0001)), box2]);
      _step(engine2, 200);
      expect(box2.position.y, greaterThan(600), reason: 'floor mask excludes the box');
    });

    test('category / mask: collision when both sides accept each other', () {
      const int floorCategory = 0x0002, boxCategory = 0x0004;
      final engine = Engine.create();
      final box = _box(CollisionFilter(category: boxCategory, mask: floorCategory));
      engine.world.add([_floor(CollisionFilter(category: floorCategory, mask: boxCategory)), box]);

      _step(engine, 200);

      expect(box.position.y, closeTo(_restingY, 0.01));
    });

    test('a filter changed at runtime takes effect on the next update', () {
      final engine = Engine.create();
      final box = _box();
      engine.world.add([_floor(), box]);
      _step(engine, 200);
      expect(box.position.y, closeTo(_restingY, 0.01));

      box.collisionFilter.mask = 0;
      _step(engine, 120);

      expect(box.position.y, greaterThan(400), reason: 'the box no longer collides with the floor');
    });

    test('two dynamic boxes in the same negative group overlap while both still land on the floor', () {
      final engine = Engine.create();
      final int group = Body.nextGroup(true);
      final lower = Bodies.rectangle(200, 250, 40, 40, BodyOptions(collisionFilter: CollisionFilter(group: group)));
      final upper = Bodies.rectangle(200, 180, 40, 40, BodyOptions(collisionFilter: CollisionFilter(group: group)));
      engine.world.add([_floor(), lower, upper]);

      _step(engine, 300);

      expect(lower.position.y, closeTo(_restingY, 0.01));
      expect(upper.position.y, closeTo(_restingY, 0.01), reason: 'the upper box sinks through the lower one');
    });
  });

  group('sensors', () {
    test('a sensor raises collisionStart and collisionEnd but does not disturb the body passing through', () {
      // Reference: the same box falling with nothing in its way.
      final freeEngine = Engine.create();
      final freeBox = _box();
      freeEngine.world.add(freeBox);

      final engine = Engine.create();
      final box = _box();
      final sensor = _floor(null, true);
      engine.world.add([sensor, box]);

      final started = <Pair>[], ended = <Pair>[];
      int activeSteps = 0;
      engine.onCollisionStart(started.addAll);
      engine.onCollisionEnd(ended.addAll);
      engine.onCollisionActive((pairs) => activeSteps++);

      for (int i = 0; i < 120; i++) {
        freeEngine.update();
        engine.update();
        expect(box.position.y, freeBox.position.y, reason: 'step $i: the sensor must not change the trajectory');
        expect(box.position.x, freeBox.position.x);
        expect(box.angle, freeBox.angle);
      }

      expect(box.position.y, greaterThan(400), reason: 'the box should be well past the sensor');
      expect(started, hasLength(1));
      expect(ended, hasLength(1));
      expect(activeSteps, greaterThan(3), reason: 'the box overlaps the sensor for several steps');
      expect(started.single.isSensor, isTrue);
      expect(started.single.involves(sensor), isTrue);
      expect(started.single.involves(box), isTrue);
      expect(identical(started.single, ended.single), isTrue);
    });

    test('a dynamic sensor body falls through the floor but still reports the contact', () {
      final engine = Engine.create();
      final ghost = Bodies.rectangle(200, 250, 40, 40, BodyOptions(isSensor: true));
      engine.world.add([_floor(), ghost]);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      _step(engine, 200);

      expect(ghost.position.y, greaterThan(600));
      expect(starts, 1);
    });

    test('turning a resting body into a sensor lets it fall through; turning it back makes it solid again', () {
      final engine = Engine.create();
      final box = _box();
      final lowerFloor = Bodies.rectangle(200, 610, 600, 20, BodyOptions(isStatic: true)); // top at y = 600
      engine.world.add([_floor(), lowerFloor, box]);
      _step(engine, 200);
      expect(box.position.y, closeTo(_restingY, 0.01));

      box.isSensor = true;
      _step(engine, 30);
      expect(box.position.y, greaterThan(_restingY + 40), reason: 'the sensor box sinks through the upper floor');

      box.isSensor = false;
      _step(engine, 300);
      expect(box.position.y, closeTo(580.05, 0.01), reason: 'solid again: it lands on the lower floor');
    });
  });

  group('static bodies', () {
    test('two overlapping static bodies never produce a pair, an event, or any movement', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(100, 100, 80, 80, BodyOptions(isStatic: true));
      final b = Bodies.rectangle(130, 120, 80, 80, BodyOptions(isStatic: true));
      engine.world.add([a, b]);
      int events = 0;
      engine.on('collisionStart collisionActive collisionEnd', (event) => events++);

      _step(engine, 60);

      expect(engine.pairs.list, isEmpty);
      expect(events, 0);
      expect(a.position.x, 100);
      expect(a.position.y, 100);
      expect(b.position.x, 130);
      expect(b.position.y, 120);
    });

    test('a static body ignores gravity, forces and velocity', () {
      final engine = Engine.create();
      final wall = Bodies.rectangle(100, 100, 80, 80, BodyOptions(isStatic: true));
      engine.world.add(wall);

      for (int i = 0; i < 60; i++) {
        wall.applyForce(wall.position, Vector(0.5, 0.5));
        engine.update();
      }

      expect(wall.position.x, 100);
      expect(wall.position.y, 100);
      expect(wall.angle, 0);
      expect(wall.inverseMass, 0);
      expect(wall.inverseInertia, 0);
    });

    test('setStatic(false) on a body touching a static floor: it stays on the floor instead of falling through', () {
      final engine = Engine.create();
      final floor = _floor();
      // Created static, resting exactly on the floor, and stepped so the broadphase has seen both as static.
      final box = Bodies.rectangle(200, 280, 40, 40, BodyOptions(isStatic: true));
      engine.world.add([floor, box]);
      _step(engine, 30);
      expect(box.position.y, 280);
      expect(engine.pairs.list, isEmpty);

      box.setStatic(false);
      _step(engine, 200);

      expect(box.isStatic, isFalse);
      expect(box.position.y, closeTo(_restingY, 0.01), reason: 'the box must rest on the floor');
      expect(engine.pairs.list.where((p) => p.isActive), hasLength(1));
    });

    test('setStatic(false) on a body overlapping a static wall: the two are pushed apart', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(100, 100, 80, 80, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(150, 100, 40, 40, BodyOptions(isStatic: true)); // overlaps the wall by 10
      engine.world.add([wall, box]);
      _step(engine, 10);
      expect(box.position.x, 150);

      box.setStatic(false);
      _step(engine, 120);

      // Wall right face at x = 140, box left face at box.x - 20.
      expect(box.position.x - 20, greaterThan(140 - 0.1), reason: 'the overlap must be resolved');
      expect(wall.position.x, 100);
    });

    test('setStatic(false) on a platform that carries a box: both fall and stack on the floor below', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 150, 100, 20, BodyOptions(isStatic: true)); // top at y = 140
      final rider = Bodies.rectangle(200, 119, 40, 40);
      engine.world.add([_floor(), platform, rider]);
      _step(engine, 120);
      expect(rider.position.y, closeTo(120.05, 0.01), reason: 'the rider rests on the static platform');

      platform.setStatic(false);
      _step(engine, 400);

      expect(platform.position.y, closeTo(290, 0.6), reason: 'the platform rests on the floor');
      expect(rider.position.y, closeTo(260, 1.2), reason: 'the rider rests on the platform');
      expect(platform.mass, closeTo(100 * 20 * 0.001, 1e-9), reason: 'the original mass is restored');
    });

    test('setStatic(true) on a moving body stops it for good', () {
      final engine = Engine.create();
      final box = _box();
      box.setVelocity(Vector(3, 0));
      box.setAngularVelocity(0.1);
      engine.world.add(box);
      _step(engine, 20);
      expect(box.speed, greaterThan(3));

      box.setStatic(true);
      final Vector position = box.position.clone();
      final double angle = box.angle;
      _step(engine, 60);

      expect(box.isStatic, isTrue);
      expect(box.position.x, position.x);
      expect(box.position.y, position.y);
      expect(box.angle, angle);
      expect(box.speed, 0);
      expect(box.angularSpeed, 0);
      expect(box.angularVelocity, 0);
    });

    test('setStatic(true) also zeroes the body.velocity vector (Matter.js leaves it stale)', () {
      final engine = Engine.create();
      final box = _box();
      box.setVelocity(Vector(3, 0));
      engine.world.add(box);
      _step(engine, 20);
      expect(box.velocity.y, greaterThan(2), reason: 'test setup: the box is falling');

      box.setStatic(true);
      expect(box.velocity.x, 0, reason: 'immediately, before any update');
      expect(box.velocity.y, 0);

      _step(engine, 5);
      expect(box.velocity.x, 0);
      expect(box.velocity.y, 0);
    });

    test('a body made static and dynamic again gets its mass, inertia, friction and restitution back', () {
      final box = Bodies.rectangle(0, 0, 40, 20, BodyOptions(friction: 0.3, restitution: 0.6));
      final double mass = box.mass, inertia = box.inertia, density = box.density;

      box.setStatic(true);
      expect(box.mass, double.infinity);
      expect(box.inverseMass, 0);
      expect(box.inverseInertia, 0);
      expect(box.friction, 1);
      expect(box.restitution, 0);

      box.setStatic(false);
      expect(box.mass, mass);
      expect(box.inertia, inertia);
      expect(box.density, density);
      expect(box.inverseMass, closeTo(1 / mass, 1e-15));
      expect(box.inverseInertia, closeTo(1 / inertia, 1e-15));
      expect(box.friction, 0.3);
      expect(box.restitution, 0.6);
    });

    test('a box dropped on a body that became static mid-fall lands on it', () {
      final engine = Engine.create();
      final ledge = Bodies.rectangle(200, 150, 100, 20); // dynamic, falling
      final box = Bodies.rectangle(200, 60, 40, 40);
      engine.world.add([ledge, box]);
      _step(engine, 10);

      ledge.setStatic(true);
      final double ledgeTop = ledge.position.y - 10;
      _step(engine, 300);

      expect(ledge.position.y - 10, ledgeTop, reason: 'the ledge is frozen in place');
      expect(box.position.y, closeTo(ledgeTop - 20 + 0.05, 0.01), reason: 'the box rests on the frozen ledge');
    });
  });
}
