import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF38BDF8);
const Color _crate = Color(0xFFFBBF24);

/// Composites.car: a chassis on two wheels that turn freely on pin joints.
/// Spinning the wheels every step drives cars of several sizes down a
/// zigzag of sloping decks: over speed bumps, through crates, off the end
/// of each deck and round on the ramp below it. A car that reaches the way
/// out at the bottom is replaced by a new one at the top.
///
/// Each deck, with its ramp and its bumps, is a single body made from
/// several outlines by Bodies.fromVertexSets.
final Demo carDemo = Demo(
  slug: 'car',
  name: 'Car',
  description: 'Cars from Composites.car drive down a zigzag of decks, over bumps and through crates',
  category: DemoCategory.composites,
  icon: Icons.directions_car_rounded,
  accent: _accent,
  sourceFile: 'car_demo.dart',
  hint: 'Tap to drop a crate in the way. Pick a car up and put it down anywhere',
  uses: ['Composites.car', 'Body.setAngularVelocity', 'Bodies.fromVertexSets', 'Composite.remove', 'Bounds.contains'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _drive,
  overlayPainter: _paintSigns,
  onTap: _dropCrate,
);

/// Wheel radius of each car: everything else about a car follows from it.
List<double> get _wheelRadii => WorldDimensions.isWide ? const [17, 26, 20, 23] : const [13, 16, 14];

/// Speed of the rim of a driven wheel, in world units per step.
double get _cruise => WorldDimensions.isWide ? 3.6 : 2.8;

/// How many decks hang above the road at the bottom, and the height of a
/// storey: the levels are spread evenly over the stage.
int get _decks => WorldDimensions.isWide ? 2 : 3;
double get _storey => WorldDimensions.innerHeight / (_decks + 1);

/// The hole between the low end of a deck and the wall, wide enough for the
/// longest car to drop through.
double get _gap => WorldDimensions.isWide ? 180 : 110;

/// How steep the decks are (drop per unit of length), and how thick.
const double _slope = 0.08;
const double _thickness = 14;

/// 1 when [level] runs downhill to the right, -1 to the left. Level 0 is
/// the top deck, level `_decks` is the road at the bottom.
double _heading(int level) => level.isEven ? 1 : -1;

/// The length of [level]: the road runs from wall to wall.
double _length(int level) => WorldDimensions.innerWidth - (level == _decks ? 0 : _gap);

/// A point [along] the surface of [level], measured from the wall at its
/// high end, and [lift] above it.
Vector _on(int level, double along, [double lift = 0]) {
  final double heading = _heading(level);
  final double wall = heading > 0 ? WorldDimensions.innerLeft : WorldDimensions.innerRight;
  if (level == _decks) return Vector(wall + heading * along, WorldDimensions.innerBottom - _thickness - lift);

  final double middle = WorldDimensions.innerTop + (level + 1) * _storey;
  return Vector(wall + heading * along, middle + (along - _length(level) / 2) * _slope - lift);
}

/// The level a body at height [y] is on: the first one whose low end is
/// below it.
int _levelAt(double y) {
  for (int level = 0; level < _decks; level++) {
    if (y < _on(level, _length(level)).y) return level;
  }
  return _decks;
}

/// Where a new car is put in: above the high end of the top deck.
Vector get _entrance => _on(0, _gap / 2, 50);

void _build(Composite world, math.Random rng) {
  // A wheel grips with the lower friction of the two bodies in contact, so
  // what the cars drive on needs as much of it as the wheels have. No rim:
  // the pieces of a level overlap and should read as one shape.
  final road = BodyOptions(isStatic: true, friction: 1, render: solid(shade(Walls.fill, 0.16), rim: 0));

  for (int level = 0; level <= _decks; level++) {
    final double length = _length(level);
    // Every outline is convex: a slab, a ramp below the hole in the deck
    // above, which turns the cars round, and the speed bumps.
    final List<List<Vector>> outlines = [
      [_on(level, 0), _on(level, length), _on(level, length, -_thickness), _on(level, 0, -_thickness)],
      if (level > 0) [_on(level, 0, _gap / 3), _on(level, _gap * 0.75), _on(level, 0)],
      for (final double bump in WorldDimensions.isWide ? const [0.4, 0.58, 0.76] : const [0.7])
        [
          _on(level, bump * length - 24),
          _on(level, bump * length - 9, 5),
          _on(level, bump * length + 9, 5),
          _on(level, bump * length + 24),
        ],
    ];

    // fromVertexSets puts the centre of mass of the finished shape on the
    // given point. Make the body anywhere, then move it until its top left
    // corner is that of the outlines.
    final Iterable<Vector> points = outlines.expand((outline) => outline);
    final body = Bodies.fromVertexSets(0, 0, outlines, road);
    body.translate(
      Vector(
        points.map((point) => point.x).reduce(math.min) - body.bounds.min.x,
        points.map((point) => point.y).reduce(math.min) - body.bounds.min.y,
      ),
    );
    world.add(body);
  }
}

/// A car with wheels of [radius], its chassis centred on [at].
Composite _car(double radius, Vector at) {
  // Chassis centre x and y, chassis width and height, wheel radius. The
  // three bodies of a car share a collision group, so wheels and chassis
  // overlap freely.
  final car = Composites.car(at.x, at.y, radius * 5.6, radius * 1.2, radius);

  // Bigger cars are lighter in colour.
  car.bodies[0].render = solid(shade(_accent, (radius - 20) / 16));
  // Composites.car gives its wheels a friction of 0.8: grip is what turns spin into speed.
  for (final wheel in car.bodies.skip(1)) {
    wheel.render = solid(const Color(0xFF475569));
  }
  for (final axle in car.constraints) {
    axle.render.strokeStyle = shade(_accent, 0.6);
  }
  return car;
}

/// What the scene remembers between steps, kept in `ctx.data`.
class _Traffic {
  _Traffic(this.wayOut);

  /// The area at the end of the road where cars and crates leave.
  final Bounds wayOut;

  final List<Composite> cars = <Composite>[];
  final List<Body> crates = <Body>[];

  /// Steps each car has spent going nowhere.
  final Map<Composite, int> stalled = <Composite, int>{};
}

void _setup(DemoContext ctx) {
  // Signs for the way in and the way out. A sensor collides with nothing:
  // it only marks a place.
  final Vector exit = _on(_decks, _length(_decks) - 40, 50);
  final sign = BodyOptions(isStatic: true, isSensor: true, render: glass(_accent, opacity: 0.08, lineWidth: 1));
  final Body wayOut = Bodies.rectangle(exit.x, exit.y, 80, 100, sign);
  ctx.world.add([Bodies.rectangle(_entrance.x, _entrance.y, _gap, 100, sign), wayOut]);

  final traffic = _Traffic(wayOut.bounds);
  ctx.data['traffic'] = traffic;

  // To begin with the cars are spread over the levels, a crate ahead of each.
  final List<double> radii = _wheelRadii;
  for (int i = 0; i < radii.length; i++) {
    final int level = i % (_decks + 1);
    final double along = _length(level) * (i <= _decks ? 0.3 : 0.62);
    final car = _car(radii[i], _on(level, along, radii[i] + 4));
    traffic.cars.add(car);
    ctx.world.add(car);
    _dropCrate(ctx, _on(level, along + _length(level) * 0.2, 16));
  }

  // Another crate now and again, somewhere along one of the levels.
  ctx.every(4, () {
    final int level = ctx.rng.nextInt(_decks + 1);
    _dropCrate(ctx, _on(level, _length(level) * (0.35 + 0.5 * ctx.rng.nextDouble()), 70));
  });
}

void _dropCrate(DemoContext ctx, Vector position) {
  final traffic = ctx.data['traffic']! as _Traffic;
  final double size = 18 + 8 * ctx.rng.nextDouble();
  final crate = Bodies.rectangle(
    position.x,
    position.y,
    size,
    size,
    BodyOptions(
      // Light and slippery: a crate slides down a deck by itself and is
      // shoved along by a car instead of getting wedged under it.
      density: 0.0005,
      friction: 0.02,
      chamfer: ChamferOptions(radius: [3]),
      render: solid(shade(_crate, ctx.rng.nextDouble() * 0.4 - 0.25)),
    ),
  );
  traffic.crates.add(crate);
  ctx.world.add(crate);
  if (traffic.crates.length > (ctx.layout.isWide ? 10 : 6)) ctx.world.remove(traffic.crates.removeAt(0));
}

void _drive(DemoContext ctx, double delta) {
  final traffic = ctx.data['traffic']! as _Traffic;

  for (int i = 0; i < traffic.cars.length; i++) {
    final Composite car = traffic.cars[i];
    final Body chassis = car.bodies[0];
    final double radius = car.bodies[1].circleRadius!;

    // Setting the spin every step makes the wheels motors: friction with
    // the road does the rest. Every level is driven in its downhill direction.
    final double spin = _heading(_levelAt(chassis.position.y)) * _cruise / radius;
    for (final wheel in car.bodies.skip(1)) {
      wheel.setAngularVelocity(spin);
    }

    // A car that has reached the way out, or has been stuck for three
    // seconds, makes room for a new one of its size at the top.
    final bool isStuck = chassis.speed < 0.3 && !car.bodies.contains(ctx.draggedBody);
    final int stalled = isStuck ? (traffic.stalled[car] ?? 0) + 1 : 0;
    traffic.stalled[car] = stalled;
    if (traffic.wayOut.contains(chassis.position) || stalled > 180) {
      ctx.world.remove(car);
      traffic.stalled.remove(car);
      traffic.cars[i] = _car(radius, _entrance);
      ctx.world.add(traffic.cars[i]);
    }
  }

  // Crates pushed to the way out go too.
  traffic.crates.removeWhere((crate) {
    if (!traffic.wayOut.contains(crate.position)) return false;
    ctx.world.remove(crate);
    return true;
  });
}

void _paintSigns(DemoContext ctx, Canvas canvas) {
  final Vector exit = (ctx.data['traffic']! as _Traffic).wayOut.centre;
  final Color color = shade(_accent, 0.2);
  drawLabel(canvas, 'IN', Offset(_entrance.x, _entrance.y - 38), color: color);
  drawLabel(canvas, 'OUT', Offset(exit.x, exit.y - 38), color: color);
}
