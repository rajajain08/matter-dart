import 'dart:ui';

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/geometry/axes.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';
import 'package:matter_dart/src/utils/common.dart';
import 'package:matter_dart/src/utils/enums.dart';

/// Keeps two bodies (or a body and a fixed world point) a set distance apart.
///
/// With full [stiffness] it behaves like a rigid rod or, at zero [length], a
/// pin joint; lower stiffness turns it into a spring or elastic rope.
/// Mirrors `Matter.Constraint`.
///
/// ```dart
/// // A pendulum: the bob hangs 150 units below a fixed world point.
/// final bob = Bodies.circle(300, 250, 20);
/// final rope = Constraint(pointA: Vector(300, 100), bodyB: bob);
///
/// // A soft spring between two bodies, attached off-centre on the first.
/// final spring = Constraint(
///   bodyA: boxA,
///   pointA: Vector(20, 0), // offset from boxA's centre
///   bodyB: boxB,
///   stiffness: 0.02,
///   damping: 0.05,
/// );
///
/// engine.world.add([bob, rope, spring]);
/// ```
///
/// When a body is given, its point ([pointA] / [pointB]) is an offset from
/// that body's centre; when the body is omitted, the point is a fixed
/// position in the world.
///
/// Three things go beyond Matter.js, all of them off unless asked for:
///
/// ```dart
/// // A rope: slack when its ends are closer than 150 units, taut at 150 (maxLength; see also minLength).
/// final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: bob, maxLength: 150);
///
/// // A hinge with stops: the door turns about a world point, a quarter turn and no further.
/// final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: math.pi / 2);
///
/// // A motor: the wheel is driven round on the chassis, with a limit on the torque.
/// final axle = Constraint.hinge(
///   bodyA: chassis,
///   bodyB: wheel,
///   anchor: wheel.position,
///   motorSpeed: 0.3, // radians per 1/60 s
///   maxMotorTorque: wheel.inertia * 0.00002,
/// );
/// ```
///
/// The offset is given in world directions as the body stands when the
/// constraint is created (for a bar standing on end, `Vector(0, 50)` is its
/// lower end), and from then on it turns with the body, whether the body is
/// dynamic, a static body turned by hand, or a kinematic one.
class Constraint extends MatterObject {
  static const double _warming = 0.4;
  static const double _torqueDampen = 1;
  static const double _minLength = 0.000001;

  /// Unique identifier, assigned automatically.
  late int id;

  /// A name for the constraint.
  String label;

  /// Arbitrary application data attached to the constraint.
  Object? userData;

  /// The first attached body, or null to attach to the world at [pointA].
  Body? bodyA;

  /// The second attached body, or null to attach to the world at [pointB].
  Body? bodyB;

  /// How rigidly the length is enforced: 1 is a rigid rod, around 0.01 a
  /// very soft spring.
  double stiffness;

  /// How quickly oscillation dies down: 0 for none, around 0.1 for heavy
  /// damping. Only has a visible effect on soft constraints.
  double damping;

  /// Resistance of the attached bodies to rotating about the anchor, from 0
  /// (free to spin) to 1.
  double angularStiffness;

  /// The rest length the constraint tries to maintain.
  late double length;

  /// The anchor on [bodyA], as an offset from its centre; or a world
  /// position if [bodyA] is null.
  late Vector pointA;

  /// The anchor on [bodyB], as an offset from its centre; or a world
  /// position if [bodyB] is null.
  late Vector pointB;

  /// How the constraint is drawn by `WorldPainter`.
  late ConstraintRenderOptions render;

  /// Solver state: the angle of [bodyA] when [pointA] was last rotated.
  late double angleA;

  /// Solver state: the angle of [bodyB] when [pointB] was last rotated.
  late double angleB;

  // The state of the optional parts below (length range, angle limits, motor). It is made the first time one of
  // them is set, so that a plain constraint carries one null and costs the solver one check.
  _Joint? _joint;
  static const int _rangeFeature = 1;

  /// The shortest distance allowed between the two anchors, in world units, or null (the default) for no lower
  /// bound.
  ///
  /// With [minLength] or [maxLength] set, the constraint stops holding the anchors at [length]: it does nothing
  /// while their distance is inside the range, and brings it back to the nearer bound (with its usual [stiffness]
  /// and [damping]) when it is outside. [minLength] alone keeps two things apart without tying them together:
  ///
  /// ```dart
  /// // The two boats may drift apart freely but never come closer than 80 units, anchor to anchor.
  /// final fender = Constraint(bodyA: boatA, bodyB: boatB, minLength: 80);
  /// ```
  ///
  /// Together with [maxLength] it makes a telescopic strut, free between the two lengths.
  double? get minLength => _joint?.lengthMin;
  set minLength(double? value) {
    assert(value == null || value >= 0, 'minLength must not be negative');
    if (value == null && _joint == null) return;
    final _Joint joint = _joint ??= _Joint();
    joint.lengthMin = value;
    joint.setFeature(_rangeFeature, value != null || joint.lengthMax != null);
  }

  /// The longest distance allowed between the two anchors, in world units, or null (the default) for no upper
  /// bound.
  ///
  /// [maxLength] alone is a rope or tether: slack while the anchors are closer than this, so the bodies move (and
  /// collide) freely, and taut at this length. See [Constraint.rope] for the usual way of making one, and
  /// [minLength] for how a range works.
  ///
  /// ```dart
  /// final leash = Constraint(bodyA: owner, bodyB: dog, maxLength: 120);
  /// leash.maxLength = 60; // reel it in
  /// ```
  double? get maxLength => _joint?.lengthMax;
  set maxLength(double? value) {
    assert(value == null || value >= 0, 'maxLength must not be negative');
    if (value == null && _joint == null) return;
    final _Joint joint = _joint ??= _Joint();
    joint.lengthMax = value;
    joint.setFeature(_rangeFeature, value != null || joint.lengthMin != null);
  }

