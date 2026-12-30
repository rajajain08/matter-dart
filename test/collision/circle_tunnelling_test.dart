import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Fast circles against thin static walls.
///
/// There is no continuous collision detection, so a circle can end a step with
/// its centre inside a wall, or already past it. Pushing it out through the
/// nearest edge would then send it on through the wall; the narrow phase
/// instead uses the edge the centre came in through. A circle can still tunnel
/// when it clears the whole wall within one step (speed > thickness +
/// diameter): that is what thicker walls and `subSteps` are for.
void main() {
  /// Fires 40 balls at a wall, starting at 40 different offsets so that they
  /// meet it at every phase of a step, and returns how many got through.
  int escapes({
    required double radius,
    required double thickness,
    required double speed,
    bool sideways = false,
    int subSteps = 1,
  }) {
    int escaped = 0;
    const int shots = 40;
    for (int k = 0; k < shots; k++) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      engine.gravity.y = 0;
      final double offset = 100 + k * speed / shots;

      final Body wall;
      final Body ball;
      if (sideways) {
        // A vertical wall whose left face is at x = 300, hit from the left.
        wall = Bodies.rectangle(300 + thickness / 2, 200, thickness, 600, BodyOptions(isStatic: true));
        ball = Bodies.circle(offset, 200, radius, BodyOptions(frictionAir: 0, restitution: 0.3));
        ball.setVelocity(Vector(speed, 0));
      } else {
        // A floor whose top is at y = 300, hit from above.
        wall = Bodies.rectangle(200, 300 + thickness / 2, 600, thickness, BodyOptions(isStatic: true));
        ball = Bodies.circle(200, offset, radius, BodyOptions(frictionAir: 0, restitution: 0.3));
        ball.setVelocity(Vector(0, speed));
      }
      engine.world.add([wall, ball]);

      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      final double travelled = sideways ? ball.position.x : ball.position.y;
      if (travelled > 300 + thickness) escaped++;
    }
    return escaped;
  }

  group('a circle does not pass through a wall it only partly cleared', () {
    for (final double radius in [4, 8, 15]) {
      for (final double thickness in [20, 30]) {
        test('radius $radius, wall $thickness thick, up to the speed cap', () {
          for (final double speed in [8, 12, 16, 20, 25]) {
            expect(
              escapes(radius: radius, thickness: thickness, speed: speed),
              0,
              reason: 'speed $speed (it would need more than ${thickness + 2 * radius} per step to clear the wall)',
            );
          }
        });
      }
    }

    test('a thin 10-unit wall stops everything slower than its thickness plus the ball', () {
      expect(escapes(radius: 4, thickness: 10, speed: 16), 0);
      expect(escapes(radius: 8, thickness: 10, speed: 25), 0);
      expect(escapes(radius: 15, thickness: 10, speed: 25), 0);
    });

    test('the same holds for a wall hit sideways', () {
      expect(escapes(radius: 4, thickness: 20, speed: 25, sideways: true), 0);
      expect(escapes(radius: 8, thickness: 10, speed: 20, sideways: true), 0);
    });
  });

  test('a ball that clears the whole wall in one step still tunnels, and sub-stepping stops it', () {
    // 20 per step is more than the wall (10) plus the ball (8).
    expect(escapes(radius: 4, thickness: 10, speed: 20), greaterThan(0));
    expect(escapes(radius: 4, thickness: 10, speed: 20, subSteps: 2), 0);
  });

  test('a ball dropped from high up comes to rest on a thin floor', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 610, 400, 20, BodyOptions(isStatic: true)); // top at y = 600
    final balls = [
      for (int i = 0; i < 12; i++) Bodies.circle(40.0 + i * 28, -900.0 - i * 37, 5, BodyOptions(restitution: 0.2)),
    ];
    engine.world.add([floor, ...balls]);

    for (int i = 0; i < 900; i++) {
      engine.update();
    }

    for (final ball in balls) {
      expect(ball.position.y, closeTo(595, 1.5), reason: 'resting on the floor, not below it');
    }
  });

  test('a circle moving out of a polygon it started inside is not pulled back in', () {
    // The centre starts inside the box and moves out through the top: the
    // entry-edge logic must not apply (it never "entered" during the step).
    final engine = Engine.create();
    engine.gravity.y = 0;
    final box = Bodies.rectangle(200, 200, 100, 100, BodyOptions(isStatic: true));
    final ball = Bodies.circle(200, 160, 10, BodyOptions(frictionAir: 0));
    ball.setVelocity(Vector(0, -3));
    engine.world.add([box, ball]);

    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    expect(ball.position.y, lessThan(140), reason: 'it left through the nearest (top) face');
    expect(ball.position.x, closeTo(200, 1e-6));
  });
}
