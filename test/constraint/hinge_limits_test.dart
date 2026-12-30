import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const double _quarterTurn = math.pi / 2;

void main() {
  group('Constraint.hinge', () {
    test('is a zero-length constraint through the given world point', () {
      final frame = Bodies.rectangle(180, 300, 40, 200, BodyOptions(isStatic: true));
      final door = Bodies.rectangle(250, 300, 100, 12);
      final hinge = Constraint.hinge(bodyA: frame, bodyB: door, anchor: Vector(200, 300));

      expect(hinge.length, 0);
      expect(hinge.stiffness, 0.7, reason: 'the default of every pin');
      expect(hinge.label, 'Hinge');
      expect(hinge.pointA.x, 20);
      expect(hinge.pointA.y, 0);
      expect(hinge.pointB.x, -50);
      expect(hinge.pointB.y, 0);
      expect(hinge.worldPointA.x, 200);
      expect(hinge.worldPointB.x, 200);
      expect(hinge.render.type, ConstraintRenderType.pin);
      expect(hinge.minAngle, isNull);
      expect(hinge.maxAngle, isNull);
      expect(hinge.jointAngle, 0);
    });

    test('without a first body the anchor is a point in the world', () {
      final door = Bodies.rectangle(250, 300, 100, 12);
      final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: -0.5, maxAngle: 1);

      expect(hinge.bodyA, isNull);
      expect(hinge.pointA.x, 200);
      expect(hinge.pointA.y, 300);
      expect(hinge.minAngle, -0.5);
      expect(hinge.maxAngle, 1);
    });
  });

  group('jointAngle', () {
    test('is measured from the pose the bodies were created in', () {
      final a = Bodies.rectangle(100, 100, 80, 10, BodyOptions(angle: 0.4));
      final b = Bodies.rectangle(180, 100, 80, 10, BodyOptions(angle: 1));
      final joint = Constraint.hinge(bodyA: a, bodyB: b, anchor: Vector(140, 100));

      expect(joint.referenceAngle, closeTo(0.6, 1e-12));
      expect(joint.jointAngle, 0);

      b.setAngle(1.5);
      expect(joint.jointAngle, closeTo(0.5, 1e-12));
      a.setAngle(0.6);
      expect(joint.jointAngle, closeTo(0.3, 1e-12), reason: 'bodyB relative to bodyA');

      joint.referenceAngle += joint.jointAngle;
      expect(joint.jointAngle, closeTo(0, 1e-12), reason: 'this pose is now zero');
    });

    test('with one body is how far that body has turned, on whichever end it is', () {
      final onB = Bodies.rectangle(250, 300, 100, 12, BodyOptions(angle: 0.2));
      final onA = Bodies.rectangle(250, 300, 100, 12, BodyOptions(angle: 0.2));
      final asB = Constraint(pointA: Vector(200, 300), bodyB: onB, pointB: Vector(-50, 0), length: 0);
      final asA = Constraint(bodyA: onA, pointA: Vector(-50, 0), pointB: Vector(200, 300), length: 0);

      onB.setAngle(0.5);
      onA.setAngle(0.5);
      expect(asB.jointAngle, closeTo(0.3, 1e-12));
      expect(asA.jointAngle, closeTo(0.3, 1e-12));
    });

    test('counts whole turns', () {
      final wheel = Bodies.circle(300, 300, 30);
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300));

      wheel.setAngle(3 * math.pi);
      expect(axle.jointAngle, closeTo(3 * math.pi, 1e-12));
    });
  });

  group('a door on a hinge with stops at 0 and 90 degrees', () {
    // The door lies level to the right of its hinge. Gravity swings it down (clockwise on screen, a positive
    // angle) to hang straight below the hinge, which is where the stop at 90 degrees is.
    for (final bool onFrame in [false, true]) {
      final String where = onFrame ? 'on a static frame' : 'on a point in the world';

      test('falls open to 90 degrees and rests against the stop ($where)', () {
        final engine = Engine();
        final frame = Bodies.rectangle(180, 300, 40, 200, BodyOptions(isStatic: true));
        final door = Bodies.rectangle(250, 300, 100, 12, BodyOptions(frictionAir: 0));
        // The door passes in front of its frame.
        frame.collisionFilter.group = -1;
        door.collisionFilter.group = -1;
        final hinge = Constraint.hinge(
          bodyA: onFrame ? frame : null,
          bodyB: door,
          anchor: Vector(200, 300),
          minAngle: 0,
          maxAngle: _quarterTurn,
        );
        engine.world.add([if (onFrame) frame, door, hinge]);

        double fastest = 0;
        for (int i = 0; i < 300; i++) {
          engine.update();
          expect(hinge.jointAngle, lessThan(_quarterTurn + 1e-9), reason: 'step $i');
          expect(hinge.jointAngle, greaterThan(-1e-9), reason: 'step $i');
          expect(hinge.currentLength, lessThan(0.05), reason: 'step $i: the hinge holds');
          fastest = math.max(fastest, door.angularSpeed);
        }
        expect(fastest, greaterThan(0.05), reason: 'it swung down at speed: without the stop it would swing on');
        expect(hinge.jointAngle, closeTo(_quarterTurn, 1e-9));
        expect(door.angularSpeed, lessThan(1e-9), reason: 'at rest against the stop, not bouncing off it');
        expect(door.position.x, closeTo(200, 0.01));
        expect(door.position.y, closeTo(350, 0.01));
      });

      test('pushed shut hard, it stops at 0 and falls open again ($where)', () {
        final engine = Engine();
        final frame = Bodies.rectangle(180, 300, 40, 200, BodyOptions(isStatic: true));
        final door = Bodies.rectangle(250, 300, 100, 12, BodyOptions(frictionAir: 0));
        // The door passes in front of its frame.
        frame.collisionFilter.group = -1;
        door.collisionFilter.group = -1;
        final hinge = Constraint.hinge(
          bodyA: onFrame ? frame : null,
          bodyB: door,
          anchor: Vector(200, 300),
          minAngle: 0,
          maxAngle: _quarterTurn,
        );
        engine.world.add([if (onFrame) frame, door, hinge]);
        for (int i = 0; i < 120; i++) {
          engine.update();
        }

        // A sixth of a radian per step: it would go round several times.
        door.setAngularVelocity(-0.17);
        double least = double.infinity, fastestAfter = 0;
        for (int i = 0; i < 300; i++) {
          engine.update();
          least = math.min(least, hinge.jointAngle);
          expect(hinge.jointAngle, greaterThan(-1e-9), reason: 'step $i');
          expect(hinge.jointAngle, lessThan(_quarterTurn + 1e-9), reason: 'step $i');
          expect(hinge.currentLength, lessThan(0.5), reason: 'step $i: the hinge holds through the slam');
          if (i > 12) fastestAfter = math.max(fastestAfter, door.angularSpeed);
        }
        expect(least, lessThan(0.01), reason: 'it reached the stop at 0');
        expect(fastestAfter, lessThan(0.08), reason: 'the stop took the speed of the push and gave none back');
        expect(hinge.jointAngle, closeTo(_quarterTurn, 1e-9), reason: 'and gravity opened it again');
        expect(door.angularSpeed, lessThan(1e-9));
      });
    }

    test('a stop does not add energy: a door thrown against it again and again never comes back faster', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final door = Bodies.rectangle(250, 300, 100, 12, BodyOptions(frictionAir: 0));
      final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: _quarterTurn);
      engine.world.add([door, hinge]);

      for (int round = 0; round < 20; round++) {
        door.setAngularVelocity(round.isEven ? 0.1 : -0.1);
        for (int i = 0; i < 60; i++) {
          engine.update();
          expect(door.angularSpeed, lessThan(0.1 + 1e-9), reason: 'round $round step $i');
          expect(hinge.jointAngle, inInclusiveRange(-1e-9, _quarterTurn + 1e-9), reason: 'round $round step $i');
        }
        expect(door.angularSpeed, lessThan(1e-4), reason: 'round $round: stopped at the stop');
        expect(door.speed, lessThan(1e-2), reason: 'round $round');
        expect(hinge.jointAngle, closeTo(round.isEven ? _quarterTurn : 0, 2e-3));
      }
    });

    test('the stops turn with a static frame that is turned by hand', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final frame = Bodies.rectangle(200, 300, 40, 40, BodyOptions(isStatic: true));
      final door = Bodies.rectangle(250, 300, 100, 12, BodyOptions(frictionAir: 0));
      final hinge = Constraint.hinge(bodyA: frame, bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: 0.5);
      engine.world.add([frame, door, hinge]);

      // Turn the frame a radian clockwise: the door, which may not be behind it, is taken along.
      for (int i = 0; i < 100; i++) {
        frame.setAngle(frame.angle + 0.01);
        engine.update();
        expect(hinge.jointAngle, greaterThan(-1e-9), reason: 'step $i');
      }
      expect(frame.angle, closeTo(1, 1e-9));
      expect(door.angle, greaterThan(1 - 1e-9));
      expect(door.angle, lessThan(1.5 + 1e-9));
    });
  });

  group('an elbow', () {
    // Two bars end to end, joined where they meet. The forearm may bend clockwise (down on screen) up to 2 radians
    // and not at all the other way.
    ({Engine engine, Body upper, Body fore, Constraint elbow}) arm() {
      final engine = Engine();
      engine.gravity.scale = 0;
      final upper = Bodies.rectangle(250, 300, 100, 16, BodyOptions(frictionAir: 0));
      final fore = Bodies.rectangle(350, 300, 100, 16, BodyOptions(frictionAir: 0));
      final elbow = Constraint.hinge(bodyA: upper, bodyB: fore, anchor: Vector(300, 300), minAngle: 0, maxAngle: 2);
      // Joined bodies do not collide with each other.
      upper.collisionFilter.group = -1;
      fore.collisionFilter.group = -1;
      engine.world.add([upper, fore, elbow]);
      return (engine: engine, upper: upper, fore: fore, elbow: elbow);
    }

    test('bends the way it is made to', () {
      final scene = arm();
      scene.fore.setAngularVelocity(0.05);

      double most = 0;
      for (int i = 0; i < 400; i++) {
        scene.engine.update();
        most = math.max(most, scene.elbow.jointAngle);
        expect(scene.elbow.jointAngle, lessThan(2 + 0.02), reason: 'step $i');
        expect(scene.elbow.jointAngle, greaterThan(-0.02), reason: 'step $i');
      }
      expect(most, greaterThan(1.9), reason: 'it bent all the way to its stop');
    });

    test('does not bend backwards: pushed that way, the whole arm turns as one', () {
      final scene = arm();
      scene.fore.setAngularVelocity(-0.05);

      for (int i = 0; i < 400; i++) {
        scene.engine.update();
        expect(scene.elbow.jointAngle, greaterThan(-0.02), reason: 'step $i');
        expect(scene.elbow.jointAngle, lessThan(0.1), reason: 'step $i: straight, or nearly');
        expect(scene.elbow.currentLength, lessThan(1), reason: 'step $i: the joint holds');
      }
      expect(scene.upper.angle, lessThan(-1), reason: 'the upper arm was taken round');
      expect(scene.fore.angle, closeTo(scene.upper.angle, 0.02));
      expect(scene.upper.angularVelocity, closeTo(scene.fore.angularVelocity, 1e-3));
    });

    test('shares the correction by how easily each body turns', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      // A heavy wheel and a light paddle on the same centre: the paddle is the one that gives way.
      final wheel = Bodies.circle(300, 300, 60, BodyOptions(frictionAir: 0, density: 0.01));
      final paddle = Bodies.rectangle(300, 300, 80, 10, BodyOptions(frictionAir: 0));
      wheel.collisionFilter.group = -1;
      paddle.collisionFilter.group = -1;
      final joint = Constraint.hinge(bodyA: wheel, bodyB: paddle, anchor: Vector(300, 300), minAngle: 0, maxAngle: 0);
      engine.world.add([wheel, paddle, joint]);
      final double momentum = paddle.inertia * 0.1;
      paddle.setAngularVelocity(0.1);

      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      // Locked together, they turn at the speed that keeps the angular momentum the paddle had.
      final double together = momentum / (wheel.inertia + paddle.inertia);
      expect(joint.jointAngle, closeTo(0, 1e-9));
      expect(wheel.angularVelocity, closeTo(together, together * 1e-6));
      expect(paddle.angularVelocity, closeTo(together, together * 1e-6));
      expect(together, lessThan(0.1 / 50), reason: 'the wheel is much the heavier');
    });
  });

  group('an arm on a wheel', () {
    test('is limited relative to the wheel, however far the wheel has turned', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final wheel = Bodies.circle(300, 300, 50, BodyOptions(frictionAir: 0, density: 0.01));
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300));
      // An arm hinged on the rim, pointing outwards, which may swing 0.4 radians either way.
      final arm = Bodies.rectangle(390, 300, 80, 10, BodyOptions(frictionAir: 0));
      wheel.collisionFilter.group = -1;
      arm.collisionFilter.group = -1;
      final joint = Constraint.hinge(bodyA: wheel, bodyB: arm, anchor: Vector(350, 300), minAngle: -0.4, maxAngle: 0.4);
      engine.world.add([wheel, axle, arm, joint]);
      wheel.setAngularVelocity(0.05);

      double least = 0, most = 0;
      for (int i = 0; i < 600; i++) {
        engine.update();
        least = math.min(least, joint.jointAngle);
        most = math.max(most, joint.jointAngle);
        expect(joint.jointAngle, inInclusiveRange(-0.4 - 0.02, 0.4 + 0.02), reason: 'step $i');
      }
      expect(wheel.angle, greaterThan(2 * math.pi), reason: 'the wheel went right round');
      expect(least, lessThan(-0.39), reason: 'the arm trailed behind, against its stop');
      expect(arm.angle, greaterThan(wheel.angle - 0.4 - 0.02), reason: 'and went round with the wheel');
      expect(most, lessThan(0.4 + 0.02));
    });
  });

  group('a chain of three limited links', () {
    test('stays within its limits for 20 seconds', () {
      final engine = Engine();
      final links = <Body>[];
      final joints = <Constraint>[];
      for (int i = 0; i < 3; i++) {
        // Level, end to end, from the hook at (300, 100).
        final link = Bodies.rectangle(330 + 60.0 * i, 100, 60, 10);
        link.collisionFilter.group = -1;
        joints.add(
          Constraint.hinge(
            bodyA: i == 0 ? null : links.last,
            bodyB: link,
            anchor: Vector(300 + 60.0 * i, 100),
            // The first link may hang anywhere from level to straight down; the others bend half a radian.
            minAngle: i == 0 ? 0 : -0.5,
            maxAngle: i == 0 ? _quarterTurn : 0.5,
          ),
        );
        links.add(link);
      }
      engine.world.add([...links, ...joints]);

      double worst = 0, worstGap = 0, mostBend = 0;
      for (int step = 0; step < 1200; step++) {
        // A shove now and then keeps it swinging against its stops.
        if (step % 150 == 75) links.last.applyImpulse(Vector(step % 300 == 75 ? -8 : 8, 0) * links.last.mass);
        engine.update();
        for (final Constraint joint in joints) {
          final double angle = joint.jointAngle;
          worst = math.max(worst, math.max(joint.minAngle! - angle, angle - joint.maxAngle!));
          worstGap = math.max(worstGap, joint.currentLength);
        }
        mostBend = math.max(mostBend, joints[1].jointAngle.abs());
      }
      expect(mostBend, greaterThan(0.45), reason: 'the stops were reached');
      // Measured: 0.032 radians (under 2 degrees) beyond a stop at the worst moment of a shove, and joints that
      // open by 0.86 units. Between two free bodies the stop and the pin take a few iterations to agree.
      expect(worst, lessThan(0.05));
      expect(worstGap, lessThan(1.5));
      for (final Body link in links) {
        expect(link.position.x.isFinite && link.position.y.isFinite, isTrue);
      }
    });
  });

  group('inside its limits a hinge is a plain pin', () {
    test('a limited door moves exactly as an unlimited one until it first reaches a stop', () {
      ({Engine engine, Body door, Constraint hinge}) scene({required bool limited}) {
        final engine = Engine();
        final door = Bodies.rectangle(250, 300, 100, 12);
        final hinge = Constraint.hinge(
          bodyB: door,
          anchor: Vector(200, 300),
          minAngle: limited ? -0.2 : null,
          maxAngle: limited ? 1.2 : null,
        );
        engine.world.add([door, hinge]);
        return (engine: engine, door: door, hinge: hinge);
      }

      final limited = scene(limited: true), plain = scene(limited: false);
      int same = 0;
      for (int step = 0; step < 200; step++) {
        limited.engine.update();
        plain.engine.update();
        if (plain.hinge.jointAngle > 1.2) break;
        expect(limited.door.angle, plain.door.angle, reason: 'step $step');
        expect(limited.door.position.x, plain.door.position.x, reason: 'step $step');
        expect(limited.door.position.y, plain.door.position.y, reason: 'step $step');
        expect(limited.door.angularVelocity, plain.door.angularVelocity, reason: 'step $step');
        same++;
      }
      expect(same, greaterThan(20), reason: 'the fall to the stop takes a while');
      expect(limited.hinge.jointAngle, closeTo(1.2, 2e-3));
      expect(limited.hinge.jointAngle, lessThan(1.2 + 1e-9));
      expect(plain.hinge.jointAngle, greaterThan(1.2));
    });

    test('taking the limits away gives back the plain pin', () {
      final engine = Engine();
      final door = Bodies.rectangle(250, 300, 100, 12, BodyOptions(frictionAir: 0));
      final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: 0.3);
      engine.world.add([door, hinge]);
      for (int i = 0; i < 120; i++) {
        engine.update();
      }
      // Held against the stop by its weight, the pin (which is not quite rigid) leaves it a hair inside.
      expect(hinge.jointAngle, closeTo(0.3, 2e-3));
      expect(hinge.jointAngle, lessThan(0.3 + 1e-9));

      hinge.minAngle = null;
      hinge.maxAngle = null;
      double most = 0;
      for (int i = 0; i < 120; i++) {
        engine.update();
        most = math.max(most, hinge.jointAngle);
      }
      expect(most, greaterThan(_quarterTurn), reason: 'it swings past straight down, as a free pendulum does');
    });
  });
}
