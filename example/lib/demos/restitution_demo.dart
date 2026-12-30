import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFEF4444);
const Color _cold = Color(0xFF6366F1);

/// Bounciness: identical balls dropped from the same height, with
/// `restitution` rising from 0 on the left to 1 on the right. A tick marks
/// how high each one bounced back.
final Demo restitutionDemo = Demo(
  slug: 'restitution',
  name: 'Restitution',
  description: 'The same drop with bounciness rising from 0 to 1',
  category: DemoCategory.basics,
  icon: Icons.sports_volleyball_rounded,
  accent: _accent,
  sourceFile: 'restitution_demo.dart',
  hint: 'Ticks mark the highest rebound. Drag a ball up and drop it',
  uses: ['BodyOptions.restitution', 'Bodies.circle', 'Body.setPosition', 'Body.setVelocity'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _trackPeaks,
  overlayPainter: _paintOverlay,
);

const double _radius = 16;
const String _label = 'ball';

int get _count => WorldDimensions.isWide ? 11 : 6;
double get _dropY => WorldDimensions.innerTop + 70;
double _columnX(int i) => WorldDimensions.innerLeft + WorldDimensions.innerWidth / _count * (i + 0.5);

void _build(Composite world, math.Random rng) {
  final int n = _count;
  for (int i = 0; i < n; i++) {
    final double restitution = i / (n - 1);
    world.add(
      Bodies.circle(
        _columnX(i),
        _dropY,
        _radius,
        BodyOptions(
          label: _label,
          restitution: restitution,
          friction: 0.05,
          frictionAir: 0.002,
          render: solid(Color.lerp(_cold, _accent, restitution)!),
        ),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final List<Body> balls = [
    for (final body in ctx.world.allBodies())
      if (body.label == _label) body,
  ];
  ctx.data['balls'] = balls;
  ctx.data['peaks'] = List<double?>.filled(balls.length, null);
  ctx.data['rising'] = List<bool>.filled(balls.length, false);

  // Lift everything back up now and then so the comparison keeps running.
  ctx.every(7, () {
    for (int i = 0; i < balls.length; i++) {
      balls[i]
        ..setPosition(Vector(_columnX(i), _dropY))
        ..setVelocity(Vector(0, 0))
        ..setAngularVelocity(0);
    }
    (ctx.data['peaks']! as List<double?>).fillRange(0, balls.length, null);
    (ctx.data['rising']! as List<bool>).fillRange(0, balls.length, false);
  });
}

/// Records the top of each ball's rebound: the moment it stops rising.
void _trackPeaks(DemoContext ctx, double delta) {
  final balls = ctx.data['balls']! as List<Body>;
  final peaks = ctx.data['peaks']! as List<double?>;
  final rising = ctx.data['rising']! as List<bool>;

  for (int i = 0; i < balls.length; i++) {
    final double vy = balls[i].velocity.y;
    if (vy < -0.2) {
      rising[i] = true;
    } else if (rising[i]) {
      rising[i] = false;
      final double y = balls[i].position.y;
      if (peaks[i] == null || y < peaks[i]!) peaks[i] = y;
    }
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final balls = ctx.data['balls']! as List<Body>;
  final peaks = ctx.data['peaks']! as List<double?>;
  final double floor = ctx.layout.innerBottom;
  final guide =
      Paint()
        ..color = const Color(0x14FFFFFF)
        ..strokeWidth = 1;
  final tick =
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;

  for (int i = 0; i < balls.length; i++) {
    final double x = _columnX(i);
    final Color color = balls[i].render.fillStyle ?? _accent;
    canvas.drawLine(Offset(x, _dropY), Offset(x, floor), guide);

    final double? peak = peaks[i];
    if (peak != null) {
      canvas.drawLine(Offset(x - _radius - 5, peak), Offset(x + _radius + 5, peak), tick..color = color);
    }
    drawLabel(canvas, (i / (balls.length - 1)).toStringAsFixed(1), Offset(x, floor + 15), color: shade(color, 0.3));
  }
}
