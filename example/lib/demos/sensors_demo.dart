import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF22D3EE);
const Color _drainColor = Color(0xFFFB7185);
const Color _ballColor = Color(0xFFE2E8F0);
const List<Color> _zoneColors = [_accent, Color(0xFFA78BFA), Color(0xFF34D399), Color(0xFFFBBF24)];

/// Sensors: bodies with `isSensor: true` take part in collision detection
/// but nothing bounces off them. The translucent zones are static sensors:
/// balls fall straight through, `collisionStart` and `collisionEnd` tell each
/// zone who came in and who left. A zone lights up while it is occupied and
/// tints its visitors. The red strip on the floor is a sensor too: whatever
/// touches it is removed, which is how the scene never fills up.
final Demo sensorsDemo = Demo(
  slug: 'sensors',
  name: 'Sensors',
  description: 'Trigger zones that count what passes through without getting in the way',
  category: DemoCategory.collision,
  icon: Icons.sensors_rounded,
  accent: _accent,
  sourceFile: 'sensors_demo.dart',
  hint: 'Tap to drop a ball, or drag one in and out of a zone',
  uses: ['BodyOptions.isSensor', 'Engine.onCollisionStart', 'Engine.onCollisionEnd', 'Pair.other', 'Composite.remove'],
  build: _build,
  onSetup: _setup,
  onTap: (ctx, position) => ctx.world.add(_ball(ctx.rng, position.x, position.y)),
  overlayPainter: _paintOverlay,
);

const Color _steel = Color(0xFF475569);
const String _zoneLabel = 'zone';
const String _drainLabel = 'drain';

Body _ball(math.Random rng, double x, double y) {
  return Bodies.circle(
    x,
    y,
    7 + rng.nextDouble() * 4,
    // The air drag keeps the fall slow enough to follow.
    BodyOptions(restitution: 0.5, friction: 0.02, frictionAir: 0.04, render: solid(_ballColor)),
  );
}

/// A sensor zone and what it has seen.
class _Zone {
  _Zone(this.body, this.color);

  final Body body;
  final Color color;

  /// The bodies overlapping the zone right now.
  final Set<Body> inside = <Body>{};

  /// How many bodies have entered so far.
  int entered = 0;
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final int count = layout.isWide ? 4 : 2;
  final double spacing = layout.innerWidth / count;

  // A sensor can have any shape: boxes in an upper row, hexagons in a lower one.
  for (int i = 0; i < count; i++) {
    final double x = layout.innerLeft + (i + 0.5) * spacing;
    final options = BodyOptions(isStatic: true, isSensor: true, label: _zoneLabel, render: glass(_zoneColors[i]));
    world.add(
      i.isEven
          ? Bodies.rectangle(x, layout.innerTop + 160, spacing * 0.84, 120, options)
          : Bodies.polygon(x, layout.innerTop + 410, 6, math.min(84, spacing * 0.42), options),
    );
  }

  // Solid pegs between the rows knock the balls sideways, so that some visit two zones.
  const double pegSpacing = 64;
  final int pegs = (layout.innerWidth / pegSpacing).floor();
  for (int i = 0; i < pegs; i++) {
    final double x = layout.centerX + (i - (pegs - 1) / 2) * pegSpacing;
    world.add(
      Bodies.circle(x, layout.innerTop + 272, 6, BodyOptions(isStatic: true, restitution: 0.5, render: solid(_steel))),
    );
  }

  world.add(
    Bodies.rectangle(
      layout.centerX,
      layout.innerBottom - 9,
      layout.innerWidth,
      18,
      BodyOptions(isStatic: true, isSensor: true, label: _drainLabel, render: glass(_drainColor, opacity: 0.3)),
    ),
  );
}

void _setup(DemoContext ctx) {
  final zones = <Body, _Zone>{};
  for (final body in ctx.world.bodies) {
    if (body.label == _zoneLabel) zones[body] = _Zone(body, body.render.strokeStyle!);
  }
  final Body drain = ctx.body(_drainLabel)!;
  ctx.data['zones'] = zones.values.toList();
  ctx.data['removed'] = 0;

  void light(_Zone zone) {
    zone.body.render.fillStyle = zone.color.withValues(alpha: zone.inside.isEmpty ? 0.16 : 0.5);
  }

  ctx.engine.onCollisionStart((pairs) {
    for (final pair in pairs) {
      if (pair.involves(drain)) {
        // Fell onto the floor strip: take it out of the world.
        ctx.world.remove(pair.other(drain)!);
        ctx.data['removed'] = (ctx.data['removed']! as int) + 1;
        continue;
      }
      // For a pair with a sensor in it, events fire but nothing is pushed apart.
      final _Zone? zone = zones[pair.bodyA] ?? zones[pair.bodyB];
      if (zone == null) continue;
      final Body visitor = pair.other(zone.body)!;
      if (zone.inside.add(visitor)) zone.entered++;
      visitor.render.fillStyle = shade(zone.color, 0.45);
      light(zone);
    }
  });

  ctx.engine.onCollisionEnd((pairs) {
    for (final pair in pairs) {
      final _Zone? zone = zones[pair.bodyA] ?? zones[pair.bodyB];
      if (zone == null) continue;
      final Body visitor = pair.other(zone.body)!;
      zone.inside.remove(visitor);
      visitor.render.fillStyle = _ballColor;
      light(zone);
    }
  });

  // A steady rain of balls, denser on the wide stage. The scene opens with
  // some already in the air, spaced like the rain that follows (the balls
  // fall about 480 units a second).
  void rain(double y) {
    final double x = ctx.layout.innerLeft + 14 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - 28);
    ctx.world.add(_ball(ctx.rng, x, y));
  }

  final double interval = ctx.layout.isWide ? 0.07 : 0.18;
  for (double y = ctx.layout.innerTop + 14; y < ctx.layout.innerBottom - 60; y += 480 * interval) {
    rain(y);
  }
  ctx.every(interval, () => rain(ctx.layout.innerTop + 14));
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  for (final zone in ctx.data['zones']! as List<_Zone>) {
    final Bounds bounds = zone.body.bounds;
    drawLabel(
      canvas,
      '${zone.inside.length} inside  ·  ${zone.entered} entered',
      Offset(bounds.centre.x, bounds.min.y - 12),
      color: shade(zone.color, 0.3),
    );
  }
  drawLabel(
    canvas,
    '${ctx.data['removed']} removed',
    Offset(ctx.layout.innerRight - 10, ctx.layout.innerBottom - 30),
    color: shade(_drainColor, 0.3),
    anchor: Alignment.centerRight,
  );
}
