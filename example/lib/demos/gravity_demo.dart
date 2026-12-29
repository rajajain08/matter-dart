import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF38BDF8);

/// Gravity is a plain vector on the engine that can be changed at any time.
/// Here it turns through a full circle every twelve seconds, so the pile
/// sloshes from wall to wall; the arrow shows where "down" currently is.
final Demo gravityDemo = Demo(
  slug: 'gravity',
  name: 'Gravity',
  description: 'The direction of gravity turns full circle and the pile sloshes after it',
  category: DemoCategory.forces,
  icon: Icons.explore_rounded,
  accent: _accent,
  sourceFile: 'gravity_demo.dart',
  hint: 'Tap to switch gravity off and back on',
  uses: ['engine.gravity', 'EngineGravityOptions'],
  // One full turn per card preview.
  previewSeconds: _period,
  build: _build,
  onBeforeUpdate: _turnGravity,
  onTap: _toggleGravity,
  overlayPainter: _paintArrow,
);

/// Seconds for gravity to turn through a full circle.
const double _period = 12;

/// Length of the gravity arrow, in world units.
const double _arrow = 54;

void _build(Composite world, math.Random rng) {
  final int count = WorldDimensions.scaledBodyCount(46, max: 110);
  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + 24 + rng.nextDouble() * (WorldDimensions.innerWidth - 48);
    final double y = WorldDimensions.innerTop + 24 + rng.nextDouble() * (WorldDimensions.innerHeight - 48);
    world.add(randomBody(rng, x, y, color: _accent, minSize: 10, maxSize: 18));
  }
}

void _turnGravity(DemoContext ctx, double delta) {
  if (ctx.data['weightless'] == true) return;

  // Straight down at the start, then through right, up and left. Only the
  // direction changes: the length of (x, y) stays 1, so the strength is constant.
  final double angle = ctx.elapsed / _period * 2 * math.pi;
  ctx.engine.gravity
    ..x = math.sin(angle)
    ..y = math.cos(angle);
}

void _toggleGravity(DemoContext ctx, Vector position) {
  final bool weightless = ctx.data['weightless'] != true;
  ctx.data['weightless'] = weightless;
  if (weightless) {
    ctx.engine.gravity
      ..x = 0
      ..y = 0;
  }
}

void _paintArrow(DemoContext ctx, Canvas canvas) {
  final Offset centre = Offset(ctx.layout.centerX, ctx.layout.centerY);
  final Offset direction = Offset(ctx.engine.gravity.x, ctx.engine.gravity.y);
  final line =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

  // A dark disc keeps the arrow readable over the bodies behind it.
  canvas.drawCircle(centre, _arrow + 12, Paint()..color = kStageColor.withValues(alpha: 0.72));
  canvas.drawCircle(
    centre,
    _arrow + 12,
    line
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1,
  );

  if (direction == Offset.zero) {
    drawLabel(canvas, 'zero g', centre, color: shade(_accent, 0.4), fontSize: 15);
    return;
  }

  final Offset tail = centre - direction * (_arrow * 0.7);
  final Offset tip = centre + direction * _arrow;
  final Offset back = tip - direction * 16;
  final Offset side = Offset(-direction.dy, direction.dx) * 9;
  line
    ..color = shade(_accent, 0.25)
    ..strokeWidth = 4;
  canvas.drawLine(tail, tip, line);
  canvas.drawPath(
    Path()
      ..moveTo(back.dx + side.dx, back.dy + side.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(back.dx - side.dx, back.dy - side.dy),
    line,
  );
  drawLabel(canvas, 'g', tail - direction * 12, color: shade(_accent, 0.4), fontSize: 13);
}