  /// Whether the constraint is doing nothing because the distance between its anchors is inside the range from
  /// [minLength] to [maxLength]: a rope that hangs loose. Always false without a range.
  ///
  /// A rope that is at its full length is not slack, and neither is one that acted on its bodies in the last
  /// step of the engine: a rope holding a load can end a step a fraction of a unit short of its length, when the
  /// thing it is tied to is resting on something and settles after the rope has pulled.
  ///
  /// ```dart
  /// if (!rope.isSlack) playCreak();
  /// ```
  bool get isSlack {
    final _Joint? joint = _joint;
    if (joint == null || joint.features & _rangeFeature == 0) return false;
    if (joint.tautStamp == (bodyB ?? bodyA)?.stepStamp) return false;
    final double distance = currentLength;
    final double? min = joint.lengthMin, max = joint.lengthMax;
    // The solver brings a taut rope back to its length to within rounding: that is not slack.
    return !(max != null && distance > max - _slackMargin) && !(min != null && distance < min + _slackMargin);
  }

  static const double _slackMargin = 1e-6;

  static const int _limitFeature = 2;

  /// The lowest [jointAngle] allowed, in radians, or null (the default) for no limit on that side.
  ///
  /// [minAngle] and [maxAngle] turn a pin into a hinge with stops: a door that opens a quarter turn, an elbow or
  /// a knee that bends one way only, a flipper. They limit how far [bodyB] has turned relative to [bodyA] (or, with
  /// a single body, how far that body has turned) since the constraint was created: see [jointAngle].
  ///
  /// ```dart
  /// // A door hinged to the world at its left edge, shut as it stands. It opens a quarter turn clockwise.
  /// final door = Bodies.rectangle(250, 300, 100, 12);
  /// final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: math.pi / 2);
  /// ```
  ///
  /// A body that reaches a stop is brought back to it and loses the speed it arrived with: it comes to rest against
  /// the stop and does not bounce. Between two bodies the correction is shared by how easily each one turns
  /// ([Body.inverseInertia]). The stops are rigid whatever the [stiffness], which only concerns the distance.
  double? get minAngle => _joint?.angleMin;
  set minAngle(double? value) {
    if (value == null && _joint == null) return;
    final _Joint joint = _joint ??= _Joint();
    joint.angleMin = value;
    joint.setFeature(_limitFeature, value != null || joint.angleMax != null);
  }

  /// The highest [jointAngle] allowed, in radians, or null (the default) for no limit on that side. See [minAngle].
  ///
  /// ```dart
  /// // A forearm that bends up to 150 degrees from the upper arm and does not bend backwards.
  /// final elbow = Constraint.hinge(bodyA: upperArm, bodyB: forearm, anchor: joint, minAngle: 0, maxAngle: 2.6);
  /// ```
  double? get maxAngle => _joint?.angleMax;
  set maxAngle(double? value) {
    if (value == null && _joint == null) return;
    final _Joint joint = _joint ??= _Joint();
    joint.angleMax = value;
    joint.setFeature(_limitFeature, value != null || joint.angleMin != null);
  }

  static const int _motorFeature = 4;

  /// The speed a motor in the joint turns [bodyB] at relative to [bodyA], in radians per 1/60 s (the unit of
  /// [Body.angularVelocity]: 0.1 is about one turn a second), or null (the default) for no motor. Positive is
  /// clockwise on screen.
  ///
  /// With a single body (the other end a point in the world) it is the speed of that body. In every step the motor
  /// brings the two bodies towards this relative speed, turning them equally and oppositely in proportion to how
  /// easily each turns and using no more torque than [maxMotorTorque]: a motor in a wheel turns the wheel one way
  /// and tries to turn the car the other way.
  ///
  /// ```dart
  /// // A driven wheel on a car.
  /// final axle = Constraint.hinge(bodyA: chassis, bodyB: wheel, anchor: wheel.position, motorSpeed: 0.3);
  ///
  /// axle.motorSpeed = -0.3; // reverse
  /// axle.motorSpeed = 0; // hold the wheel still: a brake, as strong as maxMotorTorque
  /// axle.motorSpeed = null; // let it roll freely
  /// ```
  ///
  /// The speed is the same whatever the step length, sub-step count or time scale of the engine. The motor turns
  /// the joint by the right angle in every step, so with torque to spare it keeps its speed under load, and at
  /// speed 0 it holds the joint where it is. It does not drive a joint into its stops ([minAngle], [maxAngle]): it
  /// runs up to the stop and holds there. Bodies turned by a motor do not fall asleep while it runs.
  double? get motorSpeed => _joint?.motorSpeed;
  set motorSpeed(double? value) {
    if (value == null && _joint == null) return;
    final _Joint joint = _joint ??= _Joint();
    joint.motorSpeed = value;
    joint.setFeature(_motorFeature, value != null);
  }

  /// The most torque the motor may use to reach [motorSpeed], in the units of [Body.torque], or null (the default)
  /// or infinity for as much as it takes, which gets there in one step.
  ///
  /// A body of inertia `I` gains `maxMotorTorque / I * 278` radians per 1/60 s in every 1/60 s (278 is the square
  /// of the step length in milliseconds), so the limit is best given as a multiple of [Body.inertia]:
  ///
  /// ```dart
  /// // From rest to 0.3 radians a step in about a second (0.3 / 60 a step, each step).
  /// axle.maxMotorTorque = wheel.inertia * 0.3 / 60 / 278;
  /// ```
  ///
  /// A limited motor stalls against a load it cannot move, spins a wheel up gradually, and with [motorSpeed] 0 is
  /// a brake or the friction of a stiff joint. A torque of 0 is no motor at all.
  double? get maxMotorTorque => _joint?.maxMotorTorque;
  set maxMotorTorque(double? value) {
    if (value == null && _joint == null) return;
    (_joint ??= _Joint()).maxMotorTorque = value;
  }

