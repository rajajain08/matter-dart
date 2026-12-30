import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFA3E635);
const Color _wood = Color(0xFF64748B);

/// A slingshot: a rock held between the prongs of a fork by two soft,
/// zero-length [Constraint]s, which is all an elastic band is.
///
/// Pull the rock back and let go: the dots show where it will fly. As it
/// passes the fork the bands are taken off it, and once it is out of the way
/// they are handed to a fresh rock (`band.bodyB = next`). Left alone, the
/// scene aims and fires by itself, and the tower is rebuilt when most of it
/// has been knocked down.
final Demo slingshotDemo = Demo(
  slug: 'slingshot',
  name: 'Slingshot',
  description: 'Elastic constraints fling rocks at a tower of boxes',
  category: DemoCategory.constraints,
  icon: Icons.gps_fixed_rounded,
  accent: _accent,
  sourceFile: 'slingshot_demo.dart',
  hint: 'Pull the rock back and let go. Tap for an automatic shot',
  uses: [
    'Constraint.stiffness',
    'Constraint.bodyB',
    'Composite.remove',
    'Composites.stack',
    'CollisionFilter.mask',
    'Query.point',
  ],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _step,
  overlayPainter: _paintAim,
  onTap: (ctx, position) => _startPull(ctx),
);

const double _rockRadius = 13;
const double _boxSize = 24;

/// Stiffness of each band. With a length of 0 a band pulls the rock to its
/// anchor; a low stiffness makes that a soft pull that grows with distance.
const double _stiffness = 0.005;

/// Speed a rock leaves the fork with, in units per step, for every unit it
/// was pulled back. Measured: it grows with the square root of [_stiffness].
const double _speedPerPull = 0.21;

/// Seconds a loaded rock is left alone before the scene fires it itself.
const double _idleSeconds = 1;

/// How many steps the automatic pull takes, holding the rock included.
const int _pullSteps = 50;

/// Where a loaded rock rests: midway between the tips of the fork.
Vector get _anchor => Vector(
  WorldDimensions.innerLeft + (WorldDimensions.isWide ? 170 : 80),
  WorldDimensions.innerBottom - (WorldDimensions.isWide ? 230 : 190),
);

/// The pedestal the tower stands on: its middle and the level of its top.
double get _pedestalX => WorldDimensions.innerRight - (WorldDimensions.isWide ? 200 : 88);
double get _pedestalTop => WorldDimensions.innerBottom - (WorldDimensions.isWide ? 170 : 290);

int get _towerColumns => WorldDimensions.isWide ? 5 : 3;
const int _towerRows = 6;

/// How far above the pedestal a new tower appears. Less than a box, so that
/// its boxes count as standing while they are still on their way down.
const double _dropHeight = 18;

/// Everything one run of the scene keeps track of.
class _Sling {
  _Sling(this.bands);

  final List<Constraint> bands;

  /// The rock on the bands, or null for the moment after a shot.
  Body? rock;

  /// Rocks that have been fired, oldest first.
  final List<Body> fired = <Body>[];

  /// The tower, and where each of its boxes was stacked.
  late Composite tower;
  late List<Vector> homes;
  bool rebuilding = false;

  /// When the loaded rock was last touched, in scene seconds.
  double idleSince = 0;

  /// The automatic pull: where it is taking the rock (null when there is
  /// none), where the hand holding the rock is, and the steps it has taken.
  Vector? pullTo;
  Vector hand = Vector(0, 0);
  int pullStep = 0;
}

void _build(Composite world, math.Random rng) {
  final Vector anchor = _anchor;
  final double floor = WorldDimensions.innerBottom;
  final double width = _towerColumns * _boxSize + 16;

  // The fork is only for show: a mask of 0 means it collides with nothing,
  // so a rock flies straight through it.
  BodyOptions show(double angle) {
    return BodyOptions(
      isStatic: true,
      angle: angle,
      collisionFilter: CollisionFilter(mask: 0),
      render: solid(_wood, rim: 0),
    );
  }

  world.add([
    Bodies.rectangle(anchor.x, (anchor.y + 30 + floor) / 2, 10, floor - anchor.y - 30, show(0)),
    Bodies.rectangle(anchor.x - 7, anchor.y + 16, 8, 42, show(-0.35)),
    Bodies.rectangle(anchor.x + 7, anchor.y + 16, 8, 42, show(0.35)),
    Bodies.rectangle(_pedestalX, (_pedestalTop + floor) / 2, width, floor - _pedestalTop, Walls.scenery()),
  ]);
}

