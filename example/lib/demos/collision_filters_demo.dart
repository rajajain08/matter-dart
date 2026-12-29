import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF38BDF8);

/// Collision filters: every body belongs to a `category` (one bit) and
/// collides only with the categories set in its `mask`, and only if the
/// other body's mask agrees.
///
/// Each ball colour has its own category. A gate's mask holds a single
/// colour, so it is solid for that colour and thin air for the others; a
/// ball's mask holds the walls and its own colour, so the colours also fall
/// straight through each other. The balls end up sorted on three levels.
/// When the stage is full every ball gets a mask of 0, which collides with
/// nothing, and they all drop out through the floor.
final Demo collisionFiltersDemo = Demo(
  slug: 'collision-filters',
  name: 'Collision Filters',
  description: 'Three gates that each stop one colour of ball and let the others fall through',
  category: DemoCategory.collision,
  icon: Icons.filter_alt_rounded,
  accent: _accent,
  sourceFile: 'collision_filters_demo.dart',
  hint: 'Tap to drop a ball. Drag one: it can only be pushed through gates of another colour',
  uses: ['CollisionFilter', 'CollisionFilter.category', 'CollisionFilter.mask', 'Composite.remove'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _removeFallen,
  onTap: (ctx, position) => _drop(ctx, ctx.rng.nextInt(_colors.length), position.x, position.y),
  overlayPainter: _paintLabels,
);

/// The default category, which the walls and the gates keep.
const int _defaultCategory = 0x0001;

/// One category bit per ball colour.
const List<int> _categories = [0x0002, 0x0004, 0x0008];
const List<Color> _colors = [Color(0xFFFB7185), Color(0xFFFBBF24), _accent];

const double _ballRadius = 13;
const double _gateThickness = 10;

/// Height of gate [i], counted from the top one.
double _gateY(int i) => WorldDimensions.innerTop + 190 + i * 165;

void _build(Composite world, math.Random rng) {
  for (int i = 0; i < _categories.length; i++) {
    world.add(
      Bodies.rectangle(
        WorldDimensions.centerX,
        _gateY(i),
        WorldDimensions.innerWidth,
        _gateThickness,
        BodyOptions(
          isStatic: true,
          // Only this colour may touch the gate.
          collisionFilter: CollisionFilter(mask: _categories[i]),
          render: BodyRenderOptions(fillStyle: shade(_colors[i], -0.55), strokeStyle: _colors[i], lineWidth: 1.5),
        ),
      ),
    );
  }
}

Body _ball(int color, double x, double y) {
  return Bodies.circle(
    x,
    y,
    _ballRadius,
    BodyOptions(
      restitution: 0.3,
      friction: 0.05,
      // Its own colour (other balls of it, and its gate) plus the walls.
      collisionFilter: CollisionFilter(category: _categories[color], mask: _defaultCategory | _categories[color]),
      render: solid(_colors[color]),
    ),
  );
}

/// Adds a ball of the given [color] (an index into [_colors]).
void _drop(DemoContext ctx, int color, double x, double y) {
  final double clampedX = x.clamp(ctx.layout.innerLeft + _ballRadius, ctx.layout.innerRight - _ballRadius);
  final Body ball = _ball(color, clampedX, y);
  (ctx.data['balls']! as List<Body>).add(ball);
  ctx.world.add(ball);
}

void _setup(DemoContext ctx) {
  final balls = <Body>[];
  ctx.data['balls'] = balls;

  // Enough for a layer or two of each colour, then start over.
  final int capacity = (ctx.layout.isWide ? 150 : 72) ~/ (ctx.isPreview ? 2 : 1);
  bool emptying = false;

  double randomX() => ctx.layout.innerLeft + ctx.rng.nextDouble() * ctx.layout.innerWidth;

  // The scene opens with a few balls of each colour already falling towards their gate.
  for (int i = 0; i < 12; i++) {
    final int color = i % _colors.length;
    final double top = ctx.layout.innerTop + 12;
    _drop(ctx, color, randomX(), top + ctx.rng.nextDouble() * (_gateY(color) - top - 40));
  }

  ctx.every(ctx.layout.isWide ? 0.055 : 0.11, () {
    if (emptying) return;
    _drop(ctx, ctx.rng.nextInt(_colors.length), randomX(), ctx.layout.innerTop + 12);
    if (balls.length < capacity) return;

    emptying = true;
    for (final ball in balls) {
      ball.collisionFilter.mask = 0;
    }
    ctx.after(1.8, () => emptying = false);
  });
}

/// Takes out the balls that have dropped through the floor.
void _removeFallen(DemoContext ctx, double delta) {
  (ctx.data['balls']! as List<Body>).removeWhere((ball) {
    if (ball.position.y < ctx.height + 40) return false;
    ctx.world.remove(ball);
    return true;
  });
}

void _paintLabels(DemoContext ctx, Canvas canvas) {
  for (int i = 0; i < _categories.length; i++) {
    final String category = '0x${_categories[i].toRadixString(16).padLeft(4, '0')}';
    drawLabel(
      canvas,
      'mask: $category  ·  stops only category $category',
      Offset(ctx.layout.innerLeft + 8, _gateY(i) + _gateThickness / 2 + 11),
      color: shade(_colors[i], 0.25),
      fontSize: 10.5,
      anchor: Alignment.centerLeft,
    );
  }
}