  /// The relative angle that counts as zero for [jointAngle], [minAngle] and [maxAngle]: the angle of [bodyB] minus
  /// that of [bodyA] (or the angle of the only body) when the constraint was created.
  ///
  /// Assign it to measure from another pose:
  ///
  /// ```dart
  /// hinge.referenceAngle += hinge.jointAngle; // the pose the bodies are in now is the new zero
  /// ```
  late double referenceAngle;

  /// How far, in radians, [bodyB] has turned relative to [bodyA] since the constraint was created: the angle that
  /// [minAngle] and [maxAngle] limit. Positive is clockwise on screen (y points down), as for [Body.angle].
  ///
  /// With a single body (the other end a point in the world) it is how far that body has turned, whichever end it
  /// is on. Whole turns count: after one and a half turns it reads 3π, not -π.
  ///
  /// ```dart
  /// final bool isOpen = hinge.jointAngle > 0.1;
  /// ```
  double get jointAngle {
    final Body? bodyA = this.bodyA, bodyB = this.bodyB;
    if (bodyB == null) return (bodyA?.angle ?? 0) - referenceAngle;
    return bodyB.angle - (bodyA?.angle ?? 0) - referenceAngle;
  }

  /// Creates a constraint.
  ///
  /// If [length] is omitted it is the current distance between the two
  /// anchors, so the bodies keep the spacing they were created with.
  /// [stiffness] defaults to 1, or 0.7 for zero-length (pin) constraints, as
  /// in Matter.js.
  ///
  /// With [minLength] or [maxLength] the constraint acts only outside that range of lengths, and [length] is not
  /// used: see [minLength], [maxLength] and [Constraint.rope]. [minAngle] and [maxAngle] limit how far the bodies
  /// may turn relative to each other, and [motorSpeed] (with [maxMotorTorque]) drives them round: see
  /// [Constraint.hinge].
  Constraint({
    int? id,
    this.label = 'Constraint',
    this.userData,
    this.bodyA,
    this.bodyB,
    double? stiffness,
    this.damping = 0,
    this.angularStiffness = 0,
    double? length,
    Vector? pointA,
    Vector? pointB,
    ConstraintRenderOptions? render,
    double angleA = 0,
    double angleB = 0,
    double? minLength,
    double? maxLength,
    double? minAngle,
    double? maxAngle,
    double? motorSpeed,
    double? maxMotorTorque,
  }) : assert(minLength == null || maxLength == null || minLength <= maxLength, 'minLength is above maxLength'),
       assert(minAngle == null || maxAngle == null || minAngle <= maxAngle, 'minAngle is above maxAngle'),
       stiffness = stiffness ?? 1,
       super(type: 'constraint') {
    if (minLength != null) this.minLength = minLength;
    if (maxLength != null) this.maxLength = maxLength;
    if (minAngle != null) this.minAngle = minAngle;
    if (maxAngle != null) this.maxAngle = maxAngle;
    if (motorSpeed != null) this.motorSpeed = motorSpeed;
    if (maxMotorTorque != null) this.maxMotorTorque = maxMotorTorque;
    referenceAngle = bodyB != null ? bodyB!.angle - (bodyA?.angle ?? 0) : (bodyA?.angle ?? 0);
    this.id = id ?? ID.instance.nextID;

    // If bodies defined but no points, use body centre. The points are copied
    // because the solver rotates them in place.
    this.pointA = pointA?.clone() ?? Vector(0, 0);
    this.pointB = pointB?.clone() ?? Vector(0, 0);

    // Calculate static length using initial world space points.
    final Vector initialPointA = bodyA != null ? Vector.add(bodyA!.position, this.pointA) : this.pointA;
    final Vector initialPointB = bodyB != null ? Vector.add(bodyB!.position, this.pointB) : this.pointB;
    this.length = length ?? Vector.sub(initialPointA, initialPointB).magnitude();

    if (stiffness == null) {
      this.stiffness = this.length > 0 ? 1 : 0.7;
    }

    this.angleA = bodyA != null ? bodyA!.angle : angleA;
    this.angleB = bodyB != null ? bodyB!.angle : angleB;

    // Copied, because the type chosen below is specific to this constraint.
    this.render = render?.copy() ?? ConstraintRenderOptions();

    // Defaults that depend on the kind of constraint, as in Matter.js:
    // anything set explicitly in the given options wins.
    final bool isPin = this.length == 0 && this.stiffness > 0.1;
    if (!this.render.hasExplicitType) {
      if (isPin) {
        this.render.type = ConstraintRenderType.pin;
      } else if (this.stiffness < 0.9) {
        this.render.type = ConstraintRenderType.spring;
      }
    }
    if (isPin && !this.render.hasExplicitAnchors) this.render.anchors = false;
  }

