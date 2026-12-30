import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF34D399);
const Color _rock = Color(0xFF94A3B8);
const Color _crate = Color(0xFFFBBF24);

/// PhysicsCamera: a world much larger than the view. A buggy drives up and
/// down a track several screens long, and the camera follows it: aimed a
/// little ahead of where the buggy is going, eased so that bumps do not jolt
/// the picture, and stopped at the two ends of the track. A hard landing
/// shakes the view.
///
/// The scenery is drawn in world units by PhysicsView.paintBackground. The
/// distance posts are part of the world and scroll with it; the two ridges
/// behind them are drawn from the rectangle on show and scroll more slowly.
/// The strip at the top is a map of the whole track with the part on show
/// marked on it.
final Demo cameraDemo = Demo(
  slug: 'camera',
  name: 'Follow Camera',
  description: 'A camera follows a buggy along a track several screens long, and shakes when something lands hard',
  category: DemoCategory.rendering,
  icon: Icons.videocam_rounded,
  accent: _accent,
  sourceFile: 'camera_demo.dart',
  hint: 'Tap to drop a boulder: a hard landing shakes the view. Pick the buggy up and the camera comes along',
  uses: [
    'PhysicsCamera.follow',
    'PhysicsCamera.shake',
    'PhysicsCamera.lookAt',
    'PhysicsView.paintBackground',
    'PhysicsView.paintForeground',
    'Pair.impactSpeed',
    'Composites.car',
  ],
  // The track has its own floor and end walls, far outside the view.
  walls: false,
  openWorld: true,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _drive,
  backgroundPainter: _paintScenery,
  overlayPainter: _paintMap,
  onTap: _dropBoulder,
  previewSeconds: 14,
);

/// How long the track is, in world units: eight views on a phone, a little over three on a wide screen.
const double _length = 3200;

/// Wheel radius of the buggy, and the speed of the rim of a driven wheel in world units per step.
const double _wheel = 20;
const double _cruise = 4.2;

/// Where the hills are: the middle, the width and the height of each.
const List<(double, double, double)> _hills = [
  (520, 320, 38),
  (1000, 260, 30),
  (1520, 400, 50),
  (2000, 280, 34),
  (2500, 360, 44),
  (2880, 240, 28),
];

/// Where the piles of crates stand, between the hills.
const List<double> _piles = [760, 1250, 1760, 2240, 2700];

/// The height of the road.
double _floor(WorldLayout layout) => layout.innerBottom;

void _build(Composite world, math.Random rng) {
  final double floor = _floor(WorldDimensions.layout);
  // A wheel grips with the lower friction of the two bodies in contact, so the road needs as much as the wheels.
  final road = BodyOptions(isStatic: true, friction: 1, render: solid(shade(Walls.fill, 0.16), rim: 0));

  // The road runs on well past both ends, so that a view wider than the track never shows where it stops.
  world.add(Bodies.rectangle(_length / 2, floor + 200, _length + 3000, 400, road));
  for (final double end in const [-30, _length + 30]) {
    world.add(Bodies.rectangle(end, floor - 600, 60, 1300, road));
  }

  for (final (double middle, double width, double height) in _hills) {
    // Half a sine wave, as a polygon of seven corners, sunk a little into the road so that no seam shows.
    world.add(
      Bodies.fromWorldVertices([
        for (int i = 0; i <= 6; i++)
          Vector(middle - width / 2 + width * i / 6, floor + 4 - (height + 4) * math.sin(math.pi * i / 6)),
      ], road),
    );
  }

  for (final double pile in _piles) {
    for (final (double dx, double up) in const [(-13.0, 0.0), (13.0, 0.0), (0.0, 1.0)]) {
      world.add(
        Bodies.rectangle(
          pile + dx,
          floor - 12 - up * 24,
          24,
          24,
          BodyOptions(
            // Light and slippery: the buggy shoves them along instead of getting one wedged under a wheel.
            density: 0.0003,
            friction: 0.02,
            chamfer: ChamferOptions(radius: [3]),
            render: solid(shade(_crate, rng.nextDouble() * 0.4 - 0.25)),
          ),
        ),
      );
    }
  }
}

/// What the scene remembers between steps, kept in `ctx.data`.
class _Trip {
  late Composite buggy;

  /// 1 while the buggy is driving to the right, -1 to the left.
  double heading = 1;

  /// Steps the buggy has spent going nowhere, and steps it has spent on its roof.
  int stalled = 0;
  int overturned = 0;

  final List<Body> boulders = <Body>[];

  Body get chassis => buggy.bodies[0];

  bool isLoud(Body body) => buggy.bodies.contains(body) || boulders.contains(body);
}

_Trip _trip(DemoContext ctx) => ctx.data['trip']! as _Trip;

/// Puts a new buggy on the road at [x] and points the camera at it.
void _startBuggy(DemoContext ctx, double x) {
  final _Trip trip = _trip(ctx);
  // Chassis centre x and y, chassis width and height, wheel radius.
  final Composite buggy = Composites.car(x, _floor(ctx.layout) - _wheel - 14, 110, 22, _wheel);
  buggy.bodies[0].render = solid(_accent);
  for (final Body wheel in buggy.bodies.skip(1)) {
    wheel.render = solid(const Color(0xFF475569));
  }
  for (final Constraint axle in buggy.constraints) {
    axle.render.strokeStyle = shade(_accent, 0.6);
  }
  trip.buggy = buggy;
  ctx.world.add(buggy);

  // Everything the camera does from here on is this one call. It aims 16 steps ahead of the chassis, covers a
  // tenth of the way that is left at every step, leaves the buggy a little room before it moves at all, and never
  // shows what lies beyond the ends of the track.
  ctx.camera.follow(
    trip.chassis,
    lookAhead: 16,
    smoothing: 0.9,
    deadZone: Size(ctx.width * 0.08, 0),
    bounds: Bounds.fromLTRB(0, 0, _length, ctx.height),
  );
}

