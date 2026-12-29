// `Body.maxVelocity` and `Body.maxAngularVelocity` are speeds (per 1/60 s of simulated time), whatever the step
// length or sub-step count; `Body.maxSpeed` is a limit for one body; `Body.gravityScale` weighs gravity per body.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Engine topDown([int subSteps = 1]) {
    final engine = Engine.create(EngineOptions(subSteps: subSteps));
    engine.gravity.y = 0;
    return engine;
  }

  tearDown(() {
    Body.maxVelocity = 25;
    Body.maxAngularVelocity = 0.4;
  });

  group('Body.maxVelocity', () {
    for (final int subSteps in [1, 2, 4]) {
      test('a body launched at 300 travels 25 units per update with $subSteps sub-step(s)', () {
        final engine = topDown(subSteps);
        final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
        engine.world.add(ball);
        ball.setVelocity(Vector(300, 0));
        engine.update();
        engine.update();

        expect(ball.position.x, closeTo(50, 1e-6));
        expect(ball.speed, closeTo(25, 1e-6));
      });
    }

    test('the cap follows the time scale and the length of the update', () {
      final slow = topDown()..timing.timeScale = 0.5;
      final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
      slow.world.add(ball);
      ball.setVelocity(Vector(300, 0));
      slow.update();
      expect(ball.position.x, closeTo(12.5, 1e-6), reason: 'half a step of simulated time');
      expect(ball.speed, closeTo(25, 1e-6));

      final fast = topDown();
      final other = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
      fast.world.add(other);
      other.setVelocity(Vector(300, 0));
      fast.update(1000 / 120);
      expect(other.position.x, closeTo(12.5, 1e-6));
    });

    test('raising subSteps stops a capped body tunnelling through a thin wall', () {
      int tunnelled(int subSteps) {
        int through = 0;
        for (int k = 0; k < 50; k++) {
          final engine = topDown(subSteps);
          final wall = Bodies.rectangle(205, 0, 10, 2000, BodyOptions(isStatic: true)); // x from 200 to 210
          final ball = Bodies.circle(20 + k * 0.5, 0, 4, BodyOptions(frictionAir: 0));
          engine.world.add([wall, ball]);
          ball.setVelocity(Vector(300, 0)); // as fast as it will go
          for (int i = 0; i < 30; i++) {
            engine.update();
          }
          if (ball.position.x > 210) through++;
        }
        return through;
      }

      expect(tunnelled(1), greaterThan(5), reason: 'test setup: at 25 units per step a 10 unit wall is often missed');
      expect(tunnelled(4), 0);
    });

    test('the angular cap is per 1/60 s too', () {
      for (final int subSteps in [1, 4]) {
        final engine = topDown(subSteps);
        final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
        engine.world.add(box);
        box.setAngularVelocity(3);
        engine.update();
        expect(box.angle, closeTo(0.4, 1e-9), reason: 'sub-steps: $subSteps');
        expect(box.angularVelocity, closeTo(0.4, 1e-9));
      }
    });

    test('infinity removes the cap', () {
      Body.maxVelocity = double.infinity;
      final engine = topDown(2);
      final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
      engine.world.add(ball);
      ball.setVelocity(Vector(300, 0));
      engine.update();
      expect(ball.position.x, closeTo(300, 1e-6));
    });
  });

  group('Body.maxSpeed', () {
    test('is null by default: only the global cap applies', () {
      expect(Bodies.circle(0, 0, 10).maxSpeed, isNull);
      expect(Bodies.circle(0, 0, 10, BodyOptions(maxSpeed: 12)).maxSpeed, 12);
    });

    for (final int subSteps in [1, 3]) {
      test('a capped puck hit as hard as possible never exceeds its cap ($subSteps sub-step(s))', () {
        final engine = topDown(subSteps);
        engine.world.add([
          Bodies.rectangle(200, -10, 440, 20, BodyOptions(isStatic: true, restitution: 1)),
          Bodies.rectangle(200, 410, 440, 20, BodyOptions(isStatic: true, restitution: 1)),
          Bodies.rectangle(-10, 200, 20, 440, BodyOptions(isStatic: true, restitution: 1)),
          Bodies.rectangle(410, 200, 20, 440, BodyOptions(isStatic: true, restitution: 1)),
        ]);
        final puck = Bodies.circle(200, 200, 15, BodyOptions(maxSpeed: 12, restitution: 1, frictionAir: 0));
        final striker = Bodies.circle(60, 190, 25, BodyOptions(density: 0.05, restitution: 1, frictionAir: 0));
        engine.world.add([puck, striker]);
        striker.setVelocity(Vector(25, 2));

        double fastest = 0;
        for (int i = 0; i < 300; i++) {
          if (i % 40 == 0) puck.applyImpulse(Vector(40, -30) * puck.mass);
          engine.update();
          if (puck.speed > fastest) fastest = puck.speed;
        }

        expect(fastest, greaterThan(11), reason: 'test setup: it was hit hard');
        expect(fastest, lessThanOrEqualTo(12 + 1e-9));
      });
    }

    test('in free flight it covers no more than its cap per update', () {
      for (final int subSteps in [1, 3]) {
        final engine = topDown(subSteps);
        final puck = Bodies.circle(0, 0, 15, BodyOptions(maxSpeed: 12, frictionAir: 0));
        engine.world.add(puck);
        puck.setVelocity(Vector(20, 0));
        engine.update();
        engine.update();
        expect(puck.position.x, closeTo(24, 1e-6), reason: 'sub-steps: $subSteps');
        expect(puck.speed, closeTo(12, 1e-9));
      }
    });

    test('a cap above Body.maxVelocity changes nothing', () {
      final engine = topDown();
      final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0, maxSpeed: 100));
      engine.world.add(ball);
      ball.setVelocity(Vector(300, 0));
      engine.update();
      expect(ball.position.x, closeTo(25, 1e-6));
    });
  });

  group('Body.gravityScale', () {
    test('a weightless ball stays where it is among falling ones', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 410, 800, 20, BodyOptions(isStatic: true));
      final ghost = Bodies.circle(300, 100, 10, BodyOptions(gravityScale: 0));
      final balls = [for (int i = 0; i < 4; i++) Bodies.circle(60.0 + i * 40, 100, 10)];
      engine.world.add([floor, ghost, ...balls]);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }

      expect(ghost.position.y, 100);
      expect(ghost.gravityScale, 0);
      for (final Body ball in balls) {
        expect(ball.position.y, closeTo(390, 0.5));
      }
    });

    test('a negative scale makes a balloon rise, and twice the scale falls twice as fast', () {
      final engine = Engine.create();
      final balloon = Bodies.circle(100, 300, 10, BodyOptions(gravityScale: -0.5, frictionAir: 0));
      final normal = Bodies.circle(200, 300, 10, BodyOptions(frictionAir: 0));
      final heavy = Bodies.circle(300, 300, 10, BodyOptions(gravityScale: 2, frictionAir: 0));
      engine.world.add([balloon, normal, heavy]);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }

      final double fall = normal.position.y - 300;
      expect(fall, greaterThan(10));
      expect(balloon.position.y - 300, closeTo(-0.5 * fall, 1e-9));
      expect(heavy.position.y - 300, closeTo(2 * fall, 1e-9));
    });

    test('a weightless body is still pushed about by others', () {
      final engine = Engine.create();
      final ghost = Bodies.circle(200, 200, 15, BodyOptions(gravityScale: 0));
      final faller = Bodies.circle(203, 100, 15);
      engine.world.add([ghost, faller]);
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(ghost.position.y, greaterThan(205));
    });

    test('at 1, the default, a body falls exactly as before', () {
      List<double> run(double? scale) {
        final engine = Engine.create();
        final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
        final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(angle: 0.3, gravityScale: scale));
        engine.world.add([floor, box]);
        for (int i = 0; i < 120; i++) {
          engine.update();
        }
        return [box.position.x, box.position.y, box.angle];
      }

      expect(run(1), run(null));
    });
  });
}
