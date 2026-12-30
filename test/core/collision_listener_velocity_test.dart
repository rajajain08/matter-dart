// Inside collisionStart, collisionActive and collisionEnd listeners the bodies show their velocity in the documented
// units (world units per 1/60 s), whatever the sub-step count, time scale or delta. In the middle of a step the
// solver keeps the distance per sub-step in those fields; it gets them back when the listeners return.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  /// A box flies at 6 units per 1/60 s into a wall; returns what a collisionStart listener reads.
  ({double speed, double velocityX, double impactSpeed}) impact({
    int subSteps = 1,
    double timeScale = 1,
    double delta = 1000 / 60,
  }) {
    final engine = Engine.create(EngineOptions(subSteps: subSteps))..timing.timeScale = timeScale;
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(400, 200, 20, 400, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(frictionAir: 0));
    box.setVelocity(Vector(6, 0));
    engine.world.add([wall, box]);

    double? speed, velocityX, impactSpeed;
    engine.onCollisionStart((pairs) {
      speed ??= box.speed;
      velocityX ??= box.velocity.x;
      impactSpeed ??= pairs.single.impactSpeed;
    });
    for (int i = 0; i < 2000 && speed == null; i++) {
      engine.update(delta);
    }
    return (speed: speed!, velocityX: velocityX!, impactSpeed: impactSpeed!);
  }

  group('the speed of a body read in a collisionStart listener', () {
    test('with the default step', () {
      final read = impact();
      expect(read.speed, closeTo(6, 1e-9));
      expect(read.velocityX, closeTo(6, 1e-9));
      expect(read.impactSpeed, closeTo(6, 1e-9));
    });

    test('with four sub-steps', () {
      final read = impact(subSteps: 4);
      expect(read.speed, closeTo(6, 1e-9));
      expect(read.velocityX, closeTo(6, 1e-9));
      expect(read.impactSpeed, closeTo(6, 1e-9));
    });

    test('at half the time scale', () {
      final read = impact(timeScale: 0.5);
      expect(read.speed, closeTo(6, 1e-9));
      expect(read.impactSpeed, closeTo(6, 1e-9));
    });

    test('at 120 updates per second', () {
      final read = impact(delta: 1000 / 120);
      expect(read.speed, closeTo(6, 1e-9));
      expect(read.impactSpeed, closeTo(6, 1e-9));
    });
  });

  test('the spin of a body is in per-1/60 s units too', () {
    final engine = Engine.create(EngineOptions(subSteps: 4));
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(400, 200, 20, 400, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(300, 200, 40, 40, BodyOptions(frictionAir: 0));
    box
      ..setVelocity(Vector(6, 0))
      ..setAngularVelocity(0.02);
    engine.world.add([wall, box]);

    double? spin;
    engine.onCollisionStart((pairs) => spin ??= box.angularVelocity);
    for (int i = 0; i < 200 && spin == null; i++) {
      engine.update();
    }

    expect(spin, closeTo(0.02, 1e-9));
  });

  test('a collisionActive listener reads the solved velocity of a body sliding along the floor', () {
    for (final int subSteps in [1, 4]) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      final floor = Bodies.rectangle(2000, 310, 6000, 20, BodyOptions(isStatic: true, friction: 0));
      final box = Bodies.rectangle(100, 280, 40, 40, BodyOptions(friction: 0, frictionAir: 0));
      engine.world.add([floor, box]);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      box.setVelocity(Vector(5, 0));

      final List<double> read = [];
      engine.onCollisionActive((pairs) => read.add(box.velocity.x));
      for (int i = 0; i < 10; i++) {
        engine.update();
      }

      expect(read, hasLength(10 * subSteps), reason: 'sub-steps: $subSteps');
      expect(read, everyElement(closeTo(5, 1e-6)), reason: 'sub-steps: $subSteps');
    }
  });

  test('listening does not change the simulation', () {
    List<double> run({required bool listen}) {
      final engine = Engine.create(EngineOptions(subSteps: 3));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final bodies = [
        for (int i = 0; i < 8; i++)
          i.isEven ? Bodies.rectangle(100.0 + i * 30, 50.0 + i * 20, 30, 30) : Bodies.circle(100.0 + i * 30, 40, 14),
      ];
      engine.world.add([floor, ...bodies]);
      if (listen) {
        double total = 0;
        engine
          ..onCollisionStart((pairs) => total += pairs.first.bodyA.speed)
          ..onCollisionActive((pairs) => total += pairs.first.bodyB.speed)
          ..onCollisionEnd((pairs) => total += pairs.first.bodyA.angularSpeed);
      }
      for (int i = 0; i < 240; i++) {
        engine.update();
      }
      return [
        for (final Body body in bodies) ...[body.position.x, body.position.y, body.angle],
      ];
    }

    expect(run(listen: true), run(listen: false));
  });

  test('a velocity set from a collisionStart listener is the one the body goes on with', () {
    final engine = Engine.create(EngineOptions(subSteps: 4));
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(400, 200, 20, 400, BodyOptions(isStatic: true, isSensor: true));
    final box = Bodies.rectangle(300, 200, 40, 40, BodyOptions(frictionAir: 0));
    box.setVelocity(Vector(6, 0));
    engine.world.add([wall, box]);

    engine.onCollisionStart((pairs) => box.setVelocity(Vector(0, -3))); // a jump pad
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    expect(box.velocity.x, closeTo(0, 1e-9));
    expect(box.velocity.y, closeTo(-3, 1e-9));
  });
}
