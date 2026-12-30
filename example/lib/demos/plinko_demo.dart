import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF10B981);

/// Circle against circle: balls bounce down through a grid of static pegs.
/// Each peg knocks a ball left or right at random, so the bins underneath
/// fill up as a bell curve.
final Demo plinkoDemo = Demo(
  slug: 'plinko',
  name: 'Plinko',
  description: 'Balls bounce through a grid of pegs and pile up as a bell curve',
  category: DemoCategory.collision,
  icon: Icons.grain_rounded,
  accent: _accent,
  sourceFile: 'plinko_demo.dart',
  hint: 'Tap above the pegs to drop a ball there',
  uses: ['Bodies.circle', 'isStatic', 'restitution', 'frictionAir', 'Composite.remove'],
  build: _build,
  onSetup: _setup,
  onTap: _dropAt,
);

// The pegs sit close enough together that a falling ball cannot slip between
// two rows without touching one: at every row it is knocked left or right.
const int _rows = 10;
const double _spacing = 26;
const double _rowHeight = 26;
const double _pegRadius = 4;
const double _ballRadius = 6.5;
const double _binHeight = 180;
const int _ballsPerChute = 46;
const String _ballLabel = 'ball';

/// Where balls are released: one chute on a phone, three side by side on a
/// wide screen, each growing its own bell curve.
List<double> _chutes(WorldLayout layout) {
  if (!layout.isWide) return <double>[layout.centerX];
  return <double>[
    for (final offset in const [-0.3, 0.0, 0.3]) layout.centerX + offset * layout.innerWidth,
  ];
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final int columns = (layout.innerWidth / _spacing).floor();
  final double left = layout.centerX - columns * _spacing / 2;
  final double top = layout.innerTop + 110;
  final peg = BodyOptions(
    isStatic: true,
    restitution: 0.3,
    friction: 0,
    render: solid(const Color(0xFF64748B), rim: 0),
  );

  // Staggered pegs: odd rows sit between the pegs of even rows.
  for (int row = 0; row < _rows; row++) {
    final int count = row.isOdd ? columns - 1 : columns;
    final double rowLeft = left + _spacing * (row.isOdd ? 1.0 : 0.5);
    for (int i = 0; i < count; i++) {
      world.add(Bodies.circle(rowLeft + i * _spacing, top + row * _rowHeight, _pegRadius, peg));
    }
  }

  // One bin under every gap of the last row collects the balls in single file.
  for (int i = 1; i < columns; i++) {
    world.add(
      Bodies.rectangle(
        left + i * _spacing,
        layout.innerBottom - _binHeight / 2,
        3,
        _binHeight,
        Walls.scenery(friction: 0),
      ),
    );
  }

  // A few balls already on their way down, so the scene opens in motion.
  for (final x in _chutes(layout)) {
    for (int i = 0; i < 4; i++) {
      world.add(_ball(rng, x, layout.innerTop + 14 + i * 22.0));
    }
  }
}

Body _ball(math.Random rng, double x, double y) {
  return Bodies.circle(
    x + (rng.nextDouble() - 0.5) * 6,
    y,
    _ballRadius,
    BodyOptions(
      label: _ballLabel,
      restitution: 0.3,
      friction: 0.001,
      frictionAir: 0.02,
      density: 0.002,
      slop: 0.02,
      render: solid(shade(_accent, rng.nextDouble() * 0.5 - 0.1)),
    ),
  );
}

void _setup(DemoContext ctx) {
  // A steady drip from every chute.
  ctx.every(0.27, () {
    for (final x in _chutes(ctx.layout)) {
      _drop(ctx, x);
    }
  });
}

void _dropAt(DemoContext ctx, Vector position) => _drop(ctx, position.x);

/// Releases a ball at the top; once the bins are full the oldest ball makes room.
void _drop(DemoContext ctx, double x) {
  final int capacity = _ballsPerChute * _chutes(ctx.layout).length;
  final List<Body> balls = [
    for (final body in ctx.world.bodies)
      if (body.label == _ballLabel) body,
  ];
  if (balls.length >= capacity) ctx.world.remove(balls.first);

  final double clampedX = x.clamp(ctx.layout.innerLeft + 12, ctx.layout.innerRight - 12);
  ctx.world.add(_ball(ctx.rng, clampedX, ctx.layout.innerTop + 14));
}
