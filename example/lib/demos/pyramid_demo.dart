import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF06B6D4);

/// Friction and stacking: a ten-row pyramid stands on its own, until a
/// cannonball arrives.
final Demo pyramidDemo = Demo(
  slug: 'pyramid',
  name: 'Pyramid',
  description: 'A 10-row stack held together by friction, then hit by a cannonball',
  category: DemoCategory.basics,
  icon: Icons.change_history_rounded,
  accent: _accent,
  sourceFile: 'pyramid_demo.dart',
  hint: 'Drag a box out from the bottom, or tap to drop more',
  uses: ['Bodies.rectangle', 'friction', 'frictionStatic', 'subSteps'],
  // Three sub-steps per update keep a tall stack from sinking into itself.
  subSteps: 3,
  build: _build,
  onSetup: _setup,
);

const int _rows = 10;
const double _cell = 30;

void _build(Composite world, math.Random rng) {
  final double baseY = WorldDimensions.innerBottom - _cell / 2;
  final List<Color> rowColors = ramp(shade(_accent, -0.35), shade(_accent, 0.45), _rows);

  for (int row = 0; row < _rows; row++) {
    final int count = _rows - row;
    final double y = baseY - row * _cell;
    final double startX = WorldDimensions.centerX - (count - 1) * _cell / 2;
    for (int col = 0; col < count; col++) {
      world.add(
        Bodies.rectangle(
          startX + col * _cell,
          y,
          _cell,
          _cell,
          BodyOptions(friction: 0.8, frictionStatic: 1.0, frictionAir: 0.02, render: solid(rowColors[row])),
        ),
      );
    }
  }
}

void _setup(DemoContext ctx) {
  // Give the viewer a moment to see the pyramid stand, then fire a heavy
  // ball into its flank from the left.
  ctx.after(1.6, () {
    final double baseLeft = ctx.layout.centerX - _rows * _cell / 2;
    ctx.world.add(
      Bodies.circle(
        math.max(ctx.layout.innerLeft + 26, baseLeft - 110),
        ctx.layout.innerBottom - 110,
        20,
        BodyOptions(
          label: 'cannonball',
          density: 0.03, // 30 times denser than a box
          restitution: 0.2,
          velocity: Vector(18, -2),
          render: solid(const Color(0xFFF59E0B)),
        ),
      ),
    );
  });
}
