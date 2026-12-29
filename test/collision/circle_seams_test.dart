// A circle rolling over static bodies laid flush, end to end, rolls as over one surface: the corner of the next
// body, level with the face the circle is on and buried in the seam, does not deflect it.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  /// A ball of radius 18 is set rolling at 7 units per step along a floor whose top is at y = 0.
  ({Body ball, double highestHop}) roll(Engine engine, {int updates = 300}) {
    final ball = Bodies.circle(40, -18, 18, BodyOptions(friction: 1, frictionAir: 0));
    engine.world.add(ball);
    for (int i = 0; i < 30; i++) {
      engine.update();
    }
    ball
      ..setVelocity(Vector(7, 0))
      ..setAngularVelocity(7 / 18);
    double highest = 0;
    final double rest = ball.position.y;
    for (int i = 0; i < updates; i++) {
      engine.update();
      highest = math.max(highest, rest - ball.position.y);
    }
    return (ball: ball, highestHop: highest);
  }

  for (final int subSteps in [1, 3]) {
    test('a ball rolling over boxes laid end to end keeps its speed and stays down ($subSteps sub-step(s))', () {
      // Before: it hopped up to 6 units into the air and was down to 4.3 units per step after 56 boxes.
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      for (int i = 0; i < 100; i++) {
        engine.world.add(Bodies.rectangle(15 + i * 30, 100, 30, 200, BodyOptions(isStatic: true)));
      }

      final result = roll(engine);

      expect(result.ball.position.x, greaterThan(56 * 30), reason: 'test setup: it crossed 56 boxes and more');
      expect(result.highestHop, lessThan(0.5));
      expect(result.ball.velocity.x, greaterThan(6.9));
    });
  }

  test('on one long box it does the same', () {
    final engine = Engine.create();
    engine.world.add(Bodies.rectangle(1500, 100, 3000, 200, BodyOptions(isStatic: true)));
    final result = roll(engine);
    expect(result.highestHop, lessThan(0.01));
    expect(result.ball.velocity.x, closeTo(6.98, 0.01));
  });

  test('the parts of one static compound body are crossed as smoothly', () {
    final engine = Engine.create();
    engine.world.add(
      Body.create(
        BodyOptions(parts: [for (int i = 0; i < 100; i++) Bodies.rectangle(15 + i * 30, 100, 30, 200)], isStatic: true),
      ),
    );
    final result = roll(engine);
    expect(result.highestHop, lessThan(0.5));
    expect(result.ball.velocity.x, greaterThan(6.9));
  });

  test('a floor tiled on a slope is rolled down like a single ramp', () {
    double speedAfter({required bool tiled}) {
      final engine = Engine.create();
      const double angle = 0.2;
      final double stepX = 40 * math.cos(angle), stepY = 40 * math.sin(angle);
      if (tiled) {
        for (int i = 0; i < 40; i++) {
          engine.world.add(Bodies.rectangle(i * stepX, i * stepY, 40, 20, BodyOptions(isStatic: true, angle: angle)));
        }
      } else {
        engine.world.add(
          Bodies.rectangle(19.5 * stepX, 19.5 * stepY, 1600, 20, BodyOptions(isStatic: true, angle: angle)),
        );
      }
      final ball = Bodies.circle(40, -30, 12, BodyOptions(friction: 1, frictionAir: 0));
      engine.world.add(ball);
      for (int i = 0; i < 180; i++) {
        engine.update();
      }
      return ball.speed;
    }

    final double ramp = speedAfter(tiled: false);
    expect(ramp, greaterThan(4), reason: 'test setup: the ball rolls down');
    expect(speedAfter(tiled: true), closeTo(ramp, ramp * 0.03));
  });

  group('corners that are really there still count', () {
    test('a ball rolling into a step 4 units high is thrown up by it', () {
      final engine = Engine.create();
      engine.world.add([
        Bodies.rectangle(300, 100, 600, 200, BodyOptions(isStatic: true)), // top at y = 0, up to x = 600
        Bodies.rectangle(900, 98, 600, 204, BodyOptions(isStatic: true)), // top at y = -4, from x = 600
      ]);
      final result = roll(engine, updates: 120);

      expect(result.highestHop, greaterThan(4), reason: 'it climbed the step, and more');
      expect(result.ball.position.x, greaterThan(600));
    });

    test('a slow ball is stopped by a step as high as itself', () {
      final engine = Engine.create();
      engine.world.add([
        Bodies.rectangle(300, 100, 600, 200, BodyOptions(isStatic: true)),
        Bodies.rectangle(900, 82, 600, 236, BodyOptions(isStatic: true)), // top at y = -36
      ]);
      final ball = Bodies.circle(500, -18, 18, BodyOptions(friction: 1));
      engine.world.add(ball);
      ball.setVelocity(Vector(3, 0));
      for (int i = 0; i < 240; i++) {
        engine.update();
      }

      expect(ball.position.x, lessThan(600 - 17));
    });

    test('a ball comes to rest in a notch between two boxes of different heights', () {
      final engine = Engine.create();
      engine.world.add([
        Bodies.rectangle(100, 100, 200, 200, BodyOptions(isStatic: true)), // top at y = 0, up to x = 200
        Bodies.rectangle(215, 110, 30, 200, BodyOptions(isStatic: true)), // a notch: top at y = 10, 30 wide
        Bodies.rectangle(330, 96, 200, 208, BodyOptions(isStatic: true)), // top at y = -8, from x = 230
      ]);
      final ball = Bodies.circle(214, -60, 18, BodyOptions(friction: 0.5));
      engine.world.add(ball);
      for (int i = 0; i < 400; i++) {
        engine.update();
      }

      expect(ball.speed, lessThan(0.05));
      expect(ball.position.x, inInclusiveRange(200, 230));
      // Held by the two corners of the notch, a little below where a flat floor would hold it.
      expect(ball.position.y, greaterThan(-18));
      expect(ball.position.y, lessThan(-8));
    });

    test('a ball rolls off the end of a platform and falls: the platform does not carry on into the air', () {
      final engine = Engine.create();
      engine.world.add([
        Bodies.rectangle(100, 100, 200, 200, BodyOptions(isStatic: true)), // up to x = 200
        Bodies.rectangle(500, 100, 200, 200, BodyOptions(isStatic: true)), // from x = 400, the same height
      ]);
      final ball = Bodies.circle(150, -18, 18, BodyOptions(friction: 1));
      engine.world.add(ball);
      ball.setVelocity(Vector(1.5, 0));
      for (int i = 0; i < 400; i++) {
        engine.update();
      }

      expect(ball.position.y, greaterThan(200), reason: 'it fell into the gap');
    });

    test('a ball dropped on a seam lands as on a flat floor', () {
      double restingHeight({required bool tiled}) {
        final engine = Engine.create();
        if (tiled) {
          engine.world.add([
            Bodies.rectangle(100, 100, 200, 200, BodyOptions(isStatic: true)),
            Bodies.rectangle(300, 100, 200, 200, BodyOptions(isStatic: true)),
          ]);
        } else {
          engine.world.add(Bodies.rectangle(200, 100, 400, 200, BodyOptions(isStatic: true)));
        }
        final ball = Bodies.circle(200.3, -100, 18);
        engine.world.add(ball);
        for (int i = 0; i < 300; i++) {
          engine.update();
        }
        // (On the seam it may be nudged a few units sideways as it lands: the corner under it only counts as
        // buried once the ball lies on the face next to it.)
        expect(ball.position.x, closeTo(200.3, 10));
        expect(ball.speed, lessThan(0.05));
        return ball.position.y;
      }

      expect(restingHeight(tiled: true), closeTo(restingHeight(tiled: false), 0.01));
    });
  });
}
