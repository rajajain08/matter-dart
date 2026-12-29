// A kinematic body is a static body that the engine moves by itself at the velocity it is given. Nothing else
// moves it, and it carries, pushes and strikes the dynamic bodies it meets.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  void run(Engine engine, int updates, [double delta = 1000 / 60]) {
    for (int i = 0; i < updates; i++) {
      engine.update(delta);
    }
  }

  group('creating one', () {
    test('isKinematic: true implies isStatic', () {
      final lift = Bodies.rectangle(200, 400, 120, 20, BodyOptions(isKinematic: true));
      expect(lift.isKinematic, isTrue);
      expect(lift.isStatic, isTrue);
      expect(lift.mass, double.infinity);
      expect(lift.inverseMass, 0);
      expect(Bodies.rectangle(0, 0, 10, 10).isKinematic, isFalse);
      expect(Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true)).isKinematic, isFalse);
    });

    test('the velocity options set it moving', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(
        200,
        300,
        160,
        20,
        BodyOptions(isKinematic: true, velocity: Vector(1.5, 0), angularVelocity: 0.01),
      );
      engine.world.add(platform);
      run(engine, 100);
      expect(platform.position.x, closeTo(350, 1e-6));
      expect(platform.angle, closeTo(1, 1e-9));
    });

    test('a dynamic body can be made kinematic, and made dynamic again', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      run(engine, 10);
      final double mass = box.mass;

      box.isKinematic = true;
      expect(box.isStatic, isTrue);
      expect(box.speed, 0, reason: 'it stops when it becomes static');
      box.setVelocity(Vector(2, 0));
      final double y = box.position.y;
      run(engine, 10);
      expect(box.position.y, y, reason: 'no gravity');
      expect(box.position.x, closeTo(220, 1e-9));

      box.setStatic(false);
      expect(box.isKinematic, isFalse);
      expect(box.mass, mass);
      run(engine, 10);
      expect(box.position.y, greaterThan(y + 10), reason: 'it falls again');
      expect(box.position.x, closeTo(240, 1e-6), reason: 'and keeps the velocity it was carried at');
    });

    test('isKinematic = false leaves a static body where it stands', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
      engine.world.add(platform);
      platform.setVelocity(Vector(2, 0));
      run(engine, 10);

      platform.isKinematic = false;
      run(engine, 10);

      expect(platform.isStatic, isTrue);
      expect(platform.position.x, closeTo(220, 1e-9));
    });
  });

  group('how it moves', () {
    test('at its velocity, in a straight line, until told otherwise', () {
      final engine = Engine.create();
      final lift = Bodies.rectangle(200, 400, 120, 20, BodyOptions(isKinematic: true));
      engine.world.add(lift);
      lift.setVelocity(Vector(0.5, -1));
      run(engine, 120);

      expect(lift.position.x, closeTo(260, 1e-6));
      expect(lift.position.y, closeTo(280, 1e-6));
      expect(lift.velocity.x, closeTo(0.5, 1e-9));
      expect(lift.velocity.y, closeTo(-1, 1e-9));
      final double top = lift.vertices.map((vertex) => vertex.y).reduce(math.min);
      expect(top, closeTo(270, 1e-6), reason: 'its outline went with it');

      lift.setVelocity(Vector(0, 0));
      run(engine, 60);
      expect(lift.position.y, closeTo(280, 1e-6));
      expect(lift.speed, 0);
    });

    test('the same distance per second with 1 and 4 sub-steps, at half the time scale, and at 120 Hz', () {
      double travelPerSimulatedSecond({int subSteps = 1, double timeScale = 1, double delta = 1000 / 60}) {
        final engine = Engine.create(EngineOptions(subSteps: subSteps))..timing.timeScale = timeScale;
        final platform = Bodies.rectangle(0, 300, 160, 20, BodyOptions(isKinematic: true));
        engine.world.add(platform);
        platform.setVelocity(Vector(2, 0));
        double simulated = 0;
        while (simulated < 1000 - 1e-6) {
          engine.update(delta);
          simulated += delta * timeScale;
        }
        expect(platform.velocity.x, closeTo(2, 1e-9), reason: 'its velocity reads the same throughout');
        return platform.position.x;
      }

      expect(travelPerSimulatedSecond(), closeTo(120, 1e-6));
      expect(travelPerSimulatedSecond(subSteps: 4), closeTo(120, 1e-6));
      expect(travelPerSimulatedSecond(timeScale: 0.5), closeTo(120, 1e-6));
      expect(travelPerSimulatedSecond(delta: 1000 / 120), closeTo(120, 1e-6));
      expect(travelPerSimulatedSecond(subSteps: 3, timeScale: 0.25, delta: 1000 / 90), closeTo(120, 1e-6));
    });

    test('it turns at its angular velocity', () {
      for (final int subSteps in [1, 4]) {
        final engine = Engine.create(EngineOptions(subSteps: subSteps));
        final spinner = Bodies.rectangle(200, 200, 200, 20, BodyOptions(isKinematic: true));
        engine.world.add(spinner);
        spinner.setAngularVelocity(0.05);
        run(engine, 60);
        expect(spinner.angle, closeTo(3, 1e-9), reason: 'sub-steps: $subSteps');
        expect(spinner.angularVelocity, closeTo(0.05, 1e-9));
        expect(spinner.position.x, 200);
      }
    });

    test('gravity, forces and collisions do not move it', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
      engine.world.add(platform);
      for (int i = 0; i < 120; i++) {
        platform.applyForce(platform.position, Vector(0.5, 0.5));
        if (i % 10 == 0) {
          final rock = Bodies.rectangle(150.0 + i, 100, 40, 40, BodyOptions(density: 0.05));
          rock.setVelocity(Vector(0, 15));
          engine.world.add(rock);
        }
        engine.update();
      }

      expect(platform.position.x, 200);
      expect(platform.position.y, 300);
      expect(platform.angle, 0);
    });

    test('it never falls asleep', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
      engine.world.add(platform);
      run(engine, 300);
      expect(platform.isSleeping, isFalse);
      platform.setVelocity(Vector(1, 0));
      run(engine, 300);
      expect(platform.position.x, closeTo(500, 1e-6));
    });

    test('a time scale of 0 on the body freezes it, and it moves on when it thaws', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
      engine.world.add(platform);
      platform.setVelocity(Vector(2, 0));
      run(engine, 10);

      platform.timeScale = 0;
      run(engine, 30);
      expect(platform.position.x, closeTo(220, 1e-9));

      platform.timeScale = 1;
      run(engine, 10);
      expect(platform.position.x, closeTo(240, 1e-9));
    });

    test('a compound kinematic body moves and turns as one', () {
      final engine = Engine.create();
      final cross = Body.create(
        BodyOptions(
          parts: [Bodies.rectangle(200, 200, 120, 20), Bodies.rectangle(200, 200, 20, 120)],
          isKinematic: true,
        ),
      );
      engine.world.add(cross);
      cross
        ..setVelocity(Vector(1, 0))
        ..setAngularVelocity(math.pi / 120);
      run(engine, 60);

      expect(cross.position.x, closeTo(260, 1e-6));
      expect(cross.angle, closeTo(math.pi / 2, 1e-9));
      for (final Body part in cross.parts.skip(1)) {
        expect(part.position.x, closeTo(260, 1e-6));
        expect(part.position.y, closeTo(200, 1e-6));
        expect(part.angle, closeTo(math.pi / 2, 1e-9));
        expect(part.isStatic, isTrue);
      }
      // The arm that lay flat now stands upright.
      expect(cross.parts[1].bounds.max.y - cross.parts[1].bounds.min.y, closeTo(120, 1e-6));
    });
  });

  group('what it does to other bodies', () {
    test('a platform patrolling between two points carries a box without it slipping or sinking', () {
      for (final int subSteps in [1, 4]) {
        final engine = Engine.create(EngineOptions(subSteps: subSteps));
        final platform = Bodies.rectangle(200, 300, 200, 20, BodyOptions(isKinematic: true, friction: 1));
        final box = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 1, frictionStatic: 2));
        engine.world.add([platform, box]);
        run(engine, 60);

        // To and fro between x = 200 and x = 500 at 1.5 per step, slowing down and turning round at each end.
        double speed = 0, target = 1.5;
        double worstSlip = 0, worstSink = 0;
        int turns = 0;
        for (int i = 0; i < 1500; i++) {
          if (platform.position.x > 480 && target > 0 || platform.position.x < 220 && target < 0) {
            target = -target;
            turns++;
          }
          speed += (target - speed).clamp(-0.1, 0.1);
          platform.setVelocity(Vector(speed, 0));
          engine.update();
          worstSlip = math.max(worstSlip, (box.position.x - platform.position.x).abs());
          worstSink = math.max(worstSink, (box.position.y - 270).abs());
        }

        expect(turns, greaterThan(4), reason: 'test setup: it went to and fro');
        expect(worstSlip, lessThan(12), reason: 'sub-steps: $subSteps');
        expect(worstSink, lessThan(0.5), reason: 'sub-steps: $subSteps');
        expect(box.angle.abs(), lessThan(0.02), reason: 'sub-steps: $subSteps');
      }
    });

    test('a lift raises a stack', () {
      final engine = Engine.create();
      final lift = Bodies.rectangle(200, 500, 120, 20, BodyOptions(isKinematic: true));
      final boxes = [for (int i = 0; i < 3; i++) Bodies.rectangle(200, 470.0 - i * 40, 40, 40)];
      engine.world.add([lift, ...boxes]);
      run(engine, 60);

      lift.setVelocity(Vector(0, -1));
      run(engine, 200);
      lift.setVelocity(Vector(0, 0));
      run(engine, 60);

      expect(lift.position.y, closeTo(300, 1e-6));
      for (int i = 0; i < boxes.length; i++) {
        expect(boxes[i].position.y, closeTo(270 - i * 40, 2));
        expect(boxes[i].position.x, closeTo(200, 2));
      }
    });

    test('a spinner bats a ball away', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final spinner = Bodies.rectangle(200, 200, 200, 20, BodyOptions(isKinematic: true));
      final ball = Bodies.circle(280, 160, 12, BodyOptions(frictionAir: 0));
      engine.world.add([spinner, ball]);
      spinner.setAngularVelocity(-0.08); // the right-hand arm swings up, into the ball
      run(engine, 60);

      expect(ball.speed, greaterThan(3));
      expect(ball.position.y, lessThan(100), reason: 'knocked upwards');
      expect(spinner.position.x, 200);
      expect(spinner.angle, closeTo(-0.08 * 60, 1e-9));
    });

    test('a ball struck by a kinematic paddle leaves with the paddle\'s speed added to the rebound', () {
      // A perfectly elastic ball at rest, hit by an immovable striker moving at v, leaves at 2v.
      final engine = Engine.create();
      engine.gravity.y = 0;
      final paddle = Bodies.rectangle(100, 200, 20, 100, BodyOptions(isKinematic: true, restitution: 1));
      final ball = Bodies.circle(200, 200, 15, BodyOptions(restitution: 1, friction: 0, frictionAir: 0));
      engine.world.add([paddle, ball]);
      paddle.setVelocity(Vector(4, 0));
      run(engine, 60);

      expect(ball.velocity.x, closeTo(8, 0.2));
    });

    test('a rope tied to the rim of a kinematic wheel goes round with it', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wheel = Bodies.circle(200, 200, 50, BodyOptions(isKinematic: true));
      final bob = Bodies.circle(250, 260, 10);
      final rope = Constraint(bodyA: wheel, pointA: Vector(50, 0), bodyB: bob);
      engine.world.add([wheel, bob, rope]);
      wheel.setAngularVelocity(math.pi / 180);
      run(engine, 90);

      expect(rope.worldPointA.x, closeTo(200, 0.01));
      expect(rope.worldPointA.y, closeTo(250, 0.01));
      expect(Vector.distance(rope.worldPointA, bob.position), closeTo(60, 2));
    });

    test('moved by hand with setPosition(..., true), it stops after one update like any static body', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
      engine.world.add(platform);
      platform.setPosition(Vector(210, 300), true);
      run(engine, 30);
      expect(platform.position.x, closeTo(210, 1e-9), reason: 'it is not moved a second time');
      expect(platform.speed, 0);
    });
  });
}
