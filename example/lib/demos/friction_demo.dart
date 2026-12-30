import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF59E0B);
const Color _ice = Color(0xFF7DD3FC);

/// Friction: identical boxes get the same shove along identical shelves.
/// Only `friction` differs, rising from 0 at the top to 1 at the bottom:
/// the slippery box sails to the wall, the grippy ones stop almost at once.
/// A little goes a long way: the engine's default is 0.1.
final Demo frictionDemo = Demo(
  slug: 'friction',
  name: 'Friction',
  description: 'The same shove along a shelf, with friction rising from 0 to 1',
  category: DemoCategory.basics,
  icon: Icons.texture_rounded,
  accent: _accent,
  sourceFile: 'friction_demo.dart',
  hint: 'Tap for another shove. Drag a box and throw it along its shelf',
  uses: ['BodyOptions.friction', 'Body.setVelocity', 'BodyOptions.inertia', 'frictionAir'],
  // A card preview restarts in step with the shoves.
  previewSeconds: _interval,
  build: _build,
  onSetup: _setup,
  onTap: _shoveAll,
  overlayPainter: _paintOverlay,
);

const List<double> _frictions = <double>[0, 0.05, 0.1, 0.2, 0.5, 1];
const String _label = 'box';
const double _boxWidth = 34;
const double _boxHeight = 28;

/// Seconds between shoves.
const double _interval = 4;

double get _startX => WorldDimensions.innerLeft + 12 + _boxWidth / 2;

/// The top surface of shelf [i].
double _shelfY(int i) => WorldDimensions.innerTop + (i + 1) * WorldDimensions.innerHeight / _frictions.length - 8;

/// The speed of the shove, per step. It grows with the length of the shelf,
/// so that the boxes stop at the same fractions of it on every screen.
double get _shove => math.sqrt(0.27 * WorldDimensions.innerWidth);

void _build(Composite world, math.Random rng) {
  final List<Color> colors = ramp(_ice, _accent, _frictions.length);

  for (int i = 0; i < _frictions.length; i++) {
    final double y = _shelfY(i);
    // A contact uses the smaller friction of its two bodies. The shelves have
    // plenty, so each box's own value decides.
    world.add(
      Bodies.rectangle(WorldDimensions.centerX, y + 3, WorldDimensions.innerWidth, 6, Walls.scenery(friction: 1)),
    );
    world.add(
      Bodies.rectangle(
        _startX,
        y - _boxHeight / 2,
        _boxWidth,
        _boxHeight,
        BodyOptions(
          label: _label,
          friction: _frictions[i],
          // No air drag: contact friction is the only thing slowing a box down.
          frictionAir: 0,
          // Infinite inertia stops a box tipping over when friction grabs
          // its base, so that sliding is all there is to compare.
          inertia: double.infinity,
          chamfer: ChamferOptions(radius: [4]),
          render: solid(colors[i]),
        ),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final List<Body> boxes = [
    for (final body in ctx.world.bodies)
      if (body.label == _label) body,
  ];
  ctx.data['boxes'] = boxes;

  ctx.after(0.5, () => _shoveAll(ctx));
  ctx.every(_interval, () => _shoveAll(ctx));
}

/// Puts every box back at the start of its shelf and sends it off at the same speed.
void _shoveAll(DemoContext ctx, [Vector? tap]) {
  final boxes = ctx.data['boxes']! as List<Body>;
  for (int i = 0; i < boxes.length; i++) {
    boxes[i]
      ..setPosition(Vector(_startX, _shelfY(i) - _boxHeight / 2))
      ..setVelocity(Vector(_shove, 0));
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final boxes = ctx.data['boxes']! as List<Body>;
  final track =
      Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;

  for (int i = 0; i < boxes.length; i++) {
    final Color color = boxes[i].render.fillStyle ?? _accent;
    final double y = _shelfY(i);

    // A streak from the start to the box: how far it has slid.
    final double back = boxes[i].position.x - _boxWidth / 2 - 5;
    if (back > _startX) {
      canvas.drawLine(
        Offset(_startX, y - _boxHeight / 2),
        Offset(back, y - _boxHeight / 2),
        track..color = color.withValues(alpha: 0.45),
      );
    }
    drawLabel(
      canvas,
      'friction ${_frictions[i]}',
      Offset(ctx.layout.innerLeft + 10, y - _boxHeight - 20),
      color: shade(color, 0.3),
      anchor: Alignment.centerLeft,
    );
  }
}
