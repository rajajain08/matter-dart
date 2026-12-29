import 'dart:math' as math;

import 'package:matter_dart/matter_dart.dart';

/// The two ends of the table. The player defends the near end (the bottom of an upright table), the machine the
/// far one.
enum Side {
  machine,
  player;

  /// The opponent.
  Side get other => this == player ? machine : player;

  /// The y coordinate of the goal line this side defends.
  double get goalY => this == player ? PuckTable.length : 0;

  /// Which way this side shoots along y: -1 for the player (up the table), +1 for the machine.
  double get forward => this == player ? -1 : 1;

  /// How far [y] is up the table from this side's own goal line.
  double depthOf(double y) => (y - goalY) * forward;

  /// The y coordinate [depth] units up the table from this side's own goal line.
  double yAt(double depth) => goalY + forward * depth;
}

/// The air-hockey table: its measurements, and the bodies that make it up.
///
/// The surface runs from (0, 0) to ([width], [length]); x goes across, y along. Everything is in world units, and
/// the view decides which way up the table is shown.
///
/// ```dart
/// final table = PuckTable();
/// engine.world.add(table.bodies);
/// engine.world.add(table.newPuck(PuckTable.centre));
/// ```
class PuckTable {
  PuckTable() {
    walls = _buildWalls();
    goals = <Side, Body>{for (final Side side in Side.values) side: _buildGoal(side)};
    mallets = <Side, Body>{for (final Side side in Side.values) side: _buildMallet(side)};
  }

  static const double width = 360;
  static const double length = 580;

  /// Radius of the rounded corners of the surface.
  static const double corner = 44;

  /// Width of the opening in each end wall.
  static const double goalWidth = 164;

  /// How far a goal reaches behind its goal line.
  static const double goalDepth = 60;

  static const double puckRadius = 14;
  static const double malletRadius = 23;

  /// Where a waiting mallet stands: this far in front of its own goal line. With its back almost on the line,
  /// nothing gets behind it to be knocked in.
  static const double guardDepth = malletRadius + 2;

  /// The speed limit of the puck, in units per step. It is less than the puck's radius, so the centre of a puck
  /// that meets a wall is still on the table when the engine notices. And together with the 14 units a step of the
  /// fastest mallet it is less than the distance between the centres of a mallet and a puck that touch, so the two
  /// can never swap sides between one collision check and the next. The engine has no continuous collision
  /// detection: this limit is what stops tunnelling, and it does so without sub-steps.
  static const double fastest = 13;

  /// The x coordinates of the two goal posts.
  static const double postLeft = (width - goalWidth) / 2;
  static const double postRight = (width + goalWidth) / 2;

  /// The centre spot, where the puck is served from.
  static Vector get centre => Vector(width / 2, length / 2);

  // Walls are far thicker than anything can travel in one step, and they reach outwards, so thickness costs
  // nothing on screen. The engine has no continuous collision detection: a thick wall and a bounded speed are what
  // keep the puck in.
  static const double _wall = 80;

  // A goal is counted when the puck's leading edge is this far behind the line, that is when a little more than
  // half of it is in.
  static const double _sensorInset = 20;

  /// The rails, the rounded corners and the backs of the goals. All static, and never painted as bodies: the view
  /// draws the table itself.
  late final List<Body> walls;

  /// The sensor inside each side's own goal. Touching it is a goal for the other side.
  late final Map<Side, Body> goals;

  /// The two mallets.
  late final Map<Side, Body> mallets;

  /// Everything that is on the table from the start (the puck is added when it is served).
  List<Body> get bodies => <Body>[...walls, ...goals.values, ...mallets.values];

  /// A new puck at [at].
  Body newPuck(Vector at) {
    return Bodies.circle(
      at.x,
      at.y,
      puckRadius,
      BodyOptions(
        label: 'puck',
        // A collision uses the larger restitution of the two bodies and a static body has none, so the puck's own
        // value is what every wall and mallet returns: nearly all of the speed it arrived with.
        restitution: 0.96,
        // Nothing grips the puck: it leaves a wall at the angle it came in at and never picks up spin.
        friction: 0,
        // The only thing that slows it down. Half of the speed is gone after about two seconds.
        frictionAir: 0.006,
      ),
    );
  }

  /// Where a mallet of [side] waits for the puck.
  static Vector guardPosition(Side side) => Vector(width / 2, side.yAt(guardDepth));

  /// The point nearest to [point] that the centre of [side]'s mallet may occupy: inside its own half, clear of
  /// the rails and of the rounded corners.
  static Vector reach(Side side, Vector point) {
    const double r = malletRadius;
    final double x = point.x.clamp(r, width - r);
    final double depth = side.depthOf(point.y).clamp(r, length / 2 - r);
    return _clearOfCorners(Vector(x, side.yAt(depth)), r);
  }

