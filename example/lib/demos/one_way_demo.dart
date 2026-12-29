import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF4ADE80);
const Color _ball = Color(0xFFFBBF24);

/// One-way platforms: ledges made with `isOneWay: true` are solid only from
/// above. The hopper jumps from ledge to ledge straight up through them and
/// lands on each, as a platform game character does; balls thrown up from the
/// floor pass through on the way up and are caught on the way down.
///
/// From the top ledge the hopper drops back to the floor. That is the other
/// half of the mechanism: while it is dropping, a listener on
/// Engine.onBeforeSolve switches off its contacts with the ledges
/// (Pair.disableUntilSeparated), so it falls through all of them.
final Demo oneWayDemo = Demo(
  slug: 'one-way',
  name: 'One-Way Platforms',
  description: 'Ledges that are solid only from above: a hopper jumps up through them, lands, and drops back down',
  category: DemoCategory.collision,
  icon: Icons.stairs_rounded,
  accent: _accent,
  sourceFile: 'one_way_demo.dart',
  hint: 'Tap to throw a ball up from the floor to that height: it goes up through the ledges and lands on one',
  uses: [
    'BodyOptions.isOneWay',
    'Engine.onBeforeSolve',
    'Pair.disableUntilSeparated',
    'Pair.normalFor',
    'Body.setVelocity',
  ],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _hop,
  overlayPainter: _paintState,
  onTap: _throwBall,
);

const String _ledgeLabel = 'ledge';
const String _hopperLabel = 'hopper';

/// How many ledges there are, how far apart they are in height, and how thick.
const int _ledges = 4;
const double _rise = 104;
const double _thickness = 10;

/// What gravity adds to the speed of a falling body in every step: the gravity scale (0.001) times the square
/// of the step length in milliseconds.
const double _gravity = 0.001 * (1000 / 60) * (1000 / 60);

/// How far above a ledge the hopper is at the top of a jump onto it.
const double _clearance = 30;

double _ledgeWidth(WorldLayout layout) => layout.isWide ? 170 : 130;

/// The middle of the top of ledge [level]: 1 is the lowest. They zigzag about the middle of the stage.
Vector _ledgeTop(WorldLayout layout, int level) {
  final double side = level.isOdd ? -1 : 1;
  return Vector(layout.centerX + side * (_ledgeWidth(layout) / 2 + 5), layout.innerBottom - level * _rise);
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  for (int level = 1; level <= _ledges; level++) {
    final Vector top = _ledgeTop(layout, level);
    world.add(
      Bodies.rectangle(
        top.x,
        top.y + _thickness / 2,
        _ledgeWidth(layout),
        _thickness,
        // The one line this scene is about.
        BodyOptions(isStatic: true, isOneWay: true, label: _ledgeLabel, friction: 0.8, render: glass(_accent)),
      ),
    );
  }

  world.add(
    Bodies.rectangle(
      layout.centerX,
      layout.innerBottom - 15,
      22,
      30,
      BodyOptions(
        label: _hopperLabel,
        // Never tips over, and keeps its sideways speed in the air: a jump lands where it was aimed.
        inertia: double.infinity,
        frictionAir: 0,
        friction: 0.8,
        chamfer: ChamferOptions(radius: [6]),
        render: solid(_accent),
      ),
    ),
  );
}

/// What the scene remembers between steps, kept in `ctx.data`.
class _Hopper {
  _Hopper(this.body);

  final Body body;

  /// Whether something was holding the hopper up in the last step, how many steps ago something last did, and
  /// for how many steps running it has been standing.
  bool supported = false;
  int unsupported = 0;
  int rested = 0;

  /// True from the moment the hopper lets go of the top ledge until it is back on the floor.
  bool dropping = false;

  final List<Body> balls = <Body>[];
}

_Hopper _hopper(DemoContext ctx) => ctx.data['hopper']! as _Hopper;

void _setup(DemoContext ctx) {
  final hopper = _Hopper(ctx.body(_hopperLabel)!);
  ctx.data['hopper'] = hopper;

  // Standing on something: the other body pushes the hopper upwards.
  void feel(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      if (pair.involves(hopper.body) && pair.isEnabled && pair.normalFor(hopper.body).y < -0.5) {
        hopper.supported = true;
      }
    }
  }

  ctx.engine.onCollisionStart(feel);
  ctx.engine.onCollisionActive(feel);

  // Dropping down: contacts are found as always, and switched off here before the solver sees them. A contact
  // switched off this way stays off until the two bodies have parted, so once per ledge is enough.
  ctx.engine.onBeforeSolve((pairs) {
    if (!hopper.dropping) return;
    for (final Pair pair in pairs) {
      if (pair.involves(hopper.body) && pair.other(hopper.body)!.label == _ledgeLabel) pair.disableUntilSeparated();
    }
  });

  // A ball now and again, thrown up from the floor to a height of its own.
  ctx.every(2.2, () {
    final WorldLayout layout = ctx.layout;
    final double x = layout.innerLeft + 30 + ctx.rng.nextDouble() * (layout.innerWidth - 60);
    _throwBall(ctx, Vector(x, layout.innerBottom - _rise * (1.4 + 2.8 * ctx.rng.nextDouble())));
  }, delay: 1);
}

