import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF34D399);

/// Sleeping: with `enableSleeping` a body that has stopped moving is put to
/// sleep and skipped by the solver until something disturbs it. Awake bodies
/// are bright here and sleeping ones dark, so you can watch a pile nod off
/// and a heavy ball wake up just the part it hits.
final Demo sleepingDemo = Demo(
  slug: 'sleeping',
  name: 'Sleeping',
  description: 'A pile of hundreds falls asleep; a heavy ball wakes only what it hits',
  category: DemoCategory.performance,
  icon: Icons.bedtime_rounded,
  accent: _accent,
  sourceFile: 'sleeping_demo.dart',
  hint: 'Tap to drop a heavy ball. Bright bodies are awake, dark ones asleep',
  uses: ['enableSleeping', 'Body.isSleeping', 'engine.timing.lastElapsed', 'BodyOptions.density'],
  enableSleeping: true,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _dropBallAt,
  overlayPainter: _paintStats,
);

const String _label = 'grain';
const String _ballLabel = 'ball';

final BodyRenderOptions _awake = solid(shade(_accent, 0.1));
final BodyRenderOptions _asleep = solid(shade(_accent, -0.62), rim: 0);

Body _grain(math.Random rng, double x, double y) {
  final double size = 6 + rng.nextDouble() * 3;
  final options = BodyOptions(label: _label, friction: 0.4, restitution: 0.1, render: _awake);
  return rng.nextBool() ? Bodies.circle(x, y, size, options) : Bodies.rectangle(x, y, size * 2, size * 2, options);
}

/// A random place to pour at: anywhere on a phone, the middle half of a wide
/// screen, where the grains then heap up instead of spreading thin.
double _pourX(math.Random rng) {
  final double reach = math.min(WorldDimensions.innerWidth / 2 - 20, 230);
  return WorldDimensions.centerX + (rng.nextDouble() * 2 - 1) * reach;
}

void _build(Composite world, math.Random rng) {
  // A first layer that is already settling; the rest pours in (see _setup).
  final int count = WorldDimensions.scaledBodyCount(40, max: 100);
  for (int i = 0; i < count; i++) {
    world.add(_grain(rng, _pourX(rng), WorldDimensions.innerBottom - 20 - rng.nextDouble() * 160));
  }
}

void _setup(DemoContext ctx) {
  ctx.data['stepMs'] = 0.0;

  // A card preview makes do with a smaller pile.
  final int target = ctx.isPreview ? 240 : ctx.layout.scaledBodyCount(260, max: 520);
  int grains = ctx.world.bodies.where((body) => body.label == _label).length;

  ctx.every(0.05, () {
    for (int i = 0; i < 3 && grains < target; i++, grains++) {
      ctx.world.add(_grain(ctx.rng, _pourX(ctx.rng), ctx.layout.innerTop + 20));
    }
  });
  ctx.every(4.5, delay: 3.5, () => _dropBallAt(ctx, Vector(_pourX(ctx.rng), 0)));
}

/// Drops a ball about as heavy as two hundred grains above [position]. The
/// previous ball goes: removing a body wakes whatever was resting on it.
void _dropBallAt(DemoContext ctx, Vector position) {
  final Body? old = ctx.body(_ballLabel);
  if (old != null) ctx.world.remove(old);

  final double x = position.x.clamp(ctx.layout.innerLeft + 30, ctx.layout.innerRight - 30);
  ctx.world.add(
    Bodies.circle(
      x,
      ctx.layout.innerTop + 30,
      24,
      BodyOptions(label: _ballLabel, density: 0.02, restitution: 0.2, render: solid(const Color(0xFFF8FAFC))),
    ),
  );
}

void _update(DemoContext ctx, double delta) {
  // Show each grain's state: swap between two shared styles.
  for (final body in ctx.world.bodies) {
    if (body.label == _label) body.render = body.isSleeping ? _asleep : _awake;
  }

  // The time the last engine update took, smoothed so the read-out is steady.
  final double smoothed = ctx.data['stepMs']! as double;
  ctx.data['stepMs'] = smoothed + (ctx.engine.timing.lastElapsed - smoothed) * 0.05;
}

void _paintStats(DemoContext ctx, Canvas canvas) {
  final List<Body> grains = ctx.world.bodies.where((body) => body.label == _label).toList();
  final int asleep = grains.where((body) => body.isSleeping).length;
  final double stepMs = ctx.data['stepMs']! as double;
  drawLabel(
    canvas,
    '${grains.length - asleep} awake · $asleep asleep · step ${stepMs.toStringAsFixed(2)} ms',
    Offset(ctx.layout.centerX, ctx.layout.innerBottom + 15),
    color: shade(_accent, 0.35),
    fontSize: 12,
  );
}
