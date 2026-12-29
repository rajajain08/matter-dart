import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Gravity's change of velocity per step at the default settings:
/// gravity.y * gravity.scale * delta^2 = 1 * 0.001 * (1000 / 60)^2.
const double _g = 0.001 * (1000 / 60) * (1000 / 60);

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

Body _fallingBox({double frictionAir = 0}) => Bodies.rectangle(50, 0, 20, 20, BodyOptions(frictionAir: frictionAir));

void main() {
  group('free fall', () {
    test('follows the closed form for Verlet integration with the default gravity, step by step', () {
      final engine = Engine.create();
      final box = _fallingBox();
      engine.world.add(box);

      for (int n = 1; n <= 60; n++) {
        engine.update();
        // Velocity grows by g each step and is added to the position after that.
        expect(box.velocity.y, closeTo(_g * n, 1e-9), reason: 'velocity after $n steps');
        expect(box.position.y, closeTo(_g * n * (n + 1) / 2, 1e-9), reason: 'position after $n steps');
      }

      expect(box.position.x, 50);
      expect(box.velocity.x, 0);
      expect(box.angle, 0);
      expect(box.speed, closeTo(_g * 60, 1e-9));
    });

    test('matches Matter.js 0.17.1 after 60 steps, with and without air friction', () {
      final engine = Engine.create();
      final vacuum = _fallingBox();
      final inAir = Bodies.rectangle(500, 0, 20, 20); // default frictionAir of 0.01
      engine.world.add([vacuum, inAir]);

      _step(engine, 60);

      expect(vacuum.position.y, closeTo(508.33333333332916, 1e-9));
      expect(vacuum.velocity.y, closeTo(16.666666666666465, 1e-9));
      expect(inAir.position.y, closeTo(421.3474332412622, 1e-9));
      expect(inAir.velocity.y, closeTo(12.578982155812282, 1e-9));
    });

    test('all bodies fall at the same rate whatever their mass or shape', () {
      final engine = Engine.create();
      final light = Bodies.rectangle(0, 0, 10, 10, BodyOptions(frictionAir: 0, density: 0.0001));
      final heavy = Bodies.rectangle(200, 0, 80, 80, BodyOptions(frictionAir: 0, density: 0.05));
      final ball = Bodies.circle(400, 0, 25, BodyOptions(frictionAir: 0));
      final polygon = Bodies.polygon(600, 0, 5, 30, BodyOptions(frictionAir: 0));
      engine.world.add([light, heavy, ball, polygon]);

      _step(engine, 45);

      for (final body in [light, heavy, ball, polygon]) {
        expect(body.position.y, closeTo(_g * 45 * 46 / 2, 1e-9), reason: body.label);
      }
    });

    test('update() without arguments is a 1000 / 60 ms step; a second positional argument is ignored', () {
      final a = Engine.create(), b = Engine.create(), c = Engine.create();
      final boxA = _fallingBox(), boxB = _fallingBox(), boxC = _fallingBox();
      a.world.add(boxA);
      b.world.add(boxB);
      c.world.add(boxC);

      for (int i = 0; i < 10; i++) {
        a.update();
        b.update(1000 / 60);
        c.update(1000 / 60, 3.7);
      }

      expect(boxB.position.y, boxA.position.y);
      expect(boxC.position.y, boxA.position.y);
      expect(a.timing.timestamp, closeTo(10 * 1000 / 60, 1e-9));
    });

    test('the default terminal speed is Body.maxVelocity per step', () {
      final engine = Engine.create();
      final box = _fallingBox();
      engine.world.add(box);

      _step(engine, 200); // free fall would reach 55 units per step

      expect(Body.maxVelocity, 25);
      expect(box.velocity.y, closeTo(25, 1e-9));
    });
  });

  group('engine.gravity', () {
    test('defaults to (0, 1) with scale 0.001', () {
      final engine = Engine.create();
      expect(engine.gravity.x, 0);
      expect(engine.gravity.y, 1);
      expect(engine.gravity.scale, 0.001);
    });

    test('zero gravity: a body at rest stays exactly where it is', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = _fallingBox();
      engine.world.add(box);

      _step(engine, 120);

      expect(box.position.x, 50);
      expect(box.position.y, 0);
      expect(box.speed, 0);
    });

    test('sideways gravity accelerates bodies along x only', () {
      final engine = Engine.create();
      engine.gravity
        ..x = 1
        ..y = 0;
      final box = _fallingBox();
      engine.world.add(box);

      _step(engine, 30);

      expect(box.position.x, closeTo(50 + _g * 30 * 31 / 2, 1e-9));
      expect(box.position.y, 0);
    });

    test('negative y makes things fall up, and the direction vector is not normalised', () {
      final engine = Engine.create();
      engine.gravity
        ..x = 3
        ..y = -4;
      final box = _fallingBox();
      engine.world.add(box);

      // 15 steps: the speed (5 * g per step) stays below Body.maxVelocity.
      _step(engine, 15);

      expect(box.position.x, closeTo(50 + 3 * _g * 15 * 16 / 2, 1e-9));
      expect(box.position.y, closeTo(-4 * _g * 15 * 16 / 2, 1e-9));
    });

    test('scale multiplies the acceleration; scale 0 switches gravity off', () {
      final engine = Engine.create();
      engine.gravity.scale = 0.002;
      final box = _fallingBox();
      engine.world.add(box);
      _step(engine, 20);
      expect(box.position.y, closeTo(2 * _g * 20 * 21 / 2, 1e-9));

      final weightless = Engine.create();
      weightless.gravity.scale = 0;
      final floating = _fallingBox();
      weightless.world.add(floating);
      _step(weightless, 20);
      expect(floating.position.y, 0);
    });

    test('a change made between updates applies from the next update', () {
      final engine = Engine.create();
      final box = _fallingBox();
      engine.world.add(box);
      _step(engine, 10);
      final double velocity = box.velocity.y;

      engine.gravity.y = 0;
      _step(engine, 10);

      expect(box.velocity.y, closeTo(velocity, 1e-9), reason: 'no gravity: it coasts at constant speed');
      expect(box.position.y, closeTo(_g * 10 * 11 / 2 + 10 * velocity, 1e-9));
    });
  });

  group('forces', () {
    test('a force through the centre changes the velocity by F / m * delta^2 and is cleared after the update', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      expect(box.mass, closeTo(1.6, 1e-12));

      box.applyForce(box.position, Vector(0.016, -0.008));
      engine.update();

      final double dt2 = (1000 / 60) * (1000 / 60);
      expect(box.velocity.x, closeTo(0.016 / 1.6 * dt2, 1e-9));
      expect(box.velocity.y, closeTo(-0.008 / 1.6 * dt2, 1e-9));
      expect(box.angularVelocity, 0);
      expect(box.force.x, 0);
      expect(box.force.y, 0);
      expect(box.torque, 0);

      final Vector velocity = box.velocity.clone();
      engine.update();
      expect(box.velocity.x, closeTo(velocity.x, 1e-12), reason: 'the force only acted for one update');
    });

    test('an off-centre force also spins the body: torque / inertia * delta^2', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);

      // Push down on the right edge: clockwise (positive) torque of 20 * F.
      box.applyForce(Vector(20, 0), Vector(0, 0.001));
      expect(box.torque, closeTo(0.02, 1e-15));
      engine.update();

      final double dt2 = (1000 / 60) * (1000 / 60);
      expect(box.angularVelocity, closeTo(0.02 / box.inertia * dt2, 1e-12));
      expect(box.angularVelocity, greaterThan(0));
      expect(box.velocity.y, closeTo(0.001 / 1.6 * dt2, 1e-12));
    });

    test('a force equal and opposite to gravity keeps a body hovering', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add(box);

      for (int i = 0; i < 120; i++) {
        box.applyForce(box.position, Vector(0, -box.mass * 0.001));
        engine.update();
      }

      expect(box.position.y, closeTo(0, 1e-9));
    });
  });

  group('timing', () {
    test('timestamp advances by delta * timeScale and lastDelta records the scaled delta', () {
      final engine = Engine.create();
      expect(engine.timing.timestamp, 0);
      expect(engine.timing.timeScale, 1);

      engine.update();
      expect(engine.timing.timestamp, closeTo(1000 / 60, 1e-12));
      expect(engine.timing.lastDelta, closeTo(1000 / 60, 1e-12));

      engine.update(10);
      expect(engine.timing.timestamp, closeTo(1000 / 60 + 10, 1e-12));
      expect(engine.timing.lastDelta, 10);

      engine.timing.timeScale = 0.25;
      engine.update(20);
      expect(engine.timing.timestamp, closeTo(1000 / 60 + 15, 1e-12));
      expect(engine.timing.lastDelta, 5);
    });

    test('timeScale 0 freezes every body and the clock', () {
      final engine = Engine.create();
      final falling = _fallingBox();
      final spinning = Bodies.rectangle(300, 0, 40, 40, BodyOptions(angularVelocity: 0.1, velocity: Vector(2, -3)));
      engine.world.add([falling, spinning]);
      _step(engine, 10);
      final double timestamp = engine.timing.timestamp;
      final snapshot = [falling.position.clone(), spinning.position.clone()];
      final double angle = spinning.angle;

      engine.timing.timeScale = 0;
      _step(engine, 50);

      expect(engine.timing.timestamp, timestamp);
      expect(falling.position.y, snapshot[0].y);
      expect(spinning.position.x, snapshot[1].x);
      expect(spinning.position.y, snapshot[1].y);
      expect(spinning.angle, angle);
    });

    test('momentum survives a freeze: after timeScale returns to 1 the motion continues as if never paused', () {
      Engine build() {
        final engine = Engine.create();
        engine.world.add([
          Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)),
          Bodies.rectangle(50, 0, 20, 20, BodyOptions(velocity: Vector(3, -2), angularVelocity: 0.05)),
          Bodies.circle(300, 100, 15, BodyOptions(velocity: Vector(-1, 0), restitution: 0.5)),
        ]);
        return engine;
      }

      final reference = build();
      final paused = build();
      _step(reference, 20);
      _step(paused, 20);

      paused.timing.timeScale = 0;
      _step(paused, 37);
      paused.timing.timeScale = 1;

      _step(reference, 100);
      _step(paused, 100);

      final a = reference.world.allBodies(), b = paused.world.allBodies();
      for (int i = 0; i < a.length; i++) {
        expect(b[i].position.x, closeTo(a[i].position.x, 1e-9), reason: 'body $i x');
        expect(b[i].position.y, closeTo(a[i].position.y, 1e-9), reason: 'body $i y');
        expect(b[i].angle, closeTo(a[i].angle, 1e-9), reason: 'body $i angle');
        expect(b[i].velocity.x, closeTo(a[i].velocity.x, 1e-9), reason: 'body $i velocity');
      }
    });

    test('a force applied while frozen is discarded, not saved up', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add(box);

      engine.timing.timeScale = 0;
      for (int i = 0; i < 10; i++) {
        box.applyForce(box.position, Vector(0.05, 0));
        engine.update();
      }
      expect(box.force.x, 0);

      engine.timing.timeScale = 1;
      _step(engine, 10);
      expect(box.position.x, 0);
    });

    test('timeScale 0.5 is slow motion: two updates cover about the same ground as one at full speed', () {
      final slow = Engine.create();
      slow.timing.timeScale = 0.5;
      final normal = Engine.create();
      final slowBox = _fallingBox(), normalBox = _fallingBox();
      slow.world.add(slowBox);
      normal.world.add(normalBox);

      _step(slow, 120);
      _step(normal, 60);

      expect(slow.timing.timestamp, closeTo(normal.timing.timestamp, 1e-6));
      // Same simulated second; only the integration error of the step size differs (< 1%).
      expect(slowBox.position.y, closeTo(normalBox.position.y, normalBox.position.y * 0.01));
      // Velocities are reported per 1/60 s whatever the time scale.
      expect(slowBox.velocity.y, closeTo(normalBox.velocity.y, 1e-6));

      // After one slow update the body has moved a quarter of a full step's distance (d ~ t^2).
      final probe = Engine.create();
      probe.timing.timeScale = 0.5;
      final probeBox = _fallingBox();
      probe.world.add(probeBox);
      probe.update();
      expect(probeBox.position.y, closeTo(_g / 4, 1e-9));
    });

    test('a per-body timescale of 0 freezes just that body; 0.5 slows it down', () {
      final engine = Engine.create();
      final frozen = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0, timeScale: 0));
      final slow = Bodies.rectangle(100, 0, 20, 20, BodyOptions(frictionAir: 0, timeScale: 0.5));
      final normal = Bodies.rectangle(200, 0, 20, 20, BodyOptions(frictionAir: 0));
      engine.world.add([frozen, slow, normal]);

      _step(engine, 60);

      expect(frozen.position.y, 0);
      expect(normal.position.y, closeTo(_g * 60 * 61 / 2, 1e-9));
      // Half the time has passed for the slow body: about a quarter of the distance.
      expect(slow.position.y / normal.position.y, closeTo(0.25, 0.01));
    });
  });

  group('construction', () {
    test('Engine() with no arguments is a complete, usable engine', () {
      final engine = Engine();

      expect(engine.world, isA<Composite>());
      expect(engine.world.allBodies(), isEmpty);
      expect(engine.positionIterations, 6);
      expect(engine.velocityIterations, 4);
      expect(engine.constraintIterations, 2);
      expect(engine.subSteps, 1);
      expect(engine.enableSleeping, isFalse);
      expect(engine.gravity.y, 1);
      expect(engine.timing.timeScale, 1);
      expect(engine.broadphase, same(engine.grid));

      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
      _step(engine, 200);
      expect(box.position.y, closeTo(280.05, 0.01));
    });

    test('Engine.create() without options has the same defaults as Engine()', () {
      final engine = Engine.create();

      expect(engine.positionIterations, 6);
      expect(engine.velocityIterations, 4);
      expect(engine.constraintIterations, 2);
      expect(engine.subSteps, 1);
      expect(engine.enableSleeping, isFalse);
      expect(engine.world.label, 'World');
      expect(engine.pairs.list, isEmpty);
    });

    test('Engine() honours gravity, timing and world arguments', () {
      final world = Composite(label: 'my world');
      final box = _fallingBox();
      world.add(box);
      final gravity = EngineGravityOptions(x: 1, y: 0, scale: 0.002);
      final timing = EngineTimingOptions(timeScale: 0.5, timestamp: 1000);

      final engine = Engine(gravity: gravity, timing: timing, world: world, enableSleeping: true, subSteps: 3);

      expect(engine.world, same(world));
      expect(engine.gravity, same(gravity));
      expect(engine.timing, same(timing));
      expect(engine.enableSleeping, isTrue);
      expect(engine.subSteps, 3);

      engine.update();
      expect(engine.timing.timestamp, closeTo(1000 + 0.5 * 1000 / 60, 1e-9));
      expect(box.position.x, greaterThan(50), reason: 'gravity points along +x');
      expect(box.position.y, 0);
    });

    test('Engine.create(EngineOptions) passes every option through', () {
      final world = World();
      final grid = Grid(bucketWidth: 20, bucketHeight: 30);
      final pairs = Pairs(pairMaxIdleLife: 5);
      final gravity = EngineGravityOptions(y: -1);
      final timing = EngineTimingOptions(timeScale: 2);

      final engine = Engine.create(
        EngineOptions(
          positionIterations: 11,
          velocityIterations: 7,
          constraintIterations: 5,
          subSteps: 4,
          enableSleeping: true,
          grid: grid,
          gravity: gravity,
          timing: timing,
          world: world,
          pairs: pairs,
        ),
      );

      expect(engine.positionIterations, 11);
      expect(engine.velocityIterations, 7);
      expect(engine.constraintIterations, 5);
      expect(engine.subSteps, 4);
      expect(engine.enableSleeping, isTrue);
      expect(engine.grid, same(grid));
      expect(engine.broadphase, same(grid));
      expect(engine.gravity, same(gravity));
      expect(engine.timing, same(timing));
      expect(engine.world, same(world));
      expect(engine.pairs, same(pairs));
    });

    test('EngineOptions.broadphase is accepted as an alias of grid', () {
      final grid = Grid(bucketWidth: 99);
      final engine = Engine.create(EngineOptions(broadphase: grid));
      expect(engine.grid, same(grid));
    });

    test('positionIterations and velocityIterations of 0 switch collision response off', () {
      final engine = Engine.create(EngineOptions(positionIterations: 0, velocityIterations: 0));
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      _step(engine, 200);

      expect(starts, 1, reason: 'the contact is still detected');
      expect(box.position.y, greaterThan(600), reason: 'but nothing stops the box');
    });

    test('constraintIterations of 0 switches constraints off', () {
      final engine = Engine.create(EngineOptions(constraintIterations: 0));
      final bob = Bodies.rectangle(300, 100, 40, 40);
      engine.world.add([bob, Constraint(pointA: Vector(200, 100), bodyB: bob)]);

      _step(engine, 120);

      expect(bob.position.x, 300);
      expect(bob.position.y, greaterThan(1000));
    });

    test('two engines are independent of each other', () {
      final a = Engine.create(), b = Engine.create();
      a.gravity.y = 0;
      final boxA = _fallingBox(), boxB = _fallingBox();
      a.world.add(boxA);
      b.world.add(boxB);

      _step(a, 10);
      _step(b, 10);

      expect(boxA.position.y, 0);
      expect(boxB.position.y, closeTo(_g * 55, 1e-9));
      expect(b.gravity.y, 1);
    });
  });

  group('engine.clear()', () {
    test('forgets every pair and grid cell, and the simulation carries on correctly afterwards', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
      _step(engine, 200);
      expect(engine.pairs.list, hasLength(1));
      expect(engine.grid.pairsList, isNotEmpty);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      engine.clear();

      expect(engine.pairs.list, isEmpty);
      expect(engine.pairs.table, isEmpty);
      expect(engine.grid.pairsList, isEmpty);
      expect(engine.grid.buckets, isEmpty);
      expect(engine.world.allBodies(), hasLength(2), reason: 'clear() does not empty the world');

      _step(engine, 100);
      expect(starts, 1, reason: 'the resting contact is found again');
      expect(box.position.y, closeTo(280.05, 0.01), reason: 'the box must not fall through the floor');
    });

    test('after replacing the world\'s contents, old bodies no longer take part', () {
      final engine = Engine.create();
      final oldFloor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      engine.world.add([oldFloor, Bodies.rectangle(200, 250, 40, 40)]);
      _step(engine, 100);

      engine.world.clear();
      engine.clear();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add(box);
      _step(engine, 200);

      expect(box.position.y, greaterThan(600), reason: 'the old floor is gone');
      expect(engine.pairs.list, isEmpty);
    });
  });

  group('stacking', () {
    test('six boxes settle on a floor with exactly the overlaps Matter.js 0.17.1 produces', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(100, 310, 400, 40, BodyOptions(isStatic: true)); // top at y = 290
      final boxes = [
        for (int i = 0; i < 6; i++)
          Bodies.rectangle(100, 270.0 - i * 22, 20, 20, BodyOptions(friction: 0.05, frictionAir: 0.005)),
      ];
      engine.world.add([floor, ...boxes]);

      _step(engine, 900);

      // Matter.js 0.17.1 after 900 steps.
      const expectedFloorPenetration = 0.5145627529158787;
      const expectedOverlaps = [
        0.9189385622022428,
        0.7643090967853254,
        0.566191476047635,
        0.35905807802208756,
        0.15279961169306944,
      ];

      expect(boxes[0].position.y + 10 - 290, closeTo(expectedFloorPenetration, 5e-4));
      for (int i = 0; i < 5; i++) {
        final double overlap = 20 - (boxes[i].position.y - boxes[i + 1].position.y);
        expect(overlap, closeTo(expectedOverlaps[i], 5e-4), reason: 'overlap between box $i and box ${i + 1}');
      }
      for (final box in boxes) {
        expect(box.position.x, closeTo(100, 1e-9), reason: 'the stack stays perfectly upright');
        expect(box.angle, closeTo(0, 1e-9));
      }
    });

    test('a settled stack is at rest: nothing moves over the next second', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(100, 310, 400, 40, BodyOptions(isStatic: true));
      final boxes = [for (int i = 0; i < 4; i++) Bodies.rectangle(100, 265.0 - i * 42, 40, 40)];
      engine.world.add([floor, ...boxes]);
      _step(engine, 600);
      final before = [for (final box in boxes) box.position.clone()];

      _step(engine, 60);

      for (int i = 0; i < boxes.length; i++) {
        expect(boxes[i].position.x, closeTo(before[i].x, 1e-6), reason: 'box $i x');
        expect(boxes[i].position.y, closeTo(before[i].y, 1e-3), reason: 'box $i y');
        // Each box sits on the one below, overlapping by less than a unit.
        final double below = i == 0 ? 290 : boxes[i - 1].position.y - 20;
        expect(boxes[i].position.y + 20 - below, inInclusiveRange(0, 1), reason: 'box $i penetration');
      }
    });
  });

  group('restitution', () {
    /// Drops a ball of radius 20 from y = 100 onto a floor whose top is at
    /// y = 300 and returns its heights over time.
    List<double> drop(double restitution) {
      final engine = Engine.create();
      final floor = Bodies.rectangle(0, 310, 600, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(0, 100, 20, BodyOptions(restitution: restitution, frictionAir: 0));
      engine.world.add([floor, ball]);
      return [for (int i = 0; i < 400; i++) (engine..update()).world.bodies.last.position.y];
    }

    test('a ball with restitution 0.9 rebounds to most of its drop height, and less on each bounce', () {
      final ys = drop(0.9);
      final int firstHit = ys.indexWhere((y) => y > 275);
      expect(firstHit, greaterThan(0));

      // Highest point (smallest y) reached after the first bounce.
      final double apex = ys.sublist(firstHit).reduce(math.min);
      final double reboundFraction = (280 - apex) / (280 - 100);
      // Ideal: e^2 = 0.81. The discrete solver loses a little more.
      expect(reboundFraction, inInclusiveRange(0.65, 0.82));

      // The apex after the second bounce is lower again.
      final int apexIndex = ys.indexOf(apex);
      final int secondHit = ys.indexWhere((y) => y > 275, apexIndex);
      expect(secondHit, greaterThan(apexIndex));
      final double secondApex = ys.sublist(secondHit).reduce(math.min);
      expect(secondApex, greaterThan(apex + 10));
      expect(ys.every((y) => y < 290), isTrue, reason: 'the ball never sinks deep into the floor');
    });

    test('a ball with restitution 0 does not bounce at all', () {
      final ys = drop(0);
      final int firstHit = ys.indexWhere((y) => y > 275);

      final double apexAfterHit = ys.sublist(firstHit + 1).reduce(math.min);
      expect(apexAfterHit, greaterThan(279.5), reason: 'it stays down once it has landed');
      expect(ys.last, closeTo(280.15, 0.05));
    });

    test('higher restitution always bounces higher', () {
      double reboundHeight(double restitution) {
        final ys = drop(restitution);
        final int firstHit = ys.indexWhere((y) => y > 275);
        return 280 - ys.sublist(firstHit).reduce(math.min);
      }

      final heights = [
        for (final e in [0.0, 0.3, 0.6, 0.9]) reboundHeight(e),
      ];
      for (int i = 1; i < heights.length; i++) {
        expect(heights[i], greaterThan(heights[i - 1] + 5), reason: 'restitution step $i');
      }
    });

    test('the larger restitution of the two bodies is used', () {
      // A dead ball on a bouncy (dynamic, very heavy) slab still bounces.
      final engine = Engine.create();
      engine.gravity.y = 0;
      final slab = Bodies.rectangle(0, 310, 600, 20, BodyOptions(restitution: 1, density: 10, frictionAir: 0));
      final ball = Bodies.circle(0, 200, 20, BodyOptions(restitution: 0, frictionAir: 0, velocity: Vector(0, 5)));
      engine.world.add([slab, ball]);

      _step(engine, 60);

      expect(ball.velocity.y, lessThan(-4), reason: 'the ball comes back up at nearly its incoming speed');
    });

    test('a bouncing box matches Matter.js 0.17.1', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(restitution: 0.9, frictionAir: 0));
      engine.world.add([floor, box]);

      bool hit = false;
      double apexAfterHit = double.infinity;
      for (int i = 0; i < 400; i++) {
        engine.update();
        if (box.position.y > 255) hit = true;
        if (hit) apexAfterHit = math.min(apexAfterHit, box.position.y);
      }

      // Matter.js 0.17.1 values for the same scene.
      expect(apexAfterHit, closeTo(238.44394462171783, 1e-6));
      expect(box.position.y, closeTo(260.05000027777805, 1e-6));
    });
  });

  group('collisions between two free bodies', () {
    /// Fires body a (moving at 5 units per step) at body b (at rest) in zero gravity, without friction.
    ({Body a, Body b}) headOn(Body Function(double x, double vx) make) {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final a = make(0, 5), b = make(200, 0);
      engine.world.add([a, b]);
      _step(engine, 120);
      return (a: a, b: b);
    }

    Body ball(double x, double vx, double restitution) {
      return Bodies.circle(
        x,
        100,
        20,
        BodyOptions(restitution: restitution, friction: 0, frictionAir: 0, velocity: Vector(vx, 0)),
      );
    }

    test('equal balls, restitution 1: they swap velocities', () {
      final result = headOn((x, vx) => ball(x, vx, 1));

      expect(result.a.velocity.x, closeTo(0, 1e-6));
      expect(result.b.velocity.x, closeTo(5, 1e-6));
      expect(result.a.velocity.y, closeTo(0, 1e-9));
      expect(result.b.angularVelocity, closeTo(0, 1e-9), reason: 'a frictionless head-on hit adds no spin');
    });

    test('equal balls, restitution 0.5: separation speed is half the approach speed', () {
      final result = headOn((x, vx) => ball(x, vx, 0.5));

      // Momentum: va + vb = 5. Restitution: vb - va = 0.5 * 5.
      expect(result.a.velocity.x, closeTo(1.25, 1e-6));
      expect(result.b.velocity.x, closeTo(3.75, 1e-6));
    });

    test('equal balls, restitution 0: they move on together at half speed', () {
      final result = headOn((x, vx) => ball(x, vx, 0));

      expect(result.a.velocity.x, closeTo(2.5, 1e-3));
      expect(result.b.velocity.x, closeTo(2.5, 1e-3));
    });

    test('a light ball bounces back off a heavy one, and momentum is conserved', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final light = Bodies.circle(
        0,
        100,
        10,
        BodyOptions(restitution: 1, friction: 0, frictionAir: 0, velocity: Vector(6, 0)),
      );
      final heavy = Bodies.circle(200, 100, 40, BodyOptions(restitution: 1, friction: 0, frictionAir: 0));
      engine.world.add([light, heavy]);
      final double before = light.mass * 6;

      _step(engine, 120);

      // Elastic collision with a mass ratio of 1:16.
      final double m1 = light.mass, m2 = heavy.mass;
      expect(m2 / m1, closeTo(16, 1e-9));
      expect(light.velocity.x, closeTo((m1 - m2) / (m1 + m2) * 6, 1e-6));
      expect(heavy.velocity.x, closeTo(2 * m1 / (m1 + m2) * 6, 1e-6));
      expect(light.mass * light.velocity.x + heavy.mass * heavy.velocity.x, closeTo(before, 1e-9));
    });

    test('boxes conserve momentum too, for any restitution', () {
      for (final double restitution in [0, 0.5, 1]) {
        final result = headOn(
          (x, vx) => Bodies.rectangle(
            x,
            100,
            40,
            40,
            BodyOptions(restitution: restitution, friction: 0, frictionAir: 0, velocity: Vector(vx, 0)),
          ),
        );

        final double momentum = result.a.mass * result.a.velocity.x + result.b.mass * result.b.velocity.x;
        expect(momentum, closeTo(result.a.mass * 5, 1e-9), reason: 'restitution $restitution');
        expect(
          result.b.velocity.x,
          greaterThanOrEqualTo(result.a.velocity.x - 1e-6),
          reason: 'restitution $restitution: they must not be approaching any more',
        );
      }
    });

    test('a glancing hit between two balls conserves momentum in both directions', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final a = Bodies.circle(0, 100, 20, BodyOptions(restitution: 0.8, frictionAir: 0, velocity: Vector(5, 0)));
      final b = Bodies.circle(200, 125, 20, BodyOptions(restitution: 0.8, frictionAir: 0));
      engine.world.add([a, b]);

      _step(engine, 120);

      expect(b.velocity.y, greaterThan(0.5), reason: 'test setup: b is knocked downwards');
      expect(a.velocity.y, lessThan(-0.5), reason: 'and a is deflected upwards');
      expect(a.mass * a.velocity.x + b.mass * b.velocity.x, closeTo(a.mass * 5, 1e-9));
      expect(a.mass * a.velocity.y + b.mass * b.velocity.y, closeTo(0, 1e-9));
    });

    test('perfectly bouncy balls in a closed box never gain energy', () {
      final random = math.Random(3);
      final engine = Engine.create();
      engine.gravity.y = 0;
      final walls = [
        Bodies.rectangle(200, -10, 440, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(200, 410, 440, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 200, 20, 440, BodyOptions(isStatic: true)),
        Bodies.rectangle(410, 200, 20, 440, BodyOptions(isStatic: true)),
      ];
      final balls = [
        for (int i = 0; i < 12; i++)
          Bodies.circle(
            50.0 + (i % 4) * 90,
            60.0 + (i ~/ 4) * 100,
            15,
            BodyOptions(
              restitution: 1,
              friction: 0,
              frictionAir: 0,
              velocity: Vector(random.nextDouble() * 8 - 4, random.nextDouble() * 8 - 4),
            ),
          ),
      ];
      engine.world.add([...walls, ...balls]);

      double energy() {
        return balls.fold(0, (sum, ball) {
          final double v2 = ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y;
          return sum + 0.5 * ball.mass * v2 + 0.5 * ball.inertia * ball.angularVelocity * ball.angularVelocity;
        });
      }

      final double initial = energy();
      double highest = initial;
      for (int step = 0; step < 1500; step++) {
        engine.update();
        highest = math.max(highest, energy());
      }

      expect(highest, lessThanOrEqualTo(initial * 1.001), reason: 'collisions must not create energy');
      // (A ball that meets a wall or another ball slower than 2 units per step does not bounce: such a contact is a
      // resting one. That is where the energy goes; see Resolver.restingThresh.)
      expect(energy(), greaterThan(initial * 0.15), reason: 'and bouncy balls should still be moving after 25 s');
      for (final ball in balls) {
        expect(ball.position.x, inInclusiveRange(0, 400), reason: 'no ball escapes the box');
        expect(ball.position.y, inInclusiveRange(0, 400));
      }
    });
  });

  group('friction', () {
    /// A 40 x 40 box placed on a 20 degree ramp. Returns how far it has moved after each of 300 steps.
    List<double> slide({required double friction, double frictionStatic = 0.5}) {
      final engine = Engine.create();
      const double angle = 20 * math.pi / 180;
      final ramp = Bodies.rectangle(300, 300, 600, 20, BodyOptions(isStatic: true, angle: angle));
      // 30 units along the ramp's surface normal: half the ramp's thickness plus half the box.
      final box = Bodies.rectangle(
        300 + math.sin(angle) * 30,
        300 - math.cos(angle) * 30,
        40,
        40,
        BodyOptions(angle: angle, friction: friction, frictionStatic: frictionStatic),
      );
      engine.world.add([ramp, box]);
      final Vector start = box.position.clone();
      return [for (int i = 0; i < 300; i++) Vector.distance((engine..update()).world.bodies.last.position, start)];
    }

    test('a frictionless box accelerates down a 20 degree incline', () {
      final moved = slide(friction: 0);

      expect(moved[59], greaterThan(100));
      expect(moved.last, greaterThan(1000));
      // Accelerating: the second 30 steps cover much more ground than the first 30.
      expect(moved[59] - moved[29], greaterThan(2 * moved[29]));
    });

    test('a high-friction box does not accelerate: it only creeps, exactly as in Matter.js 0.17.1', () {
      final moved = slide(friction: 1, frictionStatic: 10);

      // A known limitation inherited from Matter.js: the integrator moves the
      // body before friction is solved, so a body that friction holds on a
      // slope still slides g * sin(20 deg) * delta^2 = 0.095 per step, however
      // high its friction. Matter.js 0.17.1 moves 28.536715977531603 in 300
      // steps. (Enable sleeping to make such bodies stop: see the next test.)
      expect(moved.last, closeTo(28.536715977531603, 1e-6));
      final double perStep = _g * math.sin(20 * math.pi / 180);
      for (int i = 100; i < 300; i++) {
        expect(moved[i] - moved[i - 1], closeTo(perStep, 1e-6), reason: 'step $i');
      }
      expect(moved.last, lessThan(slide(friction: 0).last / 50));
    });

    test('with sleeping enabled the creeping box falls asleep and then stays exactly where it is', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      const double angle = 20 * math.pi / 180;
      final ramp = Bodies.rectangle(300, 300, 600, 20, BodyOptions(isStatic: true, angle: angle));
      final box = Bodies.rectangle(
        300 + math.sin(angle) * 30,
        300 - math.cos(angle) * 30,
        40,
        40,
        BodyOptions(angle: angle, friction: 1, frictionStatic: 10),
      );
      engine.world.add([ramp, box]);
      final Vector start = box.position.clone();

      _step(engine, 120);
      expect(box.isSleeping, isTrue);
      final Vector asleepAt = box.position.clone();
      // It crept for about 60 steps (0.095 per step) before dozing off.
      expect(Vector.distance(asleepAt, start), inInclusiveRange(3, 9));

      _step(engine, 300);
      expect(box.position.x, asleepAt.x);
      expect(box.position.y, asleepAt.y);
    });

    test('friction stops a box sliding on level ground; without friction it keeps going', () {
      double slideDistance(double friction) {
        final engine = Engine.create();
        final floor = Bodies.rectangle(2000, 310, 8000, 20, BodyOptions(isStatic: true));
        final box = Bodies.rectangle(0, 279.95, 40, 40, BodyOptions(friction: friction, frictionAir: 0));
        box.setVelocity(Vector(6, 0));
        engine.world.add([floor, box]);
        _step(engine, 300);
        return box.position.x;
      }

      final double icy = slideDistance(0);
      final double rough = slideDistance(0.5);

      expect(icy, closeTo(6 * 300, 1), reason: 'no friction, no air: constant speed');
      expect(rough, lessThan(200), reason: 'friction brings it to a halt quickly');
      expect(slideDistance(0.05), inExclusiveRange(rough, icy), reason: 'less friction, longer slide');
    });

    test('air friction slows a coasting body by frictionAir per step', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0.05, velocity: Vector(10, 0)));
      engine.world.add(box);

      _step(engine, 40);

      expect(box.velocity.x, closeTo(10 * math.pow(0.95, 40), 1e-9));
      expect(box.velocity.y, 0);
    });
  });

  group('static bodies in the engine', () {
    test('are never integrated: position, angle and vertices stay bit-identical', () {
      final engine = Engine.create();
      final wall = Bodies.rectangle(100, 100, 50, 80, BodyOptions(isStatic: true, angle: 0.3));
      final vertices = [for (final v in wall.vertices) v.clone()];
      engine.world.add([wall, Bodies.rectangle(100, 0, 20, 20)]);

      _step(engine, 300);

      expect(wall.position.x, 100);
      expect(wall.position.y, 100);
      expect(wall.angle, 0.3);
      for (int i = 0; i < vertices.length; i++) {
        expect(wall.vertices[i].x, vertices[i].x);
        expect(wall.vertices[i].y, vertices[i].y);
      }
    });
  });
}