  /// Creates a rope (a tether, a leash, a chain link): it lets its two anchors come as close as they like and
  /// stops them, firmly, from getting further apart than [maxLength].
  ///
  /// [maxLength] defaults to the distance between the anchors now, so a rope made between two bodies is as long as
  /// they are apart. As with every constraint, an end without a body is a fixed point in the world.
  ///
  /// ```dart
  /// // A ball on a 150 unit rope: it swings like a pendulum, and thrown above the hook it flies free until the
  /// // rope is taut again.
  /// final ball = Bodies.circle(300, 250, 20);
  /// final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball);
  ///
  /// // Two crates tied together with more rope than the gap between them: they can bump into each other.
  /// final tether = Constraint.rope(bodyA: crateA, bodyB: crateB, maxLength: 200);
  ///
  /// engine.world.add([ball, rope, tether]);
  /// ```
  ///
  /// The rope is rigid by default ([stiffness] 1), so it does not stretch like a spring when it goes taut; a lower
  /// [stiffness] makes an elastic cord that pulls only when stretched beyond [maxLength]. `WorldPainter` draws it
  /// as a straight line while it is taut and as a hanging curve while it is slack. [isSlack] tells which.
  factory Constraint.rope({
    Body? bodyA,
    Body? bodyB,
    Vector? pointA,
    Vector? pointB,
    double? maxLength,
    double stiffness = 1,
    double damping = 0,
    String label = 'Rope',
    Object? userData,
    ConstraintRenderOptions? render,
  }) {
    final Constraint rope = Constraint(
      label: label,
      userData: userData,
      bodyA: bodyA,
      bodyB: bodyB,
      pointA: pointA,
      pointB: pointB,
      length: maxLength,
      stiffness: stiffness,
      damping: damping,
      render: render,
    );
    rope.maxLength = rope.length;
    return rope;
  }

  /// Creates a hinge (a pin joint, an axle): [bodyB] turns about [anchor], a point given in world coordinates,
  /// which stays fixed on [bodyA], or fixed in the world without a [bodyA].
  ///
  /// It is a zero-length constraint with both of its points worked out from [anchor], which saves the arithmetic:
  ///
  /// ```dart
  /// // A door hinged to the world at its left edge. It opens a quarter turn clockwise and no further.
  /// final door = Bodies.rectangle(250, 300, 100, 12);
  /// final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: math.pi / 2);
  ///
  /// // A lower leg on an upper leg: the knee bends one way only.
  /// final knee = Constraint.hinge(bodyA: thigh, bodyB: shin, anchor: Vector(300, 400), minAngle: 0, maxAngle: 2.4);
  ///
  /// engine.world.add([door, hinge, knee]);
  /// ```
  ///
  /// [minAngle] and [maxAngle] are stops for [jointAngle], which is zero in the pose the bodies are created in.
  /// [motorSpeed] makes it a motor, as strong as [maxMotorTorque] allows:
  ///
  /// ```dart
  /// final axle = Constraint.hinge(bodyA: chassis, bodyB: wheel, anchor: wheel.position, motorSpeed: 0.3);
  /// ```
  ///
  /// [stiffness] defaults to 0.7, as for every zero-length constraint. Two bodies joined by a hinge still collide
  /// with each other where they overlap: give them the same negative `CollisionFilter.group` if they should not.
  factory Constraint.hinge({
    Body? bodyA,
    required Body bodyB,
    required Vector anchor,
    double? minAngle,
    double? maxAngle,
    double? motorSpeed,
    double? maxMotorTorque,
    double? stiffness,
    double damping = 0,
    String label = 'Hinge',
    Object? userData,
    ConstraintRenderOptions? render,
  }) {
    return Constraint(
      label: label,
      userData: userData,
      bodyA: bodyA,
      bodyB: bodyB,
      pointA: bodyA == null ? anchor : Vector(anchor.x - bodyA.position.x, anchor.y - bodyA.position.y),
      pointB: Vector(anchor.x - bodyB.position.x, anchor.y - bodyB.position.y),
      length: 0,
      stiffness: stiffness,
      damping: damping,
      minAngle: minAngle,
      maxAngle: maxAngle,
      motorSpeed: motorSpeed,
      maxMotorTorque: maxMotorTorque,
      render: render,
    );
  }

  /// The current world-space position of the first anchor.
  Vector get worldPointA {
    return Vector((bodyA?.position.x ?? 0) + pointA.x, (bodyA?.position.y ?? 0) + pointA.y);
  }

  /// The current world-space position of the second anchor.
  Vector get worldPointB {
    return Vector((bodyB?.position.x ?? 0) + pointB.x, (bodyB?.position.y ?? 0) + pointB.y);
  }

  /// The current distance between the two anchors.
  double get currentLength => Vector.distance(worldPointA, worldPointB);

