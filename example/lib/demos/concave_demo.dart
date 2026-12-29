import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF2DD4BF);
const Color _ballColor = Color(0xFFFBBF24);
const Color _steel = Color(0xFF475569);

/// Concave bodies: outlines that bend inwards (a star, an arrow, an "L", a
/// chevron, a "C") go through `Bodies.fromVertices`, which cuts each one into
/// convex pieces and welds the pieces into a single rigid body. The static
/// cup is made the same way, and the balls prove that the real outline
/// collides: they drop into the hollow instead of resting on an invisible lid.
final Demo concaveDemo = Demo(
  slug: 'concave',
  name: 'Concave Shapes',
  description: 'Stars, arrows and a cup built from concave outlines with fromVertices',
  category: DemoCategory.shapes,
  icon: Icons.star_rounded,
  accent: _accent,
  sourceFile: 'concave_demo.dart',
  hint: 'Hook a shape over a peg, or drop it into the cup',
  uses: ['Bodies.fromVertices', 'Vertices.fromPath', 'flagInternal', 'Body.translate', 'Composite.remove'],
  build: _build,
  onSetup: _setup,
);

const double _ballRadius = 9;
const double _cupHeight = 120;
const double _cupWall = 14;

double get _cupWidth => WorldDimensions.isWide ? 180 : 120;

/// The cup hangs by the right wall; the shapes rain down the rest of the width.
double get _cupLeft => WorldDimensions.innerRight - 10 - _cupWidth;
double get _cupTop => WorldDimensions.innerTop + 150;

/// The outlines, as corner points listed in order. They may use any origin:
/// `fromVertices` only looks at the shape.
final List<List<Vector>> _outlines = <List<Vector>>[
  // Five-pointed star: outer and inner corners alternate around the centre.
  [for (int i = 0; i < 10; i++) Vector(0, i.isEven ? -36 : -15).rotate(i * math.pi / 5)],
  // Arrow.
  Vertices.fromPath('0 20 38 20 38 0 78 34 38 68 38 48 0 48'),
  // "L".
  Vertices.fromPath('0 0 24 0 24 48 64 48 64 72 0 72'),
  // Chevron.
  Vertices.fromPath('0 0 35 22 70 0 70 28 35 52 0 28'),
  // "C".
  Vertices.fromPath('0 0 62 0 62 20 22 20 22 52 62 52 62 72 0 72'),
];

/// A "U": two walls and a base, traced around the outside and the inside.
List<Vector> _cupOutline(double width) {
  return Vertices.fromPath(
    '0 0 $_cupWall 0 $_cupWall ${_cupHeight - _cupWall} ${width - _cupWall} ${_cupHeight - _cupWall} '
    '${width - _cupWall} 0 $width 0 $width $_cupHeight 0 $_cupHeight',
  );
}

Body _shape(math.Random rng, int kind, double x, double y) {
  return Bodies.fromVertices(
    x,
    y,
    _outlines[kind],
    BodyOptions(
      angle: rng.nextDouble() * 2 * math.pi,
      angularVelocity: (rng.nextDouble() - 0.5) * 0.12,
      restitution: 0.25,
      friction: 0.3,
      render: solid(shade(_accent, 0.45 - kind * 0.17)),
    ),
    // flagInternal: the seams between the convex pieces are not outlined.
    true,
  );
}

Body _ball(math.Random rng, double y) {
  final double room = _cupWidth - 2 * _cupWall - 2 * _ballRadius;
  final double x = _cupLeft + _cupWidth / 2 + (rng.nextDouble() - 0.5) * room * 0.8;
  return Bodies.circle(x, y, _ballRadius, BodyOptions(restitution: 0.3, friction: 0.05, render: solid(_ballColor)));
}

/// The lanes the shapes fall down: as many as fit beside the cup with room
/// for a shape to pass a peg on either side.
List<double> _lanes() {
  final double free = _cupLeft - WorldDimensions.innerLeft;
  final int count = math.max(1, free ~/ 170);
  return [for (int i = 0; i < count; i++) WorldDimensions.innerLeft + free * (i + 0.5) / count];
}

void _build(Composite world, math.Random rng) {
  final scenery = BodyOptions(isStatic: true, friction: 0.3, render: solid(_steel));

  final Body cup = Bodies.fromVertices(0, 0, _cupOutline(_cupWidth), scenery, true);
  // fromVertices puts the centre of mass at (x, y), and a cup's centre of
  // mass is not the middle of its outline: line it up by its bounds instead.
  cup.translate(Vector(_cupLeft - cup.bounds.min.x, _cupTop - cup.bounds.min.y));
  world.add(cup);

  // One peg in the middle of each lane, and a lower row between the lanes.
  final List<double> lanes = _lanes();
  final double halfLane = lanes.first - WorldDimensions.innerLeft;
  for (final x in lanes) {
    world.add(Bodies.circle(x, WorldDimensions.innerTop + 170, 10, scenery));
    world.add(Bodies.circle(x + halfLane, WorldDimensions.innerTop + 380, 10, scenery));
  }

  // A few balls already in the cup, so that even the first frame makes the point.
  for (int i = 0; i < 4; i++) {
    world.add(_ball(rng, _cupTop + 20 + i * 2.2 * _ballRadius));
  }
}

void _setup(DemoContext ctx) {
  final List<double> lanes = _lanes();
  final int maxShapes = ctx.isPreview ? 6 : ctx.layout.scaledBodyCount(7, max: 18);
  final int maxBalls = ctx.layout.isWide ? 24 : 14;
  final shapes = <Body>[];
  final balls = <Body>[
    for (final body in ctx.world.bodies)
      if (body.isCircle && !body.isStatic) body,
  ];
  int dropped = 0;

  // Drops the next kind of shape above the next peg; the oldest one makes room.
  void dropShape(double y) {
    final double x = lanes[dropped % lanes.length] + (ctx.rng.nextDouble() - 0.5) * 40;
    final Body shape = _shape(ctx.rng, dropped % _outlines.length, x, y);
    dropped++;
    shapes.add(shape);
    ctx.world.add(shape);
    if (shapes.length > maxShapes) ctx.world.remove(shapes.removeAt(0));
  }

  // The scene opens with two shapes already falling in every lane, one above each row of pegs.
  for (int i = 0; i < lanes.length * 2; i++) {
    dropShape(ctx.layout.innerTop + (i < lanes.length ? 45 : 270));
  }
  ctx.every(ctx.layout.isWide ? 0.8 : 1.5, () => dropShape(ctx.layout.innerTop + 45));

  ctx.every(1.6, () {
    final Body ball = _ball(ctx.rng, ctx.layout.innerTop + 20);
    balls.add(ball);
    ctx.world.add(ball);
    if (balls.length > maxBalls) ctx.world.remove(balls.removeAt(0));
  });
}