/// The ledge the hopper is standing on: 0 for the floor.
int _level(DemoContext ctx, Body body) {
  final double feet = body.bounds.max.y;
  int level = 0;
  while (level < _ledges && _ledgeTop(ctx.layout, level + 1).y > feet - 6) {
    level++;
  }
  return level;
}

void _hop(DemoContext ctx, double delta) {
  final _Hopper hopper = _hopper(ctx);
  final Body body = hopper.body;
  final bool held = identical(ctx.draggedBody, body);

  // Held up within the last few steps and hardly moving (a contact with a ball underneath comes and goes), or
  // wedged between two balls, where nothing pushes straight up but it is not going anywhere either.
  hopper.unsupported = hopper.supported ? 0 : hopper.unsupported + 1;
  final bool settled = (hopper.unsupported < 5 && body.speed < 0.6) || body.speed < 0.05;
  hopper.rested = settled && !held ? hopper.rested + 1 : 0;
  hopper.supported = false; // the collision listeners set it again during the step, if it still is
  if (hopper.rested == 0) return;

  final int level = _level(ctx, body);
  if (level == 0) hopper.dropping = false;
  // Standing: stop sliding, and wait a moment before the next move.
  body.setVelocity(Vector(body.velocity.x * 0.6, body.velocity.y));
  if (hopper.rested < 28) return;
  // Caught on the way down by a ball lying on a ledge, which is not a ledge: carry on up from here.
  hopper.dropping = false;

  if (level == _ledges) {
    hopper.dropping = true;
    return;
  }

  // Jump onto the next ledge, through it from underneath. The way up takes speed / gravity steps and reaches
  // speed squared / (2 * gravity) high; the rest of the flight is the fall from there back to the ledge.
  final Vector target = _ledgeTop(ctx.layout, level + 1);
  final double climb = body.bounds.max.y - target.y + _clearance;
  final double speed = math.sqrt(2 * _gravity * climb);
  final double flight = speed / _gravity + math.sqrt(2 * _clearance / _gravity);
  body.setVelocity(Vector((target.x - body.position.x) / flight, -speed));
}

/// Throws a ball up from the floor below [position] with the speed that takes it to that height.
void _throwBall(DemoContext ctx, Vector position) {
  final _Hopper hopper = _hopper(ctx);
  final WorldLayout layout = ctx.layout;
  final double floor = layout.innerBottom - 12;
  final ball = Bodies.circle(
    position.x.clamp(layout.innerLeft + 14, layout.innerRight - 14),
    floor,
    11,
    // Without air friction the ball gets as high as the speed it is given says.
    BodyOptions(
      restitution: 0.2,
      friction: 0.3,
      frictionAir: 0,
      render: solid(shade(_ball, ctx.rng.nextDouble() * 0.4 - 0.2)),
    ),
  );
  // No faster than the engine lets a body go (Body.maxVelocity is 25 units a step).
  final double height = math.max(40.0, floor - position.y);
  ball.setVelocity(Vector(0, -math.min(24.0, math.sqrt(2 * _gravity * height))));
  hopper.balls.add(ball);
  ctx.world.add(ball);
  if (hopper.balls.length > (ctx.isPreview ? 6 : 10)) ctx.world.remove(hopper.balls.removeAt(0));
}

/// Marks the solid side of each ledge, and says what the hopper is doing.
void _paintState(DemoContext ctx, Canvas canvas) {
  final WorldLayout layout = ctx.layout;
  final _Hopper hopper = _hopper(ctx);
  final Paint top =
      Paint()
        ..color = shade(_accent, 0.5)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
  final double half = _ledgeWidth(layout) / 2;
  for (int level = 1; level <= _ledges; level++) {
    final Vector at = _ledgeTop(layout, level);
    canvas.drawLine(Offset(at.x - half, at.y), Offset(at.x + half, at.y), top);
  }

  final String doing =
      hopper.dropping
          ? 'dropping: ledge contacts switched off'
          : hopper.body.velocity.y < -0.5
          ? 'going up: ledges let it through'
          : 'ledges hold what lands on them';
  drawLabel(
    canvas,
    doing,
    Offset(layout.centerX, layout.innerTop + 18),
    color: shade(_accent, 0.4),
    fontSize: layout.isWide ? 12 : 10,
  );
}
