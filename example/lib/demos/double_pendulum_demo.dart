import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF22D3EE);

/// A double pendulum: two bobs on two rigid rods, hanging from a pin.
///
/// Each rod is one [Constraint] with full stiffness. Released from high up
/// the motion is chaotic, which the fading trail of the lower bob makes
/// visible. When the pendulum has lost most of its energy it is lifted to a
/// new starting angle.
final Demo doublePendulumDemo = Demo(
  slug: 'double-pendulum',
  name: 'Double Pendulum',
  description: 'Two rigid rods and two bobs trace a path that never repeats',
  category: DemoCategory.constraints,
  icon: Icons.gesture_rounded,
  accent: _accent,
  sourceFile: 'double_pendulum_demo.dart',
  hint: 'Drag a bob and fling it, or tap to restart from a new angle',
  uses: ['Constraint', 'Constraint.stiffness', 'subSteps', 'BodyOptions.frictionAir', 'Body.setPosition'],
  // A rod is enforced by moving its bob back onto the circle it may travel
  // on, which costs a little energy every step: the shorter the step, the
  // less. With 4 sub-steps a release keeps swinging two to three times as
  // long as with one.
  subSteps: 4,
  constraintIterations: 4,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _step,
  overlayPainter: _paintTrail,
  onTap: (ctx, position) => _release(ctx),
);

const double _upperRadius = 16;
const double _lowerRadius = 12;

/// Below this speed (units per step) the lower bob counts as calm: about a
/// third of the speed it reaches when dropped from the very top, which grows
/// with the square root of the height fallen.
double get _calmSpeed => 0.4 * math.sqrt(_reach);

/// How long the pendulum may stay calm before it is released again, in steps.
const int _calmSteps = 150;

Vector get _pivot => Vector(WorldDimensions.centerX, WorldDimensions.centerY);

/// Rod lengths, chosen so that the stretched-out pendulum just clears the walls.
double get _reach => math.min(WorldDimensions.innerWidth, WorldDimensions.innerHeight) / 2 - _lowerRadius - 6;
double get _upperRod => _reach * 0.55;
double get _lowerRod => _reach * 0.45;

void _build(Composite world, math.Random rng) {
  // No air friction: the only losses are the solver's own.
  BodyOptions bob(String label, Color color) {
    return BodyOptions(label: label, frictionAir: 0, density: 0.002, render: solid(color, rim: 0));
  }

  final Vector pivot = _pivot;
  final upper = Bodies.circle(pivot.x, pivot.y + _upperRod, _upperRadius, bob('upper', shade(_accent, -0.35)));
  final lower = Bodies.circle(pivot.x, upper.position.y + _lowerRod, _lowerRadius, bob('lower', _accent));

  world.add([upper, lower]);
  world.add([
    // With no bodyA, pointA is a fixed point in the world: the pin.
    Constraint(pointA: pivot, bodyB: upper, length: _upperRod, stiffness: 1, render: rope(kRopeColor, lineWidth: 3)),
    Constraint(bodyA: upper, bodyB: lower, length: _lowerRod, stiffness: 1, render: rope(kRopeColor, lineWidth: 3)),
  ]);
}

void _setup(DemoContext ctx) {
  ctx.data['trail'] = <Offset>[];
  ctx.data['calm'] = 0;
  _release(ctx);
}

/// Lifts the pendulum to a random angle above the pin and lets it go.
void _release(DemoContext ctx) {
  final Body upper = ctx.body('upper')!;
  final Body lower = ctx.body('lower')!;
  final Vector pivot = _pivot;

  // Angles from straight down. The upper rod starts 100 to 160 degrees up on
  // either side, the lower rod anywhere within a quarter turn of it.
  final double side = ctx.rng.nextBool() ? 1 : -1;
  final double upperAngle = side * (1.75 + ctx.rng.nextDouble() * 1.05);
  final double lowerAngle = upperAngle + (ctx.rng.nextDouble() - 0.5) * math.pi;

  final Vector elbow = Vector(pivot.x + math.sin(upperAngle) * _upperRod, pivot.y + math.cos(upperAngle) * _upperRod);
  upper
    ..setPosition(elbow)
    ..setVelocity(Vector(0, 0));
  lower
    ..setPosition(Vector(elbow.x + math.sin(lowerAngle) * _lowerRod, elbow.y + math.cos(lowerAngle) * _lowerRod))
    ..setVelocity(Vector(0, 0));

  (ctx.data['trail']! as List<Offset>).clear();
  ctx.data['calm'] = 0;
}

void _step(DemoContext ctx, double delta) {
  final Body lower = ctx.body('lower')!;

  final trail = ctx.data['trail']! as List<Offset>;
  trail.add(Offset(lower.position.x, lower.position.y));
  if (trail.length > (ctx.isPreview ? 100 : 240)) trail.removeAt(0);

  // A swinging pendulum is fastest at the bottom of every swing. If the lower
  // bob has not been fast for a while, the swings have become small.
  final bool calm = lower.speed < _calmSpeed && ctx.draggedBody == null;
  final int calmFor = calm ? (ctx.data['calm']! as int) + 1 : 0;
  ctx.data['calm'] = calmFor;
  if (calmFor > _calmSteps) _release(ctx);
}

void _paintTrail(DemoContext ctx, Canvas canvas) {
  final trail = ctx.data['trail']! as List<Offset>;
  final paint =
      Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;

  for (int i = 1; i < trail.length; i++) {
    final double age = i / trail.length; // 0 = oldest point, 1 = newest
    canvas.drawLine(trail[i - 1], trail[i], paint..color = _accent.withValues(alpha: 0.85 * age * age));
  }

  canvas.drawCircle(Offset(_pivot.x, _pivot.y), 5, Paint()..color = kRopeColor);
}
