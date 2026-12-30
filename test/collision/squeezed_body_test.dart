// A body squeezed between two bodies that cannot give way does not bounce off them: every bounce off one would be an
// impact on the other, and with a paddle that is closing in the speed would multiply until the body was shot
// through the wall behind it.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Engine topDown(int subSteps) {
    final engine = Engine.create(EngineOptions(subSteps: subSteps));
    engine.gravity.y = 0;
    return engine;
  }

  /// A puck lies against a wall whose face is at x = 0 and whose back is at x = -[thickness]. A paddle is pushed
  /// towards the wall, [paddleStep] units per update, until its rim touches the wall. Returns the puck and the
  /// highest speed it reached.
  ({Body puck, double topSpeed}) squeeze({
    required int subSteps,
    required double paddleStep,
    double thickness = 60,
    bool kinematic = false,
    bool box = false,
    double offsetY = 0,
  }) {
    final engine = topDown(subSteps);
    final wall = Bodies.rectangle(
      -thickness / 2,
      0,
      thickness,
      2000,
      BodyOptions(isStatic: true, restitution: 0.9, friction: 0),
    );
    final options = BodyOptions(restitution: 0.9, friction: 0, frictionAir: 0.004);
    final Body puck =
        box ? Bodies.rectangle(18.5, offsetY, 36, 36, options) : Bodies.circle(18.5, offsetY, 18, options);
    final paddle = Bodies.circle(
      200,
      0,
      30,
      BodyOptions(isStatic: !kinematic, isKinematic: kinematic, restitution: 0.9, friction: 0),
    );
    engine.world.add([wall, puck, paddle]);
    if (kinematic) paddle.setVelocity(Vector(-paddleStep, 0));

    double topSpeed = 0;
    for (int i = 0; i < 300; i++) {
      if (kinematic) {
        // Stop with the rim on the wall, without overshooting.
        final double left = paddle.position.x - 30;
        paddle.setVelocity(Vector(left > paddleStep ? -paddleStep : -left, 0));
      } else {
        final double x = (paddle.position.x - paddleStep).clamp(30.0, 1000.0);
        paddle.setPosition(Vector(x, 0), true);
      }
      engine.update();
      if (puck.speed > topSpeed) topSpeed = puck.speed;
    }
    return (puck: puck, topSpeed: topSpeed);
  }

  group('a puck squeezed against a 60 unit wall by a paddle moved by hand', () {
    for (final (int subSteps, double paddleStep) in [(1, 10.0), (2, 10.0), (4, 20.0), (1, 5.0), (2, 2.0)]) {
      test('with $subSteps sub-step(s), the paddle moving $paddleStep per update: it stays in front of the wall', () {
        final result = squeeze(subSteps: subSteps, paddleStep: paddleStep);

        expect(result.puck.position.x, greaterThan(-30), reason: 'not past the middle of the wall');
        expect(result.puck.position.x, lessThan(40));
        expect(result.puck.speed, lessThan(1), reason: 'at rest in the end');
        expect(result.topSpeed, lessThan(60), reason: 'no runaway speed on the way');
      });
    }
  });

  group('the same with other bodies', () {
    test('a kinematic paddle', () {
      for (final int subSteps in [1, 2, 4]) {
        final result = squeeze(subSteps: subSteps, paddleStep: 10, kinematic: true);
        expect(result.puck.position.x, greaterThan(-30), reason: 'sub-steps: $subSteps');
        expect(result.puck.speed, lessThan(1), reason: 'sub-steps: $subSteps');
      }
    });

    test('a box instead of a puck', () {
      for (final int subSteps in [1, 2, 4]) {
        final result = squeeze(subSteps: subSteps, paddleStep: 10, box: true);
        expect(result.puck.position.x, greaterThan(-30), reason: 'sub-steps: $subSteps');
        expect(result.puck.speed, lessThan(1), reason: 'sub-steps: $subSteps');
      }
    });

    test('a puck that is not quite in line with the paddle squirts out sideways, or stays; it does not go through', () {
      for (final int subSteps in [1, 2, 4]) {
        final result = squeeze(subSteps: subSteps, paddleStep: 5, offsetY: 3);
        final bool behindTheWall = result.puck.position.x < -60 && result.puck.position.y.abs() < 1000;
        expect(behindTheWall, isFalse, reason: 'sub-steps: $subSteps, puck at ${result.puck.position}');
      }
    });

    test('a thinner wall, as long as the paddle moves less than its thickness per update', () {
      for (final double paddleStep in [2.0, 5.0, 10.0]) {
        for (final int subSteps in [1, 2, 4]) {
          final result = squeeze(subSteps: subSteps, paddleStep: paddleStep, thickness: 30);
          expect(result.puck.position.x, greaterThan(-15), reason: 'paddle step $paddleStep, sub-steps: $subSteps');
        }
      }
    });
  });

  group('bodies that are not squeezed keep their bounce', () {
    test('a ball bouncing between two walls that are further apart than its width', () {
      final engine = topDown(1);
      final left = Bodies.rectangle(-10, 0, 20, 400, BodyOptions(isStatic: true));
      final right = Bodies.rectangle(110, 0, 20, 400, BodyOptions(isStatic: true));
      final ball = Bodies.circle(50, 0, 20, BodyOptions(restitution: 1, friction: 0, frictionAir: 0));
      engine.world.add([left, right, ball]);
      ball.setVelocity(Vector(5, 0));

      int bounces = 0;
      engine.onCollisionStart((pairs) => bounces += pairs.length);
      for (int i = 0; i < 600; i++) {
        engine.update();
      }

      expect(bounces, greaterThan(40));
      expect(ball.speed, closeTo(5, 0.01), reason: 'restitution 1: no speed lost against the walls');
    });

    test('a ball dropped into a corner bounces off the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final wall = Bodies.rectangle(-10, 200, 20, 400, BodyOptions(isStatic: true));
      // Touching the wall on its way down.
      final ball = Bodies.circle(19.9, 100, 20, BodyOptions(restitution: 0.8, friction: 0, frictionAir: 0));
      engine.world.add([floor, wall, ball]);

      bool landed = false;
      double highest = double.infinity;
      for (int i = 0; i < 200; i++) {
        engine.update();
        if (ball.position.y > 275) landed = true;
        if (landed && ball.position.y < highest) highest = ball.position.y;
      }

      // Dropped 180 units with restitution 0.8: it comes back up about 0.64 of the way.
      expect(280 - highest, greaterThan(90));
    });
  });
}
