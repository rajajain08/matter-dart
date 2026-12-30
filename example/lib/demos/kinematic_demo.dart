import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF818CF8);
const Color _steel = Color(0xFF64748B);
const String _ballLabel = 'ball';
const String _crateLabel = 'crate';

/// Kinematic bodies: machine parts that nothing can push, moved by the engine
/// at the velocity they are given. A platform shuttles crates from side to
/// side, a lift goes up and down by the wall giving a ride to whatever rolls
/// onto it, and a spinner bats away the balls that land on it. Each part is
/// created once with `isKinematic: true` and a velocity; the only code that
/// runs afterwards turns the platform and the lift round at the ends of
/// their tracks.
final Demo kinematicDemo = Demo(
  slug: 'kinematic',
  name: 'Kinematic Bodies',
  description: 'A shuttle, a lift and a spinner that move by themselves and cannot be pushed',
  category: DemoCategory.forces,
  icon: Icons.settings_ethernet_rounded,
  accent: _accent,
  sourceFile: 'kinematic_demo.dart',
  hint: 'Drag a crate onto the lift, or tap to drop a ball on the spinner',
  uses: ['BodyOptions.isKinematic', 'Body.setVelocity', 'Body.setAngularVelocity', 'Engine.onBeforeUpdate'],
  build: _build,
  onSetup: _setup,
  onTap: _dropBall,
);

const double _platformSpeed = 1.4; // world units per step
const double _liftSpeed = 1.1;

/// The floor of the shuttle's track, a third of the way up the stage.
double _shuttleY(WorldLayout layout) => layout.innerBottom - 150;

/// The parts are a little smaller on a phone, to leave the shuttle a track worth the name.
double _shuttleWidth(WorldLayout layout) => layout.isWide ? 130 : 90;
double _liftWidth(WorldLayout layout) => layout.isWide ? 80 : 56;

/// The ends of the shuttle's track: clear of the left wall, and of the lift on the right.
double _trackLeft(WorldLayout layout) => layout.innerLeft + _shuttleWidth(layout) / 2 + 20;
double _trackRight(WorldLayout layout) => layout.innerRight - _liftWidth(layout) - 15 - _shuttleWidth(layout) / 2;

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  BodyOptions part(String label, {double friction = 0.9}) {
    return BodyOptions(isKinematic: true, label: label, friction: friction, render: solid(_steel));
  }

  // The shuttle: set moving once, it keeps going until it is given another velocity.
  final shuttle = Bodies.rectangle(
    _trackLeft(layout) + 30,
    _shuttleY(layout),
    _shuttleWidth(layout),
    14,
    part('shuttle'),
  );
  shuttle.setVelocity(Vector(_platformSpeed, 0));

  // The lift, against the right wall.
  final double liftWidth = _liftWidth(layout);
  final lift = Bodies.rectangle(
    layout.innerRight - liftWidth / 2 - 5,
    layout.innerBottom - 20,
    liftWidth,
    14,
    part('lift'),
  );
  lift.setVelocity(Vector(0, -_liftSpeed));

  // The spinner needs no code at all once it is turning.
  final spinner = Bodies.rectangle(layout.centerX, layout.innerTop + 150, 150, 14, part('spinner', friction: 0.2));
  spinner.setAngularVelocity(0.045);

  world.add(<Body>[shuttle, lift, spinner]);
  world.add(Bodies.circle(spinner.position.x, spinner.position.y, 8, Walls.scenery()));

  // Cargo for the shuttle.
  final int crates = layout.isWide ? 3 : 2;
  for (int i = 0; i < crates; i++) {
    world.add(
      Bodies.rectangle(
        shuttle.position.x + (i - (crates - 1) / 2) * 34,
        shuttle.position.y - 24,
        26,
        26,
        BodyOptions(
          label: _crateLabel,
          friction: 0.8,
          chamfer: ChamferOptions(radius: [3]),
          render: solid(shade(_accent, i * 0.2)),
        ),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final WorldLayout layout = ctx.layout;
  final Body shuttle = ctx.body('shuttle')!;
  final Body lift = ctx.body('lift')!;
  final double left = _trackLeft(layout), right = _trackRight(layout);
  final double top = layout.innerTop + 90, bottom = layout.innerBottom - 20;

  // Turning round is all the steering a kinematic body needs. The shuttle slows down towards each end of its
  // track, so that its cargo is not jolted off by an instant change of direction.
  double heading = 1;
  ctx.engine.onBeforeUpdate(() {
    if (shuttle.position.x > right) heading = -1;
    if (shuttle.position.x < left) heading = 1;
    final double toEnd = heading > 0 ? right - shuttle.position.x : shuttle.position.x - left;
    final double toStart = heading > 0 ? shuttle.position.x - left : right - shuttle.position.x;
    final double ease = (math.min(toEnd, toStart) / 60 + 0.12).clamp(0.12, 1.0);
    shuttle.setVelocity(Vector(heading * _platformSpeed * ease, 0));

    if (lift.position.y < top) lift.setVelocity(Vector(0, _liftSpeed));
    if (lift.position.y > bottom) lift.setVelocity(Vector(0, -_liftSpeed));
  });

  // The balls knock a crate off now and then. One that has ended up on the floor is put back aboard.
  ctx.every(5, () {
    for (final Body crate in ctx.world.bodies.where((body) => body.label == _crateLabel)) {
      if (crate.position.y < layout.innerBottom - 40 || identical(crate, ctx.draggedBody)) continue;
      crate
        ..setPosition(Vector(shuttle.position.x, shuttle.position.y - 30))
        ..setAngle(0)
        ..setVelocity(shuttle.velocity)
        ..setAngularVelocity(0);
    }
  });

  // A ball lands on the spinner every so often; the oldest ones make room.
  ctx.every(1.3, delay: 0.5, () {
    _dropBall(ctx, Vector(layout.centerX + (ctx.rng.nextDouble() - 0.5) * 110, layout.innerTop + 40));
  });
}

void _dropBall(DemoContext ctx, Vector position) {
  final List<Body> balls = ctx.world.bodies.where((body) => body.label == _ballLabel).toList();
  if (balls.length >= (ctx.isPreview ? 8 : 18)) ctx.world.remove(balls.first);
  ctx.world.add(
    Bodies.circle(
      position.x,
      position.y,
      9,
      BodyOptions(label: _ballLabel, restitution: 0.5, friction: 0.3, render: solid(const Color(0xFFFBBF24))),
    ),
  );
}
