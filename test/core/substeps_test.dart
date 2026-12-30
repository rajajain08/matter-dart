import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Gravity's change of velocity per 1/60 s step at the default settings.
const double _g = 0.001 * (1000 / 60) * (1000 / 60);

Engine _engine(int subSteps) => Engine.create(EngineOptions(subSteps: subSteps));

void _step(Engine engine, int steps, [double? delta]) {
  for (int i = 0; i < steps; i++) {
    engine.update(delta);
  }
}

void main() {
  group('sub-stepping does not change how fast time passes', () {
    test('free fall: the height after 60 updates is the same to within 2% for 1, 2 and 4 sub-steps', () {
      final heights = <int, double>{};
      for (final int subSteps in [1, 2, 4]) {
        final engine = _engine(subSteps);
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
        engine.world.add(box);

        _step(engine, 60);

        heights[subSteps] = box.position.y;
        // Exact Verlet result with n sub-steps: g/n^2 per sub-step over 60 n sub-steps.
        expect(box.position.y, closeTo(_g * 60 * (60 + 1 / subSteps) / 2, 1e-6), reason: '$subSteps sub-steps');
      }

      expect(heights[2]! / heights[1]!, closeTo(1, 0.02));
      expect(heights[4]! / heights[1]!, closeTo(1, 0.02));
    });

    test('gravity is not multiplied by the number of sub-steps: one update adds g to the velocity', () {
      for (final int subSteps in [1, 2, 4, 8]) {
        final engine = _engine(subSteps);
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
        engine.world.add(box);

        engine.update();

        expect(box.velocity.y, closeTo(_g, 1e-9), reason: '$subSteps sub-steps');
      }
    });

    test('a force applied once before update() gives the same velocity change for 1 and 4 sub-steps', () {
      final changes = <int, Vector>{};
      for (final int subSteps in [1, 4]) {
        final engine = _engine(subSteps);
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
        engine.world.add(box);

        box.applyForce(box.position, Vector(0.016, -0.008));
        engine.update();
        changes[subSteps] = box.velocity.clone();

        // And the force is gone afterwards: the body coasts.
        engine.update();
        expect(box.velocity.x, closeTo(changes[subSteps]!.x, 1e-9), reason: '$subSteps sub-steps: force not cleared');
        expect(box.force.x, 0);
      }

      final double expected = 0.016 / 1.6 * (1000 / 60) * (1000 / 60);
      expect(changes[1]!.x, closeTo(expected, 1e-9));
      expect(changes[4]!.x / changes[1]!.x, closeTo(1, 0.02));
      expect(changes[4]!.y / changes[1]!.y, closeTo(1, 0.02));
    });

    test('a torque applied once gives the same spin for 1 and 4 sub-steps', () {
      final spins = <int, double>{};
      for (final int subSteps in [1, 4]) {
        final engine = _engine(subSteps);
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
        engine.world.add(box);

        box.torque = 0.05;
        engine.update();

        spins[subSteps] = box.angularVelocity;
      }

      expect(spins[1], greaterThan(0));
      expect(spins[4]! / spins[1]!, closeTo(1, 0.02));
    });

    test('body.velocity reads back in units per 1/60 s whatever the number of sub-steps', () {
      for (final int subSteps in [1, 2, 4, 8]) {
        final engine = _engine(subSteps);
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
        box.setVelocity(Vector(3, -1.5));
        box.setAngularVelocity(0.02);
        engine.world.add(box);

        _step(engine, 10);

        expect(box.velocity.x, closeTo(3, 1e-9), reason: '$subSteps sub-steps');
        expect(box.velocity.y, closeTo(-1.5, 1e-9), reason: '$subSteps sub-steps');
        expect(box.speed, closeTo(math.sqrt(3 * 3 + 1.5 * 1.5), 1e-9), reason: '$subSteps sub-steps');
        expect(box.angularVelocity, closeTo(0.02, 1e-9), reason: '$subSteps sub-steps');
        // 10 updates at 3 units per update.
        expect(box.position.x, closeTo(30, 1e-9), reason: '$subSteps sub-steps');
        expect(box.position.y, closeTo(-15, 1e-9), reason: '$subSteps sub-steps');
        expect(box.angle, closeTo(0.2, 1e-9), reason: '$subSteps sub-steps');
      }
    });

    test('setVelocity on a body that is already being sub-stepped still means units per 1/60 s', () {
      final engine = _engine(4);
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      _step(engine, 5);

      box.setVelocity(Vector(6, 0));
      box.setAngularVelocity(-0.03);
      _step(engine, 10);

      expect(box.position.x, closeTo(60, 1e-9));
      expect(box.velocity.x, closeTo(6, 1e-9));
      expect(box.angle, closeTo(-0.3, 1e-9));
    });

    test('air friction slows a body by about the same amount over 60 updates for 1 and 4 sub-steps', () {
      final speeds = <int, double>{};
      for (final int subSteps in [1, 4]) {
        final engine = _engine(subSteps);
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0.01, velocity: Vector(10, 0)));
        engine.world.add(box);

        _step(engine, 60);

        speeds[subSteps] = box.velocity.x;
      }

      expect(speeds[1], closeTo(10 * math.pow(0.99, 60), 1e-9));
      expect(speeds[4]! / speeds[1]!, closeTo(1, 0.03));
    });

    test('the clock advances by the full delta per update whatever the number of sub-steps', () {
      final engine = _engine(4);
      _step(engine, 6);
      expect(engine.timing.timestamp, closeTo(100, 1e-9));
    });

    test('subSteps below 1 behaves like 1', () {
      Body run(int subSteps) {
        final engine = _engine(subSteps);
        final box = Bodies.rectangle(200, 250, 40, 40);
        engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
        _step(engine, 100);
        return box;
      }

      final Body reference = run(1);
      expect(run(0).position.y, reference.position.y);
      expect(run(-3).position.y, reference.position.y);
    });

    test('subSteps can be changed while the simulation is running without a jolt', () {
      final engine = _engine(1);
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0, velocity: Vector(4, 0)));
      engine.world.add(box);
      _step(engine, 10);

      engine.subSteps = 4;
      _step(engine, 10);
      engine.subSteps = 2;
      _step(engine, 10);

      expect(box.position.x, closeTo(120, 1e-9));
      expect(box.velocity.x, closeTo(4, 1e-9));
    });
  });

  group('sub-stepping and collisions', () {
    test('a box still comes to rest on a floor, at about the same height', () {
      final resting = <int, double>{};
      for (final int subSteps in [1, 2, 4]) {
        final engine = _engine(subSteps);
        final box = Bodies.rectangle(200, 250, 40, 40);
        engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);

        _step(engine, 300);

        resting[subSteps] = box.position.y;
        expect(box.position.y, closeTo(280, 0.1), reason: '$subSteps sub-steps');
        expect(box.velocity.y.abs(), lessThan(1e-3), reason: '$subSteps sub-steps');
      }
    });

    test('a stack of boxes sinks in less with 4 sub-steps than with 1', () {
      double totalOverlap(int subSteps) {
        final engine = _engine(subSteps);
        final floor = Bodies.rectangle(100, 310, 400, 40, BodyOptions(isStatic: true)); // top at y = 290
        final boxes = [for (int i = 0; i < 6; i++) Bodies.rectangle(100, 270.0 - i * 22, 20, 20)];
        engine.world.add([floor, ...boxes]);
        _step(engine, 600);
        // An unsquashed stack of six 20-unit boxes would have its top box's centre at y = 290 - 110.
        return boxes.last.position.y - (290 - 110);
      }

      final double coarse = totalOverlap(1);
      final double fine = totalOverlap(4);

      expect(coarse, greaterThan(1), reason: 'test setup: the single-step stack is visibly squashed');
      expect(fine, lessThan(coarse * 0.6));
      expect(fine, greaterThan(0));
    });

    group('tunnelling', () {
      late double savedMaxVelocity;

      setUp(() {
        savedMaxVelocity = Body.maxVelocity;
        Body.maxVelocity = 1000;
        addTearDown(() => Body.maxVelocity = savedMaxVelocity);
      });

      /// Fires a ball of radius 5 at 60 units per step at a 10-unit thick wall whose faces are at x = 95 and 105.
      Body fire(int subSteps) {
        final engine = _engine(subSteps);
        engine.gravity.y = 0;
        final wall = Bodies.rectangle(100, 0, 10, 400, BodyOptions(isStatic: true));
        final ball = Bodies.circle(0, 0, 5, BodyOptions(frictionAir: 0));
        ball.setVelocity(Vector(60, 0));
        engine.world.add([wall, ball]);
        _step(engine, 10);
        return ball;
      }

      test('with 1 sub-step a fast small ball passes straight through a thin wall', () {
        final ball = fire(1);
        expect(ball.position.x, closeTo(600, 1e-6), reason: 'it never notices the wall');
      });

      test('with 8 sub-steps the same ball is stopped by the wall', () {
        final ball = fire(8);
        expect(ball.position.x, lessThan(95), reason: 'the ball must stay on the near side of the wall');
        expect(ball.velocity.x, lessThanOrEqualTo(1e-6), reason: 'it is no longer travelling towards the wall');
      });

      test('the default Body.maxVelocity cap alone also keeps a slower ball from tunnelling', () {
        Body.maxVelocity = savedMaxVelocity;
        final engine = _engine(1);
        engine.gravity.y = 0;
        final wall = Bodies.rectangle(100, 0, 40, 400, BodyOptions(isStatic: true));
        final ball = Bodies.circle(0, 0, 5, BodyOptions(frictionAir: 0));
        ball.setVelocity(Vector(60, 0)); // capped to 25 per step by the integrator
        engine.world.add([wall, ball]);

        _step(engine, 20);

        expect(ball.position.x, lessThan(80));
      });
    });
  });

  group('sub-stepping does not change how materials behave', () {
    /// Number of times a box on a soft spring passes through the spring's rest length in 10 seconds.
    int springCrossings({int subSteps = 1, double delta = 1000 / 60}) {
      final engine = _engine(subSteps);
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 260, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add([box, Constraint(pointA: Vector(200, 100), bodyB: box, length: 100, stiffness: 0.001)]);

      int crossings = 0;
      double previous = 60;
      for (double time = 0; time < 10000; time += delta) {
        engine.update(delta);
        final double stretch = box.position.y - 200;
        if (stretch * previous < 0) crossings++;
        previous = stretch;
      }
      return crossings;
    }

    test('reference: with one 60 Hz step per update a soft spring crosses its rest length 16 times in 10 s', () {
      // The same number as Matter.js 0.17.1 and 0.20.0.
      expect(springCrossings(), 16);
    });

    test('a soft spring oscillates at the same rate with 2 and 4 sub-steps', () {
      expect(springCrossings(subSteps: 2), inInclusiveRange(15, 17));
      expect(springCrossings(subSteps: 4), inInclusiveRange(15, 17));
    });

    test('a soft spring oscillates at the same rate when the engine is updated at 120 Hz', () {
      // Matter.js 0.20.0 gives 16 crossings at 60, 120 and 240 Hz.
      expect(springCrossings(delta: 1000 / 120), inInclusiveRange(15, 17));
    });

    test('a soft spring oscillates at the same rate in slow motion (per simulated second)', () {
      final engine = Engine.create();
      engine.timing.timeScale = 0.5;
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 260, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add([box, Constraint(pointA: Vector(200, 100), bodyB: box, length: 100, stiffness: 0.001)]);

      int crossings = 0;
      double previous = 60;
      while (engine.timing.timestamp < 10000) {
        engine.update();
        final double stretch = box.position.y - 200;
        if (stretch * previous < 0) crossings++;
        previous = stretch;
      }

      expect(crossings, inInclusiveRange(15, 17));
    });

    /// How high (as a fraction of the drop) a ball with restitution 0.9 rebounds after falling [drop] units.
    double rebound(int subSteps, double drop) {
      final engine = _engine(subSteps);
      final floor = Bodies.rectangle(0, 310, 600, 20, BodyOptions(isStatic: true)); // top at y = 300
      final ball = Bodies.circle(0, 280 - drop, 20, BodyOptions(restitution: 0.9, frictionAir: 0));
      engine.world.add([floor, ball]);

      // Follow the ball down to its first bounce and up to the top of the rebound.
      bool bounced = false;
      double top = double.infinity;
      double previous = ball.position.y;
      for (int i = 0; i < 600; i++) {
        engine.update();
        final double y = ball.position.y;
        if (!bounced && y < previous) bounced = true;
        if (bounced) {
          if (y > previous) break; // falling again
          top = y;
        }
        previous = y;
      }
      return (280 - top) / drop;
    }

    test('reference: with one step per update a bouncy ball rebounds to about 3/4 of its drop height', () {
      expect(rebound(1, 180), inInclusiveRange(0.7, 0.82));
      expect(rebound(1, 10), inInclusiveRange(0.6, 0.82));
    });

    test('a bouncy ball rebounds just as high with 2, 4 and 8 sub-steps', () {
      for (final int subSteps in [2, 4, 8]) {
        expect(rebound(subSteps, 180), inInclusiveRange(0.7, 0.82), reason: '$subSteps sub-steps, 180 unit drop');
        expect(rebound(subSteps, 10), inInclusiveRange(0.6, 0.82), reason: '$subSteps sub-steps, 10 unit drop');
      }
    });

    test('a box sliding along a floor stops after about the same distance with 1 and 4 sub-steps', () {
      double slide(int subSteps) {
        final engine = _engine(subSteps);
        final floor = Bodies.rectangle(2000, 310, 8000, 20, BodyOptions(isStatic: true));
        final box = Bodies.rectangle(0, 279.95, 40, 40, BodyOptions(friction: 0.05, frictionAir: 0));
        box.setVelocity(Vector(6, 0));
        engine.world.add([floor, box]);
        _step(engine, 600);
        expect(box.velocity.x.abs(), lessThan(0.01), reason: '$subSteps sub-steps: should have stopped');
        return box.position.x;
      }

      final double coarse = slide(1), fine = slide(4);
      expect(fine / coarse, closeTo(1, 0.25));
    });
  });

  group('variable delta', () {
    test('free fall: two updates of 1000/120 ms cover the same ground as one of 1000/60 ms, to within 1%', () {
      final coarse = Engine.create(), fine = Engine.create();
      final coarseBox = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      final fineBox = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      coarse.world.add(coarseBox);
      fine.world.add(fineBox);

      // A single pair of half-steps against one full step...
      fine.update(1000 / 120);
      fine.update(1000 / 120);
      coarse.update(1000 / 60);
      expect(fineBox.velocity.y, closeTo(coarseBox.velocity.y, 1e-9), reason: 'same velocity after the same time');

      // ...and over a whole second.
      _step(fine, 118, 1000 / 120);
      _step(coarse, 59, 1000 / 60);
      expect(fine.timing.timestamp, closeTo(coarse.timing.timestamp, 1e-6));
      expect(fineBox.position.y / coarseBox.position.y, closeTo(1, 0.01));
      expect(fineBox.velocity.y, closeTo(coarseBox.velocity.y, 1e-6));
    });

    test('a coasting body keeps its speed in units per second when the delta changes mid-flight', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      box.setVelocity(Vector(3, 0)); // 3 units per 1/60 s = 180 units per second
      engine.world.add(box);

      _step(engine, 30, 1000 / 60); // half a second
      expect(box.position.x, closeTo(90, 1e-9));

      _step(engine, 60, 1000 / 120); // another half second at 120 Hz
      expect(box.position.x, closeTo(180, 1e-9));
      expect(box.velocity.x, closeTo(3, 1e-9), reason: 'velocity is still reported per 1/60 s');

      _step(engine, 15, 1000 / 30); // and another at 30 Hz
      expect(box.position.x, closeTo(270, 1e-9));
      expect(box.velocity.x, closeTo(3, 1e-9));

      // Irregular frame times.
      double elapsed = 0;
      for (final double delta in [7.0, 21.5, 16.0, 3.25, 33.0, 12.75, 9.5, 17.0]) {
        engine.update(delta);
        elapsed += delta;
      }
      expect(box.position.x, closeTo(270 + 180 * elapsed / 1000, 1e-9));
    });

    test('a spinning body keeps its angular speed when the delta changes', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      box.setAngularVelocity(0.01);
      engine.world.add(box);

      _step(engine, 30, 1000 / 60);
      _step(engine, 60, 1000 / 120);

      expect(box.angle, closeTo(0.6, 1e-9));
      expect(box.angularVelocity, closeTo(0.01, 1e-9));
    });

    test('air friction removes the same fraction of speed per second at 60 Hz and 120 Hz, to within 1%', () {
      double speedAfterOneSecond(double delta, int steps) {
        final engine = Engine.create();
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0.02, velocity: Vector(10, 0)));
        engine.world.add(box);
        _step(engine, steps, delta);
        return box.velocity.x;
      }

      final double at60 = speedAfterOneSecond(1000 / 60, 60);
      final double at120 = speedAfterOneSecond(1000 / 120, 120);

      expect(at60, closeTo(10 * math.pow(0.98, 60), 1e-9));
      expect(at120 / at60, closeTo(1, 0.01));
    });

    test('a steady force gives the same velocity after one second at 60 Hz and at 120 Hz', () {
      double speedAfterOneSecond(double delta, int steps) {
        final engine = Engine.create();
        engine.gravity.y = 0;
        final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
        engine.world.add(box);
        for (int i = 0; i < steps; i++) {
          box.applyForce(box.position, Vector(0.0004, 0));
          engine.update(delta);
        }
        return box.velocity.x;
      }

      final double at60 = speedAfterOneSecond(1000 / 60, 60);
      final double at120 = speedAfterOneSecond(1000 / 120, 120);

      expect(at60, closeTo(60 * 0.0004 / 1.6 * (1000 / 60) * (1000 / 60), 1e-9));
      expect(at120 / at60, closeTo(1, 0.01));
    });

    test('a zero delta freezes the world for that update and keeps its momentum', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      _step(engine, 10);
      final double y = box.position.y, velocity = box.velocity.y;

      engine.update(0);
      engine.update(0);
      expect(box.position.y, y);

      engine.update();
      expect(box.velocity.y, closeTo(velocity + _g, 1e-9));
      expect(box.position.y, closeTo(y + velocity + _g, 1e-9));
    });

    test('a box dropped on a floor comes to rest at the same place at 60 Hz, 120 Hz and with jittery frames', () {
      double restingY(Iterable<double> deltas) {
        final engine = Engine.create();
        final box = Bodies.rectangle(200, 250, 40, 40);
        engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
        for (final delta in deltas) {
          engine.update(delta);
        }
        expect(box.velocity.y.abs(), lessThan(0.05), reason: 'should be at rest');
        return box.position.y;
      }

      final random = math.Random(3);
      final double at60 = restingY(List.filled(300, 1000 / 60));
      final double at120 = restingY(List.filled(600, 1000 / 120));
      final double jittery = restingY([for (int i = 0; i < 300; i++) 1000 / 60 + random.nextDouble() * 4 - 2]);

      expect(at60, closeTo(280.05, 0.01));
      expect(at120, closeTo(280, 0.1));
      expect(jittery, closeTo(280, 0.15));
    });
  });
}
