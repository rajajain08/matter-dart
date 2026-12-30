import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Fast boxes against thin static walls.
///
/// SAT separates two overlapping polygons along the axis of least overlap.
/// Once a fast body has gone past the middle of a thin wall within one step,
/// that is the far side, and the body would be pushed on through. For a new
/// contact the narrow phase therefore checks which side the body came from
/// and sends it back that way. Bodies still tunnel when they clear the whole
/// wall in a single step (speed > thickness + size).
void main() {
  /// Fires 40 boxes at a floor (top at y = 300), starting at 40 different
  /// heights so that they meet it at every phase of a step, and returns how
  /// many got through.
  int escapes({required double size, required double thickness, required double speed, double angle = 0}) {
    int escaped = 0;
    const int shots = 40;
    for (int k = 0; k < shots; k++) {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final floor = Bodies.rectangle(200, 300 + thickness / 2, 600, thickness, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(
        200,
        100 + k * speed / shots,
        size,
        size,
        BodyOptions(frictionAir: 0, restitution: 0.3, angle: angle),
      );
      box.setVelocity(Vector(0, speed));
      engine.world.add([floor, box]);

      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      if (box.position.y > 300 + thickness) escaped++;
    }
    return escaped;
  }

  group('a box does not pass through a wall it only partly cleared', () {
    for (final double size in [8, 16, 30]) {
      for (final double thickness in [20, 30]) {
        test('box $size, wall $thickness thick, up to the speed cap', () {
          for (final double speed in [8, 12, 16, 20, 25]) {
            expect(escapes(size: size, thickness: thickness, speed: speed), 0, reason: 'speed $speed');
            expect(
              escapes(size: size, thickness: thickness, speed: speed, angle: 0.5),
              0,
              reason: 'speed $speed, box tilted',
            );
          }
        });
      }
    }

    test('a thin 10-unit wall stops everything slower than its thickness plus the box', () {
      expect(escapes(size: 8, thickness: 10, speed: 16), 0);
      expect(escapes(size: 16, thickness: 10, speed: 25), 0);
      expect(escapes(size: 30, thickness: 10, speed: 25), 0);
    });
  });

  test('a box that clears the whole wall in one step still tunnels', () {
    // 25 per step is more than the wall (10) plus the box (8).
    expect(escapes(size: 8, thickness: 10, speed: 25), greaterThan(0));
  });

  test('a fast box hitting a wall from the left stops at its left face', () {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(310, 200, 20, 600, BodyOptions(isStatic: true)); // left face at x = 300
    final box = Bodies.rectangle(100, 200, 10, 10, BodyOptions(frictionAir: 0, restitution: 0));
    box.setVelocity(Vector(24, 0));
    engine.world.add([wall, box]);

    for (int i = 0; i < 40; i++) {
      engine.update();
    }

    expect(box.position.x, lessThan(300), reason: 'on the side it came from');
  });

  test('two fast boxes meeting head-on bounce apart instead of swapping sides', () {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final left = Bodies.rectangle(100, 200, 14, 14, BodyOptions(frictionAir: 0, restitution: 0.5));
    final right = Bodies.rectangle(300, 200, 14, 14, BodyOptions(frictionAir: 0, restitution: 0.5));
    left.setVelocity(Vector(11, 0));
    right.setVelocity(Vector(-11, 0));
    engine.world.add([left, right]);

    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    expect(left.position.x, lessThan(right.position.x), reason: 'they did not pass through each other');
    expect(left.velocity.x, lessThan(0));
    expect(right.velocity.x, greaterThan(0));
  });
}
