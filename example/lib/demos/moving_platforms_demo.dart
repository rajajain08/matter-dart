import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF2DD4BF);
const Color _steel = Color(0xFF64748B);

/// Static bodies moved by hand. A conveyor belt carries boxes to a lift, the
/// lift raises them and tips them out, a paddle wheel throws them on and a
/// shuttle platform gives some of them a ride before they drop back onto the
/// belt. Only the cargo is simulated: every machine part is a static body
/// that the scene repositions before each step.
final Demo movingPlatformsDemo = Demo(
  slug: 'moving-platforms',
  name: 'Moving Platforms',
  description: 'A belt, a tipping lift, a paddle wheel and a shuttle pass boxes round in a loop',
  category: DemoCategory.forces,
  icon: Icons.elevator_rounded,
  accent: _accent,
  sourceFile: 'moving_platforms_demo.dart',
  hint: 'Tap to drop a box in. Drag a box onto the lift or the wheel',
  uses: ['Body.setPosition', 'Body.setAngle', 'Body.setVelocity', 'isStatic', 'Body.userData'],
  build: _build,
  onBeforeUpdate: _moveParts,
  onTap: _dropCargo,
  overlayPainter: _paintBelts,
);

/// Puts a hand-moved part where it belongs at [time] (in seconds). Each
/// moving body carries one of these in its `userData`.
typedef _Motion = void Function(Body part, double time);

const String _beltLabel = 'belt';
const String _cargoLabel = 'cargo';
const double _thickness = 12;
const double _liftWidth = 78;
const double _liftTop = 112;
const double _liftTilt = -0.7;
const double _liftSeconds = 7;
const double _wheelRadius = 62;
const double _wheelY = 256;
const double _wheelSpeed = -1.1; // radians per second; negative turns anticlockwise
const double _shuttleWidth = 60;
const double _shuttleY = 440;
const double _shuttleSeconds = 5;
const double _beltSpeed = 1.8; // world units per step at normal speed
const int _cargoPerMachine = 13;

/// One machine on a phone, three side by side on a wide screen.
int get _machines => WorldDimensions.isWide ? 3 : 1;

/// Height of the lift deck when it is down: level with the belt.
double get _liftBottom => WorldDimensions.innerBottom - _thickness / 2;

/// Eases from 0 to 1 while [t] goes from [from] to [to].
double _ease(double t, double from, double to) {
  return Curves.easeInOut.transform(((t - from) / (to - from)).clamp(0.0, 1.0));
}

/// The lift's cycle: wait at the bottom to be loaded, rise, tip, level out, come down.
double _liftY(double time) {
  final double t = (time / _liftSeconds) % 1;
  return _liftBottom + (_liftTop - _liftBottom) * (_ease(t, 0.14, 0.52) - _ease(t, 0.82, 1));
}

double _liftAngle(double time) {
  final double t = (time / _liftSeconds) % 1;
  return _liftTilt * (_ease(t, 0.52, 0.6) - _ease(t, 0.74, 0.82));
}

/// A static machine part that [motion] moves. Passing `true` to setPosition
/// and setAngle turns the move into the body's velocity for the step, which
/// is what lets a hand-moved body carry and push the things it touches.
Body _part(double width, double height, _Motion motion, {double friction = 0.3}) {
  final part = Bodies.rectangle(
    0,
    0,
    width,
    height,
    BodyOptions(isStatic: true, friction: friction, userData: motion, render: solid(_steel)),
  );
  // Start in place and at rest.
  motion(part, 0);
  return part
    ..setVelocity(Vector(0, 0))
    ..setAngularVelocity(0);
}

/// A box or a hexagon. (A ball would be a poor passenger: a belt only makes it spin on the spot.)
Body _cargo(math.Random rng, double x, double y, {required bool hexagon}) {
  final options = BodyOptions(
    label: _cargoLabel,
    friction: 0.1,
    chamfer: ChamferOptions(radius: [3]),
    render: solid(shade(_accent, rng.nextDouble() * 0.6 - 0.2)),
  );
  return hexagon ? Bodies.polygon(x, y, 6, 12.5, options) : Bodies.rectangle(x, y, 22, 22, options);
}

