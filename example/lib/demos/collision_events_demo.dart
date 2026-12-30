import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF818CF8);
const Color _flash = Color(0xFFFFFFFF);
const Color _ringColor = Color(0xFFFDE68A);

/// Collision events: `Engine.onCollisionStart` is called with every pair of
/// bodies that began touching during the step. Here each new contact flashes
/// the two bodies and leaves a ring at the contact point. The ring's size is
/// the impact speed: the relative velocity of the two bodies measured along
/// the collision normal.
final Demo collisionEventsDemo = Demo(
  slug: 'collision-events',
  name: 'Collision Events',
  description: 'Every new contact flashes the bodies and marks the spot, sized by impact speed',
  category: DemoCategory.collision,
  icon: Icons.flare_rounded,
  accent: _accent,
  sourceFile: 'collision_events_demo.dart',
  hint: 'Tap to shove everything away from that point, or throw a body at the others',
  uses: ['Engine.onCollisionStart', 'Pair', 'Collision.normal', 'Collision.supports', 'Body.velocity', 'Body.setSpeed'],
  // A weightless box: nothing settles, so the collisions never stop.
  gravity: EngineGravityOptions(x: 0, y: 0),
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: (ctx, position) => Forces.explosion(ctx.world.allBodies(), position, radius: 220, speed: 14),
  overlayPainter: _paintOverlay,
);

/// The speed the bodies drift at, in world units per step.
const double _cruise = 3.5;

/// How long a flash and a ring last, in seconds.
const double _flashTime = 0.35;
const double _ringTime = 0.55;

/// A mark left where two bodies met.
class _Ring {
  _Ring(this.centre, this.impact, this.born);

  final Offset centre;

  /// Closing speed along the collision normal, in world units per step.
  final double impact;

  /// When the collision happened, in seconds of simulated time.
  final double born;
}

/// What the scene remembers between steps.
class _State {
  /// The moving bodies, with the colour each one returns to after a flash.
  final Map<Body, Color> colors = <Body, Color>{};

  /// How much of its flash each recently hit body still shows, from 1 to 0.
  final Map<Body, double> flashes = <Body, double>{};
  final List<_Ring> rings = <_Ring>[];
  int collisions = 0;
}

_State _stateOf(DemoContext ctx) => ctx.data['state']! as _State;

void _build(Composite world, math.Random rng) {
  final int columns = WorldDimensions.isWide ? 6 : 3;
  final int rows = WorldDimensions.isWide ? 3 : 4;
  final double cellWidth = WorldDimensions.innerWidth / columns;
  final double cellHeight = WorldDimensions.innerHeight / rows;

  for (int i = 0; i < columns * rows; i++) {
    // One body per grid cell, shaken about a little, keeps them apart at the start.
    final double x = WorldDimensions.innerLeft + (i % columns + 0.5) * cellWidth + (rng.nextDouble() - 0.5) * 44;
    final double y = WorldDimensions.innerTop + (i ~/ columns + 0.5) * cellHeight + (rng.nextDouble() - 0.5) * 44;
    final double size = 17 + rng.nextDouble() * 9;
    final options = BodyOptions(
      // Perfectly bouncy and slippery, with no air drag: nothing slows down by itself.
      restitution: 1,
      friction: 0,
      frictionAir: 0,
      angle: rng.nextDouble() * math.pi,
      velocity: Vector(0, _cruise).rotate(rng.nextDouble() * 2 * math.pi),
      angularVelocity: (rng.nextDouble() - 0.5) * 0.08,
      render: solid(shade(_accent, rng.nextDouble() * 0.5 - 0.3)),
    );
    world.add(switch (i % 3) {
      0 => Bodies.circle(x, y, size, options),
      1 => Bodies.rectangle(x, y, size * 1.8, size * 1.8, options),
      _ => Bodies.polygon(x, y, 3 + i % 4, size * 1.15, options),
    });
  }
}

void _setup(DemoContext ctx) {
  final state = _State();
  ctx.data['state'] = state;
  for (final body in ctx.world.bodies) {
    if (!body.isStatic) state.colors[body] = body.render.fillStyle!;
  }

  ctx.engine.onCollisionStart((pairs) {
    for (final pair in pairs) {
      final Collision hit = pair.collision;
      final Body a = pair.parentA;
      final Body b = pair.parentB;

      // The event fires before the solver pushes the bodies apart, so their
      // velocities are still the ones they arrived with. The part of the
      // relative velocity that lies along the normal is the impact speed.
      final double impact = Vector.dot(a.velocity - b.velocity, hit.normal!).abs();
      final Vector contact = hit.supports.first;

      state.collisions++;
      state.rings.add(_Ring(Offset(contact.x, contact.y), impact, ctx.elapsed));
      if (state.colors.containsKey(a)) state.flashes[a] = 1;
      if (state.colors.containsKey(b)) state.flashes[b] = 1;
    }
  });
}

void _update(DemoContext ctx, double delta) {
  final _State state = _stateOf(ctx);

  // Fade every flash back to the body's own colour.
  state.flashes.updateAll((body, amount) => amount - delta / 1000 / _flashTime);
  state.flashes.forEach((body, amount) {
    body.render.fillStyle = Color.lerp(state.colors[body], _flash, amount.clamp(0.0, 1.0));
  });
  state.flashes.removeWhere((body, amount) => amount <= 0);
  state.rings.removeWhere((ring) => ctx.elapsed - ring.born > _ringTime);

  // Slow, grazing contacts are resolved without bounce, so a little energy
  // leaks away with each one. Nudge every body back towards cruising speed.
  for (final body in state.colors.keys) {
    if (identical(body, ctx.draggedBody)) continue;
    if (body.speed < _cruise) {
      body.setSpeed(body.speed + 0.03);
    } else if (body.speed > 2 * _cruise) {
      body.setSpeed(body.speed * 0.98);
    }
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final _State state = _stateOf(ctx);
  final paint =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

  for (final ring in state.rings) {
    final double age = ((ctx.elapsed - ring.born) / _ringTime).clamp(0.0, 1.0);
    // A harder hit makes a ring that grows larger.
    final double radius = 4 + (6 + ring.impact * 7) * Curves.easeOut.transform(age);
    canvas.drawCircle(ring.centre, radius, paint..color = _ringColor.withValues(alpha: 0.9 * (1 - age)));
  }

  drawLabel(
    canvas,
    '${state.collisions} collisions',
    Offset(ctx.layout.innerLeft + 12, ctx.layout.innerTop + 16),
    fontSize: 12,
    anchor: Alignment.centerLeft,
  );
}
