import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

// Reproduces the ball-pit demo: many small circles falling inside an enclosure.
// Once the pile has settled we measure how far circles sink into each other
// ("circles passing into each other") and check that none of them left the box.
//
// The position solver (the same one as Matter.js) lets resting bodies overlap
// a little more the more weight they carry, so the bound depends on the engine
// settings: sub-stepping tightens a pile far more than anything else.

const double _worldW = 200;
const double _worldH = 300;
const double _wall = 40;
const int _circleCount = 40;

class _PileResult {
  _PileResult(this.worstOverlap, this.escaped, this.kineticEnergy);
  final double worstOverlap;
  final int escaped;
  final double kineticEnergy;
}

/// Drops the pile into a box whose inner area is `_worldW` × `_worldH`, lets
/// it settle and reports its state.
_PileResult _settlePile(Engine engine, {int steps = 900}) {
  final rng = math.Random(42);

  // Static enclosure. The walls are thick: with no continuous collision
  // detection, a wall should be at least as thick as the fastest body moves
  // in one step (Body.maxVelocity, 25 by default).
  final walls = <Body>[
    Bodies.rectangle(_worldW / 2, _worldH + _wall / 2, _worldW + 2 * _wall, _wall, BodyOptions(isStatic: true)),
    Bodies.rectangle(_worldW / 2, -_wall / 2, _worldW + 2 * _wall, _wall, BodyOptions(isStatic: true)),
    Bodies.rectangle(-_wall / 2, _worldH / 2, _wall, _worldH, BodyOptions(isStatic: true)),
    Bodies.rectangle(_worldW + _wall / 2, _worldH / 2, _wall, _worldH, BodyOptions(isStatic: true)),
  ];

  // Random circles; many start overlapping, as they do in the demo.
  final circles = <Body>[];
  for (int i = 0; i < _circleCount; i++) {
    final r = 6 + rng.nextDouble() * 6;
    final x = r + rng.nextDouble() * (_worldW - 2 * r);
    final y = r + rng.nextDouble() * (_worldH * 0.5);
    circles.add(
      Bodies.circle(x, y, r, BodyOptions(restitution: 0.7, friction: 0.05, frictionAir: 0.005, density: 0.001)),
    );
  }

  engine.world.add([...walls, ...circles]);

  for (int step = 0; step < steps; step++) {
    engine.update();
  }

  double worstOverlap = 0;
  double kineticEnergy = 0;
  int escaped = 0;
  for (int i = 0; i < circles.length; i++) {
    final a = circles[i];
    kineticEnergy += a.speed * a.speed;
    if (a.position.x < 0 || a.position.x > _worldW || a.position.y < 0 || a.position.y > _worldH) escaped++;

    for (int j = i + 1; j < circles.length; j++) {
      final b = circles[j];
      final overlap = (a.circleRadius! + b.circleRadius!) - Vector.distance(a.position, b.position);
      if (overlap > worstOverlap) worstOverlap = overlap;
    }
  }

  return _PileResult(worstOverlap, escaped, kineticEnergy);
}

void main() {
  test('ball-pit: every circle stays inside the enclosure and the pile comes to rest', () {
    final result = _settlePile(Engine.create());

    expect(result.escaped, 0, reason: 'no circle may tunnel out of the box');
    // Sum of squared speeds over 40 circles: anything still bouncing or
    // falling would be orders of magnitude above this.
    expect(result.kineticEnergy, lessThan(0.5), reason: 'the pile should have settled');
  });

  test('ball-pit: settled circles overlap only slightly with default settings', () {
    final result = _settlePile(Engine.create());

    // Matter.js-style position correction allows roughly a unit under the
    // weight of a small pile at 6 position iterations. Which two circles end
    // up as the worst pair depends on how the pile happened to settle: over
    // sixteen seeds of this pit the worst overlap was 0.7 to 1.7 (1.66 for
    // this seed), against radii of 6 to 12.
    expect(result.worstOverlap, lessThan(2));
  });

  test('ball-pit: more position iterations tighten the pile', () {
    final result = _settlePile(Engine.create(EngineOptions(positionIterations: 10)));

    expect(result.escaped, 0);
    expect(result.worstOverlap, lessThan(0.75)); // measured 0.46
  });

  test('ball-pit: sub-stepping brings the overlap down to the slop', () {
    final result = _settlePile(Engine.create(EngineOptions(subSteps: 4)));

    expect(result.escaped, 0);
    expect(result.worstOverlap, lessThan(0.3)); // measured 0.12
  });

  test('ball-pit: a thin-walled pit with overlapping spawns keeps almost every circle in', () {
    // The pit this file started from: walls only 10 units thick and circles
    // spawned on top of each other, so they burst apart at the speed cap.
    // A ball of radius 6-12 moving 25 per step can clear a 10-unit wall in a
    // single step, so a stray escape is possible; a wholesale leak is not.
    int escaped = 0;
    const int seeds = 10;
    for (int seed = 1; seed <= seeds; seed++) {
      const double worldW = 200, worldH = 300, wall = 10;
      final engine = Engine.create();
      final rng = math.Random(seed);
      final circles = <Body>[
        for (int i = 0; i < _circleCount; i++)
          () {
            final r = 6 + rng.nextDouble() * 6;
            return Bodies.circle(
              wall + r + rng.nextDouble() * (worldW - 2 * wall - 2 * r),
              wall + r + rng.nextDouble() * (worldH * 0.5),
              r,
              BodyOptions(restitution: 0.7, friction: 0.05, frictionAir: 0.005),
            );
          }(),
      ];
      engine.world.add([
        Bodies.rectangle(worldW / 2, worldH - wall / 2, worldW, wall, BodyOptions(isStatic: true)),
        Bodies.rectangle(worldW / 2, wall / 2, worldW, wall, BodyOptions(isStatic: true)),
        Bodies.rectangle(wall / 2, worldH / 2, wall, worldH, BodyOptions(isStatic: true)),
        Bodies.rectangle(worldW - wall / 2, worldH / 2, wall, worldH, BodyOptions(isStatic: true)),
        ...circles,
      ]);
      for (int step = 0; step < 600; step++) {
        engine.update();
      }
      escaped +=
          circles.where((c) {
            return c.position.x < 0 || c.position.x > worldW || c.position.y < 0 || c.position.y > worldH;
          }).length;
    }

    // Measured: 3 of 400. (Before the engine pushed bodies back out through
    // the side they entered by, every single circle ended up outside.)
    expect(escaped, lessThan(seeds * _circleCount * 0.03));
  });

  test('two circles head-on collision — settles without persistent overlap', () {
    final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0, scale: 0)));
    final a = Bodies.circle(50, 100, 10, BodyOptions(restitution: 0.5));
    final b = Bodies.circle(150, 100, 10, BodyOptions(restitution: 0.5));
    a.setVelocity(Vector(8, 0));
    b.setVelocity(Vector(-8, 0));
    engine.world.add([a, b]);

    for (int step = 0; step < 120; step++) {
      engine.update(1000 / 60, 1);
    }

    // Transient overlap is bounded by the integration step. What matters is
    // that the simulation recovers: after the impulse the bodies must have
    // separated and be moving apart.
    final finalOverlap = 20.0 - Vector.distance(a.position, b.position);
    expect(finalOverlap, lessThan(0.5), reason: 'after impulse propagates, bodies must separate');
    expect(a.velocity.x, lessThan(0), reason: 'a bounced back to the left');
    expect(b.velocity.x, greaterThan(0), reason: 'b bounced back to the right');
  });
}