  /// Prepares for solving by constraint warming.
  static void preSolveAll(List<Body> bodies) {
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      final BodyConstraintImpulse impulse = body.constraintImpulse;

      if (body.isStatic || (impulse.x == 0 && impulse.y == 0 && impulse.angle == 0)) {
        continue;
      }

      body.position.x += impulse.x;
      body.position.y += impulse.y;
      body.angle += impulse.angle;
    }
  }

  /// Solves all [constraints] once: those attached to something fixed first,
  /// then the free ones.
  ///
  /// [timescale] is the length of the step relative to 1/60 s, between 0 and
  /// 1 (the engine passes `delta * timeScale / Common.baseDelta`).
  static void solveAll(List<Constraint> constraints, double timescale) {
    // Solve fixed constraints.
    for (int index = 0; index < constraints.length; index++) {
      final Constraint constraint = constraints[index];
      final bool fixedA = constraint.bodyA == null || constraint.bodyA!.isStatic;
      final bool fixedB = constraint.bodyB == null || constraint.bodyB!.isStatic;

      if (fixedA || fixedB) {
        solve(constraint, timescale);
      }
    }

    // Solve free constraints last.
    for (int index = 0; index < constraints.length; index++) {
      final Constraint constraint = constraints[index];
      final bool fixedA = constraint.bodyA == null || constraint.bodyA!.isStatic;
      final bool fixedB = constraint.bodyB == null || constraint.bodyB!.isStatic;

      if (!fixedA && !fixedB) {
        solve(constraint, timescale);
      }
    }
  }

  /// Solves one constraint once, with the Gauss-Seidel method: the distance between its anchors (or its length
  /// range), then its angle limits and its motor, if it has any.
  ///
  /// Called by the engine, several times per step. [timescale] is as for [solveAll].
  static void solve(Constraint constraint, double timescale) {
    final Body? bodyA = constraint.bodyA, bodyB = constraint.bodyB;
    final Vector pointA = constraint.pointA, pointB = constraint.pointB;

    if (bodyA == null && bodyB == null) return;

    // Update reference angle: rotate the body-local anchor in place so the
    // rotation persists between steps. Static bodies are included (Matter.js
    // leaves them out): one that is turned by hand, or a kinematic body that
    // spins, takes its anchors round with it.
    if (bodyA != null) {
      _rotateInPlace(pointA, bodyA.angle - constraint.angleA);
      constraint.angleA = bodyA.angle;
    }

    if (bodyB != null) {
      _rotateInPlace(pointB, bodyB.angle - constraint.angleB);
      constraint.angleB = bodyB.angle;
    }

    // The plain constraint goes straight on. One with a length range, angle limits or a motor has something to do
    // before the distance is solved and something after.
    final _Joint? joint = constraint._joint;
    double restLength = constraint.length;
    if (joint != null && joint.features & _rangeFeature != 0) {
      restLength = _rangeLength(constraint, joint, bodyA, bodyB, pointA, pointB);
      if (restLength.isNaN) {
        // Slack: nothing to do about the distance.
        _solveRest(constraint, joint, bodyA, bodyB, pointA, pointB);
        return;
      }
    }

    final double pointAWorldX = (bodyA?.position.x ?? 0) + pointA.x;
    final double pointAWorldY = (bodyA?.position.y ?? 0) + pointA.y;
    final double pointBWorldX = (bodyB?.position.x ?? 0) + pointB.x;
    final double pointBWorldY = (bodyB?.position.y ?? 0) + pointB.y;

    final double deltaX = pointAWorldX - pointBWorldX;
    final double deltaY = pointAWorldY - pointBWorldY;
    double currentLength = Vector(deltaX, deltaY).magnitude();

    // Prevent singularity.
    if (currentLength < Constraint._minLength) {
      currentLength = Constraint._minLength;
    }

    // Solve distance constraint with Gauss-Siedel method.
    final double difference = (currentLength - restLength) / currentLength;
    // [timescale] is the length of this step relative to 1/60 s. A spring is
    // a force, so its pull per step goes with the square of the step length;
    // a rigid link is a position correction and goes with the step length.
    final bool isRigid = constraint.stiffness >= 1 || restLength == 0;
    final double stiffness = isRigid ? constraint.stiffness * timescale : constraint.stiffness * timescale * timescale;
    final double forceX = deltaX * difference * stiffness;
    final double forceY = deltaY * difference * stiffness;
    // An end that cannot be moved (no body, a static body, a frozen one) takes no share of the correction.
    final bool moveA = bodyA != null && !bodyA.isStatic && !bodyA.isFrozen;
    final bool moveB = bodyB != null && !bodyB.isStatic && !bodyB.isFrozen;
    final double massTotal = (moveA ? bodyA.inverseMass : 0) + (moveB ? bodyB.inverseMass : 0);
    final double inertiaTotal = (moveA ? bodyA.inverseInertia : 0) + (moveB ? bodyB.inverseInertia : 0);
    final double resistanceTotal = massTotal + inertiaTotal;

    // Nothing can move (e.g. both ends static).
    if (massTotal == 0) {
      if (joint != null) _solveRest(constraint, joint, bodyA, bodyB, pointA, pointB);
      return;
    }

    double normalX = 0, normalY = 0, normalVelocity = 0;
    final double damping = constraint.damping * timescale;

    if (damping != 0) {
      normalX = deltaX / currentLength;
      normalY = deltaY / currentLength;

      final double relativeVelocityX =
          (bodyB != null ? bodyB.position.x - bodyB.positionPrev.x : 0) -
          (bodyA != null ? bodyA.position.x - bodyA.positionPrev.x : 0);
      final double relativeVelocityY =
          (bodyB != null ? bodyB.position.y - bodyB.positionPrev.y : 0) -
          (bodyA != null ? bodyA.position.y - bodyA.positionPrev.y : 0);

      normalVelocity = normalX * relativeVelocityX + normalY * relativeVelocityY;
    }

    if (moveA) {
      final double share = bodyA.inverseMass / massTotal;

      // Keep track of applied impulses for post solving.
      bodyA.constraintImpulse.x -= forceX * share;
      bodyA.constraintImpulse.y -= forceY * share;

      // Apply forces.
      bodyA.position.x -= forceX * share;
      bodyA.position.y -= forceY * share;

      // Apply damping.
      if (damping != 0) {
        final double shiftX = -damping * normalX * normalVelocity * share;
        final double shiftY = -damping * normalY * normalVelocity * share;
        bodyA.positionPrev.x += shiftX;
        bodyA.positionPrev.y += shiftY;
        _noteDamping(bodyA, shiftX, shiftY);
      }

      // Apply torque.
      final double torque =
          ((pointA.x * forceY - pointA.y * forceX) / resistanceTotal) *
          Constraint._torqueDampen *
          bodyA.inverseInertia *
          (1 - constraint.angularStiffness);
      bodyA.constraintImpulse.angle -= torque;
      bodyA.angle -= torque;
    }

    if (moveB) {
      final double share = bodyB.inverseMass / massTotal;

      // Keep track of applied impulses for post solving.
      bodyB.constraintImpulse.x += forceX * share;
      bodyB.constraintImpulse.y += forceY * share;

      // Apply forces.
      bodyB.position.x += forceX * share;
      bodyB.position.y += forceY * share;

      // Apply damping.
      if (damping != 0) {
        final double shiftX = damping * normalX * normalVelocity * share;
        final double shiftY = damping * normalY * normalVelocity * share;
        bodyB.positionPrev.x += shiftX;
        bodyB.positionPrev.y += shiftY;
        _noteDamping(bodyB, shiftX, shiftY);
      }

      // Apply torque.
      final double torque =
          ((pointB.x * forceY - pointB.y * forceX) / resistanceTotal) *
          Constraint._torqueDampen *
          bodyB.inverseInertia *
          (1 - constraint.angularStiffness);
      bodyB.constraintImpulse.angle += torque;
      bodyB.angle += torque;
    }
    if (joint != null) _solveRest(constraint, joint, bodyA, bodyB, pointA, pointB);
  }

  /// The length a constraint with a range ([minLength], [maxLength]) has to be brought to in this pass: the bound
  /// it is beyond, or NaN while it is inside the range.
  static double _rangeLength(
    Constraint constraint,
    _Joint joint,
    Body? bodyA,
    Body? bodyB,
    Vector pointA,
    Vector pointB,
  ) {
    final double deltaX = (bodyA?.position.x ?? 0) + pointA.x - (bodyB?.position.x ?? 0) - pointB.x;
    final double deltaY = (bodyA?.position.y ?? 0) + pointA.y - (bodyB?.position.y ?? 0) - pointB.y;
    final double distance = Vector(deltaX, deltaY).magnitude();
    final double? min = joint.lengthMin, max = joint.lengthMax;

    final double restLength;
    if (max != null && distance > max) {
      restLength = max;
    } else if (min != null && distance < min) {
      restLength = min;
    } else {
      return double.nan;
    }

    // For [isSlack]: it acted in this step of the engine.
    joint.tautStamp = (bodyB ?? bodyA)!.stepStamp;

    if (constraint.stiffness >= 1 || restLength == 0) {
      // A rigid stop takes the speed out of whatever runs into it and gives none back: a rope that goes taut
      // does not fling its load back the way it came. Warming (see [postSolveAll]) would do just that, by
      // repeating part of the correction in the following steps, when the rope is slack again and nothing
      // answers it. [_solveRest] closes the count that is opened here.
      joint.beginCold(bodyA, bodyB);
      joint.isCountingCold = true;
    }
    return restLength;
  }

  /// What [solve] does after the distance for a constraint with a length range, angle limits or a motor.
  static void _solveRest(Constraint constraint, _Joint joint, Body? bodyA, Body? bodyB, Vector pointA, Vector pointB) {
    if (joint.isCountingCold) {
      joint.isCountingCold = false;
      _endCold(constraint, joint, bodyA, bodyB);
    }
    final int features = joint.features;
    if (features & (_limitFeature | _motorFeature) != 0) {
      _solveAngle(constraint, joint, bodyA, bodyB, pointA, pointB, features);
    }
  }

  /// The angular part of a hinge: the stops at [minAngle] and [maxAngle], then the motor.
  static void _solveAngle(
    Constraint constraint,
    _Joint joint,
    Body? bodyA,
    Body? bodyB,
    Vector pointA,
    Vector pointB,
    int features,
  ) {
    // The body whose angle is measured, and the one it is measured against: bodyB against bodyA, or the only body
    // against the world.
    final Body turning = bodyB ?? bodyA!;
    final Body? base = bodyB != null ? bodyA : null;
    final double inverseTurning = turning.isStatic || turning.isFrozen ? 0 : turning.inverseInertia;
    final double inverseBase = base == null || base.isStatic || base.isFrozen ? 0 : base.inverseInertia;
    final double inverseTotal = inverseTurning + inverseBase;

    // Neither can be turned.
    if (inverseTotal == 0) return;

    // A body pinned to something that cannot move is turned about the pin, not about its own centre: its centre
    // goes round with it and the pin is left as it is. Two free bodies each turn about their own centre, which
    // keeps their momentum; the pin then pulls them back together over the next iterations.
    final bool isPin = constraint.length == 0 && constraint.stiffness > 0.1 && features & _rangeFeature == 0;
    final bool turningAboutPin = isPin && inverseBase == 0;
    final bool baseAboutPin = isPin && inverseTurning == 0;
    final Vector turningPoint = bodyB != null ? pointB : pointA;

    final double angle = turning.angle - (base?.angle ?? 0) - constraint.referenceAngle;
    final double? min = joint.angleMin, max = joint.angleMax;
    double excess = 0;
    if (max != null && angle > max) {
      excess = angle - max;
    } else if (min != null && angle < min) {
      excess = angle - min;
    }

    if (excess != 0) {
      // Back to the stop, each body by its share. Like a taut rope, a stop gives nothing back, so the correction
      // is not warmed.
      joint.beginCold(bodyA, bodyB);
      if (inverseTurning != 0) {
        _turn(turning, turningPoint, -excess * (inverseTurning / inverseTotal), turningAboutPin);
      }
      if (inverseBase != 0) {
        _turn(base!, pointA, excess * (inverseBase / inverseTotal), baseAboutPin);
      }
      _endCold(constraint, joint, bodyA, bodyB);
    }

    final double? motorSpeed = joint.motorSpeed;
    if (motorSpeed == null) return;

    // The motor sees to it that the joint turns by the right angle in this step, which is also the angular
    // velocity it leaves the bodies with (the angle turned since the last step). So it holds its speed, or holds
    // still, against whatever the step did before the solver ran: gravity, a push, the friction of the last step.
    final Body stepped = inverseTurning != 0 ? turning : base!;
    final double stepLength = stepped.deltaTime;
    if (stepLength <= 0) return;
    double target = motorSpeed * (stepLength / Common.baseDelta);

    final double turn = _turnInStep(turning, stepLength) - (base == null ? 0 : _turnInStep(base, stepLength));

    // Up to a stop and no further.
    if (max != null || min != null) {
      final double before = angle - excess - turn;
      if (max != null && before + target > max) {
        target = max - before;
      } else if (min != null && before + target < min) {
        target = min - before;
      }
    }

    // Turning about a pin, a body has the inertia of its mass at that distance as well.
    final double motorTurning = turningAboutPin ? _inverseInertiaAbout(turning, turningPoint) : inverseTurning;
    final double motorBase = baseAboutPin ? _inverseInertiaAbout(base!, pointA) : inverseBase;

    // An angular impulse: it turns each body by itself times the inverse inertia.
    final double motorTotal = motorTurning + motorBase;
    if (motorTotal == 0) return;
    double impulse = (target - turn) / motorTotal;

    final double? maxTorque = joint.maxMotorTorque;
    if (maxTorque != null && maxTorque < double.infinity) {
      // What that torque comes to in a step (see [Body.update]), for all the solver iterations of the step
      // together.
      final double most = maxTorque.abs() * stepLength * stepLength;
      if (joint.motorStamp != stepped.stepStamp) {
        joint.motorStamp = stepped.stepStamp;
        joint.motorImpulse = 0;
      }
      double total = joint.motorImpulse + impulse;
      if (total > most) total = most;
      if (total < -most) total = -most;
      impulse = total - joint.motorImpulse;
      joint.motorImpulse = total;
    }

    if (impulse == 0) return;
    joint.beginCold(bodyA, bodyB);
    if (motorTurning != 0) _turn(turning, turningPoint, impulse * motorTurning, turningAboutPin);
    if (motorBase != 0) _turn(base!, pointA, -impulse * motorBase, baseAboutPin);
    _endCold(constraint, joint, bodyA, bodyB);
  }

  /// How far [body] turns in a step of [stepLength] milliseconds at the angular velocity it has now.
  static double _turnInStep(Body body, double stepLength) {
    final double turn = body.angle - body.anglePrev;
    final double own = body.deltaTime;
    return own > 0 && own != stepLength ? turn * (stepLength / own) : turn;
  }

  /// One over the moment of inertia of [body] about [point], an offset from its centre.
  static double _inverseInertiaAbout(Body body, Vector point) {
    return 1 / (body.inertia + body.mass * (point.x * point.x + point.y * point.y));
  }

  /// Turns [body] by [angle] as a constraint correction: about its anchor [point] (an offset from its centre) if
  /// [aboutAnchor], about its centre otherwise.
  static void _turn(Body body, Vector point, double angle, bool aboutAnchor) {
    final BodyConstraintImpulse impulse = body.constraintImpulse;
    body.angle += angle;
    impulse.angle += angle;

    if (aboutAnchor) {
      final Vector turned = point.rotate(angle);
      final double shiftX = point.x - turned.x, shiftY = point.y - turned.y;
      body.position.x += shiftX;
      body.position.y += shiftY;
      impulse.x += shiftX;
      impulse.y += shiftY;
    }
  }

  // The constraints that made corrections in this pass that are not to be warmed (see [_Joint.beginCold]).
  static final List<Constraint> _cold = <Constraint>[];

  /// Keeps count of what the correction made since [_Joint.beginCold] did to the two bodies, for [postSolveAll]
  /// to leave out of the warming.
  static void _endCold(Constraint constraint, _Joint joint, Body? bodyA, Body? bodyB) {
    joint.endCold(bodyA, bodyB);
    if (!joint.isCold) {
      joint.isCold = true;
      _cold.add(constraint);
    }
  }

  /// Takes the corrections that are not to be warmed out of what [postSolveAll] has just kept for the next pass.
  static void _dropColdImpulses() {
    for (int index = 0; index < _cold.length; index++) {
      final Constraint constraint = _cold[index];
      final _Joint joint = constraint._joint!;
      final Body? bodyA = constraint.bodyA, bodyB = constraint.bodyB;
      if (bodyA != null && !bodyA.isStatic) {
        _dropColdImpulse(bodyA.constraintImpulse, joint.coldAx, joint.coldAy, joint.coldAAngle);
      }
      if (bodyB != null && !bodyB.isStatic) {
        _dropColdImpulse(bodyB.constraintImpulse, joint.coldBx, joint.coldBy, joint.coldBAngle);
      }
      joint
        ..isCold = false
        ..coldAx = 0
        ..coldAy = 0
        ..coldAAngle = 0
        ..coldBx = 0
        ..coldBy = 0
        ..coldBAngle = 0;
    }
    _cold.clear();
  }

  static void _dropColdImpulse(BodyConstraintImpulse impulse, double x, double y, double angle) {
    impulse
      ..x -= x * Constraint._warming
      ..y -= y * Constraint._warming
      ..angle -= angle * Constraint._warming;
    // What is left is what the other constraints of the body did. Next to nothing is rounding, and nothing is
    // what lets the body be left alone (and fall asleep) while the rope is slack.
    if (impulse.x.abs() < _negligible) impulse.x = 0;
    if (impulse.y.abs() < _negligible) impulse.y = 0;
    if (impulse.angle.abs() < _negligible) impulse.angle = 0;
  }

  static const double _negligible = 1e-12;

  /// Keeps count of how far damping moved the previous position of [body] in this step. Damping acts on the
  /// velocity a body has in the middle of the step, which includes the pull of gravity that the constraint is
  /// about to take back; the engine leaves the shift out of the velocity it reports.
  static void _noteDamping(Body body, double shiftX, double shiftY) {
    final Vector shift = body.dampingShift;
    if (body.dampingStamp != body.stepStamp) {
      body.dampingStamp = body.stepStamp;
      shift
        ..x = 0
        ..y = 0;
    }
    shift
      ..x += shiftX
      ..y += shiftY;
  }

  static void _rotateInPlace(Vector point, double angle) {
    if (angle == 0) return;
    final Vector rotated = point.rotate(angle);
    point.x = rotated.x;
    point.y = rotated.y;
  }

  /// Performs body updates required after solving constraints.
  static void postSolveAll(List<Body> bodies) {
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      final BodyConstraintImpulse impulse = body.constraintImpulse;

      if (body.isStatic || (impulse.x == 0 && impulse.y == 0 && impulse.angle == 0)) {
        continue;
      }

      Sleeping.set(body, false);

      // Update geometry and reset.
      for (int j = 0; j < body.parts.length; j++) {
        final Body part = body.parts[j];
        Vertices.translate(part.vertices, impulse);

        if (j > 0) {
          part.position.x += impulse.x;
          part.position.y += impulse.y;
        }

        if (impulse.angle != 0) {
          Vertices.rotate(part.vertices, impulse.angle, body.position);
          Axes.rotate(part.axes, impulse.angle);

          if (j > 0) {
            final Vector rotated = part.position.rotateAbout(impulse.angle, body.position);
            part.position.x = rotated.x;
            part.position.y = rotated.y;
            part.angle += impulse.angle;
          }
        }

        part.updateBounds(body.velocity);
      }

      // Dampen the cached impulse for warming next step.
      impulse.angle *= Constraint._warming;
      impulse.x *= Constraint._warming;
      impulse.y *= Constraint._warming;
    }

    if (_cold.isNotEmpty) _dropColdImpulses();
  }

  /// Returns the world-space position of `constraint.pointA`.
  @Deprecated('Use the worldPointA getter')
  Vector pointAWorld(Constraint constraint) => constraint.worldPointA;

  /// Returns the world-space position of `constraint.pointB`.
  @Deprecated('Use the worldPointB getter')
  Vector pointBWorld(Constraint constraint) => constraint.worldPointB;

  @override
  String toString() => 'Constraint(id: $id, label: $label)';
}

