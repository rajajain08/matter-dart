import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF472B6);
const Color _sharp = Color(0xFF818CF8);
const Color _steel = Color(0xFF475569);

/// Rounded corners: boxes that differ only in their `ChamferOptions` (and,
/// for the pill, in width) get the same push down identical ramps. The sharp
/// box skids to a halt on its flat face. The rounder a box is, the more
/// easily it trips over its corners and the faster it rolls: a radius of half
/// the height turns a wide box into a pill and a square one into a wheel.
///
/// The wide layout has room for a second column, where every corner has a
/// radius of its own. Which corners are round decides everything: a box with
/// a flat base stays put, one whose leading bottom corner is round tumbles.
final Demo chamferDemo = Demo(
  slug: 'chamfer',
  name: 'Chamfer',
  description: 'A sharp box, a rounded box, a pill and a wheel pushed down identical ramps',
  category: DemoCategory.shapes,
  icon: Icons.rounded_corner_rounded,
  accent: _accent,
  sourceFile: 'chamfer_demo.dart',
  hint: 'Give the sharp box a flick: it tumbles once it is moving fast enough',
  uses: ['ChamferOptions', 'BodyOptions.chamfer', 'Bodies.rectangle', 'BodyOptions.friction', 'Body.setPosition'],
  build: _build,
  onSetup: _setup,
  overlayPainter: _paintOverlay,
);

/// The box of each lane: its width, its corner radii and its caption. One
/// radius rounds every corner; four are one for each corner, clockwise from
/// the top left (the bottom right corner is the one that leads downhill).
const List<({double width, List<double> radius, String caption})> _lanes = [
  (width: 40, radius: [0], caption: 'no chamfer'),
  (width: 40, radius: [10], caption: 'radius 10'),
  (width: 56, radius: [20], caption: 'radius 20, pill'),
  (width: 40, radius: [20], caption: 'radius 20, wheel'),
  // The second column, on the wide layout only.
  (width: 40, radius: [20, 20, 0, 0], caption: 'radius 20, 20, 0, 0'),
  (width: 40, radius: [0, 0, 20, 0], caption: 'radius 0, 0, 20, 0'),
  (width: 40, radius: [20, 0, 20, 0], caption: 'radius 20, 0, 20, 0'),
  (width: 40, radius: [0, 0, 20, 20], caption: 'radius 0, 0, 20, 20'),
];

/// Lanes in a column, and the space between two columns.
const int _rows = 4;
const double _columnGap = 24;

/// Every box is this tall.
const double _height = 40;
const double _rampThickness = 8;
const String _label = 'box';

/// 20 degrees: too shallow for a square to start rolling by itself, steep
/// enough for a rounded one to keep going once it has started.
const double _slope = 20 * math.pi / 180;

/// Speed, in world units per step, each box starts with.
const double _push = 3;

/// Unit vectors pointing down the ramps and straight out of their surface.
final Vector _downhill = Vector(math.cos(_slope), math.sin(_slope));
final Vector _outward = Vector(math.sin(_slope), -math.cos(_slope));

int get _columns => WorldDimensions.isWide ? 2 : 1;

/// Horizontal length of a ramp: the columns share the width of the stage.
double get _run => (WorldDimensions.innerWidth - 16 - (_columns - 1) * _columnGap) / _columns;

/// The top end of ramp [lane]. The ramps of a column are parallel, stacked
/// at an even pitch and centred on the stage.
Vector _rampTop(int lane) {
  final double drop = _run * math.tan(_slope);
  final double pitch = math.min(125, (WorldDimensions.innerHeight - drop - 90) / (_rows - 1));
  // The extra 35 leaves room above the first ramp for its box and label.
  final double top = WorldDimensions.centerY - (drop + pitch * (_rows - 1)) / 2 + 35;
  final int column = lane ~/ _rows;
  return Vector(WorldDimensions.innerLeft + 8 + column * (_run + _columnGap), top + (lane % _rows) * pitch);
}

/// Where the box of [lane] starts: resting on the top end of its ramp.
Vector _startOf(int lane) {
  return _rampTop(lane) + _downhill * (_lanes[lane].width / 2 + 12) + _outward * (_rampThickness / 2 + _height / 2);
}

void _build(Composite world, math.Random rng) {
  final int count = _columns * _rows;
  final double length = _run / math.cos(_slope);
  final scenery = BodyOptions(isStatic: true, angle: _slope, friction: 1, render: solid(_steel, rim: 0));
  final List<Color> colors = ramp(_sharp, _accent, count);

  for (int lane = 0; lane < count; lane++) {
    final Vector middle = _rampTop(lane) + _downhill * (length / 2);
    final Vector stop = _rampTop(lane) + _downhill * (length - 4) + _outward * 16;
    world.add([
      Bodies.rectangle(middle.x, middle.y, length, _rampThickness, scenery),
      // A post at the bottom end catches the box.
      Bodies.rectangle(stop.x, stop.y, _rampThickness, 32, scenery),
    ]);

    final Vector start = _startOf(lane);
    world.add(
      Bodies.rectangle(
        start.x,
        start.y,
        _lanes[lane].width,
        _height,
        BodyOptions(
          label: _label,
          angle: _slope,
          velocity: _downhill * _push,
          // The contact uses the lower friction of the two bodies: the ramp
          // has 1, so this value decides.
          friction: 0.5,
          chamfer: ChamferOptions(radius: _lanes[lane].radius),
          render: solid(colors[lane]),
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

  // Run the race again once the boxes that roll have had time to finish.
  ctx.every(2.5 + _run / 100, () {
    for (int lane = 0; lane < boxes.length; lane++) {
      boxes[lane]
        ..setPosition(_startOf(lane))
        ..setAngle(_slope)
        ..setVelocity(_downhill * _push)
        ..setAngularVelocity(0);
    }
  });
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final boxes = ctx.data['boxes']! as List<Body>;
  final spoke =
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;

  for (int lane = 0; lane < boxes.length; lane++) {
    final Body box = boxes[lane];
    final Color color = box.render.fillStyle ?? _accent;

    // A spoke from the centre, so that the wheel is seen to roll, not slide.
    final Offset centre = Offset(box.position.x, box.position.y);
    final Offset rim = Offset(math.cos(box.angle), math.sin(box.angle)) * (_height * 0.36);
    canvas.drawLine(centre, centre + rim, spoke..color = shade(color, 0.55));

    // Above the starting place of the box.
    final Vector top = _rampTop(lane);
    drawLabel(
      canvas,
      _lanes[lane].caption,
      Offset(top.x + 2, top.y - 50),
      color: shade(color, 0.25),
      anchor: Alignment.centerLeft,
    );
  }
}
