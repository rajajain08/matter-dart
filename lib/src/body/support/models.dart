import 'dart:ui';

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/composite.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/constraint/constraint.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// Configuration for a new [Body]. Every field is optional.
///
/// Pass it to a [Bodies] factory or to [Body.create]. The options object is
/// never modified and can safely be reused for several bodies.
///
/// ```dart
/// final bouncy = BodyOptions(restitution: 0.9, friction: 0.01);
/// final ball = Bodies.circle(100, 50, 20, bouncy);
/// final wall = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true));
/// ```
///
/// The most commonly used options:
///
/// - [isStatic]: the body never moves (floors, walls, pegs).
/// - [isSensor]: detects collisions (events fire) but nothing bounces off it.
/// - [restitution]: bounciness, 0 (none) to 1 (perfectly elastic).
/// - [friction], [frictionStatic], [frictionAir]: surface and air resistance.
/// - [density] or [mass]: how heavy the body is.
/// - [angle]: initial rotation in radians.
/// - [velocity], [angularVelocity]: initial motion, in units per step.
/// - [collisionFilter]: which bodies this one may collide with.
/// - [chamfer]: rounded corners for polygons.
/// - [render]: colours used by [WorldPainter].
/// - [label], [userData]: identify the body in collision callbacks.
class BodyOptions {
  /// A name for the body, handy for identifying it in collision events.
  String? label;

  /// Arbitrary application data to attach to the body.
  Object? userData;

  /// Parts of a compound body. See [Body.setParts].
  List<Body>? parts;

  /// Initial rotation in radians.
  double? angle;

  /// The body's outline in clockwise order, relative to its position.
  List<Vertex>? vertices;

  /// Initial position of the centre of mass.
  Vector? position;

  /// Initial force accumulator.
  Vector? force;

  /// Initial torque accumulator.
  double? torque;

  /// Solver state; rarely set by hand.
  Vector? positionImpulse;

  /// Solver state; rarely set by hand.
  BodyConstraintImpulse? constraintImpulse;

  /// Solver state; rarely set by hand.
  int? totalContacts;

  /// Cached linear speed; rarely set by hand.
  double? speed;

  /// Cached angular speed; rarely set by hand.
  double? angularSpeed;

  /// Initial linear velocity, in world units per step.
  Vector? velocity;

  /// Initial angular velocity, in radians per step.
  double? angularVelocity;

  /// If true the body reports collisions but does not physically react. On
  /// a compound body ([parts]) it applies to every part.
  bool? isSensor;

  /// If true the body never moves and has infinite mass.
  ///
  /// The `restitution`, `friction` and `frictionStatic` given along with it
  /// are those of the static body: `BodyOptions(isStatic: true, restitution: 0.9)`
  /// is a bouncy wall and `BodyOptions(isStatic: true, friction: 0)` an icy
  /// floor. Left out, a static body has restitution 0 and friction 1.
  bool? isStatic;

  /// If true the body is kinematic: a static body that the engine moves by
  /// itself at the velocity it is given, carrying and pushing what it meets.
  /// See [Body.isKinematic].
  ///
  /// ```dart
  /// final platform = Bodies.rectangle(
  ///   200, 300, 160, 20,
  ///   BodyOptions(isKinematic: true, velocity: Vector(1.5, 0), friction: 1),
  /// );
  /// ```
  ///
  /// Implies [isStatic].
  bool? isKinematic;

  /// If true the body is solid only on its top side: what comes down onto it
  /// lands, what comes from below or from the side passes through. See
  /// [Body.isOneWay].
  ///
  /// ```dart
  /// final ledge = Bodies.rectangle(200, 300, 160, 12, BodyOptions(isStatic: true, isOneWay: true));
  /// ```
  bool? isOneWay;

  /// If true the body is never carried through a static body by its own
  /// speed: its way is swept in every step. See [Body.isBullet].
  ///
  /// ```dart
  /// final shot = Bodies.circle(40, 300, 4, BodyOptions(isBullet: true, frictionAir: 0));
  /// ```
  bool? isBullet;

  /// If true the body starts asleep (see [Engine.enableSleeping]).
  bool? isSleeping;

  /// Sleeping state; rarely set by hand.
  double? motion;

  /// Number of calm steps before the body falls asleep. Default 60.
  int? sleepThreshold;

  /// Mass per unit area. Default 0.001. Ignored when [mass] is given.
  double? density;

  /// Bounciness from 0 to 1. Default 0.
  double? restitution;

  /// Kinetic friction from 0 to 1. Default 0.1.
  double? friction;

  /// Static friction multiplier. Default 0.5.
  double? frictionStatic;

  /// Air resistance applied every step. Default 0.01.
  double? frictionAir;

  /// Collision group, category and mask. See [CollisionFilter].
  CollisionFilter? collisionFilter;

