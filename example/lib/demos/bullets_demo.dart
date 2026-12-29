import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF87171);
const Color _plain = Color(0xFF94A3B8);
const Color _crate = Color(0xFFFBBF24);

/// Bullets: `isBullet: true` stops a fast body at a thin wall.
///
/// Two guns fire the same shot at the same wall, three units thick. The shot
/// moves 24 units in a step, so an ordinary body is on one side of the wall at
/// one step and on the other side at the next: nothing ever sees the two
/// overlap, and the shot flies on into the crates. The way of a bullet is
/// swept in every step, so it is stopped at the wall and bounces off.
final Demo bulletsDemo = Demo(
  slug: 'bullets',
  name: 'Bullets',
  description: 'The same fast shot at the same thin wall: an ordinary body flies through, a bullet is stopped',
  category: DemoCategory.collision,
  icon: Icons.bolt_rounded,
  accent: _accent,
  sourceFile: 'bullets_demo.dart',
  hint: 'Tap to fire both guns. The crates behind the upper wall get knocked about; those behind the lower never do',
  uses: ['BodyOptions.isBullet', 'BodyOptions.gravityScale', 'Body.setVelocity', 'Engine.onCollisionStart'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _count,
  overlayPainter: _paintScores,
  onTap: (ctx, position) => _fire(ctx),
);

const String _wallLabel = 'thin wall';

/// How far a shot moves in a step, and how thick the wall is.
const double _speed = 24;
const double _wallThickness = 3;

/// The floor of each lane: the ordinary shots are fired in the upper one, the bullets in the lower one.
double _floor(WorldLayout layout, int lane) => lane == 0 ? layout.centerY - 5 : layout.innerBottom;

/// The line of fire: at the height of the middle crate of a stack of three.
double _laneY(WorldLayout layout, int lane) => _floor(layout, lane) - 39;

/// Where the shots start.
double _muzzle(WorldLayout layout) => layout.innerLeft + 46;

/// The middle of the wall: half-way between two of the places an ordinary shot is at, a whole number of steps
/// from the muzzle, so that such a shot never overlaps it at the end of a step.
double _wallX(WorldLayout layout) {
  final int steps = (layout.innerWidth * 0.52 / _speed).floor();
  return _muzzle(layout) + _speed * steps + _speed / 2;
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final scenery = BodyOptions(isStatic: true, render: solid(shade(Walls.fill, 0.16), rim: 0));

  // A floor between the two lanes.
  world.add(Bodies.rectangle(layout.centerX, layout.centerY, layout.innerWidth, 10, scenery));

  for (int lane = 0; lane < 2; lane++) {
    final double y = _laneY(layout, lane), floor = _floor(layout, lane);
    world.add([
      // The gun.
      Bodies.rectangle(layout.innerLeft + 18, y, 36, 22, scenery),
      // The wall: a sheet three units thick, from the floor of the lane to well above the line of fire.
      Bodies.rectangle(
        _wallX(layout),
        floor - 75,
        _wallThickness,
        150,
        BodyOptions(isStatic: true, label: _wallLabel, render: solid(lane == 0 ? _plain : _accent, rim: 0)),
      ),
    ]);
  }
}

/// What the scene remembers between steps, kept in `ctx.data`.
class _Range {
  final List<Body> shots = <Body>[];
  final List<Body> crates = <Body>[];

  /// Shots that have got past the wall in the upper lane, and shots stopped by it in the lower one.
  int through = 0;
  int stopped = 0;

  /// The shots already counted.
  final Set<Body> counted = <Body>{};
}

_Range _range(DemoContext ctx) => ctx.data['range']! as _Range;

void _setup(DemoContext ctx) {
  final _Range range = _Range();
  ctx.data['range'] = range;

  _stackCrates(ctx);
  ctx.every(1.3, () => _fire(ctx), delay: 0.4);
  // The crates of the upper lane are knocked about: put both stacks back now and again.
  ctx.every(9, () => _stackCrates(ctx));

  // A bullet that reaches the wall is stopped there, and the contact is reported as any other.
  ctx.engine.onCollisionStart((pairs) {
    for (final Pair pair in pairs) {
      for (final Body shot in [pair.bodyA, pair.bodyB]) {
        if (!shot.isBullet || !range.shots.contains(shot)) continue;
        if (pair.other(shot)!.label == _wallLabel && range.counted.add(shot)) range.stopped++;
      }
    }
  });
}

/// Puts a stack of three crates behind the wall of each lane.
void _stackCrates(DemoContext ctx) {
  final _Range range = _range(ctx);
  final WorldLayout layout = ctx.layout;
  for (final Body crate in range.crates) {
    if (!identical(crate, ctx.draggedBody)) ctx.world.remove(crate);
  }
  range.crates.removeWhere((crate) => !identical(crate, ctx.draggedBody));

  final double x = (_wallX(layout) + layout.innerRight) / 2;
  for (int lane = 0; lane < 2; lane++) {
    final double floor = _floor(layout, lane);
    for (int i = 0; i < 3; i++) {
      final crate = Bodies.rectangle(
        x,
        floor - 13 - i * 26,
        26,
        26,
        BodyOptions(density: 0.0004, friction: 0.4, render: solid(shade(_crate, 0.15 * i - 0.2))),
      );
      range.crates.add(crate);
      ctx.world.add(crate);
    }
  }
}

/// Fires one shot from each gun: the same body twice, but for `isBullet`.
void _fire(DemoContext ctx) {
  final _Range range = _range(ctx);
  final WorldLayout layout = ctx.layout;
  for (int lane = 0; lane < 2; lane++) {
    final shot = Bodies.circle(
      _muzzle(layout),
      _laneY(layout, lane),
      4,
      BodyOptions(
        isBullet: lane == 1,
        // A shot flies straight: nothing pulls it down and the air does not slow it.
        gravityScale: 0,
        frictionAir: 0,
        restitution: 0.5,
        density: 0.004,
        render: solid(lane == 0 ? _plain : _accent, rim: 0),
      ),
    );
    shot.setVelocity(Vector(_speed, 0));
    range.shots.add(shot);
    ctx.world.add(shot);
    // A shot is taken away before the next one is fired: one coming back off the crates at a lower speed might
    // otherwise find its way through the wall again, into the way of the next.
    ctx.after(1.2, () {
      ctx.world.remove(shot);
      range.shots.remove(shot);
      range.counted.remove(shot);
    });
  }
}

/// Counts the ordinary shots that have got to the far side of their wall.
void _count(DemoContext ctx, double delta) {
  final _Range range = _range(ctx);
  final double beyond = _wallX(ctx.layout) + 10;
  for (final Body shot in range.shots) {
    if (!shot.isBullet && shot.position.x > beyond && range.counted.add(shot)) range.through++;
  }
}

void _paintScores(DemoContext ctx, Canvas canvas) {
  final _Range range = _range(ctx);
  final WorldLayout layout = ctx.layout;
  final double x = layout.innerLeft + 8;
  final double size = layout.isWide ? 12 : 10;
  drawLabel(
    canvas,
    'isBullet: false   through the wall: ${range.through}',
    Offset(x, _floor(layout, 0) - 172),
    color: shade(_plain, 0.4),
    fontSize: size,
    anchor: Alignment.centerLeft,
  );
  drawLabel(
    canvas,
    'isBullet: true   stopped by the wall: ${range.stopped}',
    Offset(x, _floor(layout, 1) - 172),
    color: shade(_accent, 0.3),
    fontSize: size,
    anchor: Alignment.centerLeft,
  );
}