  /// Whether a disc of [radius] at [point] lies on the table: on the surface or inside a goal. [slack] allows it to
  /// sink that far into a rail, as bodies in contact do.
  static bool holds(Vector point, double radius, {double slack = 0}) {
    final double r = radius - slack;
    if (point.x < r || point.x > width - r) return false;
    if (point.y >= r && point.y <= length - r) {
      final Vector cleared = _clearOfCorners(point, r);
      return (cleared.x - point.x).abs() < 1e-9 && (cleared.y - point.y).abs() < 1e-9;
    }
    // Up against an end wall or past it: only in a goal mouth.
    if (point.x < postLeft || point.x > postRight) return false;
    final double behind = point.y < r ? -point.y : point.y - length;
    if (behind > goalDepth - r) return false;
    if (point.x >= postLeft + r && point.x <= postRight - r) return true;
    // Within reach of a post: beside it only in front of the line, and then clear of its corner.
    if (point.y < 0 || point.y > length) return false;
    final double dx = point.x - (point.x < width / 2 ? postLeft : postRight);
    final double dy = point.y - (point.y < length / 2 ? 0 : length);
    return dx * dx + dy * dy >= r * r;
  }

  /// Pulls [point], the centre of a disc of [radius], out of the rounded corners of the surface.
  static Vector _clearOfCorners(Vector point, double radius) {
    final double cx = point.x < corner ? corner : (point.x > width - corner ? width - corner : point.x);
    final double cy = point.y < corner ? corner : (point.y > length - corner ? length - corner : point.y);
    // Only in a corner square are both coordinates beyond the centre of its arc.
    if (cx == point.x || cy == point.y) return point;
    final double dx = point.x - cx, dy = point.y - cy;
    final double distance = math.sqrt(dx * dx + dy * dy);
    final double limit = corner - radius;
    if (distance <= limit) return point;
    return Vector(cx + dx / distance * limit, cy + dy / distance * limit);
  }

  static List<Body> _buildWalls() {
    const double t = _wall;
    Body wall(double left, double top, double right, double bottom) {
      return Bodies.rectangle(
        (left + right) / 2,
        (top + bottom) / 2,
        right - left,
        bottom - top,
        BodyOptions(isStatic: true, label: 'wall'),
      );
    }

    return <Body>[
      wall(-t, -t, 0, length + t),
      wall(width, -t, width + t, length + t),
      for (final (double top, double bottom) in const [(-t, 0.0), (length, length + t)]) ...[
        // An end wall, in two pieces with the goal mouth between them.
        wall(-t, top, postLeft, bottom),
        wall(postRight, top, width + t, bottom),
      ],
      // The back of each goal, behind the sensor.
      wall(postLeft - t, -goalDepth - t, postRight + t, -goalDepth),
      wall(postLeft - t, length + goalDepth, postRight + t, length + goalDepth + t),
      for (final double x in const [corner, width - corner])
        for (final double y in const [corner, length - corner]) ..._buildCorner(x, y),
    ];
  }

  /// A rounded corner whose arc is centred on ([x], [y]): three flat pieces tangent to the arc, 30 degrees apart.
  /// A bare right angle would catch the puck; this sends it round.
  static List<Body> _buildCorner(double x, double y) {
    const double t = _wall;
    final double diagonal = math.atan2(y < length / 2 ? -1 : 1, x < width / 2 ? -1 : 1);
    return <Body>[
      for (final double turn in const [-math.pi / 6, 0, math.pi / 6])
        Bodies.rectangle(
          x + math.cos(diagonal + turn) * (corner + t / 2),
          y + math.sin(diagonal + turn) * (corner + t / 2),
          t,
          corner,
          BodyOptions(isStatic: true, label: 'wall', angle: diagonal + turn),
        ),
    ];
  }

  static Body _buildGoal(Side side) {
    const double depth = goalDepth - _sensorInset;
    return Bodies.rectangle(
      width / 2,
      side.yAt(-_sensorInset - depth / 2),
      goalWidth,
      depth,
      // A sensor reports the puck but does not stop it.
      BodyOptions(isStatic: true, isSensor: true, label: 'goal'),
    );
  }

  static Body _buildMallet(Side side) {
    final Vector at = guardPosition(side);
    // Static: the solver treats a mallet as immovable, so the puck can never push it back. It is moved by hand
    // every step with `setPosition(p, true)`, which makes the move its velocity, and that is what the puck feels.
    return Bodies.circle(at.x, at.y, malletRadius, BodyOptions(isStatic: true, label: 'mallet'));
  }
}
