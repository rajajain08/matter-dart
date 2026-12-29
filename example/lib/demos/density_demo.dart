import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF818CF8);
const Color _light = Color(0xFFE0E7FF);

/// Density: balls of the same size land on identical spring trays. Each
/// ball is twice as dense, and so twice as heavy, as the one to its left:
/// the heavier the ball, the further its tray sinks.
final Demo densityDemo = Demo(
  slug: 'density',
  name: 'Density',
  description: 'Balls of one size and doubling density weigh down spring trays',
  category: DemoCategory.basics,
  icon: Icons.fitness_center_rounded,
  accent: _accent,
  sourceFile: 'density_demo.dart',
  hint: 'Tap to drop the balls again. Drag one onto another tray',
  uses: ['BodyOptions.density', 'Body.mass', 'Constraint', 'stiffness', 'damping'],
  // A card preview restarts in step with the drops.
  previewSeconds: _interval,
  build: _build,
  onSetup: _setup,
  onTap: _dropAll,
  overlayPainter: _paintOverlay,
);

const String _ballLabel = 'ball';
const double _radius = 16;
const double _trayWidth = 56;

/// Seconds between drops.
const double _interval = 5.5;

/// Seven balls on a wide screen, the heaviest five of them on a phone. The
/// lightest has half the engine's default density of 0.001, and each of the
/// others twice the one before.
int get _count => WorldDimensions.isWide ? 7 : 5;
double _density(int i) => 0.0005 * (1 << (i + 7 - _count));

double get _dropY => WorldDimensions.innerTop + 30;
double get _trayY => WorldDimensions.innerTop + 170;
double _columnX(int i) => WorldDimensions.innerLeft + WorldDimensions.innerWidth / _count * (i + 0.5);

void _build(Composite world, math.Random rng) {
  final List<Color> colors = ramp(_light, shade(_accent, -0.25), _count);

  for (int i = 0; i < _count; i++) {
    final double x = _columnX(i);

    // A tray hanging from two soft constraints: a low stiffness makes a
    // constraint a spring, and damping stops it bouncing for ever.
    final tray = Bodies.rectangle(
      x,
      _trayY,
      _trayWidth,
      8,
      BodyOptions(
        density: 0.002,
        friction: 0.6,
        // The tray cannot tilt, so the ball stays on it.
        inertia: double.infinity,
        render: solid(const Color(0xFF64748B)),
      ),
    );
    world.add(tray);
    for (final side in const [-1.0, 1.0]) {
      final double offset = side * (_trayWidth / 2 - 4);
      world.add(
        Constraint(
          pointA: Vector(x + offset, WorldDimensions.innerTop),
          bodyB: tray,
          pointB: Vector(offset, 0),
          stiffness: 0.0025,
          damping: 0.04,
          render: rope(kRopeColor, lineWidth: 1.2),
        ),
      );
    }

    world.add(
      Bodies.circle(
        x,
        _dropY,
        _radius,
        BodyOptions(label: _ballLabel, density: _density(i), friction: 0.6, render: solid(colors[i])),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final List<Body> balls = [
    for (final body in ctx.world.bodies)
      if (body.label == _ballLabel) body,
  ];
  ctx.data['balls'] = balls;

  // Lift the balls off now and then: the trays spring back and are loaded again.
  ctx.every(_interval, () => _dropAll(ctx));
}

/// Puts every ball back above its tray, at rest.
void _dropAll(DemoContext ctx, [Vector? tap]) {
  final balls = ctx.data['balls']! as List<Body>;
  for (int i = 0; i < balls.length; i++) {
    balls[i]
      ..setPosition(Vector(_columnX(i), _dropY))
      ..setVelocity(Vector(0, 0))
      ..setAngularVelocity(0);
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final balls = ctx.data['balls']! as List<Body>;
  final double floor = ctx.layout.innerBottom;

  // Where an empty tray hangs.
  final double y = _trayY + 4;
  final dash = Paint()..color = const Color(0x40FFFFFF);
  for (double x = ctx.layout.innerLeft + 4; x < ctx.layout.innerRight - 4; x += 10) {
    canvas.drawRect(Rect.fromLTWH(x, y, 5, 1), dash);
  }

  for (int i = 0; i < balls.length; i++) {
    final Color color = shade(balls[i].render.fillStyle ?? _accent, 0.3);
    drawLabel(canvas, '${_density(i)}', Offset(_columnX(i), floor + 14), color: color);
    drawLabel(
      canvas,
      'mass ${balls[i].mass.toStringAsFixed(1)}',
      Offset(_columnX(i), floor + 30),
      color: color.withValues(alpha: 0.6),
      fontSize: 9,
    );
  }
}
