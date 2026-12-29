import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFA78BFA);
const Color _steel = Color(0xFF64748B);
const Color _ball = Color(0xFFFBBF24);

/// Constraint.hinge with a motor and with stops.
///
/// The windmill is a rotor on a hinge whose motor turns it at a set speed,
/// using no more than a set torque: it bats the balls that fall on it, but a
/// crate out on a blade that is going up is more than it can lift at speed,
/// and it slows right down until the crate has slid in over the hub. The
/// seesaw is a plank on a hinge with a stop on each side (minAngle and
/// maxAngle): it tips a third of a radian and no further, with nothing in
/// the world for it to rest on. The buggy has a motor in each axle and
/// reverses them at the walls.
///
/// Nothing here runs per step except the code that turns the buggy round.
final Demo motorsDemo = Demo(
  slug: 'motors',
  name: 'Motors & Limits',
  description: 'Hinges with motors and stops: a windmill that slows under load, a seesaw with limits, a driven buggy',
  category: DemoCategory.constraints,
  icon: Icons.settings_rounded,
  accent: _accent,
  sourceFile: 'motors_demo.dart',
  hint: 'Tap to drop a crate: on a rising blade it slows the windmill down, on the seesaw it tips it to its stop',
  uses: [
    'Constraint.hinge',
    'Constraint.motorSpeed',
    'Constraint.maxMotorTorque',
    'Constraint.minAngle',
    'Constraint.maxAngle',
    'Constraint.jointAngle',
    'Composites.car',
  ],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _turnRound,
  overlayPainter: _paintReadouts,
  onTap: _dropCrate,
);

const String _millLabel = 'mill';
const String _seesawLabel = 'seesaw';

/// The speed of the windmill, in radians per step: about a turn every three seconds.
const double _millSpeed = 0.035;

/// The size and the mass of a crate dropped by a tap.
const double _crateSize = 30;
const double _crateMass = 0.003 * _crateSize * _crateSize;

/// How far the seesaw tips each way, in radians.
const double _tilt = 0.32;

/// The speed of the buggy's wheels, in radians per step.
const double _wheelSpeed = 0.16;
const double _wheel = 16;

Vector _millAt(WorldLayout layout) {
  return layout.isWide
      ? Vector(layout.innerLeft + layout.innerWidth * 0.3, layout.innerTop + 190)
      : Vector(layout.centerX, layout.innerTop + 150);
}

Vector _seesawAt(WorldLayout layout) {
  return layout.isWide
      ? Vector(layout.innerLeft + layout.innerWidth * 0.72, layout.innerTop + 300)
      : Vector(layout.centerX, layout.innerTop + 370);
}

double _blade(WorldLayout layout) => layout.isWide ? 220 : 180;
double _plank(WorldLayout layout) => layout.isWide ? 300 : 230;

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;

  // The windmill: two bars made into one body, on a hinge to a point in the world.
  final Vector mill = _millAt(layout);
  final double blade = _blade(layout);
  final part = BodyOptions(render: solid(_accent));
  final rotor = Body.create(
    BodyOptions(
      label: _millLabel,
      friction: 0.3,
      // The default air friction takes a hundredth of the spin away at every step, which is about all that the
      // motor of the larger rotor has to give: it would never quite reach its speed.
      frictionAir: 0.001,
      parts: [Bodies.rectangle(mill.x, mill.y, blade, 12, part), Bodies.rectangle(mill.x, mill.y, 12, blade, part)],
    ),
  );
  world.add([
    rotor,
    Constraint.hinge(
      bodyB: rotor,
      anchor: mill,
      label: _millLabel,
      motorSpeed: _millSpeed,
      // What it takes to hold a crate a third of the way out on a level blade: its mass times gravity (0.001)
      // times that distance. A ball is no trouble; a crate further out on a blade that is going up is more than
      // the motor can lift at speed, so the windmill slows until the crate has slid in towards the hub.
      maxMotorTorque: _crateMass * 0.001 * blade / 6,
      render: rope(shade(_accent, 0.6)),
    ),
  ]);

  // The seesaw: a plank on a hinge with a stop each way. The post under it is only for show.
  final Vector seesaw = _seesawAt(layout);
  final plank = Bodies.rectangle(
    seesaw.x,
    seesaw.y,
    _plank(layout),
    12,
    BodyOptions(label: _seesawLabel, friction: 0.4, render: solid(_steel)),
  );
  world.add([
    Bodies.polygon(
      seesaw.x,
      seesaw.y + 26,
      3,
      22,
      BodyOptions(isStatic: true, isSensor: true, angle: -math.pi / 2, render: solid(shade(_steel, -0.4), rim: 0)),
    ),
    plank,
    Constraint.hinge(
      bodyB: plank,
      anchor: seesaw,
      label: _seesawLabel,
      minAngle: -_tilt,
      maxAngle: _tilt,
      render: rope(shade(_steel, 0.5)),
    ),
  ]);

  // A road for the buggy: wheels grip with the lower friction of the two bodies in contact.
  world.add(
    Bodies.rectangle(
      layout.centerX,
      layout.innerBottom - 3,
      layout.innerWidth,
      6,
      BodyOptions(isStatic: true, friction: 1, render: solid(shade(Walls.fill, 0.16), rim: 0)),
    ),
  );
}

/// What the scene remembers between steps, kept in `ctx.data`.
class _Works {
  _Works(this.rotor, this.mill, this.seesaw, this.buggy);

  final Body rotor;
  final Constraint mill;
  final Constraint seesaw;
  final Composite buggy;

  /// 1 while the buggy is driving to the right, -1 to the left; and the steps it has spent going nowhere.
  double heading = 1;
  int stalled = 0;