/// The state of the optional parts of a [Constraint]: its length range, its angle limits and its motor.
class _Joint {
  /// Which of the parts are in use: [Constraint._rangeFeature], [Constraint._limitFeature],
  /// [Constraint._motorFeature].
  int features = 0;

  double? lengthMin, lengthMax;
  double? angleMin, angleMax;
  double? motorSpeed, maxMotorTorque;

  /// The angular impulse the motor has given in the engine step [motorStamp] so far: the torque limit is for a
  /// step, and the solver runs several times in one.
  double motorImpulse = 0;
  int motorStamp = -1;

  /// The engine step in which the length range last had to act.
  int tautStamp = -1;

  /// Whether the constraint is in the list of those with corrections that are not to be warmed, and whether such
  /// a correction is being counted right now.
  bool isCold = false, isCountingCold = false;

  // What those corrections did to the two bodies in this pass, and where their impulses stood when the one being
  // counted began.
  double coldAx = 0, coldAy = 0, coldAAngle = 0;
  double coldBx = 0, coldBy = 0, coldBAngle = 0;
  double markAx = 0, markAy = 0, markAAngle = 0;
  double markBx = 0, markBy = 0, markBAngle = 0;

  void setFeature(int feature, bool isOn) {
    features = isOn ? features | feature : features & ~feature;
  }

