import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF60A5FA);
const Color _trapezoidColor = Color(0xFFA78BFA);
const Color _ballColor = Color(0xFFFBBF24);

/// A catalogue of the convex factories: `Bodies.polygon` with 3 to 10 sides
/// and `Bodies.trapezoid` with four slopes, each labelled with its call.
///
/// The shapes hang in a grid because they are asleep: a sleeping body is not
/// integrated, so not even gravity moves it until something bumps into it.
/// Balls dropped from above wake whatever they hit, the falling shapes wake
/// the ones below, and the display comes down. Then everything glides home.
final Demo polygonsDemo = Demo(
  slug: 'polygons',
  name: 'Polygon Catalogue',
  description: 'Every regular polygon and trapezoid on display, until a ball knocks them down',
  category: DemoCategory.shapes,
  icon: Icons.hexagon_rounded,
  accent: _accent,
  sourceFile: 'polygons_demo.dart',
  hint: 'Drag a shape off its spot, or tap to drop something on the display',
  uses: ['Bodies.polygon', 'Bodies.trapezoid', 'BodyOptions.isSleeping', 'Sleeping.set', 'enableSleeping'],
  enableSleeping: true,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _glideHome,
  overlayPainter: _paintLabels,
);

const List<double> _slopes = [-0.4, 0.3, 0.6, 1];

/// One place in the catalogue: the body on show, where it belongs and its caption.
class _Slot {
  _Slot(this.body, this.caption)
    : home = body.position.clone(),
      homeAngle = body.angle,
      captionAt = Offset(body.position.x, body.bounds.max.y + 14);

  final Body body;
  final String caption;
  final Vector home;
  final double homeAngle;
  final Offset captionAt;
}

void _build(Composite world, math.Random rng) {
  final int columns = WorldDimensions.isWide ? 6 : 3;
  final int count = 8 + _slopes.length;
  final int rows = (count / columns).ceil();

  // The grid leaves a strip free at the top, where the balls come in.
  final double cellWidth = WorldDimensions.innerWidth / columns;
  final double cellHeight = math.min(180, (WorldDimensions.innerHeight - 60) / rows);
  final double top = WorldDimensions.innerTop + 60 + (WorldDimensions.innerHeight - 60 - rows * cellHeight) / 2;
  final double radius = math.min(cellWidth, cellHeight) * 0.3;
  final List<Color> blues = ramp(shade(_accent, 0.35), shade(_accent, -0.3), 8);

  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + (i % columns + 0.5) * cellWidth;
    final double y = top + (i ~/ columns + 0.5) * cellHeight - 10;
    final bool isPolygon = i < 8;
    final options = BodyOptions(
      label: isPolygon ? 'polygon(${i + 3})' : 'trapezoid(${_slopes[i - 8]})',
      // Asleep from the start: see the note at the top.
      isSleeping: true,
      // Bodies.polygon puts the middle of an edge at angle 0 (pointing right):
      // a quarter turn stands every polygon on a flat side.
      angle: isPolygon ? math.pi / 2 : 0,
      restitution: 0.3,
      friction: 0.4,
      render: solid(isPolygon ? blues[i] : shade(_trapezoidColor, 0.3 - (i - 8) * 0.15)),
    );
    world.add(
      isPolygon
          ? Bodies.polygon(x, y, i + 3, radius, options)
          : Bodies.trapezoid(x, y, 2 * radius, 1.6 * radius, _slopes[i - 8], options),
    );
  }
}

void _setup(DemoContext ctx) {
  final List<_Slot> slots = [
    for (final body in ctx.world.bodies)
      if (!body.isStatic) _Slot(body, body.label),
  ];
  final Set<double> columns = {for (final slot in slots) slot.home.x};
  final balls = <Body>[];
  ctx.data['slots'] = slots;
  ctx.data['homing'] = false;

  ctx.every(9, delay: 1.5, () {
    // Knock the display down: a ball above every other column, a little off
    // centre so that it glances off sideways.
    final List<double> targets = columns.toList()..shuffle(ctx.rng);
    for (int i = 0; i < (targets.length + 1) ~/ 2; i++) {
      ctx.after(i * 0.4, () {
        final double x = targets[i] + (ctx.rng.nextBool() ? 14 : -14);
        final ball = Bodies.circle(
          x,
          ctx.layout.innerTop + 18,
          15,
          BodyOptions(density: 0.003, restitution: 0.4, velocity: Vector(0, 6), render: solid(_ballColor)),
        );
        balls.add(ball);
        ctx.world.add(ball);
      });
    }

    // Tidy up: the balls go, and every shape that left its spot flies back,
    // passing through the others (a mask of 0 collides with nothing).
    ctx.after(4.5, () {
      balls.forEach(ctx.world.remove);
      balls.clear();
      for (final slot in slots) {
        slot.body.collisionFilter.mask = 0;
        // A shape that was never touched is still asleep in its place: leave it be.
        if (Vector.distance(slot.body.position, slot.home) > 1) Sleeping.set(slot.body, false);
      }
      ctx.data['homing'] = true;
    });

    // Back on display: exactly in place, colliding again, and asleep.
    ctx.after(7, () {
      ctx.data['homing'] = false;
      for (final slot in slots) {
        slot.body
          ..setPosition(slot.home)
          ..setAngle(slot.homeAngle)
          ..setVelocity(Vector(0, 0))
          ..setAngularVelocity(0);
        slot.body.collisionFilter.mask = 0xFFFFFFFF;
        Sleeping.set(slot.body, true);
      }
    });
  });
}

/// While tidying up, steers every shape towards its spot and its upright angle.
void _glideHome(DemoContext ctx, double delta) {
  if (ctx.data['homing'] != true) return;
  for (final slot in ctx.data['slots']! as List<_Slot>) {
    final Body body = slot.body;
    if (body.isSleeping || identical(body, ctx.draggedBody)) continue;
    // The shortest way round, whatever number of turns the body has made.
    final double turn = math.atan2(math.sin(slot.homeAngle - body.angle), math.cos(slot.homeAngle - body.angle));
    body
      ..setVelocity((slot.home - body.position) * 0.1)
      ..setAngularVelocity(turn * 0.1);
  }
}

void _paintLabels(DemoContext ctx, Canvas canvas) {
  for (final slot in ctx.data['slots']! as List<_Slot>) {
    // A caption fades out while its shape is away.
    final double away = Vector.distance(slot.body.position, slot.home);
    final double opacity = 0.75 * (1 - away / 50).clamp(0.0, 1.0);
    if (opacity == 0) continue;
    drawLabel(canvas, slot.caption, slot.captionAt, color: Colors.white.withValues(alpha: opacity), fontSize: 10.5);
  }
}