  /// Allowed penetration before position correction. Default 0.05.
  double? slop;

  /// Per-body time scale. Default 1.
  double? timeScale;

  /// How strongly gravity pulls the body: 1 by default, 0 for a weightless
  /// body, negative for one that rises. See [Body.gravityScale].
  ///
  /// ```dart
  /// Bodies.circle(200, 300, 20, BodyOptions(gravityScale: -0.2)); // a balloon
  /// ```
  double? gravityScale;

  /// A speed limit for this body, in world units per 1/60 s step. Default
  /// null: no limit of its own. See [Body.maxSpeed].
  ///
  /// ```dart
  /// Bodies.circle(200, 200, 18, BodyOptions(maxSpeed: 12));
  /// ```
  double? maxSpeed;

  /// Colours and visibility used by [WorldPainter].
  BodyRenderOptions? render;

  /// Explicit bounds; normally computed from the vertices.
  Bounds? bounds;

  /// Rounds the corners of the generated polygon.
  ChamferOptions? chamfer;

  /// Marks the body as a true circle of this radius. Set by [Bodies.circle].
  double? circleRadius;

  /// Position at the previous step (sets the initial velocity for the
  /// Verlet integrator). Prefer [velocity].
  Vector? positionPrev;

  /// Angle at the previous step. Prefer [angularVelocity].
  double? anglePrev;

  /// The compound body this part belongs to.
  Body? parent;

  /// Explicit collision axes; normally computed from the vertices.
  List<Vector>? axes;

  /// Explicit area; normally computed from the vertices.
  double? area;

  /// Explicit mass; normally `density * area`.
  double? mass;

  /// Explicit inverse mass; normally computed.
  double? inverseMass;

  /// Explicit moment of inertia; normally computed. Use `double.infinity`
  /// to stop the body rotating.
  double? inertia;

  /// Explicit inverse inertia; normally computed.
  double? inverseInertia;

  /// Sleeping state; rarely set by hand.
  int? sleepCounter;

  /// Broadphase state; rarely set by hand.
  Region? region;

  /// Internal: used when summing compound body properties.
  Vector? centre;

  /// Creates a set of body options.
  BodyOptions({
    this.label,
    this.userData,
    this.parts,
    this.angle,
    this.vertices,
    this.position,
    this.force,
    this.torque,
    this.positionImpulse,
    this.constraintImpulse,
    this.totalContacts,
    this.speed,
    this.angularSpeed,
    this.velocity,
    this.angularVelocity,
    this.isSensor,
    this.isStatic,
    this.isKinematic,
    this.isOneWay,
    this.isBullet,
    this.isSleeping,
    this.motion,
    this.sleepThreshold,
    this.density,
    this.restitution,
    this.friction,
    this.frictionStatic,
    this.frictionAir,
    this.collisionFilter,
    this.slop,
    this.gravityScale,
    this.maxSpeed,
    double? timeScale,
    @Deprecated('Use timeScale') double? timescale,
    this.render,
    this.bounds,
    this.chamfer,
    this.circleRadius,
    this.positionPrev,
    this.anglePrev,
    this.parent,
    this.axes,
    this.area,
    this.mass,
    this.inverseMass,
    this.inertia,
    this.inverseInertia,
    this.sleepCounter,
    this.region,
    this.centre,
  }) : timeScale = timeScale ?? timescale;

  /// Old spelling of [timeScale].
  @Deprecated('Use timeScale')
  double? get timescale => timeScale;

  @Deprecated('Use timeScale')
  set timescale(double? value) => timeScale = value;

  /// Returns a shallow copy of these options.
  BodyOptions copy() {
    return BodyOptions(
      label: label,
      userData: userData,
      parts: parts,
      angle: angle,
      vertices: vertices,
      position: position,
      force: force,
      torque: torque,
      positionImpulse: positionImpulse,
      constraintImpulse: constraintImpulse,
      totalContacts: totalContacts,
      speed: speed,
      angularSpeed: angularSpeed,
      velocity: velocity,
      angularVelocity: angularVelocity,
      isSensor: isSensor,
      isStatic: isStatic,
      isKinematic: isKinematic,
      isOneWay: isOneWay,
      isBullet: isBullet,
      isSleeping: isSleeping,
      motion: motion,
      sleepThreshold: sleepThreshold,
      density: density,
      restitution: restitution,
      friction: friction,
      frictionStatic: frictionStatic,
      frictionAir: frictionAir,
      collisionFilter: collisionFilter,
      slop: slop,
      gravityScale: gravityScale,
      maxSpeed: maxSpeed,
      timeScale: timeScale,
      render: render,
      bounds: bounds,
      chamfer: chamfer,
      circleRadius: circleRadius,
      positionPrev: positionPrev,
      anglePrev: anglePrev,
      parent: parent,
      axes: axes,
      area: area,
      mass: mass,
      inverseMass: inverseMass,
      inertia: inertia,
      inverseInertia: inverseInertia,
      sleepCounter: sleepCounter,
      region: region,
      centre: centre,
    );
  }
}

