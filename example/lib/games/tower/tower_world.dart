import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';

/// The game's signature colour.
const Color kTowerAccent = Color(0xFFFBBF24);

/// The walls of the building the tower stands on, and of every storey that has set.
const Color kTowerWall = Color(0xFF272B45);

/// The building site, in world units.
///
/// The tower stands on the roof of a building: x = 0 is the middle of the roof and y = 0 its surface, so the tower
/// grows towards negative y. The crane's rail hangs above the tower and rises with it.
abstract final class TowerSite {
  /// Width of the roof, and how far the building under it goes down.
  static const double roofWidth = 140;
  static const double buildingDepth = 1600;

  /// Every block is this tall; its width shrinks with the [TowerLevel].
  static const double blockHeight = 34;

  /// Free fall between the underside of a hanging block and the top of the tower.
  static const double dropGap = 72;

  /// Size of the trolley that runs along the rail.
  static const double trolleyWidth = 46;
  static const double trolleyHeight = 14;

  /// Rope length when a new block appears under the trolley, before the winch pays the rope out.
  static const double reeledIn = 20;

  /// A loose block that has fallen this far below the rail is gone for good.
  static const double fallLimit = 900;

  /// Blocks resting further than this below the top of the tower are turned static.
  static const double liveDepth = blockHeight * 4.5;
}

/// The difficulty after [drops] blocks have been let go: every number that ramps up as the tower grows.
class TowerLevel {
  TowerLevel(int drops)
    : trolleySpeed = _ramp(1.3, 1.7, drops),
      trolleyReach = _ramp(56, 86, drops),
      ropeLength = _ramp(105, 150, drops),
      blockWidth = _ramp(90, 54, drops),
      gusts = drops >= 8;

  /// How fast the trolley runs back and forth: radians per second of its sine sweep. It stays well under the
  /// pendulum's own frequency (the square root of gravity over rope length: 2.6 for the longest rope), because the
  /// closer the two get, the more the block overshoots the trolley, and at resonance the swing would run away.
  final double trolleySpeed;

  /// How far the trolley travels to either side of the tower's axis.
  final double trolleyReach;

  /// Length of the rope. A longer rope swings wider and slower, so the block lags further behind the trolley.
  final double ropeLength;

  /// Width of the next block.
  final double blockWidth;

  /// Whether the wind blows.
  final bool gusts;

  /// The ramp is over after this many blocks.
  static const int hardest = 16;

  static double _ramp(double from, double to, int drops) => from + (to - from) * math.min(1, drops / hardest);
}

/// Where a block is in its life.
enum BlockState {
  /// On the rope.
  hanging,

  /// Let go and still in the air.
  falling,

  /// Touched down, but not at rest yet.
  landed,

  /// Came to rest on the tower and was counted.
  resting,
}

/// One block and what it is doing. It is stored in its body's `userData`, which is how a collision callback gets
/// from a body back to the game's own record of it.
class TowerBlock {
  TowerBlock._(this.body, this.width, this.color);

  /// Creates the block number [index] of a run, [width] wide and centred on ([x], [y]).
  factory TowerBlock(int index, double x, double y, double width) {
    final Color color = _colors[index % _colors.length];
    final Body body = Bodies.rectangle(
      x,
      y,
      width,
      TowerSite.blockHeight,
      BodyOptions(
        label: 'block',
        // Grippy and dead: a block must stay where it lands, and slide only when it really is pushed.
        friction: 0.8,
        frictionStatic: 1,
        restitution: 0,
        // Twice the usual air drag. It damps the pendulum, which would otherwise still be ringing from the last
        // gust when the next one comes, and it takes a little of the swing out of the fall.
        frictionAir: 0.02,
        // Never put to sleep by the engine: the game decides when the tower is at rest.
        sleepThreshold: 0,
        render: solid(color),
      ),
    );
    final TowerBlock block = TowerBlock._(body, width, color);
    body.userData = block;
    return block;
  }

  // The accent colour from deep to pale and back, so the tower is banded like a stick of rock.
  static final List<Color> _colors = <Color>[
    ...ramp(const Color(0xFFD97706), const Color(0xFFFDE68A), 6),
    ...ramp(const Color(0xFFFCD34D), const Color(0xFFF59E0B), 4),
  ];

  final Body body;
  final double width;
  final Color color;
  BlockState state = BlockState.hanging;

  /// What the block touched first when it came down: the block (or roof) its landing is judged against.
  Body? support;

  /// For how many steps in a row the block has lain still since it landed.
  int stillSteps = 0;

  /// The highest point of the block, wherever its corners are right now.
  double get top {
    double top = double.infinity;
    for (final Vector vertex in body.vertices) {
      if (vertex.y < top) top = vertex.y;
    }
    return top;
  }

  /// Turns the resting block into scenery. A static body costs the solver nothing and cannot be pushed, so a tall
  /// tower stays cheap and stable; only the blocks near the top stay dynamic and can still be knocked off.
  void freeze() {
    Sleeping.set(body, false);
    body.setStatic(true);
    // It takes on the look of the building below, with a tint of its own colour: the tower has grown a storey.
    body.render
      ..fillStyle = Color.lerp(color, kTowerWall, 0.72)
      ..strokeStyle = Color.lerp(color, kTowerWall, 0.4);
  }
}

/// A gust of wind: announced for [warning] milliseconds, then pushing the hanging block sideways for [blowing].
class Gust {
  Gust(this.direction);

  static const double warning = 900;
  static const double blowing = 650;

  /// -1 blows to the left, 1 to the right.
  final double direction;

  /// Milliseconds since the gust was announced.
  double age = 0;

  bool get isOver => age >= warning + blowing;

  /// How hard it blows right now, from 0 to 1: nothing during the warning, then a smooth swell.
  double get strength => age < warning ? 0 : math.sin(math.pi * (age - warning) / blowing).clamp(0.0, 1.0);
}

/// The building whose roof the tower stands on.
Body buildRoof() {
  return Bodies.rectangle(
    0,
    TowerSite.buildingDepth / 2,
    TowerSite.roofWidth,
    TowerSite.buildingDepth,
    // Drawn by the backdrop painter, windows and all.
    BodyOptions(label: 'roof', isStatic: true, friction: 0.8, render: BodyRenderOptions(visible: false)),
  );
}

/// The crane's trolley: a static body the game moves by hand every step.
Body buildTrolley(double x, double y) {
  return Bodies.rectangle(
    x,
    y,
    TowerSite.trolleyWidth,
    TowerSite.trolleyHeight,
    BodyOptions(
      label: 'trolley',
      isStatic: true,
      // It is hardware in the sky: a mask of zero means it collides with nothing.
      collisionFilter: CollisionFilter(mask: 0),
      chamfer: ChamferOptions(radius: <double>[4]),
      render: solid(const Color(0xFF4B5563)),
    ),
  );
}

/// The rope between the [trolley] and a [block], [length] long.
Constraint buildRope(Body trolley, Body block, double length) {
  return Constraint(
    bodyA: trolley,
    pointA: Vector(0, TowerSite.trolleyHeight / 2),
    bodyB: block,
    pointB: Vector(0, -TowerSite.blockHeight / 2),
    length: length,
    // Rigid along its length, and with full angular stiffness it does not turn the block: the load hangs level,
    // as under a crane's spreader bar, so every drop starts flat and only the swing is carried into the fall.
    stiffness: 1,
    angularStiffness: 1,
    render: rope(kRopeColor),
  );
}
