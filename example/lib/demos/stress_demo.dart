import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF10B981);

/// Load test: boxes rain in until there are hundreds of them. Sleeping is
/// on, so the settled part of the pile costs almost nothing: watch the step
/// time in the stats stay flat while the count climbs.
final Demo stressDemo = Demo(
  slug: 'stress',
  name: 'Stress Test',
  description: 'Hundreds of boxes rain in while sleeping keeps the step time flat',
  category: DemoCategory.performance,
  icon: Icons.bolt_rounded,
  accent: _accent,
  sourceFile: 'stress_demo.dart',
  hint: 'Tap to drop ten more boxes',
  uses: ['enableSleeping', 'Sleeping', 'engine.timing.lastElapsed', 'Composite.add'],
  enableSleeping: true,
  previewSeconds: 6,
  build: _build,
  onSetup: _setup,
  onTap: _dropTen,
  overlayPainter: _paintCount,
);

const String _label = 'box';

void _build(Composite world, math.Random rng) {
  final int count = WorldDimensions.scaledBodyCount(40, max: 80);
  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + 20 + rng.nextDouble() * (WorldDimensions.innerWidth - 40);
    final double y = WorldDimensions.innerTop + 20 + rng.nextDouble() * (WorldDimensions.innerHeight - 60);
    world.add(_box(rng, x, y));
  }
}

Body _box(math.Random rng, double x, double y) {
  final double size = 14.0 + rng.nextDouble() * 14;
  return Bodies.rectangle(
    x,
    y,
    size,
    size,
    BodyOptions(
      label: _label,
      friction: 0.05,
      frictionAir: 0.001,
      restitution: 0.1,
      slop: 0.01,
      angle: rng.nextDouble() * math.pi,
      render: solid(shade(_accent, rng.nextDouble() * 0.7 - 0.3)),
    ),
  );
}

int _target(DemoContext ctx) => ctx.isPreview ? 150 : ctx.layout.scaledBodyCount(260, max: 520);

int _boxCount(DemoContext ctx) => ctx.world.bodies.where((body) => body.label == _label).length;

void _setup(DemoContext ctx) {
  // Two more boxes every few frames until the target is reached.
  ctx.every(0.08, () {
    if (_boxCount(ctx) >= _target(ctx)) return;
    for (int i = 0; i < 2; i++) {
      final double x = ctx.layout.innerLeft + 20 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - 40);
      ctx.world.add(_box(ctx.rng, x, ctx.layout.innerTop + 20));
    }
  });
}

void _dropTen(DemoContext ctx, Vector position) {
  for (int i = 0; i < 10; i++) {
    final double x = (position.x + (ctx.rng.nextDouble() - 0.5) * 90).clamp(
      ctx.layout.innerLeft + 16,
      ctx.layout.innerRight - 16,
    );
    ctx.world.add(_box(ctx.rng, x, ctx.layout.innerTop + 20 + ctx.rng.nextDouble() * 30));
  }
}

void _paintCount(DemoContext ctx, Canvas canvas) {
  final List<Body> boxes = ctx.world.bodies.where((body) => body.label == _label).toList();
  final int asleep = boxes.where((body) => body.isSleeping).length;
  drawLabel(
    canvas,
    '${boxes.length} boxes · $asleep asleep',
    Offset(ctx.layout.centerX, ctx.layout.innerBottom + 15),
    color: shade(_accent, 0.35),
    fontSize: 12,
  );
}
