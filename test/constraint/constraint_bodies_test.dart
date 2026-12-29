// How a constraint treats the bodies at its ends: static bodies that turn, bodies that have left the world, and what
// its damping does to the velocity a body reports.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  group('an anchor on a static body turns with the body', () {
    // Matter.js 0.17.1 (checked with node) only rotates the anchors of dynamic bodies: after a quarter turn of the
    // wheel `pointA` is still { x: 50, y: 0 }.
    test('a rope tied to the rim of a static wheel follows the rim when the wheel is turned by hand', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wheel = Bodies.rectangle(200, 200, 100, 20, BodyOptions(isStatic: true));
      final bob = Bodies.circle(250, 260, 10);
      final rope = Constraint(bodyA: wheel, pointA: Vector(50, 0), bodyB: bob);
      engine.world.add([wheel, bob, rope]);

      // A quarter turn, one degree per update.
      for (int i = 0; i < 90; i++) {
        wheel.setAngle(wheel.angle + math.pi / 180, true);
        engine.update();
      }

      // The point of the wheel the rope was tied to is now straight below the axle.
      final Vector anchor = rope.worldPointA;
      expect(anchor.x, closeTo(200, 0.01));
      expect(anchor.y, closeTo(250, 0.01));
      expect(Vector.distance(anchor, bob.position), closeTo(60, 2), reason: 'and the bob has been taken along');
    });

    test('a static body that does not turn leaves its anchors exactly alone', () {
      final engine = Engine.create();
      final beam = Bodies.rectangle(200, 100, 200, 20, BodyOptions(isStatic: true, angle: 0.3));
      final bob = Bodies.circle(260, 200, 10);
      final rope = Constraint(bodyA: beam, pointA: Vector(60, 10), bodyB: bob, pointB: Vector(0, -5));
      engine.world.add([beam, bob, rope]);
      run(engine, 120);

      expect(rope.pointA.x, 60);
      expect(rope.pointA.y, 10);
    });
  });

  group('a constraint whose body has left the world', () {
    // Matter.js 0.17.1 (checked with node, same scene): the box still in the world falls 54 units in a second
    // instead of 434, held back by the removed one, and the removed box comes back with its outline 9.1 units away
    // from its position.
    ({Engine engine, Body a, Body b, Body free, Constraint rod}) scene() {
      final engine = Engine.create();
      final a = Bodies.rectangle(200, 100, 20, 20);
      final b = Bodies.rectangle(260, 100, 20, 20);
      final free = Bodies.rectangle(400, 100, 20, 20);
      final rod = Constraint(bodyA: a, bodyB: b);
      engine.world.add([a, b, rod, free]);
      engine.update();

      engine.world.remove(b); // the constraint is forgotten in the world
      run(engine, 60);
      return (engine: engine, a: a, b: b, free: free, rod: rod);
    }

    test('is not solved: the body at its other end falls like a free body', () {
      final s = scene();
      expect(s.a.position.y, closeTo(s.free.position.y, 1e-6));
      expect(s.a.angle, closeTo(0, 1e-9));
    });

    test('leaves the removed body alone', () {
      final s = scene();
      final Vector outline = Vertices.centre(s.b.vertices);
      expect(Vector.distance(s.b.position, outline), lessThan(1e-9));
      expect(s.b.constraintImpulse.x, 0);
      expect(s.b.constraintImpulse.y, 0);
    });

    test('works again when the body comes back', () {
      final s = scene();
      s.b.setPosition(Vector(s.a.position.x + 60, s.a.position.y));
      s.engine.world.add(s.b);
      run(s.engine, 60);

      expect(Vector.distance(s.a.position, s.b.position), closeTo(60, 1));
      final Vector outline = Vertices.centre(s.b.vertices);
      expect(Vector.distance(s.b.position, outline), lessThan(1e-6));
    });

    test('a constraint to a static body that was never added to the world still holds', () {
      final engine = Engine.create();
      final anchor = Bodies.rectangle(200, 100, 20, 20, BodyOptions(isStatic: true)); // not in the world
      final bob = Bodies.circle(200, 160, 10);
      engine.world.add([bob, Constraint(bodyA: anchor, bodyB: bob)]);
      run(engine, 120);

      expect(Vector.distance(anchor.position, bob.position), closeTo(60, 1));
    });
  });

  group('the velocity of a body on a damped constraint', () {
    double restingSpeed(double damping, {int subSteps = 1}) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      final bob = Bodies.circle(300, 250, 20);
      engine.world.add([bob, Constraint(pointA: Vector(300, 100), bodyB: bob, stiffness: 0.15, damping: damping)]);
      run(engine, 1200); // 20 seconds: long settled
      final double before = bob.position.y;
      engine.update();
      expect(bob.position.y - before, closeTo(0, 1e-9), reason: 'test setup: the bob does not move');
      return bob.speed;
    }

    test('a bob hanging still on a damped spring reports no speed', () {
      // Before: 0.034 per step, a HUD reading of 2 units per second for a body that does not move. The damper works
      // on the velocity the bob has in the middle of the step, which includes the pull that the spring takes back.
      expect(restingSpeed(0), closeTo(0, 1e-9));
      expect(restingSpeed(0.1), closeTo(0, 1e-9));
      expect(restingSpeed(0.5), closeTo(0, 1e-9));
      expect(restingSpeed(0.1, subSteps: 3), closeTo(0, 1e-9));
    });

    test('a chassis standing still on two damped springs reports no speed', () {
      final engine = Engine.create();
      final filter = CollisionFilter(group: Body.nextGroup(true));
      final chassis = Bodies.rectangle(200, 150, 130, 28, BodyOptions(collisionFilter: filter));
      final wheels = [
        for (final double dx in [-46, 46]) Bodies.circle(200 + dx, 176, 24, BodyOptions(collisionFilter: filter)),
      ];
      engine.world.add([chassis, ...wheels, Bodies.rectangle(200, 250, 2000, 100, BodyOptions(isStatic: true))]);
      for (int i = 0; i < 2; i++) {
        final double dx = i == 0 ? -46 : 46;
        engine.world.add([
          Constraint(bodyA: chassis, pointA: Vector(dx.sign * 8, 10), bodyB: wheels[i], stiffness: 1),
          Constraint(bodyA: chassis, pointA: Vector(dx, -10), bodyB: wheels[i], stiffness: 0.15, damping: 0.1),
        ]);
      }
      run(engine, 600);
      final Vector before = chassis.position.clone();
      engine.update();

      expect(Vector.distance(before, chassis.position), lessThan(0.002), reason: 'test setup: it stands still');
      expect(chassis.speed, lessThan(0.003));
    });

    test('a body swinging on a damped spring reports the velocity it will go on with', () {
      // Damping only ever takes speed away: where the solved velocity is the smaller, that is what is reported.
      final engine = Engine.create();
      engine.gravity.y = 0;
      final bob = Bodies.circle(300, 250, 20, BodyOptions(frictionAir: 0));
      final spring = Constraint(pointA: Vector(300, 100), bodyB: bob, stiffness: 0.05, damping: 0.2);
      engine.world.add([bob, spring]);
      bob.setVelocity(Vector(0, 6));
      run(engine, 5);
      final Vector reported = bob.velocity.clone();
      expect(reported.y.abs(), greaterThan(0.2), reason: 'test setup: it is moving');

      engine.world.remove(spring);
      final Vector before = bob.position.clone();
      engine.update();

      expect(bob.position.y - before.y, closeTo(reported.y, 1e-9));
      expect(bob.position.x - before.x, closeTo(reported.x, 1e-9));
    });
  });
}
