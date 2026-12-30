import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF8B5CF6);

/// Constraints: eighteen links pinned end to end hang from a fixed point.
/// The chain starts pulled to one side so it swings, and balls are thrown
/// at it to show that the links collide with everything except each other.
final Demo chainDemo = Demo(
  slug: 'chain',
  name: 'Chain',
  description: 'Links joined by constraints swing from a pin and get hit by balls',
  category: DemoCategory.constraints,
  icon: Icons.link_rounded,
  accent: _accent,
  sourceFile: 'chain_demo.dart',
  hint: 'Grab the end of the chain and whip it around',
  uses: ['Constraint', 'Body.nextGroup', 'CollisionFilter', 'constraintIterations'],
  constraintIterations: 6,
  positionIterations: 10,
  build: _build,
  onSetup: _setup,
);

const int _links = 18;
const double _linkW = 14;
const double _linkH = 24;
const double _gap = 2;

void _build(Composite world, math.Random rng) {
  final Vector anchor = Vector(WorldDimensions.centerX, WorldDimensions.innerTop + 10);
  const double length = _links * (_linkH + _gap);

  // Start the chain straight but swung out to the left, as far as the walls allow.
  final double reach = math.min(length * 0.85, WorldDimensions.innerWidth / 2 - 30);
  final double swing = math.asin(reach / length);
  final Vector along = Vector(-math.sin(swing), math.cos(swing));
  final Vector halfLink = along * (_linkH / 2);

  // Bodies sharing a negative group never collide with each other.
  final filter = CollisionFilter(group: Body.nextGroup(true));
  final List<Color> colors = ramp(shade(_accent, 0.45), shade(_accent, -0.15), _links);

  final links = <Body>[
    for (int i = 0; i < _links; i++)
      Bodies.rectangle(
        anchor.x + along.x * (_linkH / 2 + i * (_linkH + _gap)),
        anchor.y + along.y * (_linkH / 2 + i * (_linkH + _gap)),
        _linkW,
        _linkH,
        BodyOptions(
          angle: swing,
          density: 0.004,
          friction: 0.5,
          frictionAir: 0.012,
          collisionFilter: filter,
          chamfer: ChamferOptions(radius: [5]),
          render: solid(colors[i]),
        ),
      ),
  ];

  final joints = <Constraint>[
    // A zero-length constraint to a world point is a pin joint.
    Constraint(pointA: anchor, bodyB: links.first, pointB: -halfLink, length: 0, stiffness: 1, damping: 0.1),
    for (int i = 0; i < links.length - 1; i++)
      Constraint(
        bodyA: links[i],
        pointA: halfLink,
        bodyB: links[i + 1],
        pointB: -halfLink,
        length: _gap,
        stiffness: 1,
        damping: 0.1,
        render: rope(shade(_accent, 0.6), anchors: true),
      ),
  ];

  world.add(links);
  world.add(joints);
}

void _setup(DemoContext ctx) {
  final balls = <Body>[];
  bool fromRight = true;

  // Throw a ball at the chain every few seconds, alternating sides.
  ctx.every(3.5, delay: 2.2, () {
    final double x = fromRight ? ctx.layout.innerRight - 24 : ctx.layout.innerLeft + 24;
    final ball = Bodies.circle(
      x,
      ctx.layout.innerTop + 200,
      15,
      BodyOptions(
        density: 0.003,
        restitution: 0.5,
        velocity: Vector(fromRight ? -11 : 11, -4),
        render: solid(const Color(0xFFF472B6)),
      ),
    );
    fromRight = !fromRight;
    balls.add(ball);
    ctx.world.add(ball);
    if (balls.length > 3) ctx.world.remove(balls.removeAt(0));
  });
}
