import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Engine _space() => Engine.create()..gravity.scale = 0;

void _run(Engine engine, int steps, [void Function()? before]) {
  for (int i = 0; i < steps; i++) {
    before?.call();
    engine.update(1000 / 60);
  }
}

void main() {
  group('Forces.accelerate', () {
    test('0.001 downwards is exactly the default gravity, for any mass', () {
      final withGravity = Engine.create();
      final falling = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      withGravity.world.add(falling);

      final space = _space();
      final light = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      final heavy = Bodies.rectangle(200, 0, 40, 40, BodyOptions(frictionAir: 0, density: 0.02));
      space.world.add([light, heavy]);

      _run(withGravity, 60);
      _run(space, 60, () {
        Forces.accelerate(light, Vector(0, 0.001));
        Forces.accelerate(heavy, Vector(0, 0.001));
      });

      expect(light.position.y, closeTo(falling.position.y, 1e-9));
      expect(heavy.position.y, closeTo(falling.position.y, 1e-9));
    });

    test('a static body is left alone', () {
      final engine = _space();
      final wall = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isStatic: true));
      engine.world.add(wall);
      _run(engine, 30, () => Forces.accelerate(wall, Vector(0.01, 0)));
      expect(wall.position.x, 0);
      expect(wall.force.x, 0);
    });
  });

  group('Forces.brake', () {
    test('takes a fixed amount of speed off each step and then holds the body still', () {
      final engine = _space();
      final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0, velocity: Vector(3, 4)));
      engine.world.add(ball);

      bool stopped = false;
      int steps = 0;
      while (!stopped && steps < 1000) {
        stopped = Forces.brake(ball, 0.25);
        engine.update(1000 / 60);
        steps++;
      }

      // Speed 5, minus 0.25 a step: the twentieth call takes the last of it and reports the stop.
      expect(steps, 20);
      expect(ball.speed, 0);
      // It travelled along its original heading the whole way: 3-4-5.
      expect(ball.position.y / ball.position.x, closeTo(4 / 3, 1e-9));
      // Distance of a uniformly decelerating body: 4.75 + 4.5 + ... + 0.
      expect(ball.position.magnitude(), closeTo(47.5, 1e-6));

      final Vector rest = ball.position.clone();
      for (int i = 0; i < 30; i++) {
        Forces.brake(ball, 0.25);
        engine.update(1000 / 60);
      }
      expect(ball.position.x, rest.x);
      expect(ball.position.y, rest.y);
    });

    test('frictionAir alone never brings a body to rest; with brake it does', () {
      Body roll(bool withBrake) {
        final engine = _space();
        final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0.02, velocity: Vector(6, 0)));
        engine.world.add(ball);
        _run(engine, 600, withBrake ? () => Forces.brake(ball, 0.02) : null);
        return ball;
      }

      expect(roll(false).speed, greaterThan(0));
      expect(roll(true).speed, 0);
    });

    test('spin is braked too when asked, and static bodies count as stopped', () {
      final engine = _space();
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0, angularVelocity: 0.1));
      engine.world.add(box);
      _run(engine, 30, () => Forces.brake(box, 0, angular: 0.01));
      expect(box.angularVelocity, 0);

      expect(Forces.brake(Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true)), 1), isTrue);
    });
  });

  group('Forces.attract', () {
    test('pulls a body to the point and a negative strength pushes it away', () {
      final engine = _space();
      final pulled = Bodies.circle(100, 0, 10);
      final pushed = Bodies.circle(100, 300, 10);
      engine.world.add([pulled, pushed]);

      _run(engine, 60, () {
        Forces.attract(pulled, Vector(0, 0));
        Forces.attract(pushed, Vector(0, 300), strength: -0.001);
      });

      expect(pulled.position.x, lessThan(70));
      expect(pulled.position.y, closeTo(0, 1e-9));
      expect(pushed.position.x, greaterThan(130));
    });

    test('with a radius, nothing outside it moves and the pull is stronger near the point', () {
      final engine = _space();
      final outside = Bodies.circle(250, 0, 10, BodyOptions(frictionAir: 0));
      final edge = Bodies.circle(180, 200, 10, BodyOptions(frictionAir: 0));
      final near = Bodies.circle(40, 400, 10, BodyOptions(frictionAir: 0));
      engine.world.add([outside, edge, near]);

      Forces.attract(outside, Vector(0, 0), radius: 200);
      Forces.attract(edge, Vector(0, 200), radius: 200);
      Forces.attract(near, Vector(0, 400), radius: 200);
      engine.update(1000 / 60);

      expect(outside.velocity.x, 0);
      expect(edge.velocity.x, lessThan(0));
      expect(near.velocity.x, lessThan(edge.velocity.x * 5), reason: '80% of the pull against 10%');
    });

    test('a body sitting exactly on the point is not given a NaN', () {
      final engine = _space();
      final body = Bodies.circle(50, 50, 10);
      engine.world.add(body);
      _run(engine, 5, () => Forces.attract(body, Vector(50, 50)));
      expect(body.position.x, 50);
      expect(body.position.y, 50);
    });
  });

  group('Forces.gravitate', () {
    test('a planet launched at circular speed keeps orbiting a static sun', () {
      final engine = _space();
      final sun = Bodies.circle(300, 300, 40, BodyOptions(isStatic: true));
      // v = sqrt(G M dt^2 / d), with M the sun's area at default density and dt the 1/60 s step in milliseconds.
      const double distance = 180;
      final double sunMass = sun.area * 0.001;
      final double speed = math.sqrt(sunMass * math.pow(1000 / 60, 2) / distance);
      final planet = Bodies.circle(300, 300 - distance, 10, BodyOptions(frictionAir: 0, velocity: Vector(speed, 0)));
      engine.world.add([sun, planet]);
      expect(speed, closeTo(2.8, 0.1), reason: 'the speed quoted in the doc comment');

      double nearest = double.infinity, farthest = 0, turned = 0, lastAngle = -math.pi / 2;
      _run(engine, 1200, () {
        Forces.gravitate(sun, planet);
        final double d = Vector.distance(planet.position, sun.position);
        nearest = math.min(nearest, d);
        farthest = math.max(farthest, d);
        final double angle = math.atan2(planet.position.y - 300, planet.position.x - 300);
        double step = angle - lastAngle;
        if (step > math.pi) step -= 2 * math.pi;
        if (step < -math.pi) step += 2 * math.pi;
        turned += step;
        lastAngle = angle;
      });

      expect(nearest, greaterThan(distance * 0.9));
      expect(farthest, lessThan(distance * 1.1));
      expect(turned.abs(), greaterThan(2 * math.pi), reason: 'it has gone all the way round at least once');
      expect(sun.position.x, 300);
    });

    test('two free bodies pull each other with equal and opposite force', () {
      final engine = _space();
      final a = Bodies.circle(0, 0, 20, BodyOptions(frictionAir: 0));
      final b = Bodies.circle(200, 0, 10, BodyOptions(frictionAir: 0));
      engine.world.add([a, b]);

      _run(engine, 30, () => Forces.gravitate(a, b));

      expect(a.velocity.x, greaterThan(0));
      expect(b.velocity.x, lessThan(0));
      // Momentum is conserved.
      expect(a.mass * a.velocity.x + b.mass * b.velocity.x, closeTo(0, 1e-9));
    });

    test('touching bodies are not flung apart', () {
      final engine = _space();
      final a = Bodies.circle(0, 0, 5, BodyOptions(frictionAir: 0, isSensor: true));
      final b = Bodies.circle(0.001, 0, 5, BodyOptions(frictionAir: 0, isSensor: true));
      engine.world.add([a, b]);
      _run(engine, 10, () => Forces.gravitate(a, b));
      expect(a.speed, lessThan(1));
      expect(a.position.x.isFinite, isTrue);
    });
  });

  group('Forces.explosion', () {
    test('throws bodies outwards, hardest at the centre, and reports whom it reached', () {
      final engine = _space();
      final close = Bodies.circle(20, 0, 5, BodyOptions(frictionAir: 0));
      final far = Bodies.circle(0, 120, 5, BodyOptions(frictionAir: 0));
      final outside = Bodies.circle(-300, 0, 5, BodyOptions(frictionAir: 0));
      final wall = Bodies.rectangle(0, -60, 100, 10, BodyOptions(isStatic: true));
      engine.world.add([close, far, outside, wall]);

      final reached = Forces.explosion(engine.world.allBodies(), Vector(0, 0), radius: 150, speed: 12);

      expect(reached, unorderedEquals([close, far]));
      expect(close.velocity.x, closeTo(12 * (1 - 20 / 150), 1e-9));
      expect(close.velocity.y, closeTo(0, 1e-9));
      expect(far.velocity.y, closeTo(12 * (1 - 120 / 150), 1e-9));
      expect(outside.velocity.x, 0);

      engine.update(1000 / 60);
      expect(
        close.position.x,
        closeTo(20 + 12 * (1 - 20 / 150), 1e-6),
        reason: 'the kick is a velocity, in units per step',
      );
    });

    test('adds to the velocity a body already has, and is the same for light and heavy bodies', () {
      final light = Bodies.circle(50, 0, 5, BodyOptions(frictionAir: 0, velocity: Vector(0, 3)));
      final heavy = Bodies.circle(-50, 0, 5, BodyOptions(frictionAir: 0, density: 0.05));
      Forces.explosion([light, heavy], Vector(0, 0), radius: 100, speed: 10);
      expect(light.velocity.x, closeTo(5, 1e-9));
      expect(light.velocity.y, closeTo(3, 1e-9));
      expect(heavy.velocity.x, closeTo(-5, 1e-9));
    });

    test('wakes sleeping bodies, and sends a body at the exact centre upwards', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(0, 30, 400, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add([floor, box]);
      _run(engine, 200);
      expect(box.isSleeping, isTrue);

      Forces.explosion([box], box.position, speed: 8);
      expect(box.isSleeping, isFalse);
      _run(engine, 5);
      expect(box.position.y, lessThan(-5));
    });
  });

  group('Forces.buoyancy', () {
    const double surface = 300;

    /// Drops [body] into the water and returns the share of it that ends up below the surface.
    double settle(Body body) {
      final engine = Engine.create();
      engine.world.add([Bodies.rectangle(0, 1000, 4000, 40, BodyOptions(isStatic: true)), body]);
      _run(engine, 1500, () => Forces.buoyancy(body, surfaceY: surface));
      expect(body.speed, lessThan(0.05), reason: 'it has come to rest');
      return ((body.bounds.max.y - surface) / (body.bounds.max.y - body.bounds.min.y)).clamp(0.0, 1.0);
    }

    test('a body of half the fluid density floats half submerged', () {
      expect(settle(Bodies.rectangle(0, 200, 60, 60)), closeTo(0.5, 0.02));
    });

    test('a lighter body rides higher and a heavier one sinks to the bottom', () {
      expect(settle(Bodies.rectangle(0, 200, 60, 60, BodyOptions(density: 0.0005))), closeTo(0.25, 0.02));

      final anvil = Bodies.rectangle(0, 200, 60, 60, BodyOptions(density: 0.004));
      expect(settle(anvil), 1);
      expect(anvil.bounds.max.y, closeTo(980, 1), reason: 'resting on the bottom, whose top is at 980');
    });

    test('a ball floats too, and a body above the water is untouched', () {
      final double share = settle(Bodies.circle(0, 200, 25));
      expect(share, inInclusiveRange(0.4, 0.6));

      final dry = Bodies.rectangle(0, 0, 40, 40);
      expect(Forces.buoyancy(dry, surfaceY: surface), 0);
      expect(dry.force.y, 0);
    });

    test('a boat hull dropped on its side rights itself, and a plank dropped on end lies down', () {
      final engine = Engine.create();
      // Wide on deck (top), narrow at the keel.
      final hull = Bodies.fromVertices(0, 280, [
        Vector(0, 0),
        Vector(150, 0),
        Vector(122, 40),
        Vector(28, 40),
      ], BodyOptions(density: 0.0006, angle: 1.2));
      final plank = Bodies.rectangle(400, 280, 120, 20, BodyOptions(density: 0.0008, angle: math.pi / 2 - 0.15));
      engine.world.add([hull, plank]);

      _run(engine, 2400, () {
        Forces.buoyancy(hull, surfaceY: surface);
        Forces.buoyancy(plank, surfaceY: surface);
      });

      double tilt(Body body) => math.atan2(math.sin(body.angle), math.cos(body.angle)).abs();
      expect(tilt(hull), lessThan(0.08), reason: 'deck up, level');
      expect(math.min(tilt(plank), math.pi - tilt(plank)), lessThan(0.08), reason: 'lying flat');
      expect(hull.speed + plank.speed, lessThan(0.1));
    });

    test('returns the submerged share, and drag slows a body that is under water', () {
      final body = Bodies.rectangle(0, 320, 40, 40, BodyOptions(frictionAir: 0, velocity: Vector(10, 0)));
      // Top at 300: fully under.
      expect(Forces.buoyancy(body, surfaceY: surface, drag: 0.1), 1);
      expect(body.velocity.x, closeTo(9, 1e-9));
      expect(Forces.buoyancy(Bodies.rectangle(0, 300, 40, 40), surfaceY: surface), closeTo(0.5, 1e-9));
    });
  });

  group('Forces.wrap', () {
    final screen = Bounds.fromLTRB(0, 0, 400, 600);

    test('a body that has left on one side comes back in on the other, keeping its velocity', () {
      final body = Bodies.rectangle(430, 100, 40, 40, BodyOptions(velocity: Vector(6, 1)));
      // Its left edge is at 410: completely outside.
      expect(Forces.wrap(body, screen), isTrue);
      expect(body.position.x, closeTo(-20, 1e-9), reason: 'its right edge is at 0: just outside, about to slide in');
      expect(body.position.y, 100);
      expect(body.velocity.x, 6);
      expect(body.velocity.y, 1);
    });

    test('every edge wraps, and a body still partly inside is left where it is', () {
      Body at(double x, double y) => Bodies.circle(x, y, 10);

      expect(Forces.wrap(at(405, 100), screen), isFalse, reason: 'still overlapping the right edge');
      final left = at(-20, 100);
      expect(Forces.wrap(left, screen), isTrue);
      expect(left.position.x, closeTo(410, 1e-9));
      final top = at(100, -20);
      expect(Forces.wrap(top, screen), isTrue);
      expect(top.position.y, closeTo(610, 1e-9));
      final bottom = at(100, 620);
      expect(Forces.wrap(bottom, screen), isTrue);
      expect(bottom.position.y, closeTo(-10, 1e-9));
      expect(Forces.wrap(Bodies.rectangle(900, 0, 10, 10, BodyOptions(isStatic: true)), screen), isFalse);
    });

    test('in a running world a body flies off the right edge and reappears on the left', () {
      final engine = _space();
      final body = Bodies.circle(380, 300, 10, BodyOptions(frictionAir: 0, velocity: Vector(5, 0)));
      engine.world.add(body);
      bool wrapped = false;
      _run(engine, 30, () => wrapped = Forces.wrap(body, screen) || wrapped);
      expect(wrapped, isTrue);
      expect(body.position.x, inInclusiveRange(-10, 150));
      expect(body.velocity.x, closeTo(5, 1e-9));
    });
  });
}
