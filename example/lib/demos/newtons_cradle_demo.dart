import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFEAB308);

/// Momentum transfer: five perfectly elastic balls on strings. The first one
/// starts lifted; when it lands, the last one flies out.
final Demo newtonsCradleDemo = Demo(
  slug: 'newtons-cradle',
  name: "Newton's Cradle",
  description: 'Elastic balls on strings pass momentum down the line',
  category: DemoCategory.constraints,
  icon: Icons.swap_horiz_rounded,
  accent: _accent,
  sourceFile: 'newtons_cradle_demo.dart',
  hint: 'Pull one or two balls aside and let go',
  uses: ['Constraint', 'restitution: 1', 'frictionAir: 0', 'velocityIterations'],
  constraintIterations: 8,
  positionIterations: 20,
  velocityIterations: 16,
  onTap: Demo.ignoreTap,
  build: _build,
  onSetup: _setup,
);

const int _balls = 5;
const double _radius = 18;
const double _stringLength = 200;
const String _ballLabel = 'cradle ball';

void _build(Composite world, math.Random rng) {
  final double anchorY = WorldDimensions.innerTop + 60;
  const double spacing = _radius * 2 + 0.5;
  final double startX = WorldDimensions.centerX - (_balls - 1) * spacing / 2;

  // The beam the strings hang from.
  world.add(
    Bodies.rectangle(
      WorldDimensions.centerX,
      anchorY - 5,
      _balls * spacing + 40,
      10,
      Walls.scenery(label: 'beam')..chamfer = ChamferOptions(radius: [4]),
    ),
  );

  // Pull the first ball aside along a taut string, as far as the wall allows.
  final double room = startX - WorldDimensions.innerLeft - _radius - 4;
  final double lift = math.min(_stringLength * 0.8, room);
  final double drop = math.sqrt(_stringLength * _stringLength - lift * lift);

  for (int i = 0; i < _balls; i++) {
    final double x = startX + i * spacing;
    final bool lifted = i == 0;
    final ball = Bodies.circle(
      lifted ? x - lift : x,
      lifted ? anchorY + drop : anchorY + _stringLength,
      _radius,
      BodyOptions(
        label: _ballLabel,
        restitution: 1,
        friction: 0,
        frictionAir: 0,
        slop: 0.01,
        density: 0.02,
        render: solid(shade(_accent, lifted ? 0.1 : -0.12)),
      ),
    );
    world.add(ball);
    world.add(
      Constraint(
        pointA: Vector(x, anchorY),
        bodyB: ball,
        length: _stringLength,
        stiffness: 1,
        damping: 0.02,
        render: rope(kRopeColor, lineWidth: 1.5),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final List<Body> balls = [
    for (final body in ctx.world.allBodies())
      if (body.label == _ballLabel) body,
  ];
  final List<Vector> start = [for (final ball in balls) ball.position.clone()];
  final double restY = balls.last.position.y;

  // Kinetic plus potential energy per unit of mass, to tell when the swing has died down.
  double energy() {
    final double g = ctx.engine.gravity.y * ctx.engine.gravity.scale * 1000 / 60 * 1000 / 60;
    double sum = 0;
    for (final ball in balls) {
      sum += 0.5 * ball.speed * ball.speed + g * (restY - ball.position.y);
    }
    return sum;
  }

  final double initial = energy();

  // No cradle swings for ever: once most of the energy is gone, lift the first ball again
  // (unless the user is holding a ball or has turned gravity around).
  ctx.every(3, () {
    final bool gravityIsDown = ctx.engine.gravity.x == 0 && ctx.engine.gravity.y > 0;
    if (!gravityIsDown || ctx.draggedBody != null || energy() > initial * 0.2) return;
    for (int i = 0; i < balls.length; i++) {
      balls[i]
        ..setPosition(start[i])
        ..setVelocity(Vector(0, 0));
    }
  });
}
