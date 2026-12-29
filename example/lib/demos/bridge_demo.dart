import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFEAB308);
const Color _cargo = Color(0xFF38BDF8);

/// Composites.stack + Composites.chain: a row of planks hinged end to end and
/// tied to a cliff and a post makes a rope bridge. It slopes, so the cargo
/// dropped on it rolls and slides down the swaying deck and off the far end.
final Demo bridgeDemo = Demo(
  slug: 'bridge',
  name: 'Rope Bridge',
  description: 'Planks stacked in a row and chained together carry cargo down a swaying bridge',
  category: DemoCategory.composites,
  icon: Icons.linear_scale_rounded,
  accent: _accent,
  sourceFile: 'bridge_demo.dart',
  hint: 'Tap to drop cargo. Pull the deck down and let go',
  uses: [
    'Composites.stack',
    'Composites.chain',
    'Composite.rotate',
    'Constraint',
    'Body.nextGroup',
    'constraintIterations',
  ],
  // A chain of twenty joints is solved a few more times per step so that it stays the length it was built.
  constraintIterations: 10,
  build: _build,
  onSetup: _setup,
  onTap: _drop,
);

const double _plankHeight = 12;

/// How far neighbouring planks overlap. The hinge sits in the middle of the overlap.
const double _overlap = 10;

/// The two points the bridge is tied to: the edge of the cliff and, lower
/// down, the top of the post.
Vector get _high {
  final double x = WorldDimensions.innerLeft + (WorldDimensions.isWide ? 170 : 36);
  return Vector(x, WorldDimensions.centerY - (WorldDimensions.isWide ? 95 : 45));
}

Vector get _low {
  final Vector high = _high;
  final double x = WorldDimensions.innerRight - (WorldDimensions.isWide ? 250 : 72);
  return Vector(x, high.y + (x - high.x) * 0.36);
}

void _build(Composite world, math.Random rng) {
  final Vector high = _high;
  final Vector low = _low;
  final double floor = WorldDimensions.innerBottom;

  // The pillars stop just short of the deck so the planks never rub on them.
  const double clearance = _plankHeight / 2 + 2;
  final double cliffWidth = high.x - WorldDimensions.innerLeft;
  world.add([
    Bodies.rectangle(
      high.x - cliffWidth / 2,
      (high.y + clearance + floor) / 2,
      cliffWidth,
      floor - high.y - clearance,
      Walls.scenery(),
    ),
    Bodies.rectangle(low.x + 10, (low.y + clearance + floor) / 2, 20, floor - low.y - clearance, Walls.scenery()),
  ]);

  // Built a touch shorter than the gap it spans: stretched taut, its low end stays the lowest point even when loaded.
  final double length = Vector.distance(high, low) * 0.985;
  final int count = (length / 30).round();
  final double pitch = length / count; // hinge to hinge
  final double plankWidth = pitch + _overlap;

  // Bodies sharing a negative group never collide: the planks can overlap.
  final filter = CollisionFilter(group: Body.nextGroup(true));
  final List<Color> colors = ramp(shade(_accent, 0.1), shade(_accent, -0.45), count);

  Body plank(double x, double y, int column, int row, Body? lastBody, int index) {
    return Bodies.rectangle(
      x,
      y,
      plankWidth,
      _plankHeight,
      BodyOptions(
        collisionFilter: filter,
        chamfer: ChamferOptions(radius: [4]),
        // Heavy and air-damped, so the deck is not flung about by its cargo.
        density: 0.004,
        frictionAir: 0.04,
        render: solid(colors[column]),
      ),
    );
  }

  // One row of planks, built level. The negative column gap makes each plank
  // start `_overlap` before the previous one ends.
  final bridge = Composites.stack(high.x - _overlap / 2, high.y - _plankHeight / 2, count, 1, -_overlap, 0, plank);

  // Hinge each plank to the next. Offsets are fractions of a plank's width
  // from its centre; these two meet in the middle of the overlap.
  final double hinge = pitch / 2 / plankWidth;
  Composites.chain(bridge, hinge, 0, -hinge, 0, stiffness: 1, length: 0, render: rope(shade(_accent, 0.55)));

  // Tie both ends to the world, then swing the whole composite about its upper end so that it points at the post.
  bridge
    ..addConstraint(
      Constraint(pointA: high, bodyB: bridge.bodies.first, pointB: Vector(-pitch / 2, 0), length: 0, stiffness: 1),
    )
    ..addConstraint(
      Constraint(pointA: low, bodyB: bridge.bodies.last, pointB: Vector(pitch / 2, 0), length: 0, stiffness: 1),
    )
    ..rotate(math.atan2(low.y - high.y, low.x - high.x), high);

  world.add(bridge);
}

void _setup(DemoContext ctx) {
  ctx.data['cargo'] = <Body>[];

  // Keep dropping cargo on the upper half of the bridge.
  ctx.every(0.8, delay: 0.2, () {
    final Vector high = _high;
    final double x = high.x + (_low.x - high.x) * (0.1 + 0.45 * ctx.rng.nextDouble());
    _drop(ctx, Vector(x, high.y - 150));
  });
}

/// Adds a ball or a crate at [position]. The oldest piece makes room for it.
void _drop(DemoContext ctx, Vector position) {
  final double size = 10 + 4 * ctx.rng.nextDouble();
  final Color color = shade(_cargo, ctx.rng.nextDouble() * 0.5 - 0.2);
  final Body piece =
      ctx.rng.nextBool()
          ? Bodies.circle(
            position.x,
            position.y,
            size,
            BodyOptions(restitution: 0.3, friction: 0.3, render: solid(color)),
          )
          : Bodies.rectangle(
            position.x,
            position.y,
            size * 2,
            size * 2,
            // Nearly frictionless, so that crates slide down the slope the balls roll down.
            BodyOptions(friction: 0.001, chamfer: ChamferOptions(radius: [3]), render: solid(color)),
          );

  final cargo = ctx.data['cargo']! as List<Body>;
  cargo.add(piece);
  ctx.world.add(piece);
  final int limit = ctx.isPreview ? 6 : (ctx.layout.isWide ? 14 : 9);
  if (cargo.length > limit) ctx.world.remove(cargo.removeAt(0));
}
