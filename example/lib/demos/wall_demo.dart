import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF97316);
const Color _iron = Color(0xFF4B5563);

/// Composites.stack: each call lays one course of a brick wall, in running
/// bond. A cannon knocks two holes in the wall, then the rubble fades away
/// and a fresh wall drops into its place, course after course.
///
/// Sleeping is on. A wall at rest falls asleep and costs nothing until a
/// cannonball wakes it, and the bricks above a hole wake up as well when
/// what they were resting on is shot away.
final Demo wallDemo = Demo(
  slug: 'wall',
  name: 'Brick Wall',
  description: 'A cannon knocks holes in a brick wall laid with Composites.stack, and a new wall drops in',
  category: DemoCategory.composites,
  icon: Icons.view_module_rounded,
  accent: _accent,
  sourceFile: 'wall_demo.dart',
  hint: 'Tap anywhere to aim the cannon there and fire',
  uses: [
    'Composites.stack',
    'StackCallback',
    'Composite.add',
    'Composite.remove',
    'Body.setAngle',
    'Engine.enableSleeping',
  ],
  // Asleep, a wall that has not been hit yet costs nothing and cannot creep out of shape.
  enableSleeping: true,
  build: _build,
  onSetup: _setup,
  onTap: _fireAt,
);

const double _brickW = 36;
const double _brickH = 18;
const double _barrelLength = 64;
const double _ballRadius = 13;
const double _muzzleSpeed = 22;

/// How far above its place a course of a new wall appears.
const double _dropHeight = 40;

/// Bricks in a full course, and the number of courses.
int get _bricksAcross => WorldDimensions.isWide ? 6 : 4;
int get _courses => WorldDimensions.isWide ? 19 : 14;

double get _wallLeft => WorldDimensions.centerX + (WorldDimensions.isWide ? 60 : -20);

/// The axle the barrel turns about.
Vector get _pivot {
  final double x = math.max(WorldDimensions.innerLeft + 40, _wallLeft - 380);
  return Vector(x, WorldDimensions.innerBottom - 26);
}

void _build(Composite world, math.Random rng) {
  final Vector pivot = _pivot;
  final wall = Composite(label: 'Wall');
  for (int course = 0; course < _courses; course++) {
    wall.add(_course(course));
  }

  world.add([
    Bodies.rectangle(
      pivot.x,
      pivot.y,
      _barrelLength,
      22,
      BodyOptions(isStatic: true, label: 'barrel', chamfer: ChamferOptions(radius: [5]), render: solid(_iron)),
    ),
    Bodies.circle(pivot.x, pivot.y + 8, 18, BodyOptions(isStatic: true, render: solid(shade(_iron, -0.35)))),
    wall,
  ]);
}

/// Course number [course] of the wall, counted from the floor, [lift] above
/// its place. A course is a stack of a single row: a grid of
/// `_bricksAcross + 1` columns whose callback decides what goes in each cell.
Composite _course(int course, {double lift = 0}) {
  final int columns = _bricksAcross + 1;
  final double top = WorldDimensions.innerBottom - (course + 1) * _brickH - lift;

  Body brick(double x, double y, double width, int shadeIndex) {
    return Bodies.rectangle(
      x,
      y,
      width,
      _brickH,
      BodyOptions(friction: 0.6, render: solid(shade(_accent, shadeIndex.isEven ? -0.12 : 0.12))),
    );
  }

  // A column gap of 1 leaves a joint between neighbours: bricks that touched
  // side by side would slowly push each other out of the wall.
  return Composites.stack(_wallLeft, top, columns, 1, 1, 0, (x, y, column, row, lastBody, index) {
    final bool isLastColumn = column == columns - 1;
    // Even courses: whole bricks, and the spare last cell stays empty.
    if (course.isEven) return isLastColumn ? null : brick(x, y, _brickW, column);
    // Odd courses start and end with a half brick (less half a joint), which
    // shifts every joint half a brick sideways. The stack places each body
    // after the one before it, whatever its width, so all courses end flush.
    return brick(x, y, column == 0 || isLastColumn ? (_brickW - 1) / 2 : _brickW, column + 1);
  });
}

void _setup(DemoContext ctx) {
  ctx.data['balls'] = <Body>[];
  ctx.data['wall'] = ctx.world.composites.single;

  void shoot() {
    final double height = _courses * _brickH * (0.2 + 0.6 * ctx.rng.nextDouble());
    _fireAt(ctx, Vector(_wallLeft, ctx.layout.innerBottom - height));
  }

  // Two shots at random heights, then a new wall. It has time to settle and
  // fall asleep before the next round.
  ctx.every(7.5, delay: 1.5, () {
    shoot();
    ctx.after(2, shoot);
    ctx.after(4, () => _rebuild(ctx));
  });
}

/// Fades the rubble out, then drops a new wall in.
void _rebuild(DemoContext ctx) {
  final old = ctx.data['wall']! as Composite;
  final balls = ctx.data['balls']! as List<Body>;
  final List<Body> spent = balls.toList();
  balls.clear();

  for (int i = 1; i <= 10; i++) {
    ctx.after(i * 0.05, () {
      for (final body in [...old.allBodies(), ...spent]) {
        body.render.opacity = 1 - i / 10;
      }
    });
  }

  final wall = Composite(label: 'Wall');
  ctx.data['wall'] = wall;
  ctx.after(0.5, () {
    // A composite is removed, like it was added, in one call.
    ctx.world.remove(old);
    ctx.world.remove(spent);
    ctx.world.add(wall);
  });

  // Bodies can be added to a composite that is already in the world. Each
  // course falls a short way onto the one before it: a whole wall dropped
  // in one piece would land too hard to stay in shape.
  for (int course = 0; course < _courses; course++) {
    ctx.after(0.55 + course * 0.05, () => wall.add(_course(course, lift: _dropHeight)));
  }
}

/// Turns the barrel towards [target] and fires a cannonball out of it.
void _fireAt(DemoContext ctx, Vector target) {
  final Vector pivot = _pivot;
  final Vector aim = (target - pivot).normalise();
  final Vector muzzle = pivot + aim * (_barrelLength / 2 + _ballRadius);

  ctx.body('barrel')!.setAngle(math.atan2(aim.y, aim.x));

  final ball = Bodies.circle(
    muzzle.x,
    muzzle.y,
    _ballRadius,
    BodyOptions(
      // Twelve times as dense as a brick, so it ploughs through instead of bouncing off.
      density: 0.012,
      frictionAir: 0,
      restitution: 0.2,
      velocity: aim * _muzzleSpeed,
      render: solid(shade(_iron, 0.35)),
    ),
  );

  final balls = ctx.data['balls']! as List<Body>;
  balls.add(ball);
  ctx.world.add(ball);
  if (balls.length > 4) ctx.world.remove(balls.removeAt(0));
}
