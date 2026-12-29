import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFFBBF24);
const Color _planetColor = Color(0xFF7DD3FC);

/// Custom forces: there is no gravity here. Every step each planet is pulled
/// towards two suns with `applyForce`, by an inverse-square law, and a
/// sideways starting velocity turns the fall into an orbit.
final Demo attractorsDemo = Demo(
  slug: 'attractors',
  name: 'Attractors',
  description: 'Planets orbit two suns that pull them with an inverse-square force',
  category: DemoCategory.forces,
  icon: Icons.public_rounded,
  accent: _accent,
  sourceFile: 'attractors_demo.dart',
  hint: 'Tap to launch a planet. Drag one and let go to change its orbit',
  uses: ['Body.applyForce', 'EngineGravityOptions', 'Body.setVelocity', 'frictionAir'],
  gravity: EngineGravityOptions(x: 0, y: 0),
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _attract,
  onTap: _launchAt,
  overlayPainter: _paintTrails,
);

const String _planetLabel = 'planet';
const double _sunRadius = 22;

/// Strength of a sun: the acceleration it causes at distance 1, in world
/// units per millisecond squared. It falls off with the square of the distance.
const double _pull = 3.2;

const int _maxPlanets = 34;

/// Points kept per trail, one every other step.
const int _trailLength = 34;

/// The suns: side by side on a wide screen, one above the other on a phone.
List<Vector> _suns(WorldLayout layout) {
  final Vector offset = layout.isWide ? Vector(220, 0) : Vector(0, 145);
  final Vector centre = Vector(layout.centerX, layout.centerY);
  return <Vector>[centre - offset, centre + offset];
}

/// Puts [planet] at [position], moving sideways to the nearest sun at about
/// the speed of a circular orbit: the speed at which the pull is exactly the
/// centripetal acceleration. A little more or less gives an ellipse.
void _launch(Body planet, math.Random rng, WorldLayout layout, Vector position) {
  final List<Vector> suns = _suns(layout);
  final Vector sun = Vector.distance(suns[0], position) <= Vector.distance(suns[1], position) ? suns[0] : suns[1];
  final Vector fromSun = position - sun;
  final double distance = math.max(fromSun.magnitude(), _sunRadius);
  final double speed = math.sqrt(_pull / distance) * (1000 / 60) * (0.9 + rng.nextDouble() * 0.2);
  planet
    ..setPosition(position)
    ..setVelocity(Vector.perp(fromSun.normalise(), rng.nextBool()) * speed);
}

/// A point at a random distance and direction from one of the suns.
Vector _somewhereInOrbit(math.Random rng, WorldLayout layout) {
  final List<Vector> suns = _suns(layout);
  final double distance = 55 + rng.nextDouble() * 70;
  final double angle = rng.nextDouble() * 2 * math.pi;
  return suns[rng.nextInt(suns.length)] + Vector(math.cos(angle), math.sin(angle)) * distance;
}

Body _planet(math.Random rng) {
  return Bodies.circle(
    0,
    0,
    5 + rng.nextDouble() * 5,
    BodyOptions(
      label: _planetLabel,
      // Nothing may slow an orbit down: no air, and elastic walls.
      frictionAir: 0,
      friction: 0,
      restitution: 0.9,
      render: solid(shade(_planetColor, rng.nextDouble() * 0.7 - 0.25), rim: 0),
    ),
  );
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  for (final sun in _suns(layout)) {
    world.add(Bodies.circle(sun.x, sun.y, _sunRadius, BodyOptions(isStatic: true, render: solid(_accent, rim: 0))));
  }
  for (int i = 0; i < (layout.isWide ? 22 : 16); i++) {
    final Body planet = _planet(rng);
    _launch(planet, rng, layout, _somewhereInOrbit(rng, layout));
    world.add(planet);
  }
}

void _setup(DemoContext ctx) {
  ctx.data['trails'] = <Body, List<Offset>>{};
}

List<Body> _planets(DemoContext ctx) => [
  for (final body in ctx.world.bodies)
    if (body.label == _planetLabel) body,
];

void _attract(DemoContext ctx, double delta) {
  final trails = ctx.data['trails']! as Map<Body, List<Offset>>;
  final List<Vector> suns = _suns(ctx.layout);

  for (final planet in _planets(ctx)) {
    final List<Offset> trail = trails.putIfAbsent(planet, () => <Offset>[]);

    for (final sun in suns) {
      final Vector toSun = sun - planet.position;
      final double distance = toSun.magnitude();
      if (distance < _sunRadius + planet.circleRadius! + 1) {
        // Swallowed by the sun: start again on a fresh orbit. This also
        // keeps the pull finite, which would otherwise grow without limit
        // as the distance shrinks to nothing.
        _launch(planet, ctx.rng, ctx.layout, _somewhereInOrbit(ctx.rng, ctx.layout));
        trail.clear();
        break;
      }
      // A force is mass times acceleration, so every planet falls alike.
      planet.applyForce(planet.position, toSun * (_pull / (distance * distance * distance) * planet.mass));
    }

    if (ctx.stepCount.isEven) {
      trail.add(Offset(planet.position.x, planet.position.y));
      if (trail.length > _trailLength) trail.removeAt(0);
    }
  }
}

void _launchAt(DemoContext ctx, Vector position) {
  final List<Body> planets = _planets(ctx);
  if (planets.length >= _maxPlanets) {
    ctx.world.remove(planets.first);
    (ctx.data['trails']! as Map<Body, List<Offset>>).remove(planets.first);
  }
  final Body planet = _planet(ctx.rng);
  _launch(planet, ctx.rng, ctx.layout, position);
  ctx.world.add(planet);
}

void _paintTrails(DemoContext ctx, Canvas canvas) {
  // A soft glow around each sun.
  final glow = Paint();
  for (final sun in _suns(ctx.layout)) {
    for (final (double radius, double alpha) in const [(34.0, 0.16), (50.0, 0.09), (72.0, 0.05)]) {
      canvas.drawCircle(Offset(sun.x, sun.y), radius, glow..color = _accent.withValues(alpha: alpha));
    }
  }

  // Each trail fades out towards its older end.
  final trails = ctx.data['trails']! as Map<Body, List<Offset>>;
  final line =
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
  for (final MapEntry(key: planet, value: trail) in trails.entries) {
    final Color color = planet.render.fillStyle ?? _planetColor;
    for (int i = 1; i < trail.length; i++) {
      canvas.drawLine(trail[i - 1], trail[i], line..color = color.withValues(alpha: 0.7 * i / trail.length));
    }
  }
}