  /// Notes what the solver has done to the two bodies so far in this pass, before a correction that is not to be
  /// warmed. [endCold] follows the correction.
  void beginCold(Body? bodyA, Body? bodyB) {
    if (bodyA != null) {
      final BodyConstraintImpulse impulse = bodyA.constraintImpulse;
      markAx = impulse.x;
      markAy = impulse.y;
      markAAngle = impulse.angle;
    }
    if (bodyB != null) {
      final BodyConstraintImpulse impulse = bodyB.constraintImpulse;
      markBx = impulse.x;
      markBy = impulse.y;
      markBAngle = impulse.angle;
    }
  }

  /// Adds what the correction made since [beginCold] did to the two bodies to the count.
  void endCold(Body? bodyA, Body? bodyB) {
    if (bodyA != null) {
      final BodyConstraintImpulse impulse = bodyA.constraintImpulse;
      coldAx += impulse.x - markAx;
      coldAy += impulse.y - markAy;
      coldAAngle += impulse.angle - markAAngle;
    }
    if (bodyB != null) {
      final BodyConstraintImpulse impulse = bodyB.constraintImpulse;
      coldBx += impulse.x - markBx;
      coldBy += impulse.y - markBy;
      coldBAngle += impulse.angle - markBAngle;
    }
  }
}

