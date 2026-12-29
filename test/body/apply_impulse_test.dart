// `Body.applyImpulse` changes a body's velocity at once, by impulse / mass.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Engine topDown({int subSteps = 1, double timeScale = 1}) {
    final engine = Engine.create(EngineOptions(subSteps: subSteps))..timing.timeScale = timeScale;
    engine.gravity.y = 0;
    return engine;
  }

  test('an impulse of mass times v adds v to the velocity, whatever the mass', () {
    for (final double density in [0.001, 0.02]) {
      final box = Bodies.rectangle(100, 100, 40, 40, BodyOptions(density: density, frictionAir: 0));
      box.setVelocity(Vector(1, 0));

      box.applyImpulse(Vector(3, -6) * box.mass);

      expect(box.velocity.x, closeTo(4, 1e-12));
      expect(box.velocity.y, closeTo(-6, 1e-12));
      expect(box.speed, closeTo(Vector(4, -6).magnitude(), 1e-12));
      expect(box.angularVelocity, 0);
    }
  });

  test('the body then moves at that velocity, at any step length, sub-step count and time scale', () {
    for (final (int subSteps, double timeScale, double delta) in [
      (1, 1.0, 1000 / 60),
      (4, 1.0, 1000 / 60),
      (1, 0.5, 1000 / 60),
      (2, 1.0, 1000 / 120),
    ]) {
      final engine = topDown(subSteps: subSteps, timeScale: timeScale);
      final box = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      engine.update(delta); // so that the body knows the engine's step
      box.applyImpulse(Vector(5, 0) * box.mass);
      final double simulated = delta * timeScale * 12 / (1000 / 60); // in 1/60 s steps
      for (int i = 0; i < 12; i++) {
        engine.update(delta);
      }

      expect(box.velocity.x, closeTo(5, 1e-9), reason: '$subSteps sub-steps, time scale $timeScale');
      expect(box.position.x, closeTo(100 + 5 * simulated, 1e-6), reason: '$subSteps sub-steps, time scale $timeScale');
    }
  });

  test('an impulse off-centre sets the body spinning as well', () {
    final box = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0));
    final Vector impulse = Vector(0, 2) * box.mass;

    box.applyImpulse(impulse, Vector(120, 100)); // a downward blow on its right edge

    expect(box.velocity.y, closeTo(2, 1e-12));
    // Torque arm 20: the change of spin is 20 x 2 x mass / inertia.
    expect(box.angularVelocity, closeTo(20 * 2 * box.mass * box.inverseInertia, 1e-12));
    expect(box.angularVelocity, greaterThan(0), reason: 'clockwise on screen');

    final engine = topDown();
    engine.world.add(box);
    engine.update();
    expect(box.angle, closeTo(box.angularVelocity, 1e-9));
  });

  test('an impulse at the centre of mass, given as the point, does not spin the body', () {
    final box = Bodies.rectangle(100, 100, 40, 40);
    box.applyImpulse(Vector(1, 1), box.position);
    expect(box.angularVelocity, 0);
  });

  test('static and kinematic bodies ignore it', () {
    final wall = Bodies.rectangle(100, 100, 40, 40, BodyOptions(isStatic: true));
    final lift = Bodies.rectangle(100, 100, 40, 40, BodyOptions(isKinematic: true));
    wall.applyImpulse(Vector(5, 5));
    lift.applyImpulse(Vector(5, 5));
    expect(wall.velocity.x, 0);
    expect(wall.positionPrev.x, wall.position.x);
    expect(lift.velocity.x, 0);
  });

  test('a sleeping body wakes up and moves', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, box]);
    for (int i = 0; i < 200; i++) {
      engine.update();
    }
    expect(box.isSleeping, isTrue);

    box.applyImpulse(Vector(0, -8) * box.mass);
    expect(box.isSleeping, isFalse);
    for (int i = 0; i < 10; i++) {
      engine.update();
    }
    expect(box.position.y, lessThan(230));
  });

  test('it works from a collisionStart listener: a bumper', () {
    final List<double> heights = [];
    for (final int subSteps in [1, 4]) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true, label: 'floor'));
      final ball = Bodies.circle(200, 200, 15, BodyOptions(frictionAir: 0));
      engine.world.add([floor, ball]);

      bool kicked = false;
      engine.onCollisionStart((pairs) {
        if (kicked) return;
        kicked = true;
        ball.setVelocity(Vector(0, 0));
        ball.applyImpulse(Vector(0, -9) * ball.mass);
      });
      double highest = double.infinity;
      for (int i = 0; i < 200; i++) {
        engine.update();
        if (kicked && ball.position.y < highest) highest = ball.position.y;
      }
      heights.add(285 - highest);
    }

    // Thrown up at 9 per step against a gravity of 0.2778 per step per step: about 146 units high, plus the little
    // the ball had sunk into the floor when it was kicked.
    expect(heights[0], closeTo(150, 8));
    expect(heights[1], closeTo(150, 8));
  });
}