  final List<Body> dropped = <Body>[];
}

_Works _works(DemoContext ctx) => ctx.data['works']! as _Works;

void _setup(DemoContext ctx) {
  final WorldLayout layout = ctx.layout;

  // Chassis centre x and y, chassis width and height, wheel radius.
  final Composite buggy = Composites.car(layout.innerLeft + 90, layout.innerBottom - 6 - _wheel - 10, 84, 18, _wheel);
  buggy.bodies[0].render = solid(shade(_accent, 0.2));
  for (final Body wheel in buggy.bodies.skip(1)) {
    wheel.render = solid(const Color(0xFF475569));
  }
  for (final Constraint axle in buggy.constraints) {
    // The wheels spin up over a quarter of a second, and spin on the spot against something too heavy to push.
    axle.maxMotorTorque = buggy.bodies[1].inertia * _wheelSpeed / 15 / 278;
    axle.render.strokeStyle = shade(_accent, 0.6);
  }
  ctx.world.add(buggy);

  Constraint named(String label) => ctx.world.allConstraints().firstWhere((constraint) => constraint.label == label);
  final works = _Works(ctx.body(_millLabel)!, named(_millLabel), named(_seesawLabel), buggy);
  ctx.data['works'] = works;
  _drive(works);

  // A ball now and again, above one side of the windmill. On a wide screen, where the seesaw stands beside the
  // windmill instead of under it, every other ball is for the seesaw.
  int count = 0;
  ctx.every(1.4, () {
    count++;
    final bool forSeesaw = layout.isWide && count.isEven;
    final double x =
        forSeesaw
            ? _seesawAt(layout).x + (ctx.rng.nextDouble() - 0.35) * _plank(layout) * 0.8
            : _millAt(layout).x + (ctx.rng.nextDouble() - 0.3) * _blade(layout) * 0.7;
    final ball = Bodies.circle(
      x,
      layout.innerTop + 16,
      9 + 4 * ctx.rng.nextDouble(),
      BodyOptions(restitution: 0.3, friction: 0.05, render: solid(shade(_ball, ctx.rng.nextDouble() * 0.4 - 0.2))),
    );
    ctx.world.add(ball);
    // A ball has done its work after eight seconds: taking it away keeps the road clear for the buggy.
    ctx.after(8, () => ctx.world.remove(ball));
  }, delay: 0.3);
}

/// Points the motors of the buggy the way it is heading.
void _drive(_Works works) {
  for (final Constraint axle in works.buggy.constraints) {
    // An axle made by Composites.car runs from the wheel (bodyA) to the chassis (bodyB), and a motor turns bodyB
    // relative to bodyA: for wheels that turn clockwise, which drives to the right, the speed is negative.
    axle.motorSpeed = -works.heading * _wheelSpeed;
  }
}

void _turnRound(DemoContext ctx, double delta) {
  final _Works works = _works(ctx);
  final Body chassis = works.buggy.bodies[0];
  final double before = works.heading;

  if (chassis.position.x > ctx.layout.innerRight - 80) works.heading = -1;
  if (chassis.position.x < ctx.layout.innerLeft + 80) works.heading = 1;
  // Something in the way for a second and a half: try the other direction.
  final bool held = works.buggy.bodies.contains(ctx.draggedBody);
  works.stalled = chassis.speed < 0.2 && !held ? works.stalled + 1 : 0;
  if (works.stalled > 90) {
    works.heading = -works.heading;
    works.stalled = 0;
  }
  if (works.heading != before) _drive(works);
}

void _dropCrate(DemoContext ctx, Vector position) {
  final _Works works = _works(ctx);
  final crate = Bodies.rectangle(
    position.x,
    position.y,
    _crateSize,
    _crateSize,
    BodyOptions(density: 0.003, friction: 0.5, chamfer: ChamferOptions(radius: [4]), render: solid(_steel)),
  );
  works.dropped.add(crate);
  ctx.world.add(crate);
  // Only the last few crates are kept.
  if (works.dropped.length > 5) ctx.world.remove(works.dropped.removeAt(0));
}

/// Says what the motor of the windmill and the stops of the seesaw are doing.
void _paintReadouts(DemoContext ctx, Canvas canvas) {
  final _Works works = _works(ctx);
  final WorldLayout layout = ctx.layout;

  final Vector mill = _millAt(layout);
  final bool loaded = works.rotor.angularSpeed < _millSpeed * 0.7;
  drawLabel(
    canvas,
    loaded ? 'motor: under load' : 'motor: at speed',
    Offset(mill.x, mill.y - _blade(layout) / 2 - 22),
    color: loaded ? const Color(0xFFF87171) : shade(_accent, 0.4),
  );

  // The two stops, drawn as the lines the plank comes to rest along.
  final Vector seesaw = _seesawAt(layout);
  final double half = _plank(layout) / 2;
  final Paint stop =
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 1;
  for (final double angle in const [-_tilt, _tilt]) {
    final Offset arm = Offset(math.cos(angle), math.sin(angle)) * half;
    canvas.drawLine(Offset(seesaw.x, seesaw.y) - arm, Offset(seesaw.x, seesaw.y) + arm, stop);
  }
  final double tilt = works.seesaw.jointAngle;
  final bool atStop = tilt.abs() > _tilt - 0.01;
  drawLabel(
    canvas,
    'tilt ${(tilt * 180 / math.pi).toStringAsFixed(0)}°${atStop ? ': at its stop' : ''}',
    Offset(seesaw.x, seesaw.y + 62),
    color: shade(_steel, atStop ? 0.7 : 0.4),
  );
}