/// The range of broadphase grid cells a body currently occupies.
class Region {
  /// First grid column covered.
  final int startCol;

  /// Last grid column covered.
  final int endCol;

  /// First grid row covered.
  final int startRow;

  /// Last grid row covered.
  final int endRow;

  /// Creates a region covering the given grid columns and rows (inclusive).
  Region({required this.startCol, required this.endCol, required this.startRow, required this.endRow});

  /// A string identifying the region, e.g. `"0,1,3,4"`.
  String get id => '$startCol,$endCol,$startRow,$endRow';

  /// Whether this region covers exactly the same cells as [other].
  bool sameAs(Region other) {
    return startCol == other.startCol && endCol == other.endCol && startRow == other.startRow && endRow == other.endRow;
  }
}

/// The accumulated constraint impulse on a body (linear and angular).
class BodyConstraintImpulse extends Vector {
  /// Angular part of the impulse.
  double angle;

  /// Creates a constraint impulse, zero by default.
  BodyConstraintImpulse({double x = 0, double y = 0, this.angle = 0}) : super(x, y);
}

/// How a [Body] is drawn by [WorldPainter].
///
/// ```dart
/// Bodies.circle(
///   100, 100, 20,
///   BodyOptions(render: BodyRenderOptions(fillStyle: const Color(0xFF60A5FA))),
/// );
/// ```
class BodyRenderOptions {
  /// Whether the body is drawn at all.
  bool visible;

  /// Opacity from 0 to 1.
  double opacity;

  /// Fill colour. Defaults to a colour picked from the Matter.js palette.
  Color? fillStyle;

  /// Outline colour.
  Color? strokeStyle;

  /// Outline width. 0 draws no outline.
  double? lineWidth;

  /// Sprite settings for custom renderers.
  BodyRenderOptionsSprite sprite;

  /// Creates render options.
  BodyRenderOptions({
    this.visible = true,
    this.opacity = 1.0,
    this.fillStyle,
    this.strokeStyle,
    this.lineWidth,
    BodyRenderOptionsSprite? sprite,
  }) : sprite = sprite ?? BodyRenderOptionsSprite();

  /// Returns an independent copy of these options.
  BodyRenderOptions copy() {
    return BodyRenderOptions(
      visible: visible,
      opacity: opacity,
      fillStyle: fillStyle,
      strokeStyle: strokeStyle,
      lineWidth: lineWidth,
      sprite: BodyRenderOptionsSprite(
        texture: sprite.texture,
        xScale: sprite.xScale,
        yScale: sprite.yScale,
        xOffset: sprite.xOffset,
        yOffset: sprite.yOffset,
      ),
    );
  }
}

/// Sprite settings for custom renderers. [WorldPainter] does not draw sprites
/// itself; the values are carried for your own painter to use.
class BodyRenderOptionsSprite {
  /// Identifier (asset path, key, ...) of the texture to draw.
  String? texture;

  /// Horizontal scale of the sprite.
  double xScale;

  /// Vertical scale of the sprite.
  double yScale;

  /// Horizontal anchor offset, as a fraction of the sprite width.
  double xOffset;

  /// Vertical anchor offset, as a fraction of the sprite height.
  double yOffset;

  /// Creates sprite settings.
  BodyRenderOptionsSprite({this.texture, this.xScale = 1, this.yScale = 1, this.xOffset = 0, this.yOffset = 0});
}

/// Rounds the corners of a polygon body.
///
/// ```dart
/// Bodies.rectangle(100, 100, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10])));
/// ```
class ChamferOptions {
  /// Corner radius per vertex. The last value is reused for remaining
  /// vertices, so `[10]` rounds every corner by 10. Default `[8]`.
  List<double>? radius;

  /// Segments per corner. Default `-1` (automatic).
  double? quality;

  /// Lower bound for the automatic quality. Default 2.
  double? qualityMin;

  /// Upper bound for the automatic quality. Default 14.
  double? qualityMax;

  /// Creates chamfer options.
  ChamferOptions({this.radius, this.quality, this.qualityMin, this.qualityMax});
}

/// Configuration for a new [Composite].
class CompositeOptions {
  /// Explicit id; normally assigned automatically.
  int? id;

  /// A name for the composite.
  String? label;

  /// The parent composite.
  Composite? parent;

  /// Initial value of the modified flag.
  bool? isModified;

  /// Bodies to start with.
  List<Body>? bodies;

  /// Child composites to start with.
  List<Composite>? composites;

  /// Constraints to start with.
  List<Constraint>? constraints;

  /// Creates composite options.
  CompositeOptions({this.id, this.label, this.parent, this.isModified, this.bodies, this.composites, this.constraints});
}
