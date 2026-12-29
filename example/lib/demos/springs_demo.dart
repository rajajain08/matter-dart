import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF34D399);
const Color _amber = Color(0xFFFBBF24);

/// Springs: a [Constraint] with low `stiffness` stretches and bounces.
///
/// Top row: identical weights on springs of rising stiffness. Softer springs
/// sag further under the same weight and bounce more slowly. Bottom row: the
/// same spring with rising `damping`, which decides how soon the bounce dies
/// away. All of them get the same downward kick every few seconds.
final Demo springsDemo = Demo(
  slug: 'springs',
  name: 'Springs',
  description: 'The same weight on springs of rising stiffness and rising damping',
  category: DemoCategory.constraints,
  icon: Icons.waves_rounded,
  accent: _accent,
  sourceFile: 'springs_demo.dart',
  hint: 'Pull a weight down and let go, or tap to kick them all',
  uses: ['Constraint.stiffness', 'Constraint.damping', 'Constraint.length', 'Body.setVelocity'],
  build: _build,
  onSetup: _setup,
  overlayPainter: _paintLabels,
  onTap: (ctx, position) => _kick(ctx),
);

const String _label = 'weight';
const double _weightSize = 32;
const double _restLength = 80;
const double _beamHeight = 36;

/// Downward speed given to every weight, in units per step.
const double _kickSpeed = 8;

/// Stiffness of every spring in the damping row.
const double _dampingRowStiffness = 0.002;

List<double> get _stiffnesses =>
    WorldDimensions.isWide ? const [0.001, 0.002, 0.004, 0.008, 0.016, 0.04] : const [0.001, 0.003, 0.01, 0.04];
List<double> get _dampings =>
    WorldDimensions.isWide ? const [0, 0.005, 0.01, 0.02, 0.05, 0.1] : const [0, 0.01, 0.03, 0.1];

double _columnX(int i, int count) => WorldDimensions.innerLeft + WorldDimensions.innerWidth / count * (i + 0.5);

/// The shelf between the two rows: the springs of the bottom row hang from it.
double get _beamY => WorldDimensions.centerY;

void _build(Composite world, math.Random rng) {
  world.add(
    Bodies.rectangle(WorldDimensions.centerX, _beamY, WorldDimensions.innerWidth, _beamHeight, Walls.scenery()),
  );

  _addRow(
    world,
    anchorY: WorldDimensions.innerTop,
    stiffnesses: _stiffnesses,
    // A little damping, so that each kick starts from rest.
    dampings: List<double>.filled(_stiffnesses.length, 0.005),
    colors: ramp(shade(_accent, -0.5), _accent, _stiffnesses.length),
  );
  _addRow(
    world,
    anchorY: _beamY + _beamHeight / 2,
    stiffnesses: List<double>.filled(_dampings.length, _dampingRowStiffness),
    dampings: _dampings,
    colors: ramp(shade(_amber, -0.5), _amber, _dampings.length),
  );
}

void _addRow(
  Composite world, {
  required double anchorY,
  required List<double> stiffnesses,
  required List<double> dampings,
  required List<Color> colors,
}) {
  final int count = stiffnesses.length;
  for (int i = 0; i < count; i++) {
    final double x = _columnX(i, count);
    final weight = Bodies.rectangle(
      x,
      anchorY + _restLength,
      _weightSize,
      _weightSize,
      BodyOptions(
        label: _label,
        // Nearly no air friction: what stops a weight is its spring's damping.
        frictionAir: 0.001,
        chamfer: ChamferOptions(radius: [6]),
        render: solid(colors[i]),
      ),
    );
    world.add(weight);
    world.add(
      Constraint(
        // A fixed point in the world, attached to the middle of the weight's top edge.
        pointA: Vector(x, anchorY),
        bodyB: weight,
        pointB: Vector(0, -_weightSize / 2),
        // The spring is relaxed at this length: gravity stretches it from here.
        length: _restLength - _weightSize / 2,
        stiffness: stiffnesses[i],
        damping: dampings[i],
        render: rope(kRopeColor, lineWidth: 1.5),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  ctx.every(4, delay: 1, () => _kick(ctx));
}

/// The same downward push for every weight.
void _kick(DemoContext ctx) {
  for (final body in ctx.world.allBodies()) {
    if (body.label == _label && !identical(body, ctx.draggedBody)) body.setVelocity(Vector(0, _kickSpeed));
  }
}

void _paintLabels(DemoContext ctx, Canvas canvas) {
  void row(String name, List<double> values, double y, Color color) {
    for (int i = 0; i < values.length; i++) {
      final double x = _columnX(i, values.length);
      drawLabel(canvas, name, Offset(x, y - 7), fontSize: 9, color: const Color(0x80FFFFFF));
      drawLabel(canvas, '${values[i]}', Offset(x, y + 6), color: shade(color, 0.3));
    }
  }

  row('stiffness', _stiffnesses, ctx.layout.innerTop - 18, _accent);
  row('damping', _dampings, _beamY, _amber);
}
