import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF93C5FD);

/// Many circles in constant motion: they pour down a zigzag of tilted
/// shelves, drop out of the bottom and come back in at the top. Circles are
/// the cheapest shape to collide, and two sub-steps keep the dense stream
/// from squeezing through itself.
final Demo avalancheDemo = Demo(
  slug: 'avalanche',
  name: 'Avalanche',
  description: 'Hundreds of circles cascade down tilted shelves, round and round',
  category: DemoCategory.performance,
  icon: Icons.landscape_rounded,
  accent: _accent,
  sourceFile: 'avalanche_demo.dart',
  hint: 'Tap to blow a hole in the stream. Drag a ball to throw it',
  uses: ['Bodies.circle', 'subSteps', 'Body.setPosition', 'engine.timing.lastElapsed'],
  subSteps: 2,
  // No floor: balls leave through the bottom and are put back at the top.
  walls: false,
  openWorld: true,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _recycle,
  onTap: _scatter,
  overlayPainter: _paintCount,
);

const String _label = 'ball';
const Color _shelfColor = Color(0xFF3B4660);

/// Where balls enter: a band above the high end of the top shelf.
Vector _entry(math.Random rng) {
  return Vector(
    WorldDimensions.innerLeft + 20 + rng.nextDouble() * WorldDimensions.innerWidth * 0.3,
    WorldDimensions.innerTop + 14 + rng.nextDouble() * 50,
  );
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;

  // Side walls and a ceiling in the style of the usual enclosure, thick
  // enough that nothing can be thrown through them.
  const double thick = 240;
  world.add(<Body>[
    Bodies.rectangle(layout.innerLeft - thick / 2, layout.height / 2, thick, layout.height + 400, Walls.scenery()),
    Bodies.rectangle(layout.innerRight + thick / 2, layout.height / 2, thick, layout.height + 400, Walls.scenery()),
    Bodies.rectangle(layout.centerX, layout.innerTop - thick / 2, layout.width + 400, thick, Walls.scenery()),
  ]);

  // A zigzag of shelves, each starting at a side wall and sloping down
  // towards a gap at the other side.
  final int shelves = layout.isWide ? 3 : 4;
  final double length = layout.innerWidth * 0.76;
  final double slope = layout.isWide ? 0.16 : 0.3;
  for (int i = 0; i < shelves; i++) {
    final bool fromLeft = i.isEven;
    final double x = fromLeft ? layout.innerLeft + length / 2 - 6 : layout.innerRight - length / 2 + 6;
    final double y = layout.innerTop + 125 + i * (layout.height - layout.innerTop - 260) / (shelves - 1);
    final double angle = fromLeft ? slope : -slope;
    world.add(
      Bodies.rectangle(
        x,
        y,
        length,
        10,
        BodyOptions(isStatic: true, angle: angle, friction: 0.05, render: solid(_shelfColor, rim: 0)),
      ),
    );

    // A few balls already rolling down every shelf, so the scene opens in motion.
    for (int j = 0; j < 14; j++) {
      final double along = (rng.nextDouble() - 0.5) * (length - 40);
      final double above = 20 + rng.nextDouble() * 30;
      world.add(_ball(rng, Vector(x + math.cos(angle) * along, y + math.sin(angle) * along - above)));
    }
  }
}

Body _ball(math.Random rng, Vector at) {
  return Bodies.circle(
    at.x,
    at.y,
    // Mostly small, a few large.
    5 + rng.nextDouble() * rng.nextDouble() * 9,
    BodyOptions(
      label: _label,
      friction: 0.02,
      restitution: 0.25,
      frictionAir: 0.002,
      render: solid(shade(_accent, rng.nextDouble() * 0.9 - 0.45)),
    ),
  );
}

void _setup(DemoContext ctx) {
  ctx.data['stepMs'] = 0.0;

  // A card preview makes do with fewer.
  final int count = ctx.isPreview ? 150 : ctx.layout.scaledBodyCount(130, max: 320);

  // Let the rest in a few at a time, so they do not arrive in one lump.
  int balls = ctx.world.bodies.where((body) => body.label == _label).length;
  ctx.every(0.05, () {
    for (int i = 0; i < 3 && balls < count; i++, balls++) {
      ctx.world.add(_ball(ctx.rng, _entry(ctx.rng)));
    }
  });
}

void _recycle(DemoContext ctx, double delta) {
  for (final body in ctx.world.bodies) {
    if (body.label == _label && body.position.y > ctx.height + 30) {
      // Moving a body does not change its velocity: reset that as well.
      body
        ..setPosition(_entry(ctx.rng))
        ..setVelocity(Vector(0, 0));
    }
  }

  // The time the last engine update took, smoothed so the read-out is steady.
  final double smoothed = ctx.data['stepMs']! as double;
  ctx.data['stepMs'] = smoothed + (ctx.engine.timing.lastElapsed - smoothed) * 0.05;
}

void _scatter(DemoContext ctx, Vector position) {
  Forces.explosion(ctx.world.bodies, position, radius: 130, speed: 11);
}

void _paintCount(DemoContext ctx, Canvas canvas) {
  final int balls = ctx.world.bodies.where((body) => body.label == _label).length;
  final double stepMs = ctx.data['stepMs']! as double;
  final Offset centre = Offset(ctx.layout.centerX, ctx.layout.innerBottom + 15);

  // On a plate, because the stream passes behind it.
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromCenter(center: centre, width: 190, height: 24), const Radius.circular(12)),
    Paint()..color = kStageColor.withValues(alpha: 0.8),
  );
  drawLabel(
    canvas,
    '$balls circles · step ${stepMs.toStringAsFixed(2)} ms',
    centre,
    color: shade(_accent, 0.2),
    fontSize: 12,
  );
}