void _setup(DemoContext ctx) {
  final _Trip trip = _Trip();
  ctx.data['trip'] = trip;
  _startBuggy(ctx, 170);
  // Start on the buggy instead of easing over to it.
  ctx.camera.lookAt(trip.chassis.position);

  // A knock the buggy or a boulder takes at speed shakes the view, the harder the more.
  ctx.engine.onCollisionStart((pairs) {
    for (final Pair pair in pairs) {
      if (pair.impactSpeed < 7 || !(trip.isLoud(pair.bodyA) || trip.isLoud(pair.bodyB))) continue;
      ctx.camera.shake(math.min((pair.impactSpeed - 5) * 0.9, 9));
    }
  });
}

void _drive(DemoContext ctx, double delta) {
  final _Trip trip = _trip(ctx);
  final Body chassis = trip.chassis;
  final bool held = trip.buggy.bodies.contains(ctx.draggedBody);

  // Turn round at the ends, and when something has been in the way for a second and a half.
  if (chassis.position.x > _length - 260) trip.heading = -1;
  if (chassis.position.x < 260) trip.heading = 1;
  trip.stalled = chassis.speed < 0.3 && !held ? trip.stalled + 1 : 0;
  if (trip.stalled > 90) {
    trip.heading = -trip.heading;
    trip.stalled = 0;
  }

  // Setting the spin every step makes the wheels motors: friction with the road does the rest.
  for (final Body wheel in trip.buggy.bodies.skip(1)) {
    wheel.setAngularVelocity(trip.heading * _cruise / _wheel);
  }

  // A buggy left on its roof for two seconds is taken away and a new one put down in its place.
  final double lean = (chassis.angle + math.pi) % (2 * math.pi) - math.pi;
  trip.overturned = lean.abs() > 1.9 && !held ? trip.overturned + 1 : 0;
  if (trip.overturned > 120) {
    final double x = chassis.position.x.clamp(260.0, _length - 260);
    ctx.world.remove(trip.buggy);
    trip.overturned = 0;
    _startBuggy(ctx, x);
  }
}

void _dropBoulder(DemoContext ctx, Vector position) {
  final _Trip trip = _trip(ctx);
  final boulder = Bodies.circle(
    position.x,
    position.y,
    18 + 8 * ctx.rng.nextDouble(),
    BodyOptions(density: 0.004, friction: 0.6, restitution: 0.15, render: solid(_rock)),
  );
  trip.boulders.add(boulder);
  ctx.world.add(boulder);
  if (trip.boulders.length > 5) ctx.world.remove(trip.boulders.removeAt(0));
}

/// Draws what lies behind the bodies. The canvas is in world units, and
/// [visible] is the part of the world on show at the moment.
void _paintScenery(DemoContext ctx, Canvas canvas, Rect visible) {
  final double floor = _floor(ctx.layout);

  // Two ridges that are not part of the world. A ridge that scrolls at `pace` times the speed of the world is
  // drawn `1 - pace` of the camera's travel further on: the smaller the pace, the further away it looks.
  for (final (double pace, double rise, Color color) in const [
    (0.2, 250.0, Color(0xFF191B29)),
    (0.45, 150.0, Color(0xFF1F2233)),
  ]) {
    final double shift = visible.left * (1 - pace);
    final Path ridge = Path()..moveTo(visible.left, floor);
    for (double x = visible.left; x <= visible.right + 16; x += 16) {
      final double along = x - shift;
      final double height = 0.6 + 0.3 * math.sin(along * 0.006 + pace * 9) + 0.1 * math.sin(along * 0.021);
      ridge.lineTo(x, floor - rise * height);
    }
    ridge
      ..lineTo(visible.right + 16, floor)
      ..close();
    canvas.drawPath(ridge, Paint()..color = color);
  }

  // Distance posts, which are part of the world: only the ones on show are drawn.
  final Paint post =
      Paint()
        ..color = const Color(0x40FFFFFF)
        ..strokeWidth = 2;
  final double first = math.max(0, (visible.left / 200).floorToDouble() * 200);
  for (double x = first; x <= math.min(_length, visible.right); x += 200) {
    canvas.drawLine(Offset(x, floor), Offset(x, floor - 16), post);
    drawLabel(canvas, '${x ~/ 10} m', Offset(x, floor - 28), color: const Color(0x66FFFFFF), fontSize: 10);
  }
}

/// Draws a map of the track along the top of the view: where the view is, where the buggy is.
void _paintMap(DemoContext ctx, Canvas canvas) {
  // The rectangle on show, in world units. The map is drawn inside it, so it stays put on the screen however the
  // camera moves.
  final Rect visible = ctx.visibleWorld;

  final double left = visible.left + 24, width = visible.width - 48, y = visible.top + 46;
  double onMap(double x) => left + width * (x / _length).clamp(0.0, 1.0);

  final Paint line =
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = const Color(0x33FFFFFF);
  canvas.drawLine(Offset(left, y), Offset(left + width, y), line);
  canvas.drawLine(Offset(onMap(visible.left), y), Offset(onMap(visible.right), y), line..color = shade(_accent, -0.2));

  final _Trip trip = _trip(ctx);
  for (final Body boulder in trip.boulders) {
    canvas.drawCircle(Offset(onMap(boulder.position.x), y), 2.5, Paint()..color = _rock);
  }
  canvas.drawCircle(Offset(onMap(trip.chassis.position.x), y), 4.5, Paint()..color = shade(_accent, 0.5));
}
