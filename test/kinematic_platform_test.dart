import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A static body that the application moves by hand (a lift, a conveyor, a
/// paddle) must carry and strike the bodies it touches. The documented way to
/// do that is to set its velocity as well as its position every step.
void main() {
  test('a box riding a moving static platform is carried along with it', () {
    final engine = Engine.create();
    final platform = Bodies.rectangle(200, 300, 200, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 0.8, frictionStatic: 1));
    engine.world.add([platform, box]);

    // Let the box settle on the platform.
    for (int i = 0; i < 60; i++) {
      engine.update();
    }
    final double startOffset = box.position.x - platform.position.x;

    const double speed = 1.5;
    for (int i = 0; i < 120; i++) {
      platform.setVelocity(Vector(speed, 0));
      platform.setPosition(Vector(platform.position.x + speed, platform.position.y));
      engine.update();
    }

    expect(platform.position.x, closeTo(200 + 120 * speed, 1e-9));
    expect(platform.isStatic, isTrue);
    // The box has travelled with the platform (180 units), not stayed behind.
    expect(box.position.x - platform.position.x, closeTo(startOffset, 12));
    expect(box.position.y, closeTo(270, 2), reason: 'still resting on top');
  });

  test('setPosition(..., true) is the one-call form: the move becomes the velocity', () {
    final engine = Engine.create();
    final platform = Bodies.rectangle(200, 300, 200, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 0.8, frictionStatic: 1));
    engine.world.add([platform, box]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }
    final double startOffset = box.position.x - platform.position.x;

    for (int i = 0; i < 120; i++) {
      platform.setPosition(Vector(platform.position.x + 1.5, platform.position.y), true);
      expect(platform.velocity.x, closeTo(1.5, 1e-9), reason: 'the move is its velocity for the update to come');
      engine.update();
      // The move has been made and felt: a static body does not go on moving by itself.
      expect(platform.velocity.x, 0);
    }

    expect(platform.position.x, closeTo(380, 1e-9));
    expect(box.position.x - platform.position.x, closeTo(startOffset, 12));

    // Stopping: a move of zero length gives zero velocity, and the box stays on.
    for (int i = 0; i < 120; i++) {
      platform.setPosition(Vector(platform.position.x, platform.position.y), true);
      engine.update();
    }
    expect(platform.velocity.x, 0);
    expect(box.position.x - platform.position.x, closeTo(startOffset, 20));
    expect(box.speed, lessThan(0.5));
  });

  test('a static spinner turned with setAngle(..., true) flings a resting box', () {
    final engine = Engine.create();
    final spinner = Bodies.rectangle(200, 300, 300, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(300, 270, 30, 30);
    engine.world.add([spinner, box]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    for (int i = 0; i < 20; i++) {
      spinner.setAngle(spinner.angle - 0.05, true); // right end swings upwards
      expect(spinner.angularVelocity, closeTo(-0.05, 1e-9));
      engine.update();
    }

    expect(spinner.angularVelocity, 0, reason: 'the turn lasted for the update it was made for');
    expect(box.velocity.y, lessThan(-2), reason: 'the rising end throws the box upwards');
  });

  test('without a velocity the platform slides out from under the box', () {
    final engine = Engine.create();
    final platform = Bodies.rectangle(200, 300, 2000, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 0.8, frictionStatic: 1));
    engine.world.add([platform, box]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    for (int i = 0; i < 120; i++) {
      platform.setPosition(Vector(platform.position.x + 1.5, platform.position.y));
      engine.update();
    }

    // Teleporting a static body imparts no motion: the box stays where it was.
    expect(box.position.x, closeTo(200, 5));
  });

  test('a rising static lift pushes a resting box upwards', () {
    final engine = Engine.create();
    final lift = Bodies.rectangle(200, 400, 120, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 370, 40, 40);
    engine.world.add([lift, box]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    for (int i = 0; i < 100; i++) {
      lift.setVelocity(Vector(0, -1));
      lift.setPosition(Vector(lift.position.x, lift.position.y - 1));
      engine.update();
    }

    expect(lift.position.y, closeTo(300, 1e-9));
    // The box sits on the lift: its centre is 30 above the lift's centre.
    expect(box.position.y, closeTo(270, 2.5));
  });

  group('the velocity of a static body means the same at every step length', () {
    // A box on a conveyor belt: a static body that stays where it is but has a velocity. Reported by the gallery's
    // moving-platforms scene, where cargo raced along the belt in slow motion.
    double beltTravelPerSecond({double timeScale = 1, int subSteps = 1, double delta = 1000 / 60}) {
      final engine =
          Engine.create()
            ..timing.timeScale = timeScale
            ..subSteps = subSteps;
      final belt = Bodies.rectangle(2000, 300, 6000, 20, BodyOptions(isStatic: true, friction: 1));
      final box = Bodies.rectangle(100, 270, 40, 40, BodyOptions(friction: 1, frictionStatic: 2));
      engine.world.add([belt, box]);
      belt.setVelocity(Vector(2, 0));

      // Two simulated seconds to get up to speed, then measure one more.
      double simulated = 0;
      while (simulated < 2000) {
        engine.update(delta);
        simulated += delta * timeScale;
      }
      final double start = box.position.x;
      simulated = 0;
      while (simulated < 1000 - 1e-6) {
        engine.update(delta);
        simulated += delta * timeScale;
      }
      expect(belt.position.x, 2000, reason: 'a belt does not travel');
      expect(box.position.y, closeTo(270, 2), reason: 'the box still rides the belt');
      return box.position.x - start;
    }

    test('at the default step a box is carried at the belt speed: 2 units per 1/60 s', () {
      expect(beltTravelPerSecond(), closeTo(120, 3));
    });

    test('in slow motion the box covers the same distance per simulated second', () {
      expect(beltTravelPerSecond(timeScale: 0.25), closeTo(120, 4));
      expect(beltTravelPerSecond(timeScale: 0.5), closeTo(120, 4));
    });

    test('with sub-steps the box covers the same distance per second', () {
      expect(beltTravelPerSecond(subSteps: 2), closeTo(120, 4));
      expect(beltTravelPerSecond(subSteps: 4), closeTo(120, 4));
    });

    test('with a shorter update the box covers the same distance per second', () {
      expect(beltTravelPerSecond(delta: 1000 / 120), closeTo(120, 4));
    });

    test('a spinning static wheel turns what rests on it at the same rate in slow motion', () {
      double spinAfterOneSecond(double timeScale) {
        final engine =
            Engine.create()
              ..timing.timeScale = timeScale
              ..gravity.y = 0;
        final wheel = Bodies.circle(200, 200, 60, BodyOptions(isStatic: true, friction: 1));
        final ball = Bodies.circle(200, 119, 20, BodyOptions(friction: 1, frictionAir: 0));
        engine.world.add([wheel, ball]);
        wheel.setAngularVelocity(0.05);
        // Press the ball onto the wheel.
        final int steps = (60 / timeScale).round();
        for (int i = 0; i < steps; i++) {
          ball.applyForce(ball.position, Vector(0, 0.002));
          engine.update();
        }
        return ball.position.x - 200;
      }

      final double normal = spinAfterOneSecond(1);
      final double slow = spinAfterOneSecond(0.25);
      expect(normal.abs(), greaterThan(5), reason: 'test setup: the wheel drags the ball sideways');
      expect(slow, closeTo(normal, normal.abs() * 0.25));
    });

    test(
      'setPosition(..., true) with sub-steps: a platform moved once per update carries its load at its own speed',
      () {
        final engine = Engine.create()..subSteps = 4;
        final platform = Bodies.rectangle(200, 300, 200, 20, BodyOptions(isStatic: true, friction: 1));
        final box = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 1, frictionStatic: 2));
        engine.world.add([platform, box]);
        for (int i = 0; i < 60; i++) {
          engine.update();
        }
        final double startOffset = box.position.x - platform.position.x;

        for (int i = 0; i < 120; i++) {
          platform.setPosition(Vector(platform.position.x + 1.5, platform.position.y), true);
          expect(platform.velocity.x, closeTo(1.5, 1e-9));
          engine.update();
        }

        // Carried along, neither left behind nor thrown ahead (four sub-steps used to make it four times too fast).
        expect(box.position.x - platform.position.x, closeTo(startOffset, 12));
      },
    );

    test('a static body that never had a velocity is left exactly alone', () {
      final engine = Engine.create()..timing.timeScale = 0.3;
      final floor = Bodies.rectangle(200, 300, 400, 20, BodyOptions(isStatic: true));
      engine.world.add([floor, Bodies.rectangle(200, 100, 40, 40)]);
      for (int i = 0; i < 50; i++) {
        engine.update();
      }
      expect(floor.positionPrev.x, floor.position.x);
      expect(floor.positionPrev.y, floor.position.y);
      expect(floor.anglePrev, floor.angle);
    });
  });

  group('the velocity a move by hand gives a static body lasts for one update', () {
    Engine topDown([int subSteps = 1]) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      engine.gravity.y = 0;
      return engine;
    }

    test('a paddle that last moved two seconds ago is standing still: a puck that drifts into it just stops', () {
      // Before, the paddle kept the velocity of its last move for ever and flung the puck away at 10 per step.
      final engine = topDown();
      final paddle = Bodies.circle(100, 0, 30, BodyOptions(isStatic: true));
      final puck = Bodies.circle(200, 0, 18, BodyOptions(frictionAir: 0));
      engine.world.add([paddle, puck]);

      paddle.setPosition(Vector(110, 0), true); // one pointer event: 10 units to the right
      expect(paddle.velocity.x, 10);
      for (int i = 0; i < 120; i++) {
        engine.update(); // two seconds pass; the paddle is not touched again
      }
      expect(paddle.position.x, 110);
      expect(paddle.velocity.x, 0);
      expect(paddle.speed, 0);
      expect(paddle.isMoving, isFalse);

      puck.setVelocity(Vector(-1, 0)); // a puck drifts into the stationary paddle
      for (int i = 0; i < 120; i++) {
        engine.update();
      }
      expect(puck.velocity.x.abs(), lessThan(0.2), reason: 'restitution is 0: it comes to rest against the paddle');
    });

    test('the move is felt in every sub-step of that one update, and adds up to itself', () {
      for (final int subSteps in [1, 4]) {
        final engine = topDown(subSteps);
        final paddle = Bodies.rectangle(100, 0, 20, 100, BodyOptions(isStatic: true));
        final puck = Bodies.circle(128.5, 0, 18, BodyOptions(frictionAir: 0, friction: 0));
        engine.world.add([paddle, puck]);

        paddle.setPosition(Vector(105, 0), true);
        engine.update();

        // An immovable striker moving at 5 per step, restitution 0: the puck leaves at its speed.
        expect(puck.velocity.x, closeTo(5, 0.3), reason: 'sub-steps: $subSteps');
        expect(paddle.velocity.x, 0, reason: 'sub-steps: $subSteps');
        engine.update();
        expect(puck.velocity.x, closeTo(5, 0.3), reason: 'nothing more is added by a paddle that has stopped');
      }
    });

    test('moves made before one update add up', () {
      final engine = topDown();
      final paddle = Bodies.rectangle(100, 0, 20, 100, BodyOptions(isStatic: true));
      engine.world.add(paddle);

      // Two pointer events between two frames.
      paddle.setPosition(Vector(103, 0), true);
      paddle.setPosition(Vector(108, 0), true);

      expect(paddle.velocity.x, closeTo(8, 1e-9));
      expect(paddle.position.x - paddle.positionPrev.x, closeTo(8, 1e-9));
      engine.update();
      expect(paddle.velocity.x, 0);
    });

    test('translate(..., true) and rotate(..., true) are moves by hand as well', () {
      final engine = topDown();
      final paddle = Bodies.rectangle(100, 0, 20, 100, BodyOptions(isStatic: true));
      engine.world.add(paddle);

      paddle.translate(Vector(4, 0), true);
      paddle.rotate(0.1, null, true);
      expect(paddle.velocity.x, closeTo(4, 1e-9));
      expect(paddle.angularVelocity, closeTo(0.1, 1e-9));
      engine.update();

      expect(paddle.velocity.x, 0);
      expect(paddle.angularVelocity, 0);
      expect(paddle.position.x, 104);
      expect(paddle.angle, closeTo(0.1, 1e-12));
    });

    test('a velocity given with setVelocity or setAngularVelocity stays: a conveyor belt, a spinning surface', () {
      final engine = topDown();
      final belt = Bodies.rectangle(100, 0, 400, 20, BodyOptions(isStatic: true));
      engine.world.add(belt);
      belt
        ..setVelocity(Vector(2, 0))
        ..setAngularVelocity(0.01);
      for (int i = 0; i < 120; i++) {
        engine.update();
      }

      expect(belt.velocity.x, closeTo(2, 1e-9));
      expect(belt.angularVelocity, closeTo(0.01, 1e-9));
      expect(belt.position.x, 100, reason: 'a belt does not travel');
      expect(belt.isMoving, isTrue);
    });

    test('a move by hand is worth exactly itself at any update rate, from the first update on', () {
      // The paddle is moved 6 units before each update and pushes a puck ahead of it.
      double puckAfterTenUpdates(double delta, {double timeScale = 1}) {
        final engine = topDown()..timing.timeScale = timeScale;
        final paddle = Bodies.rectangle(100, 0, 20, 100, BodyOptions(isStatic: true));
        final puck = Bodies.circle(128.5, 0, 18, BodyOptions(frictionAir: 0, friction: 0));
        engine.world.add([paddle, puck]);
        for (int i = 0; i < 10; i++) {
          paddle.setPosition(Vector(paddle.position.x + 6, 0), true);
          engine.update(delta);
        }
        expect(paddle.position.x, 160);
        return puck.position.x;
      }

      final double at60 = puckAfterTenUpdates(1000 / 60);
      expect(at60, inInclusiveRange(188, 198), reason: 'test setup: pushed along just ahead of the paddle');
      expect(puckAfterTenUpdates(1000 / 120), closeTo(at60, 1e-6));
      // In slow motion the puck is pushed out of the paddle more gently, so it stays closer; it is still pushed
      // the whole way.
      expect(puckAfterTenUpdates(1000 / 60, timeScale: 0.5), inInclusiveRange(187.9, at60));
    });

    test('a dynamic body keeps the velocity of a move with updateVelocity, as before', () {
      final engine = topDown();
      final box = Bodies.rectangle(100, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      box.setPosition(Vector(103, 0), true);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(box.velocity.x, closeTo(3, 1e-9));
      expect(box.position.x, closeTo(133, 1e-9));
    });
  });
}
