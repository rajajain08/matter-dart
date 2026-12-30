import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Steps [engine] [steps] times and returns the longest [rope] was after any of them.
double _longest(Engine engine, Constraint rope, int steps) {
  double longest = 0;
  for (int i = 0; i < steps; i++) {
    engine.update();
    longest = math.max(longest, rope.currentLength);
  }
  return longest;
}

void main() {
  group('Constraint.rope', () {
    test('is as long as its anchors are apart, rigid, and a plain line', () {
      final ball = Bodies.circle(300, 250, 20);
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball);

      expect(rope.maxLength, 150);
      expect(rope.minLength, isNull);
      expect(rope.length, 150);
      expect(rope.stiffness, 1);
      expect(rope.label, 'Rope');
      expect(rope.render.type, ConstraintRenderType.line);
      expect(rope.isSlack, isFalse, reason: 'at its full length');
    });

    test('takes a length longer than the gap, and is then slack', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(200, 100, 40, 40);
      final rope = Constraint.rope(bodyA: a, bodyB: b, maxLength: 250, stiffness: 0.5, damping: 0.1, label: 'tow');

      expect(rope.maxLength, 250);
      expect(rope.length, 250);
      expect(rope.currentLength, 100);
      expect(rope.isSlack, isTrue);
      expect(rope.stiffness, 0.5);
      expect(rope.damping, 0.1);
      expect(rope.label, 'tow');

      b.setPosition(Vector(400, 100));
      expect(rope.isSlack, isFalse);
    });

    test('a rope made with coincident anchors is still drawn as a line, not as a pin', () {
      final ball = Bodies.circle(300, 100, 20);
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball, maxLength: 150);

      expect(rope.render.type, ConstraintRenderType.line);
      expect(rope.render.anchors, isTrue);
    });
  });

  group('a length range', () {
    test('a plain constraint has none and is never slack', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(200, 100, 40, 40);
      final rod = Constraint(bodyA: a, bodyB: b);

      expect(rod.minLength, isNull);
      expect(rod.maxLength, isNull);
      expect(rod.isSlack, isFalse);
    });

    test('isSlack follows the two bounds', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(200, 100, 40, 40);
      final strut = Constraint(bodyA: a, bodyB: b, minLength: 80, maxLength: 120);

      expect(strut.isSlack, isTrue);
      b.setPosition(Vector(170, 100));
      expect(strut.isSlack, isFalse, reason: '70 apart, below the 80 allowed');
      b.setPosition(Vector(230, 100));
      expect(strut.isSlack, isFalse, reason: '130 apart, above the 120 allowed');

      strut.minLength = null;
      b.setPosition(Vector(170, 100));
      expect(strut.isSlack, isTrue, reason: 'only a rope now');
    });

    test('taking the range away again gives back the plain rod', () {
      Engine world(bool ranged) {
        final engine = Engine();
        final bob = Bodies.circle(450, 100, 20);
        final rod = Constraint(pointA: Vector(300, 100), bodyB: bob);
        if (ranged) {
          rod.maxLength = 400;
          rod.maxLength = null;
        }
        engine.world.add([bob, rod]);
        return engine;
      }

      final plain = world(false), restored = world(true);
      for (int i = 0; i < 120; i++) {
        plain.update();
        restored.update();
        final Body a = plain.world.allBodies().single, b = restored.world.allBodies().single;
        expect(b.position.x, a.position.x);
        expect(b.position.y, a.position.y);
        expect(b.angle, a.angle);
      }
    });
  });

  group('a ball on a rope', () {
    test('swings at the full length of the rope', () {
      final engine = Engine();
      // Let go level with the hook, rope taut.
      final ball = Bodies.circle(450, 100, 20, BodyOptions(frictionAir: 0));
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball);
      engine.world.add([ball, rope]);

      double lowest = 0, leftmost = 450;
      for (int i = 0; i < 600; i++) {
        engine.update();
        expect(rope.currentLength, lessThan(150 + 1e-9), reason: 'step $i');
        expect(rope.currentLength, greaterThan(149.5), reason: 'step $i: gravity keeps it taut');
        lowest = math.max(lowest, ball.position.y);
        leftmost = math.min(leftmost, ball.position.x);
      }
      expect(lowest, closeTo(250, 0.5), reason: 'through the bottom of the arc');
      expect(leftmost, lessThan(200), reason: 'and well up the other side');
    });

    test('goes slack when the ball is lifted, which then falls as a free ball does until the rope is taut', () {
      final engine = Engine();
      final ball = Bodies.circle(300, 250, 20);
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball);
      // The same ball without a rope, out of reach of the first.
      final free = Bodies.circle(900, 250, 20);
      engine.world.add([ball, rope, free]);

      // Hangs for a second, the rope taking its weight.
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(ball.position.y, closeTo(250, 1e-9));
      expect(rope.isSlack, isFalse);
      expect(free.position.y, greaterThan(500));

      // Lift both to 50 below the hook and let go.
      for (final Body body in [ball, free]) {
        body.setPosition(Vector(body.position.x, 150));
        body.setVelocity(Vector(0, 0));
      }
      int slackSteps = 0;
      while (true) {
        engine.update();
        if (ball.position.y != free.position.y) break;
        slackSteps++;
        expect(rope.currentLength, lessThan(150));
        expect(rope.isSlack, isTrue, reason: 'step $slackSteps of the fall');
        expect(slackSteps, lessThan(1000));
      }
      // 100 units of free fall from rest take 26 or 27 steps at 1/60 s (0.278 units per step, per step).
      expect(slackSteps, inInclusiveRange(24, 28));

      // Then the rope catches it, and it stays caught.
      expect(rope.currentLength, closeTo(150, 1e-9));
      expect(free.position.y, greaterThan(250));
      expect(_longest(engine, rope, 120), lessThan(150 + 1e-9));
      expect(ball.position.y, closeTo(250, 1e-6));
      expect(ball.speed, lessThan(1e-6), reason: 'the rope gives nothing back: no bounce');
    });
  });
  group('a rope that holds a light load', () {
    test('is not slack while it holds a balloon to a weight on the floor, and is when the balloon is pulled down', () {
      final engine = Engine();
      const double x = 400, floorTop = 500;
      final floor = Bodies.rectangle(x, floorTop + 10, 800, 20, BodyOptions(isStatic: true));
      final weight = Bodies.rectangle(x, floorTop - 9, 34, 18, BodyOptions(density: 0.01, friction: 0.8));
      final balloon = Bodies.circle(
        x,
        floorTop - 60,
        20,
        BodyOptions(gravityScale: -0.6, density: 0.0004, frictionAir: 0.04, restitution: 0.4),
      );
      final rope = Constraint.rope(
        bodyA: weight,
        pointA: Vector(0, -9),
        bodyB: balloon,
        pointB: Vector(0, 20),
        maxLength: 150,
      );
      engine.world.add([floor, weight, balloon, rope]);

      // The balloon rises, the rope catches it, and it comes to rest.
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(balloon.position.y, lessThan(floorTop - 150), reason: 'up at the end of its rope');

      // The weight sinks a hair into the floor under gravity in every step and is put back after the rope has
      // pulled, so the step ends with the anchors a fraction of a unit closer than the rope is long. The rope is
      // holding the balloon all the same: nothing else is.
      for (int i = 0; i < 100; i++) {
        engine.update();
        expect(rope.isSlack, isFalse, reason: 'step $i');
        expect(rope.currentLength, lessThan(150 + 1e-9), reason: 'step $i');
        expect(rope.currentLength, greaterThan(150 - 0.5), reason: 'step $i');
        expect(balloon.speed, lessThan(1e-3), reason: 'step $i');
      }

      // Pulled down 40 units and let go: slack while it rises again.
      balloon.setPosition(Vector(x, balloon.position.y + 40));
      engine.update();
      engine.update();
      expect(rope.isSlack, isTrue);
      expect(rope.currentLength, lessThan(150 - 30));

      int steps = 0;
      while (rope.isSlack) {
        engine.update();
        expect(++steps, lessThan(600), reason: 'it does come back up');
      }
      expect(rope.currentLength, greaterThan(150 - 0.5), reason: 'taut again at the top');
    });

    test('a rope that has never been stepped goes by the distance alone', () {
      final ball = Bodies.circle(300, 200, 20);
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball, maxLength: 150);
      expect(rope.isSlack, isTrue);
      ball.setPosition(Vector(300, 250));
      expect(rope.isSlack, isFalse);
    });
  });

  group('a rope under a hard jerk', () {
    // Measured: with the anchor at the centre of the body the rope ends each step at its length to within
    // rounding, at 2 constraint iterations as at 6. A rope tied to a corner turns the body as it catches it and
    // ends a little short of its length, never beyond it.
    for (final int iterations in [2, 6]) {
      test('does not stretch when a ball is thrown to the end of it at 30 units a step ($iterations iterations)', () {
        final engine = Engine(constraintIterations: iterations);
        engine.gravity.scale = 0;
        final ball = Bodies.circle(300, 100, 20, BodyOptions(frictionAir: 0));
        final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball, maxLength: 150);
        engine.world.add([ball, rope]);
        ball.setVelocity(Vector(30, 10));

        expect(_longest(engine, rope, 300), lessThan(150 + 1e-9));
        expect(rope.currentLength, closeTo(150, 1e-9));
        expect(
          ball.speed,
          lessThan(1e-9),
          reason: 'thrown straight out, it is stopped dead: the rope gives nothing back',
        );
      });

      test('does not stretch when it catches a box by its corner ($iterations iterations)', () {
        final engine = Engine(constraintIterations: iterations);
        engine.gravity.scale = 0;
        final box = Bodies.rectangle(300, 100, 60, 40, BodyOptions(frictionAir: 0));
        final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: box, pointB: Vector(30, 20), maxLength: 150);
        engine.world.add([box, rope]);
        box.setVelocity(Vector(30, 10));

        expect(_longest(engine, rope, 300), lessThan(150 + 1e-9));
        expect(box.speed, lessThan(31.7), reason: 'no faster than it was thrown');
      });

      test('holds two bodies flung apart, and keeps their momentum ($iterations iterations)', () {
        final engine = Engine(constraintIterations: iterations);
        engine.gravity.scale = 0;
        final a = Bodies.rectangle(300, 100, 40, 40, BodyOptions(frictionAir: 0));
        final b = Bodies.circle(360, 100, 15, BodyOptions(frictionAir: 0));
        final rope = Constraint.rope(bodyA: a, bodyB: b, maxLength: 150);
        engine.world.add([a, b, rope]);
        a.setVelocity(Vector(-20, 0));
        b.setVelocity(Vector(20, 5));
        final double momentumX = a.mass * -20 + b.mass * 20, momentumY = b.mass * 5;

        expect(_longest(engine, rope, 300), lessThan(150 + 1e-9));
        expect(a.mass * a.velocity.x + b.mass * b.velocity.x, closeTo(momentumX, 1e-9));
        expect(a.mass * a.velocity.y + b.mass * b.velocity.y, closeTo(momentumY, 1e-9));
      });
    }

    test('with sub-steps the correction is spread over them: under 1.5 units at 2 iterations, 0.1 at 6', () {
      double stretch(int iterations) {
        final engine = Engine(constraintIterations: iterations, subSteps: 4);
        engine.gravity.scale = 0;
        final box = Bodies.rectangle(300, 100, 60, 40, BodyOptions(frictionAir: 0));
        final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: box, pointB: Vector(30, 20), maxLength: 150);
        engine.world.add([box, rope]);
        box.setVelocity(Vector(30, 10));
        return _longest(engine, rope, 300) - 150;
      }

      expect(stretch(2), lessThan(1.5));
      expect(stretch(6), lessThan(0.1));
    });

    test('a chain of eight rope links let go from level stretches about a unit per 20 unit link, less with more '
        'iterations', () {
      double worstLink(int iterations) {
        final engine = Engine(constraintIterations: iterations);
        final links = <Body>[];
        final ropes = <Constraint>[];
        for (int i = 0; i < 8; i++) {
          final link = Bodies.circle(320 + 20.0 * i, 100, 5);
          ropes.add(
            i == 0
                ? Constraint.rope(pointA: Vector(300, 100), bodyB: link)
                : Constraint.rope(bodyA: links.last, bodyB: link),
          );
          links.add(link);
        }
        engine.world.add([...links, ...ropes]);
        double worst = 0;
        for (int i = 0; i < 900; i++) {
          engine.update();
          for (final Constraint rope in ropes) {
            worst = math.max(worst, rope.currentLength - 20);
          }
        }
        return worst;
      }

      // Measured: 1.09 and 0.32. The same chain made of rods (plain constraints) gives 0.68 and 0.20.
      expect(worstLink(2), lessThan(1.2));
      expect(worstLink(6), lessThan(0.4));
    });
  });

  group('two bodies tied together', () {
    test('can come together and collide', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final a = Bodies.rectangle(200, 300, 40, 40, BodyOptions(frictionAir: 0));
      final b = Bodies.rectangle(350, 300, 40, 40, BodyOptions(frictionAir: 0));
      final rope = Constraint.rope(bodyA: a, bodyB: b, maxLength: 200);
      engine.world.add([a, b, rope]);
      a.setVelocity(Vector(3, 0));
      b.setVelocity(Vector(-3, 0));

      bool touched = false;
      double closest = double.infinity, furthest = 0;
      for (int i = 0; i < 600; i++) {
        engine.update();
        touched = touched || engine.areTouching(a, b);
        closest = math.min(closest, rope.currentLength);
        furthest = math.max(furthest, rope.currentLength);
      }

      expect(touched, isTrue);
      expect(closest, closeTo(40, 1), reason: 'side against side, not held apart at the length they started with');
      expect(furthest, lessThan(200 + 1e-9));
    });

    test('a minimum length alone keeps them apart, without tying them together', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final a = Bodies.circle(200, 300, 10, BodyOptions(frictionAir: 0));
      final b = Bodies.circle(400, 300, 10, BodyOptions(frictionAir: 0));
      final bumper = Constraint(bodyA: a, bodyB: b, minLength: 80);
      engine.world.add([a, b, bumper]);
      a.setVelocity(Vector(4, 0));
      b.setVelocity(Vector(-4, 0));

      double closest = double.infinity;
      for (int i = 0; i < 600; i++) {
        engine.update();
        closest = math.min(closest, bumper.currentLength);
        expect(engine.areTouching(a, b), isFalse);
      }
      expect(closest, greaterThan(80 - 1e-9));
      expect(closest, lessThan(80 + 1e-6), reason: 'they did reach the bound');

      // Nothing holds them at 80 either: sent apart, they go.
      a.setVelocity(Vector(-4, 0));
      b.setVelocity(Vector(4, 0));
      for (int i = 0; i < 100; i++) {
        engine.update();
      }
      expect(bumper.currentLength, greaterThan(800));
    });
  });

  group('a telescopic strut', () {
    test('holds both of its bounds and is free between them', () {
      final engine = Engine();
      // A weight under a fixed point on a strut that may be 80 to 120 long. It starts at 100.
      final weight = Bodies.circle(300, 200, 15);
      final strut = Constraint(pointA: Vector(300, 100), bodyB: weight, minLength: 80, maxLength: 120);
      final free = Bodies.circle(900, 200, 15);
      engine.world.add([weight, strut, free]);

      // Falls freely to the long end.
      engine.update();
      expect(weight.position.y, free.position.y);
      double longest = 0;
      for (int i = 0; i < 180; i++) {
        engine.update();
        longest = math.max(longest, strut.currentLength);
      }
      expect(longest, lessThan(120 + 1e-9));
      expect(weight.position.y, closeTo(220, 1e-6));

      // With gravity upside down it comes to rest at the short end.
      engine.gravity.y = -1;
      double shortest = double.infinity;
      for (int i = 0; i < 180; i++) {
        engine.update();
        shortest = math.min(shortest, strut.currentLength);
      }
      expect(shortest, greaterThan(80 - 1e-9));
      expect(weight.position.y, closeTo(180, 1e-6));
      expect(weight.speed, lessThan(1e-6));
    });
  });

  group('inside its range a constraint does nothing', () {
    test('two bodies on a slack rope move exactly as two free bodies do', () {
      List<Body> scene(Engine engine, {required bool tied}) {
        final floor = Bodies.rectangle(400, 500, 800, 40, BodyOptions(isStatic: true));
        final a = Bodies.rectangle(300, 100, 50, 30, BodyOptions(angle: 0.3));
        final b = Bodies.circle(420, 60, 20);
        engine.world.add([floor, a, b]);
        if (tied) {
          engine.world.add(Constraint.rope(bodyA: a, pointA: Vector(20, 10), bodyB: b, maxLength: 5000));
          engine.world.add(Constraint(bodyA: a, bodyB: b, minLength: 1, maxLength: 5000, stiffness: 0.2, damping: 0.1));
        }
        a.setVelocity(Vector(2, -3));
        b.setVelocity(Vector(-4, 1));
        a.setAngularVelocity(0.05);
        return [a, b];
      }

      final tiedEngine = Engine(), freeEngine = Engine();
      final tied = scene(tiedEngine, tied: true), free = scene(freeEngine, tied: false);

      // Long enough to fall, hit each other and the floor, and roll.
      for (int step = 0; step < 300; step++) {
        tiedEngine.update();
        freeEngine.update();
        for (int i = 0; i < 2; i++) {
          expect(tied[i].position.x, free[i].position.x, reason: 'step $step');
          expect(tied[i].position.y, free[i].position.y, reason: 'step $step');
          expect(tied[i].angle, free[i].angle, reason: 'step $step');
          expect(tied[i].velocity.x, free[i].velocity.x, reason: 'step $step');
          expect(tied[i].angularVelocity, free[i].angularVelocity, reason: 'step $step');
        }
      }
      expect(tied[0].position.y, greaterThan(400), reason: 'they did fall to the floor');
    });
  });

  group('an elastic cord', () {
    test('a rope with low stiffness stretches past its length and throws its load back', () {
      final engine = Engine();
      final ball = Bodies.circle(300, 100, 20, BodyOptions(frictionAir: 0));
      final cord = Constraint.rope(pointA: Vector(300, 100), bodyB: ball, maxLength: 150, stiffness: 0.02);
      engine.world.add([ball, cord]);

      // Down past the end of the cord, then back up.
      double lowest = 0, highestAfter = double.infinity;
      for (int i = 0; i < 300; i++) {
        engine.update();
        if (ball.position.y > lowest) {
          lowest = ball.position.y;
          highestAfter = double.infinity;
        } else {
          highestAfter = math.min(highestAfter, ball.position.y);
        }
      }
      expect(lowest, greaterThan(270), reason: 'well past the 150 units of cord');
      // Thrown back above the point where the cord went taut: slack again on the way.
      expect(highestAfter, lessThan(240));
    });
  });
}
