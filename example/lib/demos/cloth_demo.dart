import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF2DD4BF);
const Color _ball = Color(0xFFFBBF24);

/// Composites.mesh: a grid of small particles from Composites.stack, each
/// joined to its neighbours, hangs from a pinned top row like a cloth. Only
/// the joins are drawn. Balls are lobbed into it to make it billow.
final Demo clothDemo = Demo(
  slug: 'cloth',
  name: 'Cloth',
  description: 'A mesh of hidden particles hangs from its top row and billows when balls hit it',
  category: DemoCategory.composites,
  icon: Icons.grid_on_rounded,
  accent: _accent,
  sourceFile: 'cloth_demo.dart',
  hint: 'Grab the cloth by a knot and pull. Tap to lob a ball there',
  uses: [
    'Composites.stack',
    'Composites.mesh',
    'BodyRenderOptions.visible',
    'ConstraintRenderOptions',
    'constraintIterations',
  ],
  // More solver passes keep the mesh from stretching under its own weight.
  constraintIterations: 4,
  build: _build,
  onSetup: _setup,
  onTap: _lobAt,
);

/// Radius of a particle and the space between two of them. The particles
/// are invisible, so their size only decides how close a ball gets to the
/// threads and how easy a knot is to grab. The gap is narrower than a
/// particle, so one can never slip between two others and leave the cloth
/// folded through itself.
double get _particle => WorldDimensions.isWide ? 9 : 7;
const double _gap = 10;
double get _pitch => 2 * _particle + _gap;
const double _ballRadius = 17;

int get _columns => WorldDimensions.isWide ? 15 : 12;
const int _rows = 11;

double get _top => WorldDimensions.innerTop + 24;

void _build(Composite world, math.Random rng) {
  final int columns = _columns;
  final double width = columns * _pitch - _gap;
  final double left = WorldDimensions.centerX - width / 2;
  final double top = _top;

  final cloth = Composites.stack(left, top, columns, _rows, _gap, _gap, (x, y, column, row, lastBody, index) {
    return Bodies.circle(
      x,
      y,
      _particle,
      BodyOptions(
        // The top row never moves: it is the rail the cloth hangs from.
        isStatic: row == 0,
        frictionAir: 0.02,
        render: BodyRenderOptions(visible: false),
      ),
    );
  });

  // Join every particle to its left and upper neighbour. An explicit line
  // type, because soft constraints are otherwise drawn as zig-zag springs.
  Composites.mesh(
    cloth,
    columns,
    _rows,
    false,
    stiffness: 0.6,
    render: ConstraintRenderOptions(type: ConstraintRenderType.line, anchors: false, lineWidth: 1.5),
  );

  // Shade the threads from the rail down.
  final double height = _rows * _pitch;
  for (final thread in cloth.constraints) {
    final double depth = (thread.bodyB!.position.y - top) / height;
    thread.render.strokeStyle = Color.lerp(shade(_accent, 0.35), shade(_accent, -0.45), depth);
  }

  world.add([Bodies.rectangle(WorldDimensions.centerX, top + _particle, width + 16, 6, Walls.scenery()), cloth]);
}

void _setup(DemoContext ctx) {
  ctx.data['balls'] = <Body>[];
  bool fromLeft = true;

  // Lob a ball at the lower half of the cloth, from alternate corners.
  ctx.every(2.4, delay: 0.2, () {
    final double reach = (_columns * _pitch) / 2 - 30;
    final double x = ctx.layout.centerX + (fromLeft ? -1 : 1) * reach * ctx.rng.nextDouble();
    _lobAt(ctx, Vector(x, _top + _rows * _pitch * (0.55 + 0.35 * ctx.rng.nextDouble())));
    fromLeft = !fromLeft;
  });
}

/// Throws a ball from the nearer bottom corner so that it passes through [target].
void _lobAt(DemoContext ctx, Vector target) {
  final bool fromLeft = target.x < ctx.layout.centerX;
  final Vector from = Vector(
    fromLeft ? ctx.layout.innerLeft + 24 : ctx.layout.innerRight - 24,
    ctx.layout.innerBottom - 24,
  );

  // Under gravity g (per step squared) a body launched at v is at v * n + g * n * (n + 1) / 2 after n steps.
  const int steps = 28;
  const double stepMs = 1000 / 60;
  final double g = ctx.engine.gravity.y * ctx.engine.gravity.scale * stepMs * stepMs;
  final Vector velocity = Vector((target.x - from.x) / steps, (target.y - from.y) / steps - g * (steps + 1) / 2);

  final ball = Bodies.circle(
    from.x,
    from.y,
    _ballRadius,
    BodyOptions(density: 0.003, frictionAir: 0, restitution: 0.4, velocity: velocity, render: solid(_ball)),
  );

  final balls = ctx.data['balls']! as List<Body>;
  balls.add(ball);
  ctx.world.add(ball);
  if (balls.length > 3) ctx.world.remove(balls.removeAt(0));
}