void _setup(DemoContext ctx) {
  final sling = _Sling([
    // One band from the tip of each prong.
    for (final double side in [-14, 14])
      Constraint(
        pointA: _anchor + Vector(side, 0),
        length: 0,
        stiffness: _stiffness,
        // A soft constraint is drawn as a coil unless told otherwise.
        render: ConstraintRenderOptions(
          type: ConstraintRenderType.line,
          strokeStyle: kRopeColor,
          lineWidth: 3,
          anchors: false,
        ),
      ),
  ]);
  ctx.data['sling'] = sling;
  _standTower(ctx, sling);
  _load(ctx, sling);
}

/// Puts a fresh rock on the bands.
void _load(DemoContext ctx, _Sling sling) {
  // Much denser than the boxes, and with no air friction to slow it.
  final rock = Bodies.circle(
    _anchor.x,
    _anchor.y,
    _rockRadius,
    BodyOptions(density: 0.004, frictionAir: 0, restitution: 0.3, render: solid(_accent)),
  );
  for (final band in sling.bands) {
    band.bodyB = rock;
  }
  ctx.world.add([rock, ...sling.bands]);
  sling.rock = rock;
  sling.idleSince = ctx.elapsed;
}

/// Takes the bands off the rock, which flies on by itself.
void _release(DemoContext ctx, _Sling sling) {
  ctx.world.remove(sling.bands);
  sling.fired.add(sling.rock!);
  sling.rock = null;
  if (sling.fired.length > 4) ctx.world.remove(sling.fired.removeAt(0));
}

/// Stacks a new tower on the pedestal, [lift] above it.
void _standTower(DemoContext ctx, _Sling sling, {double lift = 0}) {
  final int columns = _towerColumns;
  final List<Color> colors = ramp(shade(_accent, -0.25), shade(_accent, -0.6), _towerRows);
  final double left = _pedestalX - columns * _boxSize / 2;
  final double top = _pedestalTop - _towerRows * _boxSize - lift;

  sling.tower = Composites.stack(left, top, columns, _towerRows, 0, 0, (x, y, column, row, lastBody, index) {
    return Bodies.rectangle(
      x,
      y,
      _boxSize,
      _boxSize,
      BodyOptions(density: 0.001, friction: 0.6, render: solid(colors[row])),
    );
  });
  sling.homes = [for (final box in sling.tower.bodies) box.position + Vector(0, lift)];
  ctx.world.add(sling.tower);
}

/// The boxes that are still where they were stacked.
List<Body> _standing(_Sling sling) {
  final List<Body> boxes = sling.tower.bodies;
  return [
    for (int i = 0; i < boxes.length; i++)
      if (Vector.distance(boxes[i].position, sling.homes[i]) < _boxSize) boxes[i],
  ];
}

void _step(DemoContext ctx, double delta) {
  final sling = ctx.data['sling']! as _Sling;
  final Body? rock = sling.rock;

  if (rock == null) {
    // Reload once the rock just fired is clear of the fork: a new rock made
    // on top of it would shove it off course.
    if (Vector.distance(sling.fired.last.position, _anchor) > 40) _load(ctx, sling);
  } else if (identical(ctx.draggedBody, rock)) {
    // The user is aiming: stay out of the way.
    sling.pullTo = null;
    sling.idleSince = ctx.elapsed;
  } else if (sling.pullTo != null) {
    _continuePull(ctx, sling, rock);
  } else if (_isLeaving(rock)) {
    _release(ctx, sling);
  } else if (ctx.elapsed - sling.idleSince > _idleSeconds) {
    _startPull(ctx);
  }

  // With a rock on the bands, every rock in `fired` is a spent one.
  if (sling.rock != null && !sling.rebuilding && _standing(sling).length < sling.tower.bodies.length * 0.4) {
    _rebuild(ctx, sling);
  }
}

/// Whether [rock] has passed the fork and is flying away from it. That is
/// the moment to let go: from here on the bands would only slow it down.
bool _isLeaving(Body rock) {
  final Vector out = rock.position - _anchor;
  return rock.speed > 3 && out.x * rock.velocity.x + out.y * rock.velocity.y > 0;
}

