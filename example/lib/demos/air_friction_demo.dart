import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF60A5FA);
const Color _feather = Color(0xFFF1F5F9);

/// Air drag: identical boxes dropped together, with `frictionAir` rising
/// from 0.001 on the left to 0.1 on the right. The more drag, the lower the
/// speed at which a box stops accelerating, and the later it lands.
final Demo airFrictionDemo = Demo(
  slug: 'air-friction',
  name: 'Air Friction',
  description: 'The same drop with air drag rising from 0.001 to 0.1',
  category: DemoCategory.basics,
  icon: Icons.air_rounded,
  accent: _accent,
  sourceFile: 'air_friction_demo.dart',
  hint: 'Tap to drop them again. The number above a box is how long its fall took',
  uses: ['BodyOptions.frictionAir', 'Bodies.rectangle', 'Body.setPosition', 'Body.setVelocity'],
  // A card preview restarts in step with the drops.
  previewSeconds: _interval,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _timeLandings,
  onTap: _dropAll,
  overlayPainter: _paintOverlay,
);

const String _label = 'box';
const double _size = 30;

/// Seconds between drops: long enough for the slowest box to land.
const double _interval = 5.5;

/// The drag of each box, left to right. The engine's default is 0.01.
List<double> get _drags =>
    WorldDimensions.isWide
        ? const [0.001, 0.005, 0.01, 0.02, 0.03, 0.04, 0.05, 0.06, 0.075, 0.09, 0.1]
        : const [0.001, 0.01, 0.025, 0.05, 0.075, 0.1];

double get _dropY => WorldDimensions.innerTop + 40;
double _columnX(int i) => WorldDimensions.innerLeft + WorldDimensions.innerWidth / _drags.length * (i + 0.5);

void _build(Composite world, math.Random rng) {
  final List<double> drags = _drags;
  final List<Color> colors = ramp(_accent, _feather, drags.length);

  for (int i = 0; i < drags.length; i++) {
    world.add(
      Bodies.rectangle(
        _columnX(i),
        _dropY,
        _size,
        _size,
        BodyOptions(
          label: _label,
          frictionAir: drags[i],
          chamfer: ChamferOptions(radius: [6]),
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
  ctx.data['dropped'] = 0.0;
  ctx.data['times'] = List<double?>.filled(boxes.length, null);

  // Lift everything back up now and then so the comparison keeps running.
  ctx.every(_interval, () => _dropAll(ctx));
}

/// Puts every box back at the top, at rest, and restarts the clock.
void _dropAll(DemoContext ctx, [Vector? tap]) {
  final boxes = ctx.data['boxes']! as List<Body>;
  for (int i = 0; i < boxes.length; i++) {
    boxes[i]
      ..setPosition(Vector(_columnX(i), _dropY))
      ..setAngle(0)
      ..setVelocity(Vector(0, 0))
      ..setAngularVelocity(0);
  }
  ctx.data['dropped'] = ctx.elapsed;
  (ctx.data['times']! as List<double?>).fillRange(0, boxes.length, null);
}

/// Notes the moment each box reaches the floor.
void _timeLandings(DemoContext ctx, double delta) {
  final boxes = ctx.data['boxes']! as List<Body>;
  final times = ctx.data['times']! as List<double?>;
  final double dropped = ctx.data['dropped']! as double;

  for (int i = 0; i < boxes.length; i++) {
    if (times[i] == null && boxes[i].bounds.max.y >= ctx.layout.innerBottom - 1) times[i] = ctx.elapsed - dropped;
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final boxes = ctx.data['boxes']! as List<Body>;
  final times = ctx.data['times']! as List<double?>;
  final List<double> drags = _drags;
  final double floor = ctx.layout.innerBottom;
  final guide =
      Paint()
        ..color = const Color(0x14FFFFFF)
        ..strokeWidth = 1;

  for (int i = 0; i < boxes.length; i++) {
    final double x = _columnX(i);
    final Color color = boxes[i].render.fillStyle ?? _accent;
    canvas.drawLine(Offset(x, _dropY), Offset(x, floor), guide);

    final double? time = times[i];
    if (time != null) {
      drawLabel(canvas, '${time.toStringAsFixed(1)} s', Offset(x, floor - _size - 14), color: shade(color, 0.3));
    }
    drawLabel(canvas, '${drags[i]}', Offset(x, floor + 15), color: shade(color, 0.3));
  }
}
