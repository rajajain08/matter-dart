import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFEC4899);

/// True circles in bulk: a block of bouncy balls pours into the pit, and
/// every tap pushes them apart like a splash.
final Demo ballPitDemo = Demo(
  slug: 'ball-pit',
  name: 'Ball Pit',
  description: 'Over a hundred bouncy true circles: tap to make a splash',
  category: DemoCategory.collision,
  icon: Icons.circle_rounded,
  accent: _accent,
  sourceFile: 'ball_pit_demo.dart',
  hint: 'Tap to make a splash, drag to throw a ball',
  uses: ['Bodies.circle', 'restitution', 'Forces.explosion'],
  build: _build,
  onSetup: _setup,
  onTap: _splash,
);

const double _minRadius = 6;
const double _maxRadius = 12;

void _build(Composite world, math.Random rng) {
  final int count = WorldDimensions.scaledBodyCount(120, max: 220);
  const double pitch = _maxRadius * 2 + 2;
  final int columns = ((WorldDimensions.innerWidth - 8) / pitch).floor();
  final double left = WorldDimensions.centerX - (columns - 1) * pitch / 2;

  // A loose grid, so that nothing starts overlapping.
  for (int i = 0; i < count; i++) {
    final double radius = _minRadius + rng.nextDouble() * (_maxRadius - _minRadius);
    world.add(
      Bodies.circle(
        left + (i % columns) * pitch + (rng.nextDouble() - 0.5) * 3,
        WorldDimensions.innerTop + _maxRadius + 4 + (i ~/ columns) * pitch,
        radius,
        BodyOptions(
          restitution: 0.7,
          friction: 0.05,
          frictionAir: 0.005,
          // Bigger balls are lighter in colour.
          render: solid(shade(_accent, (radius - _minRadius) / (_maxRadius - _minRadius) * 0.6 - 0.2)),
        ),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  // Splash on its own from time to time so the pit never goes quiet.
  ctx.every(3.5, delay: 3, () {
    final double x = ctx.layout.innerLeft + ctx.rng.nextDouble() * ctx.layout.innerWidth;
    _splash(ctx, Vector(x, ctx.layout.innerBottom - 20));
  });
}

void _splash(DemoContext ctx, Vector position) {
  Forces.explosion(ctx.world.allBodies(), position, radius: 150, speed: 14);
}
