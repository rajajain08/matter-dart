// `Body.timeScale` slows one body down as `engine.timing.timeScale` slows all of them, and 0 freezes it.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('a body slowed through its own time scale bounces like one slowed through the engine', () {
    /// How high a ball of radius 10 with restitution 0.8 comes back up after a fall of 200 units.
    ///
    /// Matter.js 0.17.1 (checked with node) loses the bounce at a body time scale of 0.1, as this engine did: the
    /// resting threshold was scaled by the engine's time scale only.
    double rebound({double bodyScale = 1, double engineScale = 1}) {
      final engine = Engine.create();
      engine.timing.timeScale = engineScale;
      final floor = Bodies.rectangle(0, 250, 400, 100, BodyOptions(isStatic: true)); // top at y = 200
      final ball = Bodies.circle(0, -10, 10, BodyOptions(restitution: 0.8, frictionAir: 0, timeScale: bodyScale));
      engine.world.add([floor, ball]);

      double lowest = ball.position.y, top = double.infinity;
      bool hit = false;
      for (int i = 0; i < 40000; i++) {
        engine.update();
        if (!hit) {
          if (ball.position.y < lowest - 0.01 && lowest > 150) hit = true;
          if (ball.position.y > lowest) lowest = ball.position.y;
        } else {
          if (ball.position.y > top + 0.001) break; // falling again
          if (ball.position.y < top) top = ball.position.y;
        }
      }
      return 190 - top;
    }

    test('at full speed the ball comes back up about 0.64 of the way', () {
      expect(rebound(), closeTo(125, 6));
    });

    test('at a body time scale of 0.5, 0.2 and 0.1', () {
      final double slowedEngine = rebound(engineScale: 0.1);
      expect(slowedEngine, closeTo(127, 3), reason: 'test setup: a slowed engine keeps the bounce');

      expect(rebound(bodyScale: 0.5), closeTo(slowedEngine, 4));
      expect(rebound(bodyScale: 0.2), closeTo(slowedEngine, 4));
      expect(rebound(bodyScale: 0.1), closeTo(slowedEngine, 4));
    });

    test('at a body time scale of 0.05 on top of an engine time scale of 0.5', () {
      expect(rebound(bodyScale: 0.05, engineScale: 0.5), closeTo(127, 5));
    });
  });

  group('a body with a time scale of 0 is frozen', () {
    Engine engineWithFloor() {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(200, 610, 800, 20, BodyOptions(isStatic: true)));
      return engine;
    }

    test('it stops in mid-air, reports no velocity, and takes up its fall again when it thaws', () {
      // Matter.js 0.17.1 (checked with node): a body with timeScale 0 keeps coasting at its last velocity.
      final engine = engineWithFloor();
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      final double speedBefore = box.velocity.y;
      expect(speedBefore, greaterThan(5), reason: 'test setup: the box is falling');
      final Vector frozenAt = box.position.clone();

      box.timeScale = 0;
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(box.isFrozen, isTrue);
      expect(box.position.x, frozenAt.x);
      expect(box.position.y, frozenAt.y);
      expect(box.speed, 0);
      expect(box.velocity.y, 0);

      box.timeScale = 1;
      engine.update();
      // One more step of gravity (0.2778 per step per step) on top of the speed it had.
      expect(box.velocity.y, closeTo(speedBefore + 0.2778, 1e-3));
      expect(box.position.y, greaterThan(frozenAt.y + speedBefore));
    });

    test('a body that lands on it does not push it down, and comes to rest on it', () {
      final engine = engineWithFloor();
      final frozen = Bodies.rectangle(200, 200, 40, 40);
      engine.world.add(frozen);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      frozen.timeScale = 0;
      final double frozenY = frozen.position.y;

      final faller = Bodies.rectangle(200, 100, 40, 40);
      engine.world.add(faller);
      for (int i = 0; i < 240; i++) {
        engine.update();
      }

      expect(frozen.position.y, closeTo(frozenY, 1e-9));
      expect(faller.position.y, closeTo(frozenY - 40, 0.5));
      expect(faller.speed, lessThan(0.05));
    });

    test('a fast body bounces off it without moving it', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final frozen = Bodies.rectangle(300, 200, 40, 40, BodyOptions(timeScale: 0));
      final ball = Bodies.circle(100, 200, 15, BodyOptions(restitution: 1, frictionAir: 0));
      ball.setVelocity(Vector(8, 0));
      engine.world.add([frozen, ball]);
      for (int i = 0; i < 120; i++) {
        engine.update();
      }

      expect(frozen.position.x, 300);
      expect(frozen.angle, 0);
      expect(ball.velocity.x, closeTo(-8, 0.5));
    });

    test('a constraint does not drag it along, and the body at the other end hangs from it', () {
      final engine = Engine.create();
      final anchor = Bodies.rectangle(200, 100, 20, 20, BodyOptions(timeScale: 0));
      final bob = Bodies.circle(260, 100, 10);
      engine.world.add([anchor, bob, Constraint(bodyA: anchor, bodyB: bob)]);
      for (int i = 0; i < 600; i++) {
        engine.update();
      }

      expect(anchor.position.x, 200);
      expect(anchor.position.y, 100);
      expect(Vector.distance(anchor.position, bob.position), closeTo(60, 1));
      expect(bob.position.y, greaterThan(140), reason: 'the bob has swung down');
    });

    test('a velocity given to it while frozen is the one it leaves with', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0, timeScale: 0));
      engine.world.add(box);
      box.setVelocity(Vector(9, 0));
      engine.update();
      box.setVelocity(Vector(3, 0));
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(box.position.x, 100);

      box.timeScale = 1;
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(box.position.x, closeTo(130, 1e-9));
    });

    test('it does not fall asleep, so it moves on as soon as it thaws', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add(Bodies.rectangle(200, 610, 800, 20, BodyOptions(isStatic: true)));
      final box = Bodies.rectangle(200, 100, 40, 40);
      engine.world.add(box);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      box.timeScale = 0;
      for (int i = 0; i < 200; i++) {
        engine.update();
      }
      expect(box.isSleeping, isFalse);

      box.timeScale = 1;
      final double y = box.position.y;
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      expect(box.position.y, greaterThan(y + 50));
    });
  });

  group('an engine with a time scale of 0', () {
    test('keeps every body in place with its momentum, and reports no collisions', () {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(200, 610, 800, 20, BodyOptions(isStatic: true)));
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      final Vector position = box.position.clone();
      final double speed = box.velocity.y;

      engine.timing.timeScale = 0;
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(box.position.y, position.y);
      expect(box.velocity.y, speed, reason: 'its velocity is still there to read');

      engine.timing.timeScale = 1;
      engine.update();
      expect(box.velocity.y, closeTo(speed + 0.2778, 1e-3));
    });
  });
}