void _build(Composite world, math.Random rng) {
  final double width = WorldDimensions.innerWidth / _machines;

  for (int i = 0; i < _machines; i++) {
    final double left = WorldDimensions.innerLeft + i * width;
    // A machine that is not against the right wall gets a thin wall of its own.
    final bool needsWall = i < _machines - 1;
    final double right = left + width - (needsWall ? 6 : 0);
    if (needsWall) {
      world.add(
        Bodies.rectangle(right + 3, WorldDimensions.centerY + 30, 6, WorldDimensions.innerHeight - 60, Walls.scenery()),
      );
    }
    final double shaft = right - _liftWidth;
    // Neighbouring machines run out of step.
    final double phase = i * 2.6;

    // The belt never moves: the velocity it is given in _moveParts is all
    // that drags along whatever lies on it.
    final belt = Bodies.rectangle(
      (left + shaft) / 2,
      _liftBottom,
      shaft - left,
      _thickness,
      BodyOptions(isStatic: true, label: _beltLabel, friction: 0.5, render: solid(shade(_accent, -0.6), rim: 0)),
    );

    // The deck tips about its left end. It is slippery, so that the cargo
    // slides off when it does.
    final lift = _part(_liftWidth, _thickness, friction: 0.004, (part, time) {
      final double angle = _liftAngle(time + phase);
      final Vector hinge = Vector(shaft, _liftY(time + phase));
      part
        ..setPosition(hinge + Vector(math.cos(angle), math.sin(angle)) * (_liftWidth / 2), true)
        ..setAngle(angle, true);
    });

    // The apron hangs below the deck and closes the shaft while the lift is
    // up, so nothing can get underneath and be crushed on the way down.
    final double travel = _liftBottom - _liftTop;
    final apron = _part(6, travel, friction: 0, (part, time) {
      part.setPosition(Vector(shaft + 3, _liftY(time + phase) + (_thickness + travel) / 2), true);
    });

    final Vector hub = Vector(shaft - 34 - _wheelRadius, _wheelY);
    final paddles = <Body>[
      for (final offset in const [0.0, math.pi / 2])
        _part(_wheelRadius * 2, 10, (part, time) {
          part
            ..setPosition(hub)
            ..setAngle(offset + time * _wheelSpeed, true);
        }),
    ];

    // The shuttle keeps a box's width away from the walls at both ends of its
    // run, so that it cannot squeeze anything against them.
    final double from = left + 40 + _shuttleWidth / 2;
    final double to = shaft - 40 - _shuttleWidth / 2;
    final shuttle = _part(_shuttleWidth, 10, friction: 0.8, (part, time) {
      final double sway = 0.5 - 0.5 * math.cos((time + phase) / _shuttleSeconds * 2 * math.pi);
      part.setPosition(Vector(from + (to - from) * sway, _shuttleY), true);
    });

    world.add(<Body>[belt, apron, lift, ...paddles, shuttle]);
    world.add(Bodies.circle(hub.x, hub.y, 9, BodyOptions(isStatic: true, render: solid(shade(_steel, 0.25), rim: 0))));

    // Cargo, spread along the belt.
    for (int j = 0; j < _cargoPerMachine; j++) {
      final double x = left + 20 + (shaft - left - 40) * j / (_cargoPerMachine - 1);
      world.add(_cargo(rng, x, _liftBottom - 50 - (j.isOdd ? 30 : 0), hexagon: j % 3 == 2));
    }
  }
}

void _moveParts(DemoContext ctx, double delta) {
  for (final body in ctx.world.bodies) {
    final Object? motion = body.userData;
    if (motion is _Motion) {
      // Driven by simulated time, so slow motion slows the machines too.
      motion(body, ctx.elapsed);
    } else if (body.label == _beltLabel) {
      // A static body with a velocity is a conveyor belt: it stays where it
      // is and drags along whatever touches it. (Setting it once would do.)
      body.setVelocity(Vector(_beltSpeed, 0));
    } else if (body.label == _cargoLabel && body.position.y > _liftBottom) {
      // Pressed into the floor: it was dropped or dragged into a shaft and
      // the lift came down on it. Put it back at the start of its belt.
      final double width = ctx.layout.innerWidth / _machines;
      final int machine = ((body.position.x - ctx.layout.innerLeft) / width).floor().clamp(0, _machines - 1);
      body
        ..setPosition(Vector(ctx.layout.innerLeft + machine * width + 30, _liftBottom - 80))
        ..setVelocity(Vector(0, 0));
    }
  }
}

void _dropCargo(DemoContext ctx, Vector position) {
  final List<Body> cargo = ctx.world.bodies.where((body) => body.label == _cargoLabel).toList();
  if (cargo.length >= _cargoPerMachine * _machines + 12) ctx.world.remove(cargo.first);
  ctx.world.add(_cargo(ctx.rng, position.x, position.y, hexagon: ctx.rng.nextInt(3) == 0));
}

/// Marks that run along each belt at its speed, to show which way it carries.
void _paintBelts(DemoContext ctx, Canvas canvas) {
  const double spacing = 18;
  final mark =
      Paint()
        ..color = shade(_accent, 0.2).withValues(alpha: 0.7)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
  // The belt speed is in units per step, and there are 60 steps a second.
  final double shift = (ctx.elapsed * 60 * _beltSpeed) % spacing;

  for (final body in ctx.world.bodies) {
    if (body.label != _beltLabel) continue;
    final Bounds belt = body.bounds;
    for (double x = belt.min.x + 5 + shift; x < belt.max.x - 8; x += spacing) {
      canvas.drawLine(Offset(x, belt.min.y + 4), Offset(x + 4, belt.max.y - 4), mark);
    }
  }
}
