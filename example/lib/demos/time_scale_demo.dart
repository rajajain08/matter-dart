import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFA78BFA);

/// Slow motion, side by side. Every lane starts with the same handful of
/// balls over the same pegs, but each lane's balls have their own
/// `timeScale`, so the same cascade plays at full speed on the left and ever
/// more slowly towards the right. The speed control under the stage sets
/// `engine.timing.timeScale`, which slows the whole world on top of that.
final Demo timeScaleDemo = Demo(
  slug: 'time-scale',
  name: 'Time Scale',
  description: 'The same ball cascade side by side at full speed and in ever deeper slow motion',
  category: DemoCategory.forces,
  icon: Icons.slow_motion_video_rounded,
  accent: _accent,
  sourceFile: 'time_scale_demo.dart',
  hint: 'Tap a lane to drop more balls into it. The speed control below slows every lane',
  uses: ['BodyOptions.timeScale', 'Body.timeScale', 'engine.timing.timeScale', 'Body.velocity', 'Body.setPosition'],
  // A card preview restarts while the lanes are still visibly out of step.
  previewSeconds: 6,
  build: _build,
  onBeforeUpdate: _recycle,
  onTap: _dropHandful,
  overlayPainter: _paintOverlay,
);

const String _ballLabel = 'ball';
const double _ballRadius = 7;
const double _spoutY = 16;
const int _pegRows = 7;

/// Thick enough that a ball knocked sideways by a peg cannot end up on the
/// far side within one step.
const double _dividerWidth = 10;

/// The time scale of each lane, left to right.
List<double> get _scales => WorldDimensions.isWide ? const [1, 0.6, 0.35, 0.2, 0.1] : const [1, 0.4, 0.15];

double get _laneWidth => WorldDimensions.innerWidth / _scales.length;
double _laneCentre(int lane) => WorldDimensions.innerLeft + (lane + 0.5) * _laneWidth;

/// The lane that [x] is in.
int _laneAt(double x) => ((x - WorldDimensions.innerLeft) / _laneWidth).floor().clamp(0, _scales.length - 1);

/// The colour of [lane]: the slower, the deeper.
Color _laneColor(int lane) => Color.lerp(shade(_accent, 0.6), shade(_accent, -0.3), lane / (_scales.length - 1))!;

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final peg = BodyOptions(isStatic: true, restitution: 0.5, render: solid(const Color(0xFF64748B), rim: 0));

  // Pegs, and the balls a lane starts with, are this many abreast.
  final int columns = (_laneWidth / 54).round();
  final double spacing = (_laneWidth - _dividerWidth) / columns;

  // The same random start in every lane, so that the lanes can be compared.
  final List<double> jitter = [for (int i = 0; i < 5 * columns; i++) (rng.nextDouble() - 0.5) * 12];

  for (int lane = 0; lane < _scales.length; lane++) {
    final double centre = _laneCentre(lane);

    // A divider on the right.
    if (lane < _scales.length - 1) {
      world.add(
        Bodies.rectangle(centre + _laneWidth / 2, layout.centerY, _dividerWidth, layout.innerHeight, Walls.scenery()),
      );
    }

    // Staggered rows of pegs, centred in the lane.
    for (int row = 0; row < _pegRows; row++) {
      final int count = row.isOdd ? columns : columns - 1;
      for (int i = 0; i < count; i++) {
        world.add(Bodies.circle(centre + (i - (count - 1) / 2) * spacing, layout.innerTop + 150 + row * 60, 5.5, peg));
      }
    }

    // The balls, in rows above the pegs.
    for (int i = 0; i < jitter.length; i++) {
      final double x = centre + (i % columns - (columns - 1) / 2) * spacing + jitter[i];
      world.add(_ball(lane, x, layout.innerTop + _spoutY + (i ~/ columns) * 17));
    }
  }
}

/// A ball that lives in [lane]'s time.
Body _ball(int lane, double x, double y) {
  return Bodies.circle(
    x,
    y,
    _ballRadius,
    BodyOptions(
      label: _ballLabel,
      // The body's own time scale: 1 is normal, 0.1 moves it a tenth as far
      // each step along the same path. It can be changed at any time
      // (`body.timeScale = ...`) and multiplies with the engine's.
      timeScale: _scales[lane],
      restitution: 0.55,
      friction: 0.02,
      frictionAir: 0.004,
      render: solid(_laneColor(lane), rim: 0),
    ),
  );
}

/// Sends every ball that has reached the floor back to the top of its lane.
void _recycle(DemoContext ctx, double delta) {
  for (final body in ctx.world.bodies) {
    if (body.label != _ballLabel || body.position.y < ctx.layout.innerBottom - _ballRadius - 2) continue;
    final double x = _laneCentre(_laneAt(body.position.x)) + (ctx.rng.nextDouble() - 0.5) * _laneWidth / 2;
    body
      ..setPosition(Vector(x, ctx.layout.innerTop + _spoutY))
      ..setVelocity(Vector(0, 0));
  }
}

void _dropHandful(DemoContext ctx, Vector position) {
  // These join the others and are recycled with them, so only the latest few handfuls are kept.
  final extras = (ctx.data['extras'] ??= <Body>[]) as List<Body>;
  final int lane = _laneAt(position.x);
  // Clear of the dividers and of the ceiling.
  final double x = position.x.clamp(_laneCentre(lane) - _laneWidth / 4, _laneCentre(lane) + _laneWidth / 4);
  final double y = math.max(position.y, ctx.layout.innerTop + 8 * _ballRadius);
  for (int i = 0; i < 4; i++) {
    final Body ball = _ball(lane, x, y - i * 2 * _ballRadius);
    extras.add(ball);
    ctx.world.add(ball);
    if (extras.length > 24) ctx.world.remove(extras.removeAt(0));
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final double worldScale = ctx.engine.timing.timeScale;

  // A streak behind each ball as long as the distance it covers in four
  // frames. `velocity` is measured in the ball's own time, so on screen it
  // is shortened by both time scales.
  final streak =
      Paint()
        ..strokeWidth = _ballRadius
        ..strokeCap = StrokeCap.round;
  for (final body in ctx.world.bodies) {
    if (body.label != _ballLabel) continue;
    final Offset head = Offset(body.position.x, body.position.y);
    final Offset tail = Offset(body.velocity.x, body.velocity.y) * (4 * body.timeScale * worldScale);
    canvas.drawLine(head, head - tail, streak..color = body.render.fillStyle!.withValues(alpha: 0.35));
  }

  // Under each lane: its time scale, as a bar and as a number.
  final bar =
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
  for (int lane = 0; lane < _scales.length; lane++) {
    final double scale = _scales[lane] * worldScale;
    final double width = _laneWidth - 24;
    final Offset start = Offset(_laneCentre(lane) - width / 2, ctx.layout.innerBottom + 10);
    canvas.drawLine(start, start.translate(width, 0), bar..color = const Color(0x26FFFFFF));
    canvas.drawLine(start, start.translate(width * scale.clamp(0.0, 1.0), 0), bar..color = _laneColor(lane));

    // 0.35 rather than 0.350, 1 rather than 1.000.
    final String number = scale.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
    drawLabel(canvas, '$number×', start.translate(width / 2, 17), color: shade(_accent, 0.5), fontSize: 13);
  }
}
