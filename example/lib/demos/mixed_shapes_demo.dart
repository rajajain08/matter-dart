import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF59E0B);
const Color _projectile = Color(0xFF38BDF8);

/// Convex shapes of different kinds colliding: a stack of boxes and
/// trapezoids is bombarded with balls and polygons.
final Demo mixedShapesDemo = Demo(
  slug: 'mixed-shapes',
  name: 'Mixed Shapes',
  description: 'Boxes and trapezoids stacked up, bombarded by balls and polygons',
  category: DemoCategory.shapes,
  icon: Icons.category_rounded,
  accent: _accent,
  sourceFile: 'mixed_shapes_demo.dart',
  hint: 'Tap to drop another shape, drag to throw one',
  uses: ['Bodies.rectangle', 'Bodies.trapezoid', 'Bodies.polygon', 'Bodies.circle'],
  subSteps: 2,
  build: _build,
  onSetup: _setup,
);

const int _rows = 6;
const double _cell = 40;

void _build(Composite world, math.Random rng) {
  final double baseY = WorldDimensions.innerBottom - _cell / 2;

  for (int row = 0; row < _rows; row++) {
    final int count = _rows - row;
    final double y = baseY - row * _cell;
    final double startX = WorldDimensions.centerX - (count - 1) * _cell / 2;
    for (int col = 0; col < count; col++) {
      final double x = startX + col * _cell;
      final bool trapezoid = (row + col) % 3 == 0;
      world.add(
        trapezoid
            ? Bodies.trapezoid(x, y, _cell, _cell, 0.3, BodyOptions(frictionAir: 0.02, render: solid(_accent)))
            : Bodies.rectangle(
              x,
              y,
              _cell - 2,
              _cell - 2,
              BodyOptions(frictionAir: 0.02, render: solid(shade(_accent, 0.45))),
            ),
      );
    }
  }
}

void _setup(DemoContext ctx) {
  int launched = 0;
  // Six projectiles, one after another, each a different shape.
  ctx.every(0.9, delay: 0.3, () {
    if (launched >= 6) return;
    final math.Random rng = ctx.rng;
    final double x = ctx.layout.innerLeft + 30 + rng.nextDouble() * (ctx.layout.innerWidth - 60);
    final double size = 16 + rng.nextDouble() * 10;
    final options = BodyOptions(
      density: 0.003,
      restitution: 0.3,
      frictionAir: 0.01,
      velocity: Vector((ctx.layout.centerX - x) / 40, 9),
      angularVelocity: (rng.nextDouble() - 0.5) * 0.4,
      render: solid(shade(_projectile, rng.nextDouble() * 0.3)),
    );
    ctx.world.add(
      launched.isEven
          ? Bodies.circle(x, ctx.layout.innerTop + 30, size, options)
          : Bodies.polygon(x, ctx.layout.innerTop + 30, 3 + launched, size * 1.2, options),
    );
    launched++;
  });
}
