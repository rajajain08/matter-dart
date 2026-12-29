import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF06B6D4);

/// Every body factory in one pot: circles, rectangles, regular polygons and
/// trapezoids, coloured by kind, with something popping every few seconds.
final Demo mixedSoupDemo = Demo(
  slug: 'mixed-soup',
  name: 'Mixed Soup',
  description: 'Circles, boxes, polygons and trapezoids tumbling together',
  category: DemoCategory.shapes,
  icon: Icons.bubble_chart_rounded,
  accent: _accent,
  sourceFile: 'mixed_soup_demo.dart',
  hint: 'Tap to add a shape, drag to stir',
  uses: ['Bodies.circle', 'Bodies.rectangle', 'Bodies.polygon', 'Bodies.trapezoid', 'Forces.explosion'],
  build: _build,
  onSetup: _setup,
);

// One colour per kind of shape.
const Color _circleColor = Color(0xFF22D3EE);
const Color _boxColor = Color(0xFF818CF8);
const Color _polygonColor = Color(0xFF34D399);
const Color _trapezoidColor = Color(0xFFFBBF24);

void _build(Composite world, math.Random rng) {
  final int count = WorldDimensions.scaledBodyCount(40, max: 90);
  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + 25 + rng.nextDouble() * (WorldDimensions.innerWidth - 50);
    final double y = WorldDimensions.innerTop + 25 + rng.nextDouble() * (WorldDimensions.innerHeight - 110);
    final double s = 12.0 + rng.nextDouble() * 18;

    BodyOptions options(Color color) {
      return BodyOptions(
        restitution: 0.4 + rng.nextDouble() * 0.3,
        friction: 0.1,
        frictionAir: 0.005,
        density: 0.0015,
        velocity: Vector((rng.nextDouble() - 0.5) * 4, rng.nextDouble() * 2),
        angularVelocity: (rng.nextDouble() - 0.5) * 0.3,
        render: solid(shade(color, rng.nextDouble() * 0.25 - 0.1)),
      );
    }

    world.add(switch (rng.nextInt(4)) {
      0 => Bodies.circle(x, y, s, options(_circleColor)),
      1 => Bodies.rectangle(x, y, s * 1.6, s, options(_boxColor)),
      2 => Bodies.polygon(x, y, 3 + rng.nextInt(5), s, options(_polygonColor)),
      _ => Bodies.trapezoid(x, y, s * 1.6, s, 0.3 + rng.nextDouble() * 0.3, options(_trapezoidColor)),
    });
  }
}

void _setup(DemoContext ctx) {
  // Keep the soup simmering: now and then something underneath pops.
  ctx.every(3, () {
    final double x = ctx.layout.innerLeft + ctx.rng.nextDouble() * ctx.layout.innerWidth;
    Forces.explosion(ctx.world.allBodies(), Vector(x, ctx.layout.innerBottom), radius: 170, speed: 13);
  });
}