/// What gravity adds to the velocity of a body every step.
Vector _gravityPerStep(Engine engine) {
  const double delta = 1000 / 60;
  return Vector(engine.gravity.x, engine.gravity.y) * (engine.gravity.scale * delta * delta);
}

/// Begins an automatic shot at what is left of the tower.
void _startPull(DemoContext ctx) {
  final sling = ctx.data['sling']! as _Sling;
  final Body? rock = sling.rock;
  if (rock == null || sling.pullTo != null || identical(ctx.draggedBody, rock)) return;

  // Aim at the highest box that still stands, give or take half a box: the
  // top of the tower is never hidden behind the pedestal.
  final List<Body> standing = _standing(sling);
  Vector target = Vector(_pedestalX, _pedestalTop);
  if (standing.isNotEmpty) target = standing.reduce((a, b) => a.position.y < b.position.y ? a : b).position;
  target += Vector(ctx.rng.nextDouble() - 0.5, ctx.rng.nextDouble() - 0.5) * _boxSize;

  // A body thrown with velocity v is at `start + v * n + gravity * n * n / 2`
  // after n steps. Choose how long the flight takes (short is flat, long is
  // a lob), solve for v, and pull back far enough for the bands to give it.
  final double steps = Vector.distance(target, _anchor) / (11 + 4 * ctx.rng.nextDouble());
  final Vector velocity = (target - _anchor) / steps - _gravityPerStep(ctx.engine) * (steps / 2);
  sling
    ..pullTo = _anchor - velocity / _speedPerPull
    ..hand = rock.position.clone()
    ..pullStep = 0;
}

/// Moves the hand a tenth of the remaining way back, so that it is fast at
/// first and then holds still, and the rock with it. Lets go when the time
/// is up.
void _continuePull(DemoContext ctx, _Sling sling, Body rock) {
  sling.pullStep++;
  if (sling.pullStep > _pullSteps) {
    // From here on the bands do the work.
    sling.pullTo = null;
    sling.idleSince = ctx.elapsed;
    return;
  }

  sling.hand += (sling.pullTo! - sling.hand) * 0.1;
  rock
    ..setPosition(sling.hand)
    ..setVelocity(Vector(0, 0));
}

/// Fades the fallen tower and the spent rocks out, then drops a new tower
/// onto the pedestal.
void _rebuild(DemoContext ctx, _Sling sling) {
  final Composite fallen = sling.tower;
  final List<Body> spent = sling.fired.toList();
  sling.fired.clear();
  sling.rebuilding = true;

  // The boxes get a second to finish falling first.
  for (int i = 1; i <= 10; i++) {
    ctx.after(1 + i * 0.04, () {
      for (final body in [...fallen.bodies, ...spent]) {
        body.render.opacity = 1 - i / 10;
      }
    });
  }
  ctx.after(1.4, () {
    ctx.world.remove(fallen);
    ctx.world.remove(spent);
    _standTower(ctx, sling, lift: _dropHeight);
    sling.rebuilding = false;
  });
}

/// Dots along the path the rock would take if it were let go now.
void _paintAim(DemoContext ctx, Canvas canvas) {
  final sling = ctx.data['sling']! as _Sling;
  final Body? rock = sling.rock;
  if (rock == null || (sling.pullTo == null && !identical(ctx.draggedBody, rock))) return;

  // No body travels further than Body.maxVelocity in a step.
  final Vector pull = _anchor - rock.position;
  final double speed = math.min(pull.magnitude() * _speedPerPull, Body.maxVelocity);
  if (speed < 3) return;

  final Vector velocity = pull.normalise() * speed;
  final Vector gravity = _gravityPerStep(ctx.engine);
  final List<Body> bodies = ctx.world.allBodies();
  final dot = Paint();
  for (int step = 3; step <= 63; step += 3) {
    final Vector at = _anchor + velocity * step.toDouble() + gravity * (step * step / 2);
    // The path ends at the first solid thing in its way (the fork is not).
    if (Query.point(bodies, at).any((body) => body.collisionFilter.mask != 0)) break;
    canvas.drawCircle(Offset(at.x, at.y), 3, dot..color = _accent.withValues(alpha: 0.85 - step / 120));
  }
}
