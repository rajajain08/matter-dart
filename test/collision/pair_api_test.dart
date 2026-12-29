// What a pair tells a collision listener: the normal towards a body, how hard the contact began, and where.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('Pair.normalFor', () {
    test('points up for a box standing on the floor, and down for the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 280, 40, 40);
      engine.world.add([floor, box]);
      Pair? seen;
      engine.onCollisionStart((pairs) => seen ??= pairs.single);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }

      final Pair pair = seen!;
      final Vector onBox = pair.normalFor(box);
      expect(onBox.x, closeTo(0, 1e-9));
      expect(onBox.y, closeTo(-1, 1e-9), reason: 'the floor pushes the box up the screen');
      final Vector onFloor = pair.normalFor(floor);
      expect(onFloor.y, closeTo(1, 1e-9));
      expect(onBox.magnitude(), closeTo(1, 1e-12));
    });

    test('is the same whichever of the two bodies was created first', () {
      for (final bool floorFirst in [true, false]) {
        final engine = Engine.create();
        final Body floor, ball;
        if (floorFirst) {
          floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
          ball = Bodies.circle(200, 290, 15);
        } else {
          ball = Bodies.circle(200, 290, 15);
          floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
        }
        engine.world.add([floor, ball]);
        engine.update();
        engine.update();

        final Pair pair = engine.pairs.list.single;
        expect(pair.normalFor(ball).y, closeTo(-1, 1e-9), reason: 'floor first: $floorFirst');
        expect(pair.normalFor(floor).y, closeTo(1, 1e-9));
      }
    });

    test('accepts a compound body or one of its parts', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final left = Bodies.rectangle(180, 280, 40, 40);
      final compound = Body.create(BodyOptions(parts: [left, Bodies.rectangle(220, 280, 40, 40)]));
      engine.world.add([floor, compound]);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }

      final Pair pair = engine.pairs.list.firstWhere((pair) => pair.involves(left));
      expect(pair.normalFor(compound).y, closeTo(-1, 1e-9));
      expect(pair.normalFor(left).y, closeTo(-1, 1e-9));
      expect(pair.normalFor(floor).y, closeTo(1, 1e-9));
    });

    test('returns a vector of its own, and refuses a body that is not in the pair', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 100, 40, 40);
      final pair = Pair(Detector.collides(a, b), 0);

      final Vector normal = pair.normalFor(a);
      normal.x = 99;
      expect(pair.normalFor(a).x, closeTo(-1, 1e-9), reason: 'a is to the left of b: it is pushed to the left');
      expect(() => pair.normalFor(Bodies.circle(0, 0, 5)), throwsArgumentError);
    });
  });

  group('Pair.impactSpeed', () {
    double landing({required double fall, int subSteps = 1}) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(200, 285 - fall, 15, BodyOptions(frictionAir: 0));
      engine.world.add([floor, ball]);
      double? impact;
      engine.onCollisionStart((pairs) => impact ??= pairs.single.impactSpeed);
      for (int i = 0; i < 400 && impact == null; i++) {
        engine.update();
      }
      return impact!;
    }

    test('is the closing speed along the normal, in units per 1/60 s', () {
      // A fall of h under a gravity of 0.2778 per step per step ends at about sqrt(2 * 0.2778 * h).
      expect(landing(fall: 50), closeTo(5.3, 0.4));
      expect(landing(fall: 200), closeTo(10.5, 0.4));
    });

    test('does not depend on the sub-step count', () {
      expect(landing(fall: 200, subSteps: 4), closeTo(landing(fall: 200), 0.4));
    });

    test('counts only the part of the velocity along the normal', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(400, 200, 20, 800, BodyOptions(isStatic: true));
      final ball = Bodies.circle(300, 200, 15, BodyOptions(frictionAir: 0));
      ball.setVelocity(Vector(3, 4));
      engine.world.add([wall, ball]);
      double? impact;
      engine.onCollisionStart((pairs) => impact ??= pairs.single.impactSpeed);
      for (int i = 0; i < 100 && impact == null; i++) {
        engine.update();
      }

      expect(impact, closeTo(3, 1e-9));
    });

    test('adds up the speeds of two bodies that meet head on', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final a = Bodies.circle(100, 200, 15, BodyOptions(frictionAir: 0));
      final b = Bodies.circle(300, 200, 15, BodyOptions(frictionAir: 0));
      a.setVelocity(Vector(4, 0));
      b.setVelocity(Vector(-2, 0));
      engine.world.add([a, b]);
      double? impact;
      engine.onCollisionStart((pairs) => impact ??= pairs.single.impactSpeed);
      for (int i = 0; i < 100 && impact == null; i++) {
        engine.update();
      }

      expect(impact, closeTo(6, 1e-9));
    });

    test('keeps its value while the contact lasts, and is measured again when the bodies meet again', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(200, 185, 15, BodyOptions(frictionAir: 0, restitution: 0.6));
      engine.world.add([floor, ball]);
      final List<double> starts = [];
      double? duringContact;
      engine
        ..onCollisionStart((pairs) => starts.add(pairs.single.impactSpeed))
        ..onCollisionActive((pairs) => duringContact = pairs.single.impactSpeed)
        ..onCollisionEnd((pairs) {
          if (starts.length == 1) expect(pairs.single.impactSpeed, starts.single);
        });
      for (int i = 0; i < 300; i++) {
        engine.update();
      }

      expect(starts.length, greaterThan(2), reason: 'test setup: it bounced a few times');
      expect(starts[1], lessThan(starts[0]), reason: 'each bounce is slower than the one before');
      expect(starts[1], closeTo(starts[0] * 0.6, 0.6));
      expect(duringContact, starts.last);
    });

    test('is 0 for bodies that are not approaching', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 100, 40, 40);
      a.setVelocity(Vector(-2, 0)); // moving away from b
      final pair = Pair(Detector.collides(a, b), 0);
      pair
        ..update(pair.collision, 0)
        ..startContact();
      expect(pair.impactSpeed, 0);
    });
  });

  group('Pair.contactPoint', () {
    test('is where a ball touches the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(230, 280, 15);
      engine.world.add([floor, ball]);
      Vector? point;
      engine.onCollisionStart((pairs) => point ??= pairs.single.contactPoint);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }

      expect(point!.x, closeTo(230, 1e-6));
      expect(point!.y, closeTo(300, 0.5));
    });

    test('is the middle of the two contact points of a box lying on the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(260, 280, 40, 40);
      engine.world.add([floor, box]);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }

      final Vector point = engine.pairs.list.single.contactPoint!;
      expect(point.x, closeTo(260, 1e-6));
      expect(point.y, closeTo(300, 0.5));
    });

    test('is still there in a collisionEnd listener: where the bodies last touched', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(400, 200, 20, 800, BodyOptions(isStatic: true));
      final ball = Bodies.circle(300, 200, 15, BodyOptions(frictionAir: 0, restitution: 1));
      ball.setVelocity(Vector(5, 0));
      engine.world.add([wall, ball]);
      Vector? last;
      engine.onCollisionEnd((pairs) => last = pairs.single.contactPoint);
      for (int i = 0; i < 100; i++) {
        engine.update();
      }

      expect(last, isNotNull);
      expect(last!.x, closeTo(390, 1e-6));
      expect(last!.y, closeTo(200, 1e-6));
    });
  });
}
