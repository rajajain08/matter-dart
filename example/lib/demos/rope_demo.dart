import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF472B6);
const Color _rod = Color(0xFF60A5FA);
const Color _crate = Color(0xFFFBBF24);

/// Constraint.rope: a constraint that only pulls. A plain constraint holds
/// its two ends at one distance, like a rod; a rope stops them getting
/// further apart than its length and otherwise leaves them alone.
///
/// Two balls hang side by side, one on a rope and one on a rod. Swinging,
/// they cannot be told apart. Lifted above its hook and let go, the ball on
/// the rope falls free until the rope is taut, while the rod carries its ball
/// round in a circle. Below them, balloons (bodies with a negative gravity
/// scale) pull their strings taut, and two crates are tied together with more
/// rope than the gap between them.
///
/// A slack rope is drawn hanging by the built-in painter; the labels read
/// Constraint.isSlack.
final Demo ropeDemo = Demo(
  slug: 'rope',
  name: 'Slack Rope',
  description: 'A rope only pulls: it goes slack when its ends come together, where a rod would push',
  category: DemoCategory.constraints,
  icon: Icons.gesture_rounded,
  accent: _accent,
  sourceFile: 'rope_demo.dart',
  hint: 'Lift a ball above its hook and let go. Pull a balloon down, or drag a crate until its rope is taut',
  uses: ['Constraint.rope', 'Constraint.maxLength', 'Constraint.isSlack', 'BodyOptions.gravityScale'],
  // A rope that goes taut stops a falling ball in one step: more passes keep it from stretching as it does.
  constraintIterations: 4,
  build: _build,
  onSetup: _setup,
  overlayPainter: _paintLabels,
);

const String _ropeLabel = 'rope';
const String _rodLabel = 'rod';

/// How long the two pendulums are, and how high their hooks.
double _reach(WorldLayout layout) => layout.isWide ? 230 : 200;
double _hookY(WorldLayout layout) => layout.innerTop + 70;

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final double length = _reach(layout), hookY = _hookY(layout);
  // How far the balls are pulled to one side to begin with: less on a phone, where the wall is nearer.
  final double pull = layout.isWide ? 0.7 : 0.33;

  // The same ball twice, pulled the same way to one side: on a rope, and on a rod.
  for (final (String label, double share, Color color) in [(_ropeLabel, 0.32, _accent), (_rodLabel, 0.68, _rod)]) {
    final Vector hook = Vector(layout.innerLeft + layout.innerWidth * share, hookY);
    final ball = Bodies.circle(
      hook.x - length * math.sin(pull),
      hook.y + length * math.cos(pull),
      18,
      BodyOptions(density: 0.002, frictionAir: 0.002, render: solid(color)),
    );
    world.add([
      Bodies.circle(hook.x, hook.y, 5, BodyOptions(isStatic: true, isSensor: true, render: solid(kRopeColor, rim: 0))),
      ball,
      label == _ropeLabel
          // A rope as long as the ball is from the hook now. It is never longer; it may be shorter.
          ? Constraint.rope(pointA: hook, bodyB: ball, label: label, render: rope(shade(color, 0.3)))
          // A plain constraint keeps the distance it was made with, both ways.
          : Constraint(pointA: hook, bodyB: ball, label: label, render: rope(shade(color, 0.3), lineWidth: 3)),
    ]);
  }

  // Balloons: a negative gravity scale makes a body rise. Each is held by a string from a weight on the floor.
  final List<double> balloons = layout.isWide ? const [0.08, 0.24, 0.76, 0.92] : const [0.14, 0.86];
  for (int i = 0; i < balloons.length; i++) {
    final double x = layout.innerLeft + layout.innerWidth * balloons[i];
    final double string = 150 + 40.0 * (i % 2);
    final weight = Bodies.rectangle(
      x,
      layout.innerBottom - 9,
      34,
      18,
      BodyOptions(density: 0.01, friction: 0.8, render: solid(const Color(0xFF64748B))),
    );
    final balloon = Bodies.circle(
      x,
      layout.innerBottom - 60,
      20,
      BodyOptions(
        gravityScale: -0.6,
        density: 0.0004,
        frictionAir: 0.04,
        restitution: 0.4,
        render: solid(shade(_accent, 0.25 * i - 0.1)),
      ),
    );
    world.add([
      weight,
      balloon,
      Constraint.rope(
        bodyA: weight,
        pointA: Vector(0, -9),
        bodyB: balloon,
        pointB: Vector(0, 20),
        maxLength: string,
        label: 'string',
        render: rope(kRopeColor, lineWidth: 1.5),
      ),
    ]);
  }

  // Two crates tied together with more rope than the gap between them, each on a stand of its own so that the
  // rope has somewhere to hang. One can be moved, or can bump into the other, without the other knowing. Pull it
  // far enough and the second one comes along.
  final double middle = layout.centerX, top = layout.innerBottom - 90;
  for (final double side in const [-1, 1]) {
    world.add(
      Bodies.rectangle(
        middle + side * 52,
        top + 45,
        44,
        90,
        BodyOptions(isStatic: true, friction: 0.6, render: solid(shade(Walls.fill, 0.16), rim: 0)),
      ),
    );
  }
  final crateA = Bodies.rectangle(middle - 52, top - 17, 34, 34, BodyOptions(friction: 0.4, render: solid(_crate)));
  final crateB = Bodies.rectangle(
    middle + 52,
    top - 17,
    34,
    34,
    BodyOptions(friction: 0.4, render: solid(shade(_crate, -0.2))),
  );
  world.add([
    crateA,
    crateB,
    Constraint.rope(bodyA: crateA, bodyB: crateB, maxLength: 190, label: 'tether', render: rope(shade(_crate, 0.3))),
  ]);
}

void _setup(DemoContext ctx) {
  ctx.data['rope'] = ctx.world.allConstraints().firstWhere((constraint) => constraint.label == _ropeLabel);
}

/// Names the two pendulums, and says which state the rope is in.
void _paintLabels(DemoContext ctx, Canvas canvas) {
  final WorldLayout layout = ctx.layout;
  final Constraint rope = ctx.data['rope']! as Constraint;
  final double y = _hookY(layout) - 26;
  drawLabel(
    canvas,
    rope.isSlack ? 'rope: slack' : 'rope: taut',
    Offset(layout.innerLeft + layout.innerWidth * 0.32, y),
    color: shade(_accent, rope.isSlack ? 0.1 : 0.5),
  );
  drawLabel(canvas, 'rod', Offset(layout.innerLeft + layout.innerWidth * 0.68, y), color: shade(_rod, 0.4));
}
