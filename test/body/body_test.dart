import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Body.*` on `Bodies.rectangle(100, 200, 80, 40)`) and are expected
/// to match to 1e-9.
const double _eps = 1e-9;

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

void _expectPoints(List<Vector> actual, List<double> expectedFlat, {double tolerance = _eps}) {
  expect(actual.length, expectedFlat.length ~/ 2, reason: 'number of points in $actual');
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i].x, closeTo(expectedFlat[2 * i], tolerance), reason: 'x of point $i (${actual[i]})');
    expect(actual[i].y, closeTo(expectedFlat[2 * i + 1], tolerance), reason: 'y of point $i (${actual[i]})');
  }
}

void _expectBounds(Bounds bounds, double left, double top, double right, double bottom, {double tolerance = _eps}) {
  expect(bounds.min.x, closeTo(left, tolerance), reason: 'min.x of $bounds');
  expect(bounds.min.y, closeTo(top, tolerance), reason: 'min.y of $bounds');
  expect(bounds.max.x, closeTo(right, tolerance), reason: 'max.x of $bounds');
  expect(bounds.max.y, closeTo(bottom, tolerance), reason: 'max.y of $bounds');
}

/// The body every Matter.js reference in this file starts from.
Body _rect([BodyOptions? options]) => Bodies.rectangle(100, 200, 80, 40, options);

/// The corners of [_rect] before anything is done to it.
const List<double> _rectVertices = [60, 180, 140, 180, 140, 220, 60, 220];

/// An engine without gravity, so bodies only move by their own velocity.
Engine _zeroGravityEngine({int subSteps = 1}) {
  return Engine(subSteps: subSteps, gravity: EngineGravityOptions(x: 0, y: 0));
}

void main() {
  group('Body.setPosition', () {
    test('teleports the body, its vertices and its bounds (Matter.js values)', () {
      final body = _rect();

      body.setPosition(Vector(150, 120));

      // Matter.js: Body.setPosition(body, {x: 150, y: 120})
      _expectVector(body.position, 150, 120);
      _expectVector(body.positionPrev, 150, 120);
      _expectPoints(body.vertices, [110, 100, 190, 100, 190, 140, 110, 140]);
      _expectBounds(body.bounds, 110, 100, 190, 140);
      expect(body.angle, 0);
    });

    test('keeps the velocity of a moving body and extends the bounds along it (Matter.js values)', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.setPosition(Vector(150, 120));

      // Matter.js: Body.setVelocity(body, {x: 3, y: -4}); Body.setPosition(body, {x: 150, y: 120})
      _expectVector(body.position, 150, 120);
      _expectVector(body.positionPrev, 147, 124);
      _expectVector(body.velocity, 3, -4);
      expect(body.speed, closeTo(5, _eps));
      _expectBounds(body.bounds, 110, 96, 193, 140);
    });

    test('does not keep a reference to the vector it is given', () {
      final body = _rect();
      final target = Vector(150, 120);

      body.setPosition(target);
      target.x = -999;

      _expectVector(body.position, 150, 120);
      expect(identical(body.position, target), isFalse);
    });

    test('a teleported body continues with its old velocity on the next update', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -4));

      body.setPosition(Vector(150, 120));
      engine.update();

      _expectVector(body.position, 153, 116);
    });

    test('moves a circle together with its exact bounds and its outline', () {
      final body = Bodies.circle(100, 50, 30);

      body.setPosition(Vector(-20, 400));

      _expectVector(body.position, -20, 400);
      _expectBounds(body.bounds, -50, 370, 10, 430, tolerance: 0);
      for (final vertex in body.vertices) {
        expect(Vector.distance(vertex, body.position), closeTo(30, 1e-9));
      }
    });
  });

  group('Body.setAngle', () {
    test('rotates the vertices about the centre and updates the bounds (Matter.js values)', () {
      final body = _rect();

      body.setAngle(0.7);

      // Matter.js: Body.setAngle(body, 0.7)
      expect(body.angle, 0.7);
      expect(body.anglePrev, closeTo(0.7, 1e-15));
      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectPoints(body.vertices, [
        // x, y pairs
        82.29066625337428, 158.9344487648026, 143.47804123613338, 210.47186374381786,
        117.70933374662572, 241.0655512351974, 56.521958763866635, 189.52813625618214,
      ]);
      _expectBounds(body.bounds, 56.521958763866635, 158.9344487648026, 143.47804123613338, 241.0655512351974);
    });

    test('rotates the axes by the same amount', () {
      final body = _rect();
      final before = [for (final axis in body.axes) axis.clone()];

      body.setAngle(0.7);

      expect(body.axes, hasLength(before.length));
      for (var i = 0; i < before.length; i++) {
        final expected = before[i].rotate(0.7);
        _expectVector(body.axes[i], expected.x, expected.y);
      }
    });

    test('keeps the angular velocity of a spinning body (Matter.js values)', () {
      final body = _rect();
      body.setAngularVelocity(0.05);

      body.setAngle(0.7);

      // Matter.js: Body.setAngularVelocity(body, 0.05); Body.setAngle(body, 0.7)
      expect(body.angle, 0.7);
      expect(body.anglePrev, closeTo(0.6499999999999999, 1e-12));
      expect(body.angularVelocity, 0.05);
    });

    test('is absolute, not cumulative', () {
      final body = _rect();

      body.setAngle(0.7);
      body.setAngle(0.7);
      body.setAngle(0);

      expect(body.angle, 0);
      _expectPoints(body.vertices, _rectVertices);
    });

    test('does not change area, mass or inertia', () {
      final body = _rect();

      body.setAngle(1.3);

      expect(body.area, closeTo(3200, _eps));
      expect(Vertices.area(body.vertices), closeTo(3200, 1e-8));
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
    });
  });

  group('Body.setVelocity', () {
    test('sets velocity, speed and the previous position (Matter.js values)', () {
      final body = _rect();

      body.setVelocity(Vector(3, -4));

      // Matter.js: Body.setVelocity(body, {x: 3, y: -4})
      _expectVector(body.velocity, 3, -4, tolerance: 0);
      _expectVector(body.positionPrev, 97, 204);
      _expectVector(body.position, 100, 200, tolerance: 0);
      expect(body.speed, closeTo(5, _eps));
    });

    test('does not keep a reference to the vector it is given', () {
      final body = _rect();
      final velocity = Vector(3, -4);

      body.setVelocity(velocity);
      velocity.x = 99;

      _expectVector(body.velocity, 3, -4, tolerance: 0);
    });

    test('setting zero stops a moving body', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -4));
      engine.update();

      body.setVelocity(Vector(0, 0));
      engine.update();

      _expectVector(body.position, 103, 196);
      _expectVector(body.velocity, 0, 0);
      expect(body.speed, 0);
    });
  });

  group('velocity units (per 1/60 s step, whatever the sub-step count)', () {
    for (final subSteps in [1, 4]) {
      test('setVelocity((3, 0)) moves the body exactly 3 units per update with subSteps: $subSteps', () {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);

        body.setVelocity(Vector(3, 0));
        _expectVector(body.velocity, 3, 0, tolerance: 0);

        for (var step = 1; step <= 6; step++) {
          engine.update();

          expect(body.position.x, closeTo(100 + 3.0 * step, 1e-9), reason: 'x after update $step');
          expect(body.position.y, closeTo(200, 1e-12), reason: 'y after update $step');
          _expectVector(body.velocity, 3, 0);
          expect(body.speed, closeTo(3, 1e-9), reason: 'speed after update $step');
          _expectVector(body.vertices[0], 60 + 3.0 * step, 180);
        }
      });

      test('setVelocity after the engine has already run still means 3 units per update (subSteps: $subSteps)', () {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);
        engine.update();
        engine.update();
        _expectVector(body.position, 100, 200, tolerance: 0);

        body.setVelocity(Vector(3, 0));
        _expectVector(body.velocity, 3, 0, tolerance: 0);
        engine.update();

        _expectVector(body.position, 103, 200);
        _expectVector(body.velocity, 3, 0);

        engine.update();
        _expectVector(body.position, 106, 200);
      });

      test(
        're-applying the same velocity before every update neither speeds up nor slows down (subSteps: $subSteps)',
        () {
          final engine = _zeroGravityEngine(subSteps: subSteps);
          final body = _rect(BodyOptions(frictionAir: 0));
          engine.world.add(body);

          for (var step = 1; step <= 5; step++) {
            body.setVelocity(Vector(3, -1.5));
            engine.update();

            _expectVector(body.position, 100 + 3.0 * step, 200 - 1.5 * step);
            _expectVector(body.velocity, 3, -1.5);
          }
        },
      );

      test('a new velocity set mid-flight replaces the old one (subSteps: $subSteps)', () {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);
        body.setVelocity(Vector(3, 0));
        engine.update();
        engine.update();

        body.setVelocity(Vector(-1, 2));
        engine.update();

        _expectVector(body.position, 105, 202);
        _expectVector(body.velocity, -1, 2);
      });
    }

    test('single-step and sub-stepped engines move a free body identically', () {
      final positions = <int, List<Vector>>{};
      for (final subSteps in [1, 2, 4, 8]) {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);
        body.setVelocity(Vector(3, -1.5));
        positions[subSteps] = [];
        for (var step = 0; step < 10; step++) {
          engine.update();
          positions[subSteps]!.add(body.position.clone());
        }
      }

      for (final subSteps in [2, 4, 8]) {
        for (var step = 0; step < 10; step++) {
          final expected = positions[1]![step];
          _expectVector(positions[subSteps]![step], expected.x, expected.y);
        }
      }
      _expectVector(positions[1]!.last, 130, 185);
    });

    test('a doubled engine delta moves the body twice as far and still reports the per-1/60 s velocity', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, 0));

      engine.update(2 * Common.baseDelta);
      _expectVector(body.position, 106, 200);
      _expectVector(body.velocity, 3, 0);

      engine.update(2 * Common.baseDelta);
      _expectVector(body.position, 112, 200);
      _expectVector(body.velocity, 3, 0);

      engine.update();
      _expectVector(body.position, 115, 200);
      _expectVector(body.velocity, 3, 0);
    });

    test('setAngularVelocity(0.05) turns the body 0.05 rad per update with and without sub-steps', () {
      for (final subSteps in [1, 4]) {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);

        body.setAngularVelocity(0.05);
        for (var step = 1; step <= 4; step++) {
          engine.update();
          expect(body.angle, closeTo(0.05 * step, 1e-10), reason: 'subSteps $subSteps, update $step');
          expect(body.angularVelocity, closeTo(0.05, 1e-10), reason: 'subSteps $subSteps, update $step');
          expect(body.angularSpeed, closeTo(0.05, 1e-10));
        }
      }
    });

    test('free spin matches Matter.js after four engine updates', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setAngularVelocity(0.05);

      for (var i = 0; i < 4; i++) {
        engine.update();
      }

      // Matter.js: Body.setAngularVelocity(body, 0.05) then 4 x Engine.update (no gravity, frictionAir 0)
      expect(body.angle, closeTo(0.20000000000000004, 1e-12));
      _expectPoints(body.vertices, [
        // x, y pairs
        64.77072350225157, 172.4518952113727, 143.17604972955087, 188.34544167497762,
        135.22927649774843, 227.54810478862728, 56.8239502704491, 211.65455832502238,
      ]);
      _expectBounds(body.bounds, 56.8239502704491, 172.4518952113727, 143.17604972955087, 227.54810478862728);
    });

    test('the velocity gained from a force is the same with and without sub-steps', () {
      for (final subSteps in [1, 4]) {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = _rect(BodyOptions(frictionAir: 0));
        engine.world.add(body);

        body.applyForce(body.position, Vector(0.01, 0));
        engine.update();

        // a = F / m, and one update lasts (1000 / 60) ms: dv = 0.01 / 3.2 x (1000/60)².
        expect(body.velocity.x, closeTo(0.01 / 3.2 * Common.baseDelta * Common.baseDelta, 1e-9), reason: '$subSteps');
        expect(body.velocity.y, closeTo(0, 1e-12));
      }
    });
  });

  group('Body.setAngularVelocity', () {
    test('sets angular velocity, angular speed and the previous angle (Matter.js values)', () {
      final body = _rect();

      body.setAngularVelocity(-0.05);

      // Matter.js: Body.setAngularVelocity(body, -0.05)
      expect(body.angularVelocity, -0.05);
      expect(body.angularSpeed, 0.05);
      expect(body.anglePrev, closeTo(0.05, 1e-15));
      expect(body.angle, 0);
    });

    test('does not move the vertices until the next update', () {
      final body = _rect();

      body.setAngularVelocity(0.3);

      _expectPoints(body.vertices, _rectVertices, tolerance: 0);
    });
  });

  group('Body.setSpeed', () {
    test('rescales the velocity, keeping its direction', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.setSpeed(10);

      _expectVector(body.velocity, 6, -8);
      expect(body.speed, closeTo(10, _eps));
      _expectVector(body.positionPrev, 94, 208);
    });

    test('moves the body that distance on the next update', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -4));

      body.setSpeed(2.5);
      engine.update();

      _expectVector(body.position, 101.5, 198);
    });

    test('zero stops the body', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.setSpeed(0);

      _expectVector(body.velocity, 0, 0);
      expect(body.speed, 0);
      _expectVector(body.positionPrev, 100, 200);
    });

    test('on a body at rest has no direction to use, so it stays at rest without producing NaN', () {
      final body = _rect();

      body.setSpeed(5);

      _expectVector(body.velocity, 0, 0, tolerance: 0);
      _expectVector(body.positionPrev, 100, 200, tolerance: 0);
      expect(body.speed, 0);
    });
  });

  group('Body.translate', () {
    test('moves the body by an offset (Matter.js values)', () {
      final body = _rect();

      body.translate(Vector(-30, 12));

      // Matter.js: Body.translate(body, {x: -30, y: 12})
      _expectVector(body.position, 70, 212);
      _expectVector(body.positionPrev, 70, 212);
      _expectPoints(body.vertices, [30, 192, 110, 192, 110, 232, 30, 232]);
      _expectBounds(body.bounds, 30, 192, 110, 232);
    });

    test('does not change the velocity', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(2, 1));

      body.translate(Vector(-30, 12));
      _expectVector(body.velocity, 2, 1);
      engine.update();

      _expectVector(body.position, 72, 213);
    });

    test('does not mutate the translation vector', () {
      final delta = Vector(-30, 12);
      _rect().translate(delta);
      _expectVector(delta, -30, 12, tolerance: 0);
    });
  });

  group('Body.rotate', () {
    test('without a point spins the body about its own centre (Matter.js values)', () {
      final body = _rect();

      body.rotate(0.4);

      // Matter.js: Body.rotate(body, 0.4)
      expect(body.angle, 0.4);
      expect(body.anglePrev, closeTo(0.4, 1e-15));
      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectPoints(body.vertices, [
        // x, y pairs
        70.94592708605761, 166.00204642759627, 144.63080660628842, 197.15551381228832,
        129.05407291394238, 233.99795357240373, 55.36919339371158, 202.84448618771168,
      ]);
      _expectBounds(body.bounds, 55.36919339371158, 166.00204642759627, 144.63080660628842, 233.99795357240373);
    });

    test('is cumulative', () {
      final body = _rect();

      body.rotate(0.25);
      body.rotate(0.15);

      expect(body.angle, closeTo(0.4, 1e-12));
      _expectBounds(body.bounds, 55.36919339371158, 166.00204642759627, 144.63080660628842, 233.99795357240373);
    });

    test('about the origin orbits the body round it (Matter.js values)', () {
      final body = _rect();

      body.rotate(0.4, Vector(0, 0));

      // Matter.js: Body.rotate(body, 0.4, {x: 0, y: 0})
      expect(body.angle, 0.4);
      expect(body.anglePrev, closeTo(0.4, 1e-15));
      _expectVector(body.position, 14.222430938558404, 223.15403303144208);
      _expectVector(body.positionPrev, 14.222430938558404, 223.15403303144208);
      _expectPoints(body.vertices, [
        // x, y pairs
        -14.831641975383988, 189.15607945903835, 58.85323754484682, 220.3095468437304,
        43.276503852500795, 257.1519866038458, -30.408375667730013, 225.99851921915376,
      ]);
      _expectBounds(body.bounds, -30.408375667730013, 189.15607945903835, 58.85323754484682, 257.1519866038458);
    });

    test('about an arbitrary point with a negative angle (Matter.js values)', () {
      final body = _rect();

      body.rotate(-1.1, Vector(130, 170));

      // Matter.js: Body.rotate(body, -1.1, {x: 130, y: 170})
      expect(body.angle, -1.1);
      _expectVector(body.position, 143.12833715907573, 210.34410444461037);
      _expectPoints(body.vertices, [
        // x, y pairs
        107.16034510082392, 236.92047641855623, 143.4480348148701, 165.6238876136414,
        179.09632921732754, 183.7677324706645, 142.80863950328134, 255.06432127557935,
      ]);
      _expectBounds(body.bounds, 107.16034510082392, 165.6238876136414, 179.09632921732754, 255.06432127557935);
    });

    test('about a point keeps the distance to that point', () {
      final body = _rect();
      final pivot = Vector(130, 170);
      final before = Vector.distance(body.position, pivot);

      body.rotate(2.2, pivot);

      expect(Vector.distance(body.position, pivot), closeTo(before, _eps));
      _expectVector(pivot, 130, 170, tolerance: 0);
    });

    test('about the body\'s own centre is the same as rotating without a point', () {
      final a = _rect();
      final b = _rect();

      a.rotate(0.4);
      b.rotate(0.4, Vector(100, 200));

      _expectVector(b.position, 100, 200);
      for (var i = 0; i < 4; i++) {
        _expectVector(b.vertices[i], a.vertices[i].x, a.vertices[i].y);
      }
    });

    test('does not give the body any velocity', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);

      body.rotate(0.4, Vector(0, 0));
      final position = body.position.clone();
      engine.update();

      _expectVector(body.position, position.x, position.y);
      expect(body.angle, closeTo(0.4, 1e-12));
    });
  });

  group('Body.scale', () {
    test('uniformly doubles the size about the centre (Matter.js values)', () {
      final body = _rect();

      body.scale(2, 2);

      // Matter.js: Body.scale(body, 2, 2)
      _expectVector(body.position, 100, 200);
      _expectPoints(body.vertices, [20, 160, 180, 160, 180, 240, 20, 240]);
      _expectBounds(body.bounds, 20, 160, 180, 240);
      expect(body.area, closeTo(12800, _eps));
      expect(body.mass, closeTo(12.8, _eps));
      expect(body.inverseMass, closeTo(0.078125, _eps));
      expect(body.inertia, closeTo(136533.33333333334, 1e-7));
      expect(body.inverseInertia, closeTo(7.32421875e-06, 1e-15));
      expect(body.density, closeTo(0.001, 1e-15));
    });

    test('non-uniformly stretches and squashes (Matter.js values)', () {
      final body = _rect();

      body.scale(1.5, 0.5);

      // Matter.js: Body.scale(body, 1.5, 0.5)
      _expectVector(body.position, 100, 200);
      _expectPoints(body.vertices, [40, 190, 160, 190, 160, 210, 40, 210]);
      _expectBounds(body.bounds, 40, 190, 160, 210);
      expect(body.area, closeTo(2400, _eps));
      expect(body.mass, closeTo(2.4, _eps));
      expect(body.inverseMass, closeTo(0.4166666666666667, _eps));
      expect(body.inertia, closeTo(11839.999999999998, 1e-8));
      expect(body.inverseInertia, closeTo(8.445945945945948e-05, 1e-15));
    });

    test('about an external point also moves the centre (Matter.js values)', () {
      final body = _rect();

      body.scale(2, 3, Vector(60, 180));

      // Matter.js: Body.scale(body, 2, 3, {x: 60, y: 180})
      _expectVector(body.position, 140, 240);
      _expectPoints(body.vertices, [60, 180, 220, 180, 220, 300, 60, 300]);
      _expectBounds(body.bounds, 60, 180, 220, 300);
      expect(body.area, closeTo(19200, _eps));
      expect(body.mass, closeTo(19.2, _eps));
      expect(body.inverseMass, closeTo(0.052083333333333336, _eps));
    });

    test('about an external point gives the inertia of the scaled shape about its own centre', () {
      final body = _rect();

      body.scale(2, 3, Vector(60, 180));

      // 4 x m(w² + h²)/12 for the resulting 160x120 rectangle of mass 19.2.
      // (Matter.js 0.17.1 reports 501760 here: it measures the inertia about the body's old centre.)
      expect(body.inertia, closeTo(4 * 19.2 * (160 * 160 + 120 * 120) / 12, 1e-6));
      expect(body.inverseInertia, closeTo(1 / 256000, 1e-15));
    });

    test('about an external point does not give the body a velocity', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);

      body.scale(2, 3, Vector(60, 180));
      _expectVector(body.position, 140, 240);
      engine.update();

      _expectVector(body.position, 140, 240);
      _expectVector(body.velocity, 0, 0);
    });

    test('of a rotated body keeps its angle (Matter.js values)', () {
      final body = _rect(BodyOptions(angle: 0.3));

      body.scale(1.25, 1.25);

      // Matter.js: Body.scale(Bodies.rectangle(100, 200, 80, 40, {angle: 0.3}), 1.25, 1.25)
      expect(body.angle, 0.3);
      _expectVector(body.position, 100, 200);
      _expectPoints(body.vertices, [
        // x, y pairs
        59.62118071025319, 161.34057743879288, 155.1548296228138, 190.89259810492683,
        140.37881928974682, 238.65942256120712, 44.845170377186214, 209.10740189507317,
      ]);
      _expectBounds(body.bounds, 44.845170377186214, 161.34057743879288, 155.1548296228138, 238.65942256120712);
      expect(body.area, closeTo(5000, 1e-8));
      expect(body.mass, closeTo(5, 1e-11));
      expect(body.inertia, closeTo(20833.333333333332, 1e-6));
    });

    test('by (1, 1) changes nothing', () {
      final body = _rect();

      body.scale(1, 1);

      _expectPoints(body.vertices, _rectVertices, tolerance: 0);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
    });

    test('scaling up then down by the inverse restores mass and inertia', () {
      final body = _rect();

      body.scale(4, 4);
      body.scale(0.25, 0.25);

      _expectPoints(body.vertices, _rectVertices);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, 1e-8));
    });

    test('keeps a custom density', () {
      final body = _rect(BodyOptions(density: 0.004));

      body.scale(2, 2);

      expect(body.density, closeTo(0.004, 1e-15));
      expect(body.mass, closeTo(0.004 * 12800, _eps));
    });

    test('a circle scaled uniformly stays a circle with radius, area, mass and inertia updated', () {
      final body = Bodies.circle(100, 50, 20);

      body.scale(1.5, 1.5);

      final area = math.pi * 30 * 30;
      final mass = 0.001 * area;
      expect(body.isCircle, isTrue);
      expect(body.circleRadius, closeTo(30, 1e-12));
      _expectVector(body.position, 100, 50, tolerance: 0);
      expect(body.area, closeTo(area, 1e-9));
      expect(body.mass, closeTo(mass, 1e-12));
      expect(body.inverseMass, closeTo(1 / mass, 1e-12));
      expect(body.inertia, closeTo(0.5 * mass * 900, 1e-9));
      expect(body.inverseInertia, closeTo(1 / (0.5 * mass * 900), 1e-15));
      _expectBounds(body.bounds, 70, 20, 130, 80, tolerance: 1e-12);
      for (final vertex in body.vertices) {
        expect(Vector.distance(vertex, body.position), closeTo(30, 1e-9));
      }
    });

    test('a circle can be shrunk too', () {
      final body = Bodies.circle(100, 50, 20);

      body.scale(0.5, 0.5);

      expect(body.circleRadius, closeTo(10, 1e-12));
      expect(body.area, closeTo(math.pi * 100, 1e-9));
      expect(body.inertia, closeTo(0.5 * 0.001 * math.pi * 100 * 100, 1e-9));
      _expectBounds(body.bounds, 90, 40, 110, 60, tolerance: 1e-12);
    });

    test('a circle scaled uniformly about an external point moves and stays a circle', () {
      final body = Bodies.circle(100, 50, 20);

      body.scale(2, 2, Vector(0, 0));

      expect(body.isCircle, isTrue);
      expect(body.circleRadius, closeTo(40, 1e-12));
      _expectVector(body.position, 200, 100);
      _expectBounds(body.bounds, 160, 60, 240, 140);
      for (final vertex in body.vertices) {
        expect(Vector.distance(vertex, body.position), closeTo(40, 1e-9));
      }
    });

    test('a circle scaled non-uniformly becomes a polygon (circleRadius null)', () {
      final body = Bodies.circle(100, 50, 20);
      final sides = body.vertices.length;
      expect(sides, 8);

      body.scale(2, 1);

      expect(body.circleRadius, isNull);
      expect(body.isCircle, isFalse);
      _expectVector(body.position, 100, 50);

      // The outline is the original regular octagon stretched to twice its width.
      final area = 2 * (sides / 2 * 20 * 20 * math.sin(2 * math.pi / sides));
      expect(body.area, closeTo(area, 1e-8));
      expect(body.area, closeTo(Vertices.area(body.vertices), 1e-9));
      expect(body.mass, closeTo(0.001 * area, 1e-11));

      final halfWidth = 2 * 20 * math.cos(math.pi / sides);
      final halfHeight = 20 * math.cos(math.pi / sides);
      _expectBounds(body.bounds, 100 - halfWidth, 50 - halfHeight, 100 + halfWidth, 50 + halfHeight);

      final centred = Vertices.create(body.vertices);
      Vertices.translate(centred, body.position, -1);
      expect(body.inertia, closeTo(4 * Vertices.inertia(centred, body.mass), 1e-8));
    });

    test('a static body stays static when scaled and gets the scaled mass once made dynamic', () {
      final body = _rect(BodyOptions(isStatic: true));

      body.scale(2, 2);

      expect(body.isStatic, isTrue);
      expect(body.mass, double.infinity);
      expect(body.inverseMass, 0);
      expect(body.inverseInertia, 0);
      expect(body.area, closeTo(12800, _eps));
      _expectBounds(body.bounds, 20, 160, 180, 240);

      body.setStatic(false);

      expect(body.mass, closeTo(12.8, _eps));
      expect(body.inverseMass, closeTo(0.078125, _eps));
      expect(body.inertia, closeTo(136533.33333333334, 1e-7));
      expect(body.inverseInertia, closeTo(7.32421875e-06, 1e-15));
    });
  });

  group('Body.setStatic', () {
    test('true gives infinite mass and inertia, zero inverses and static friction values (Matter.js values)', () {
      final body = _rect(BodyOptions(restitution: 0.6, friction: 0.3));

      body.setStatic(true);

      // Matter.js: Body.setStatic(body, true)
      expect(body.isStatic, isTrue);
      expect(body.mass, double.infinity);
      expect(body.inertia, double.infinity);
      expect(body.density, double.infinity);
      expect(body.inverseMass, 0);
      expect(body.inverseInertia, 0);
      expect(body.restitution, 0);
      expect(body.friction, 1);
      expect(body.area, closeTo(3200, _eps));
    });

    test('true then false restores mass, inertia, density, restitution and friction (Matter.js values)', () {
      final body = _rect(BodyOptions(restitution: 0.6, friction: 0.3));

      body.setStatic(true);
      body.setStatic(false);

      // Matter.js: Body.setStatic(body, true); Body.setStatic(body, false)
      expect(body.isStatic, isFalse);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      expect(body.inverseInertia, closeTo(0.0001171875, 1e-15));
      expect(body.density, closeTo(0.001, 1e-15));
      expect(body.restitution, 0.6);
      expect(body.friction, 0.3);
    });

    test('true twice then false still restores the dynamic properties', () {
      final body = _rect(BodyOptions(restitution: 0.6, friction: 0.3));

      body.setStatic(true);
      body.setStatic(true);
      body.setStatic(false);

      // Matter.js 0.17.1 loses the original values here (mass stays Infinity); 0.20 fixed it.
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      expect(body.restitution, 0.6);
      expect(body.friction, 0.3);
    });

    test('false on a body that was never static changes nothing', () {
      final body = _rect(BodyOptions(restitution: 0.6, friction: 0.3));

      body.setStatic(false);

      expect(body.isStatic, isFalse);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      expect(body.restitution, 0.6);
      expect(body.friction, 0.3);
    });

    test('a body created static becomes a normal dynamic body (Matter.js values)', () {
      final body = _rect(BodyOptions(isStatic: true, restitution: 0.6, friction: 0.3));

      body.setStatic(false);

      // Matter.js: Body.setStatic(Bodies.rectangle(100, 200, 80, 40, {isStatic: true, ...}), false)
      expect(body.isStatic, isFalse);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      expect(body.inverseInertia, closeTo(0.0001171875, 1e-15));
      expect(body.density, closeTo(0.001, 1e-15));
      expect(body.restitution, 0.6);
      expect(body.friction, 0.3);
    });

    test('true stops a moving body where it is', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -4));
      body.setAngularVelocity(0.1);
      engine.update();

      body.setStatic(true);

      _expectVector(body.positionPrev, body.position.x, body.position.y, tolerance: 0);
      expect(body.anglePrev, body.angle);
      expect(body.angularVelocity, 0);
      expect(body.speed, 0);
      expect(body.angularSpeed, 0);

      engine.update();
      engine.update();
      _expectVector(body.position, 103, 196);
      expect(body.angle, closeTo(0.1, 1e-12));
    });

    test('true zeroes the velocity vector of a moving body', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.setStatic(true);

      _expectVector(body.velocity, 0, 0, tolerance: 0);
    });

    test('a body made static and dynamic again starts from rest', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -4));
      engine.update();

      body.setStatic(true);
      body.setStatic(false);
      engine.update();

      _expectVector(body.position, 103, 196);
      _expectVector(body.velocity, 0, 0);
    });

    test('a circle keeps its radius through a static round trip', () {
      final body = Bodies.circle(0, 0, 20);
      final mass = body.mass;
      final inertia = body.inertia;

      body.setStatic(true);
      expect(body.isCircle, isTrue);
      body.setStatic(false);

      expect(body.circleRadius, 20);
      expect(body.mass, mass);
      expect(body.inertia, inertia);
    });
  });

  group('Body.setMass / setDensity / setInertia', () {
    test('setMass updates inverse mass, density and inertia (Matter.js values)', () {
      final body = _rect();

      body.setMass(4);

      // Matter.js: Body.setMass(body, 4)
      expect(body.mass, 4);
      expect(body.inverseMass, 0.25);
      expect(body.density, closeTo(0.00125, 1e-15));
      expect(body.inertia, closeTo(10666.666666666668, 1e-8));
      expect(body.inverseInertia, closeTo(9.374999999999999e-05, 1e-15));
      expect(body.area, closeTo(3200, _eps));
    });

    test('setMass scales inertia in proportion to the mass', () {
      final body = _rect();
      final ratio = body.inertia / body.mass;

      body.setMass(10);
      expect(body.inertia / body.mass, closeTo(ratio, 1e-9));

      body.setMass(0.5);
      expect(body.inertia / body.mass, closeTo(ratio, 1e-9));
    });

    test('setDensity updates mass, inverse mass and inertia (Matter.js values)', () {
      final body = _rect();

      body.setDensity(0.005);

      // Matter.js: Body.setDensity(body, 0.005)
      expect(body.density, 0.005);
      expect(body.mass, closeTo(16, _eps));
      expect(body.inverseMass, closeTo(0.0625, _eps));
      expect(body.inertia, closeTo(42666.66666666667, 1e-8));
      expect(body.inverseInertia, closeTo(2.3437499999999997e-05, 1e-15));
    });

    test('setDensity on a circle uses the exact circle area', () {
      final body = Bodies.circle(0, 0, 20);

      body.setDensity(0.003);

      final mass = 0.003 * math.pi * 400;
      expect(body.mass, closeTo(mass, 1e-12));
      expect(body.inertia, closeTo(0.5 * mass * 400, 1e-9));
    });

    test('setInertia updates only inertia and its inverse (Matter.js values)', () {
      final body = _rect();

      body.setInertia(999);

      // Matter.js: Body.setInertia(body, 999)
      expect(body.inertia, 999);
      expect(body.inverseInertia, closeTo(0.001001001001001001, 1e-15));
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
    });

    test('setInertia(double.infinity) locks rotation and survives a later setMass', () {
      final body = _rect();

      body.setInertia(double.infinity);
      expect(body.inertia, double.infinity);
      expect(body.inverseInertia, 0);

      body.setMass(10);
      expect(body.inertia, double.infinity);
      expect(body.inverseInertia, 0);
      expect(body.inverseMass, closeTo(0.1, 1e-15));
    });

    test('a heavier body accelerates less under the same force', () {
      final engine = _zeroGravityEngine();
      final light = _rect(BodyOptions(frictionAir: 0));
      final heavy = Bodies.rectangle(100, 600, 80, 40, BodyOptions(frictionAir: 0));
      heavy.setMass(light.mass * 4);
      engine.world.add([light, heavy]);

      light.applyForce(light.position, Vector(0.01, 0));
      heavy.applyForce(heavy.position, Vector(0.01, 0));
      engine.update();

      expect(heavy.velocity.x, closeTo(light.velocity.x / 4, 1e-12));
    });
  });

  group('Body.setCentre', () {
    test('absolute: moves the centre of mass but not the geometry (Matter.js values)', () {
      final body = _rect();
      body.setVelocity(Vector(2, 1));

      body.setCentre(Vector(110, 190));

      // Matter.js: Body.setVelocity(body, {x: 2, y: 1}); Body.setCentre(body, {x: 110, y: 190})
      _expectVector(body.position, 110, 190);
      _expectVector(body.positionPrev, 108, 189);
      _expectVector(body.velocity, 2, 1);
      _expectPoints(body.vertices, _rectVertices, tolerance: 0);
      _expectBounds(body.bounds, 60, 180, 140, 220);
    });

    test('relative: offsets the centre of mass but not the geometry (Matter.js values)', () {
      final body = _rect();
      body.setVelocity(Vector(2, 1));

      body.setCentre(Vector(5, -5), true);

      // Matter.js: Body.setVelocity(body, {x: 2, y: 1}); Body.setCentre(body, {x: 5, y: -5}, true)
      _expectVector(body.position, 105, 195);
      _expectVector(body.positionPrev, 103, 194);
      _expectVector(body.velocity, 2, 1);
      _expectPoints(body.vertices, _rectVertices, tolerance: 0);
    });

    test('does not keep a reference to the vector it is given', () {
      final body = _rect();
      final centre = Vector(110, 190);

      body.setCentre(centre);
      centre.x = -1;

      _expectVector(body.position, 110, 190);
    });

    test('the body then rotates about the new centre', () {
      final body = _rect();
      body.setCentre(Vector(60, 180));

      body.rotate(math.pi / 2);

      // The top-left corner is now the pivot, so it stays put; the top-right corner swings below it.
      _expectVector(body.vertices[0], 60, 180);
      _expectVector(body.vertices[1], 60, 260);
    });

    test('on a circle turns it into a polygon body with the same outline', () {
      final body = Bodies.circle(100, 200, 30);
      final outline = [for (final vertex in body.vertices) vertex.clone()];
      final outlineBounds = Bounds.fromVertices(outline);

      body.setCentre(Vector(110, 200));
      body.updateBounds();

      // A true circle is positioned by body.position, so it cannot keep its
      // shape in place once the centre of mass moves away from its centre.
      expect(body.isCircle, isFalse);
      expect(body.position.x, 110);

      // The geometry must not move: neither the outline...
      for (var i = 0; i < outline.length; i++) {
        _expectVector(body.vertices[i], outline[i].x, outline[i].y, tolerance: 0);
      }
      // ...nor the bounds, which now come from that outline.
      _expectBounds(body.bounds, outlineBounds.min.x, outlineBounds.min.y, outlineBounds.max.x, outlineBounds.max.y);
    });
  });

  group('Body.setVertices', () {
    const pentagon = 'L 0 0 L 60 0 L 60 30 L 20 50 L 0 30';

    test('replaces the outline and recomputes area, mass, inertia and bounds (Matter.js values)', () {
      final body = _rect();

      body.setVertices(Vertices.fromPath(pentagon));

      // Matter.js: Body.setVertices(body, Vertices.fromPath('L 0 0 L 60 0 L 60 30 L 20 50 L 0 30'))
      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectPoints(body.vertices, [
        // x, y pairs
        70.83333333333333, 179.58333333333334, 130.83333333333334, 179.58333333333334,
        130.83333333333334, 209.58333333333334, 90.83333333333333, 229.58333333333334,
        70.83333333333333, 209.58333333333334,
      ]);
      expect(body.area, closeTo(2400, _eps));
      expect(body.mass, closeTo(2.4, _eps));
      expect(body.inverseMass, closeTo(0.4166666666666667, _eps));
      expect(body.inertia, closeTo(3991.666666666666, 1e-8));
      expect(body.inverseInertia, closeTo(0.00025052192066805847, 1e-15));
      _expectBounds(body.bounds, 70.83333333333333, 179.58333333333334, 130.83333333333334, 229.58333333333334);
    });

    test('recomputes the axes (Matter.js values)', () {
      final body = _rect();

      body.setVertices(Vertices.fromPath(pentagon));

      // Matter.js: body.axes after the same Body.setVertices call
      _expectPoints(body.axes, [
        // x, y pairs
        0, -1, -1, 0,
        0.4472135954999579, 0.8944271909999159, -0.7071067811865475, 0.7071067811865475,
      ]);
    });

    test('puts the centroid of the new outline on the current position', () {
      final body = _rect();

      body.setVertices(Vertices.fromPath(pentagon));

      final centroid = Vertices.centre(body.vertices);
      _expectVector(centroid, 100, 200);
    });

    test('copies the vertices: they become owned by the body and the input is untouched', () {
      final body = _rect();
      final input = Vertices.fromPath(pentagon);

      body.setVertices(input);

      expect(identical(body.vertices, input), isFalse);
      _expectPoints(input, [0, 0, 60, 0, 60, 30, 20, 50, 0, 30], tolerance: 0);
      for (var i = 0; i < body.vertices.length; i++) {
        expect(identical(body.vertices[i].body, body), isTrue);
        expect(body.vertices[i].index, i);
      }
    });

    test('keeps the current density', () {
      final body = _rect(BodyOptions(density: 0.004));

      body.setVertices(Vertices.fromPath(pentagon));

      expect(body.density, closeTo(0.004, 1e-15));
      expect(body.mass, closeTo(0.004 * 2400, _eps));
    });

    test('with an empty list changes nothing', () {
      final body = _rect();

      body.setVertices(<Vertex>[]);

      _expectPoints(body.vertices, _rectVertices, tolerance: 0);
      expect(body.mass, closeTo(3.2, _eps));
    });

    test('re-setting a rotated body\'s own vertices changes nothing', () {
      final body = _rect(BodyOptions(angle: 0.5));
      final vertices = body.vertices;
      final before = [for (final vertex in vertices) vertex.clone()];
      final axes = [for (final axis in body.axes) axis.clone()];

      body.setVertices(vertices);

      expect(identical(body.vertices, vertices), isTrue, reason: 'vertices already owned by the body are reused');
      for (var i = 0; i < before.length; i++) {
        _expectVector(body.vertices[i], before[i].x, before[i].y);
      }
      expect(body.axes, hasLength(axes.length));
      for (var i = 0; i < axes.length; i++) {
        _expectVector(body.axes[i], axes[i].x, axes[i].y);
      }
      expect(body.area, closeTo(3200, 1e-8));
      expect(body.mass, closeTo(3.2, 1e-11));
      expect(body.inertia, closeTo(8533.333333333334, 1e-7));
      _expectVector(body.position, 100, 200, tolerance: 0);
    });

    test('on a moving body extends the new bounds along the velocity (Matter.js values)', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.setVertices(Vertices.fromPath(pentagon));

      // Matter.js: Body.setVelocity(body, {x: 3, y: -4}); Body.setVertices(body, pentagon)
      _expectBounds(body.bounds, 70.83333333333333, 175.58333333333334, 133.83333333333334, 229.58333333333334);
    });

    test('on a circle replaces the circle: area and mass follow the new outline', () {
      final body = Bodies.circle(100, 200, 30);

      body.setVertices(Vertices.fromPath(pentagon));

      expect(body.isCircle, isFalse, reason: 'a body with a custom outline must not collide as a circle');
      expect(body.area, closeTo(2400, _eps));
      expect(body.mass, closeTo(2.4, _eps));
      _expectBounds(body.bounds, 70.83333333333333, 179.58333333333334, 130.83333333333334, 229.58333333333334);
    });
  });

  group('Body.applyForce', () {
    test('accumulates force and torque (Matter.js values)', () {
      final body = _rect();

      body.applyForce(Vector(120, 210), Vector(0.01, -0.02));

      // Matter.js: Body.applyForce(body, {x: 120, y: 210}, {x: 0.01, y: -0.02})
      _expectVector(body.force, 0.01, -0.02, tolerance: 1e-15);
      expect(body.torque, closeTo(-0.5, 1e-12));

      body.applyForce(Vector(90, 185), Vector(-0.004, 0.003));

      // Matter.js: ...then Body.applyForce(body, {x: 90, y: 185}, {x: -0.004, y: 0.003})
      _expectVector(body.force, 0.006, -0.017, tolerance: 1e-15);
      expect(body.torque, closeTo(-0.59, 1e-12));
    });

    test('a force through the centre of mass produces no torque', () {
      final body = _rect();

      body.applyForce(body.position, Vector(0.01, -0.02));

      expect(body.torque, 0);
      _expectVector(body.force, 0.01, -0.02, tolerance: 1e-15);
    });

    test('pushing down on the right-hand side gives a positive (clockwise on screen) torque', () {
      final body = _rect();

      body.applyForce(Vector(140, 200), Vector(0, 0.01));

      // Matter.js: Body.applyForce(body, {x: 140, y: 200}, {x: 0, y: 0.01}) -> torque 0.4
      expect(body.torque, closeTo(0.4, 1e-12));
    });

    test('pushing down on the left-hand side gives a negative torque', () {
      final body = _rect();

      body.applyForce(Vector(60, 200), Vector(0, 0.01));

      expect(body.torque, closeTo(-0.4, 1e-12));
    });

    test('does not move the body or change its velocity until the engine updates', () {
      final body = _rect();

      body.applyForce(Vector(140, 200), Vector(0.5, 0.5));

      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectVector(body.velocity, 0, 0, tolerance: 0);
      expect(body.angle, 0);
    });

    test('an off-centre push translates and spins the body on the next update (Matter.js values)', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);

      body.applyForce(Vector(140, 200), Vector(0, 0.01));
      engine.update();

      // Matter.js: same force, then Engine.update(engine, 1000 / 60) with no gravity
      expect(body.angle, closeTo(0.013020833333333336, 1e-12));
      expect(body.angularVelocity, closeTo(0.013020833333333336, 1e-12));
      _expectVector(body.position, 100, 200.86805555555554);
      _expectVector(body.velocity, 0, 0.8680555555555429);

      engine.update();

      // Matter.js: after a second Engine.update the body coasts on.
      expect(body.angle, closeTo(0.02604166666666667, 1e-12));
      _expectVector(body.position, 100, 201.7361111111111);
    });

    test('the engine clears force and torque after an update, so a force lasts one update', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);

      body.applyForce(Vector(140, 200), Vector(0.01, 0.01));
      engine.update();

      _expectVector(body.force, 0, 0, tolerance: 0);
      expect(body.torque, 0);

      final velocity = body.velocity.clone();
      engine.update();
      _expectVector(body.velocity, velocity.x, velocity.y);
    });

    test('does not mutate the point or the force vector', () {
      final point = Vector(120, 210);
      final force = Vector(0.01, -0.02);

      _rect().applyForce(point, force);

      _expectVector(point, 120, 210, tolerance: 0);
      _expectVector(force, 0.01, -0.02, tolerance: 0);
    });
  });

  group('Body.update', () {
    test('integrates velocity, spin, force and torque exactly like Matter.js (one step)', () {
      final body = _rect();
      body.setVelocity(Vector(2, -1));
      body.setAngularVelocity(0.03);
      body.applyForce(Vector(120, 210), Vector(0.01, -0.02));

      body.update(Common.baseDelta);

      // Matter.js: Body.update(body, 1000 / 60, 1, 1) after the same three calls
      _expectVector(body.position, 102.84805555555556, 197.27388888888888);
      _expectVector(body.positionPrev, 100, 200);
      _expectVector(body.velocity, 2.848055555555556, -2.7261111111111114);
      expect(body.angle, closeTo(0.01342395833333333, 1e-12));
      expect(body.anglePrev, 0);
      expect(body.angularVelocity, closeTo(0.01342395833333333, 1e-12));
      expect(body.speed, closeTo(3.9424741264406955, _eps));
      expect(body.angularSpeed, closeTo(0.01342395833333333, 1e-12));
      _expectPoints(body.vertices, [
        // x, y pairs
        63.12013065787703, 176.73874868180934, 143.1129226598263, 177.81263309499377,
        142.57598045323408, 217.8090290959684, 62.58318845128481, 216.73514468278398,
      ]);
      _expectBounds(body.bounds, 62.58318845128481, 174.01263757069822, 145.96097821538186, 217.8090290959684);
    });

    test('keeps integrating an uncleared force like Matter.js (five steps)', () {
      final body = _rect();
      body.setVelocity(Vector(2, -1));
      body.setAngularVelocity(0.03);
      body.applyForce(Vector(120, 210), Vector(0.01, -0.02));

      for (var i = 0; i < 5; i++) {
        body.update(Common.baseDelta);
      }

      // Matter.js: 5 x Body.update(body, 1000 / 60, 1, 1); Body.update itself never clears the force
      _expectVector(body.position, 122.5524892257028, 169.45097672829428);
      _expectVector(body.positionPrev, 116.39617317972224, 178.91063867055544);
      _expectVector(body.velocity, 6.156316045980558, -9.45966194226115);
      expect(body.angle, closeTo(-0.0953501814386771, 1e-12));
      expect(body.anglePrev, closeTo(-0.044111083944791685, 1e-12));
      expect(body.angularVelocity, closeTo(-0.051239097493885416, 1e-12));
      expect(body.speed, closeTo(11.286515464033249, _eps));
      _expectPoints(body.vertices, [
        // x, y pairs
        80.83006934085068, 153.35005504808925, 160.46667850077807, 145.7335938285356,
        164.27490911055492, 185.5518984084993, 84.6382999506275, 193.16835962805297,
      ]);
      _expectBounds(body.bounds, 80.83006934085068, 136.27393188627445, 170.43122515653548, 193.16835962805297);
      _expectVector(body.force, 0.01, -0.02, tolerance: 1e-15);
    });

    test('rotates the axes together with the vertices', () {
      final body = _rect();
      final before = [for (final axis in body.axes) axis.clone()];
      body.setAngularVelocity(0.03);

      body.update(Common.baseDelta);

      final turned = body.angle;
      expect(turned, closeTo(0.03 * 0.99, 1e-12));
      for (var i = 0; i < before.length; i++) {
        final expected = before[i].rotate(turned);
        _expectVector(body.axes[i], expected.x, expected.y);
      }
    });

    test('free flight without air friction conserves velocity over many engine updates', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -1.5));
      body.setAngularVelocity(0.02);

      for (var i = 0; i < 50; i++) {
        engine.update();
      }

      _expectVector(body.position, 100 + 50 * 3, 200 - 50 * 1.5, tolerance: 1e-8);
      _expectVector(body.velocity, 3, -1.5);
      expect(body.speed, closeTo(math.sqrt(3 * 3 + 1.5 * 1.5), _eps));
      expect(body.angle, closeTo(50 * 0.02, 1e-9));
      expect(body.angularVelocity, closeTo(0.02, 1e-10));
    });

    test('free flight matches Matter.js engine updates (frictionAir 0)', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, 0));

      engine.update();

      // Matter.js: Engine.update(engine, 1000 / 60) with gravity.y = 0
      _expectVector(body.position, 103, 200);
      _expectBounds(body.bounds, 63, 180, 146, 220);

      engine.update();
      engine.update();

      // Matter.js: after three updates
      _expectVector(body.position, 109, 200);
      _expectVector(body.positionPrev, 106, 200);
      _expectPoints(body.vertices, [69, 180, 149, 180, 149, 220, 69, 220]);
      _expectBounds(body.bounds, 69, 180, 152, 220);
    });

    test('default frictionAir of 0.01 removes 1% of the velocity per update (Matter.js values)', () {
      final body = _rect();
      body.setVelocity(Vector(5, 0));
      body.setAngularVelocity(0.1);

      body.update(Common.baseDelta);

      // Matter.js: Body.update(body, 1000 / 60, 1, 1)
      _expectVector(body.position, 104.95, 200);
      _expectVector(body.velocity, 4.95, 0);
      expect(body.angle, closeTo(0.099, 1e-12));
      expect(body.angularVelocity, closeTo(0.099, 1e-12));

      for (var i = 0; i < 9; i++) {
        body.update(Common.baseDelta);
      }

      // Matter.js: after ten updates in total
      _expectVector(body.position, 147.33087287064188, 200);
      _expectVector(body.velocity, 4.521910375044044, 0);
      expect(body.velocity.x, closeTo(5 * math.pow(0.99, 10), _eps));
      expect(body.angle, closeTo(0.9466174574128359, 1e-11));
      expect(body.angularVelocity, closeTo(0.09043820750088052, 1e-12));
      _expectPoints(body.vertices, [
        // x, y pairs
        140.18249185279566, 155.8536451241589, 186.9369853820224, 220.76910811122764,
        154.47925388848813, 244.14635487584098, 107.72476035926131, 179.23089188877233,
      ]);
      _expectBounds(body.bounds, 107.72476035926131, 155.8536451241589, 191.45889575706644, 244.14635487584098);
    });

    test('frictionAir f multiplies the velocity by (1 - f) on every engine update', () {
      for (final frictionAir in [0.0, 0.05, 0.1, 0.5]) {
        final engine = _zeroGravityEngine();
        final body = _rect(BodyOptions(frictionAir: frictionAir));
        engine.world.add(body);
        body.setVelocity(Vector(4, -2));

        var expected = 1.0;
        for (var step = 1; step <= 3; step++) {
          engine.update();
          expected *= 1 - frictionAir;
          _expectVector(body.velocity, 4 * expected, -2 * expected);
        }
      }
    });

    test('frictionAir of 1 or more stops the body instead of reversing it', () {
      for (final frictionAir in [1.0, 2.5]) {
        final engine = _zeroGravityEngine();
        final body = _rect(BodyOptions(frictionAir: frictionAir));
        engine.world.add(body);
        body.setVelocity(Vector(4, -2));

        engine.update();

        _expectVector(body.position, 100, 200);
        _expectVector(body.velocity, 0, 0);
      }
    });

    test('falls under default gravity exactly like Matter.js (ten engine updates)', () {
      final engine = Engine();
      final body = _rect();
      engine.world.add(body);

      for (var i = 0; i < 10; i++) {
        engine.update();
      }

      // Matter.js: 10 x Engine.update(engine, 1000 / 60) with default gravity and frictionAir
      _expectVector(body.position, 100, 214.8284840519903);
      _expectVector(body.positionPrev, 100, 212.17243058001262);
      _expectVector(body.velocity, 0, 2.656053471977673);
      _expectBounds(body.bounds, 60, 194.8284840519903, 140, 237.484537523968);
      expect(body.angle, 0);
    });

    test('a zero delta leaves the body untouched', () {
      final body = _rect();
      body.setVelocity(Vector(3, -4));

      body.update(0);

      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectVector(body.positionPrev, 97, 204);
      _expectVector(body.velocity, 3, -4, tolerance: 0);
    });

    test('a moving circle keeps exact bounds, extended along its velocity', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.circle(100, 50, 30, BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, -2));

      engine.update();
      engine.update();

      _expectVector(body.position, 106, 46);
      // Centre ± radius, plus 3 on the right and 2 on the top for the velocity.
      _expectBounds(body.bounds, 76, 14, 139, 76);
      for (final vertex in body.vertices) {
        expect(Vector.distance(vertex, body.position), closeTo(30, 1e-9));
      }
    });

    test('a body with timescale 0 stays put and resumes with its old velocity', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, 0));
      engine.update();

      body.timeScale = 0;
      engine.update();
      engine.update();
      _expectVector(body.position, 103, 200);

      body.timeScale = 1;
      engine.update();
      _expectVector(body.position, 106, 200);
      _expectVector(body.velocity, 3, 0);
    });
  });

  group('Body.maxVelocity / maxAngularVelocity', () {
    test('default to 25 units and 0.4 rad per step', () {
      expect(Body.maxVelocity, 25);
      expect(Body.maxAngularVelocity, 0.4);
    });

    test('the default cap limits the distance travelled per update and keeps the direction of travel', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(100, -60));

      engine.update();

      // The speed is cut to 25; the direction (100, -60) is unchanged.
      final capped = Vector(100, -60).normalise() * 25;
      _expectVector(body.velocity, capped.x, capped.y);
      _expectVector(body.position, 100 + capped.x, 200 + capped.y);
      expect(body.speed, closeTo(25, 1e-9));
    });

    test('a velocity below the cap is not affected', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(24.5, -3));

      engine.update();

      _expectVector(body.position, 124.5, 197);
    });

    test('a lower Body.maxVelocity caps the per-step speed', () {
      final original = Body.maxVelocity;
      addTearDown(() => Body.maxVelocity = original);
      Body.maxVelocity = 10;

      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(18, -40));
      final capped = Vector(18, -40).normalise() * 10;

      engine.update();
      _expectVector(body.position, 100 + capped.x, 200 + capped.y);
      _expectVector(body.velocity, capped.x, capped.y);

      engine.update();
      _expectVector(body.position, 100 + 2 * capped.x, 200 + 2 * capped.y);
    });

    test('Body.maxVelocity = double.infinity removes the cap', () {
      final original = Body.maxVelocity;
      addTearDown(() => Body.maxVelocity = original);
      Body.maxVelocity = double.infinity;

      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(100, -60));

      engine.update();

      _expectVector(body.position, 200, 140);
      _expectVector(body.velocity, 100, -60);
    });

    test('the cap also limits velocity gained from a huge force', () {
      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);

      body.applyForce(body.position, Vector(-1000, 0));
      engine.update();

      _expectVector(body.position, 75, 200);
    });

    test('Body.maxAngularVelocity caps the rotation per step', () {
      final original = Body.maxAngularVelocity;
      addTearDown(() => Body.maxAngularVelocity = original);

      final engine = _zeroGravityEngine();
      final body = _rect(BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setAngularVelocity(-1.5);
      engine.update();
      expect(body.angle, closeTo(-0.4, 1e-12));

      Body.maxAngularVelocity = 0.1;
      engine.update();
      expect(body.angle, closeTo(-0.5, 1e-12));
    });

    test('the tear-downs restored the defaults', () {
      expect(Body.maxVelocity, 25);
      expect(Body.maxAngularVelocity, 0.4);
    });
  });

  group('Body.updateBounds', () {
    test('recomputes the bounds from the current vertices', () {
      final body = _rect();
      Vertices.translate(body.vertices, Vector(10, -5));
      _expectBounds(body.bounds, 60, 180, 140, 220, tolerance: 0);

      body.updateBounds();

      _expectBounds(body.bounds, 70, 175, 150, 215);
    });

    test('extends the bounds along the given velocity', () {
      final body = _rect();

      body.updateBounds(Vector(5, -6));
      _expectBounds(body.bounds, 60, 174, 145, 220);

      body.updateBounds(Vector(-5, 6));
      _expectBounds(body.bounds, 55, 180, 140, 226);

      body.updateBounds();
      _expectBounds(body.bounds, 60, 180, 140, 220);
    });

    test('for a circle uses the exact radius about the current position', () {
      final body = Bodies.circle(100, 50, 30);
      body.position.x = 110;

      body.updateBounds();
      _expectBounds(body.bounds, 80, 20, 140, 80, tolerance: 0);

      body.updateBounds(Vector(4, 0));
      _expectBounds(body.bounds, 80, 20, 144, 80, tolerance: 0);
    });

    test('keeps the same Bounds object', () {
      final body = _rect();
      final bounds = body.bounds;

      body.updateBounds(Vector(1, 1));

      expect(identical(body.bounds, bounds), isTrue);
    });
  });

  group('Body.updateVelocities', () {
    test('derives velocity and speed from the current and previous position', () {
      final body = _rect();
      body.positionPrev.setValues(97, 204);
      body.anglePrev = -0.1;

      body.updateVelocities();

      _expectVector(body.velocity, 3, -4);
      expect(body.speed, closeTo(5, _eps));
      expect(body.angularVelocity, closeTo(0.1, 1e-12));
      expect(body.angularSpeed, closeTo(0.1, 1e-12));
    });

    test('reports per-1/60 s values when the last step was shorter', () {
      final body = _rect();
      body.deltaTime = Common.baseDelta / 4;
      body.positionPrev.setValues(99.25, 201);
      body.anglePrev = 0.01;

      body.updateVelocities();

      _expectVector(body.velocity, 3, -4);
      expect(body.speed, closeTo(5, _eps));
      expect(body.angularVelocity, closeTo(-0.04, 1e-12));
      expect(body.angularSpeed, closeTo(0.04, 1e-12));
    });

    test('is the inverse of setVelocity and setAngularVelocity', () {
      final body = _rect();
      body.setVelocity(Vector(1.25, -7.5));
      body.setAngularVelocity(0.2);
      body.velocity.setValues(0, 0);
      body.angularVelocity = 0;

      body.updateVelocities();

      _expectVector(body.velocity, 1.25, -7.5);
      expect(body.angularVelocity, closeTo(0.2, 1e-12));
    });

    test('a body at rest reports zero', () {
      final body = _rect();

      body.updateVelocities();

      _expectVector(body.velocity, 0, 0, tolerance: 0);
      expect(body.speed, 0);
      expect(body.angularVelocity, 0);
    });
  });

  group('derived properties stay consistent through a mix of operations', () {
    /// Applies a fixed pseudo-random sequence of mutators to [body], calling [check] after each one.
    ///
    /// `boundsFresh` is false right after `setVelocity`, the one mutator that does not refresh the bounds.
    void exercise(Body body, void Function(String step, {required bool boundsFresh}) check, {required bool uniform}) {
      final random = math.Random(20240229);
      double between(double min, double max) => min + random.nextDouble() * (max - min);

      check('creation', boundsFresh: true);
      for (var i = 0; i < 60; i++) {
        final String step;
        var boundsFresh = true;
        switch (random.nextInt(7)) {
          case 0:
            body.setPosition(Vector(between(-300, 300), between(-300, 300)));
            step = 'setPosition';
          case 1:
            body.translate(Vector(between(-50, 50), between(-50, 50)));
            step = 'translate';
          case 2:
            body.setAngle(between(-math.pi, math.pi));
            step = 'setAngle';
          case 3:
            body.rotate(between(-1, 1));
            step = 'rotate';
          case 4:
            body.rotate(between(-1, 1), Vector(between(-100, 100), between(-100, 100)));
            step = 'rotate about a point';
          case 5:
            final sx = between(0.6, 1.5);
            body.scale(sx, uniform ? sx : between(0.6, 1.5));
            step = 'scale';
          default:
            body.setVelocity(Vector(between(-5, 5), between(-5, 5)));
            boundsFresh = false;
            step = 'setVelocity';
        }
        check('operation $i ($step)', boundsFresh: boundsFresh);
      }
    }

    /// The tight bounds of [body] grown along its velocity, as every geometry mutator leaves them.
    Bounds expectedBounds(Body body, Bounds tight) {
      if (body.velocity.x > 0) {
        tight.max.x += body.velocity.x;
      } else {
        tight.min.x += body.velocity.x;
      }
      if (body.velocity.y > 0) {
        tight.max.y += body.velocity.y;
      } else {
        tight.min.y += body.velocity.y;
      }
      return tight;
    }

    final polygons = <String, Body Function()>{
      'rectangle': () => Bodies.rectangle(100, 200, 80, 40),
      'trapezoid': () => Bodies.trapezoid(300, 150, 120, 60, 0.4),
      'pentagon': () => Bodies.polygon(10, 20, 5, 30),
      'chamfered rectangle':
          () => Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10]), density: 0.003)),
    };

    polygons.forEach((name, create) {
      test('$name: position, area, mass, inertia, axes and bounds always agree with the vertices', () {
        final body = create();
        final density = body.density;

        exercise(body, uniform: false, (step, {required boundsFresh}) {
          final vertices = body.vertices;

          final centroid = Vertices.centre(vertices);
          expect(centroid.x, closeTo(body.position.x, 1e-7), reason: '$step: centroid x');
          expect(centroid.y, closeTo(body.position.y, 1e-7), reason: '$step: centroid y');
          expect(Vertices.area(vertices, true), greaterThan(0), reason: '$step: winding');

          final area = Vertices.area(vertices);
          expect(body.area, closeTo(area, 1e-9 * area), reason: '$step: area');
          expect(body.density, closeTo(density, 1e-12), reason: '$step: density');
          expect(body.mass, closeTo(density * area, 1e-9 * body.mass), reason: '$step: mass');
          expect(body.inverseMass * body.mass, closeTo(1, 1e-12), reason: '$step: inverse mass');

          final centred = Vertices.create(vertices);
          Vertices.translate(centred, body.position, -1);
          final inertia = 4 * Vertices.inertia(centred, body.mass);
          expect(body.inertia, closeTo(inertia, 1e-7 * inertia), reason: '$step: inertia');
          expect(body.inverseInertia * body.inertia, closeTo(1, 1e-12), reason: '$step: inverse inertia');

          for (var i = 0; i < vertices.length; i++) {
            final a = vertices[i];
            final b = vertices[(i + 1) % vertices.length];
            final normal = Vector(b.y - a.y, a.x - b.x).normalise();
            expect(
              body.axes.any((axis) => Vector.cross(axis, normal).abs() < 1e-3),
              isTrue,
              reason: '$step: edge $i has no axis',
            );
          }
          for (final axis in body.axes) {
            expect(axis.magnitude(), closeTo(1, 1e-9), reason: '$step: axis length');
          }

          final tight = Bounds.fromVertices(vertices);
          for (final vertex in vertices) {
            expect(vertex.x, inInclusiveRange(body.bounds.min.x - 1e-9, body.bounds.max.x + 1e-9), reason: step);
            expect(vertex.y, inInclusiveRange(body.bounds.min.y - 1e-9, body.bounds.max.y + 1e-9), reason: step);
          }
          if (boundsFresh) {
            final expected = expectedBounds(body, tight);
            _expectBounds(body.bounds, expected.min.x, expected.min.y, expected.max.x, expected.max.y);
          }
        });
      });
    });

    test('circle: radius, area, mass, inertia, outline and bounds always agree', () {
      final body = Bodies.circle(100, 50, 20, BodyOptions(density: 0.002));

      exercise(body, uniform: true, (step, {required boundsFresh}) {
        expect(body.isCircle, isTrue, reason: step);
        final radius = body.circleRadius!;
        final area = math.pi * radius * radius;

        // The outline is the best witness of the true size: every vertex lies on the circle.
        for (final vertex in body.vertices) {
          expect(Vector.distance(vertex, body.position), closeTo(radius, 1e-7), reason: '$step: outline');
        }
        expect(body.area, closeTo(area, 1e-9 * area), reason: '$step: area');
        expect(body.mass, closeTo(0.002 * area, 1e-9 * body.mass), reason: '$step: mass');
        expect(body.inverseMass * body.mass, closeTo(1, 1e-12), reason: '$step: inverse mass');
        expect(body.inertia, closeTo(0.5 * body.mass * radius * radius, 1e-9 * body.inertia), reason: '$step: inertia');
        expect(body.inverseInertia * body.inertia, closeTo(1, 1e-12), reason: '$step: inverse inertia');

        if (boundsFresh) {
          final expected = expectedBounds(
            body,
            Bounds.fromLTRB(
              body.position.x - radius,
              body.position.y - radius,
              body.position.x + radius,
              body.position.y + radius,
            ),
          );
          _expectBounds(body.bounds, expected.min.x, expected.min.y, expected.max.x, expected.max.y);
        }
      });
    });
  });

  group('Body.nextGroup / nextCategory', () {
    test('nextGroup() returns increasing positive group ids', () {
      final a = Body.nextGroup();
      final b = Body.nextGroup();
      final c = Body.nextGroup(false);

      expect(a, greaterThan(0));
      expect(b, a + 1);
      expect(c, b + 1);
    });

    test('nextGroup(true) returns decreasing negative group ids', () {
      final a = Body.nextGroup(true);
      final b = Body.nextGroup(true);

      expect(a, lessThan(0));
      expect(b, a - 1);
    });

    test('colliding and non-colliding groups are counted separately', () {
      final positive = Body.nextGroup();
      Body.nextGroup(true);
      Body.nextGroup(true);

      expect(Body.nextGroup(), positive + 1);
    });

    test('bodies sharing a non-colliding group never collide, bodies sharing a colliding group always do', () {
      final never = Body.nextGroup(true);
      final always = Body.nextGroup();

      expect(CollisionFilter(group: never).canCollideWith(CollisionFilter(group: never)), isFalse);
      expect(CollisionFilter(group: always, mask: 0).canCollideWith(CollisionFilter(group: always, mask: 0)), isTrue);
    });

    test('nextCategory() returns successive single bits above the default category', () {
      final a = Body.nextCategory();
      final b = Body.nextCategory();
      final c = Body.nextCategory();

      expect(a, greaterThan(0x0001));
      expect(a & (a - 1), 0, reason: '$a is not a single bit');
      expect(b, a << 1);
      expect(c, a << 2);
    });

    test('categories from nextCategory() can be combined into a mask', () {
      final walls = Body.nextCategory();
      final players = Body.nextCategory();

      final player = CollisionFilter(category: players, mask: walls);
      final wall = CollisionFilter(category: walls);
      final otherPlayer = CollisionFilter(category: players, mask: walls);

      expect(player.canCollideWith(wall), isTrue);
      expect(player.canCollideWith(otherPlayer), isFalse);
    });
  });
}
