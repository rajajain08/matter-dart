import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFEF4444);

/// A heavy ball on a rope swings into a brick wall: one constraint, a big
/// mass ratio, and sub-stepping to keep the impact solid.
final Demo wreckingBallDemo = Demo(
  slug: 'wrecking-ball',
  name: 'Wrecking Ball',
  description: 'A heavy ball on a rope swings through a brick wall',
  category: DemoCategory.constraints,
  icon: Icons.sports_baseball_rounded,
  accent: _accent,
  sourceFile: 'wrecking_ball_demo.dart',
  hint: 'Drag the ball back and let go',
  uses: ['Constraint', 'BodyOptions.density', 'subSteps'],
  constraintIterations: 6,
  positionIterations: 10,
  subSteps: 2,
  build: _build,
);

const double _ballRadius = 24;
const double _brickW = 32;
const double _brickH = 22;

void _build(Composite world, math.Random rng) {
  final bool wide = WorldDimensions.isWide;
  final int columns = wide ? 6 : 3;
  final int rows = wide ? 8 : 7;
  // A shorter rope on the narrow field, so the ball can still be lifted to a steep angle.
  final double ropeLength = wide ? 260 : 170;
  final double baseY = WorldDimensions.innerBottom - _brickH / 2;

  // The wall stands just past the lowest point of the ball's swing, where
  // the ball is fastest.
  final double anchorX = WorldDimensions.centerX - (wide ? 60 : 0);
  final double wallLeft = anchorX + _ballRadius - 4;

  // Running bond: every other course is shifted by half a brick.
  for (int row = 0; row < rows; row++) {
    final int count = row.isOdd ? columns - 1 : columns;
    final double rowLeft = wallLeft + (row.isOdd ? _brickW / 2 : 0);
    for (int col = 0; col < count; col++) {
      world.add(
        Bodies.rectangle(
          rowLeft + col * _brickW + _brickW / 2,
          baseY - row * _brickH,
          _brickW - 1,
          _brickH - 1,
          BodyOptions(
            friction: 0.6,
            frictionAir: 0.01,
            density: 0.0015,
            render: solid(shade(_accent, (row + col).isEven ? -0.1 : 0.18)),
          ),
        ),
      );
    }
  }

  // Hang the ball so that at rest it sits level with the middle of the wall,
  // then lift it sideways along a taut rope as far as the side wall allows.
  final Vector anchor = Vector(anchorX, baseY - rows * _brickH / 2 - ropeLength);
  final double room = anchor.x - WorldDimensions.innerLeft - _ballRadius - 6;
  final double lift = math.min(ropeLength * 0.92, room);
  final double drop = math.sqrt(ropeLength * ropeLength - lift * lift);

  final ball = Bodies.circle(
    anchor.x - lift,
    anchor.y + drop,
    _ballRadius,
    BodyOptions(
      label: 'wrecking ball',
      density: 0.06,
      restitution: 0.15,
      friction: 0.4,
      frictionAir: 0.002,
      render: solid(const Color(0xFF4B5563)),
    ),
  );

  world.add(ball);
  world.add(
    Constraint(
      pointA: anchor,
      bodyB: ball,
      length: ropeLength,
      stiffness: 0.95,
      damping: 0.02,
      render: rope(kRopeColor, lineWidth: 2.5, anchors: true),
    ),
  );
}
