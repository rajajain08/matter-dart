import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF97316);

/// An explosion is one `Forces.explosion` call: a kick to every body near a point,
/// pushing it away. A blast goes off somewhere in the pile every couple of
/// seconds. With sleeping on, the settled pile costs nothing in between, and
/// each blast wakes just the bodies it reaches.
final Demo explosionsDemo = Demo(
  slug: 'explosions',
  name: 'Explosions',
  description: 'Blasts throw a pile of boxes and balls into the air',
  category: DemoCategory.forces,
  icon: Icons.flare_rounded,
  accent: _accent,
  sourceFile: 'explosions_demo.dart',
  hint: 'Tap anywhere to set off a blast',
  uses: ['Forces.explosion', 'enableSleeping', 'Sleeping', 'Composite.allBodies'],
  enableSleeping: true,
  build: _build,
  onSetup: _setup,
  onTap: _detonate,
  overlayPainter: _paintRings,
);

/// How far a blast reaches, in world units.
const double _blastRadius = 170;

/// Seconds the ring of a blast stays visible.
const double _ringSeconds = 0.55;

void _build(Composite world, math.Random rng) {
  final int count = WorldDimensions.scaledBodyCount(84, max: 150);
  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + 20 + rng.nextDouble() * (WorldDimensions.innerWidth - 40);
    final double y = WorldDimensions.innerBottom - 20 - rng.nextDouble() * 260;
    final double size = 9 + rng.nextDouble() * 5;
    final options = BodyOptions(
      // Light and a little bouncy, so a blast sends them flying.
      density: 0.0006,
      restitution: 0.3,
      friction: 0.3,
      angle: rng.nextDouble() * math.pi,
      render: solid(shade(_accent, rng.nextDouble() * 0.75 - 0.3)),
    );
    world.add(i.isEven ? Bodies.rectangle(x, y, size * 2, size * 2, options) : Bodies.circle(x, y, size, options));
  }
}

void _setup(DemoContext ctx) {
  ctx.data['rings'] = <({Vector centre, double at})>[];

  // A blast somewhere inside the pile, which lies on the floor.
  ctx.every(2.2, delay: 1, () {
    final double x = ctx.layout.innerLeft + 40 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - 80);
    _detonate(ctx, Vector(x, ctx.layout.innerBottom - 10 - ctx.rng.nextDouble() * 40));
  });
}

void _detonate(DemoContext ctx, Vector centre) {
  // Wakes each body in range and throws it away from the centre, harder the closer it is: at the centre a body
  // gains 24 units per step.
  Forces.explosion(ctx.world.allBodies(), centre, radius: _blastRadius, speed: 24);

  final rings = ctx.data['rings']! as List<({Vector centre, double at})>;
  rings.removeWhere((ring) => ctx.elapsed - ring.at > _ringSeconds);
  rings.add((centre: centre, at: ctx.elapsed));
}

void _paintRings(DemoContext ctx, Canvas canvas) {
  final rings = ctx.data['rings']! as List<({Vector centre, double at})>;
  for (final ring in rings) {
    final double t = (ctx.elapsed - ring.at) / _ringSeconds;
    if (t >= 1) continue;

    // The ring races outwards and fades; a short flash fills it at first.
    final Offset centre = Offset(ring.centre.x, ring.centre.y);
    final double radius = _blastRadius * Curves.easeOutCubic.transform(t);
    final double fade = 1 - t;
    canvas.drawCircle(centre, radius, Paint()..color = shade(_accent, 0.5).withValues(alpha: 0.28 * fade * fade));
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + 4 * fade
        ..color = shade(_accent, 0.6).withValues(alpha: fade),
    );
  }
}