/// How a [Constraint] is drawn by `WorldPainter`.
class ConstraintRenderOptions {
  /// Width of the line.
  double lineWidth;

  /// Colour of the line. If null the painter's `constraintColor` is used.
  Color? strokeStyle;

  /// Whether the constraint is drawn at all.
  bool visible;

  bool? _anchors;

  ConstraintRenderType? _type;

  /// Creates constraint render options.
  ///
  /// [type] is chosen automatically from the constraint's length and
  /// stiffness unless given here.
  ConstraintRenderOptions({
    this.lineWidth = 2,
    this.strokeStyle,
    this.visible = true,
    bool? anchors,
    ConstraintRenderType? type,
  }) : _anchors = anchors,
       _type = type;

  /// Whether dots are drawn at the two anchors. On by default, except for
  /// pin (zero-length) constraints.
  bool get anchors => _anchors ?? true;
  set anchors(bool value) => _anchors = value;

  /// Whether [anchors] was set explicitly rather than left at its default.
  bool get hasExplicitAnchors => _anchors != null;

  /// Line, spring or pin.
  ConstraintRenderType get type => _type ?? ConstraintRenderType.line;
  set type(ConstraintRenderType value) => _type = value;

  /// Whether [type] was set explicitly rather than left to be chosen
  /// automatically.
  bool get hasExplicitType => _type != null;

  /// Returns an independent copy of these options.
  ConstraintRenderOptions copy() {
    return ConstraintRenderOptions(
      lineWidth: lineWidth,
      strokeStyle: strokeStyle,
      visible: visible,
      anchors: _anchors,
      type: _type,
    );
  }
}
