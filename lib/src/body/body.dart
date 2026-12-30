import 'dart:math' as math;
import 'dart:ui';

import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/geometry/axes.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';
import 'package:matter_dart/src/utils/common.dart';

/// A rigid body: a convex shape (or a compound of them) with mass, position,
/// velocity and material properties, simulated by an `Engine`.
///
/// Bodies are normally created with the `Bodies` factories and added to a
/// world:
///
/// ```dart
/// final ball = Bodies.circle(200, 40, 24, BodyOptions(restitution: 0.8));
/// engine.world.add(ball);
///
/// ball.setVelocity(Vector(4, 0)); // units per step
/// ball.applyForce(ball.position, Vector(0, -0.02)); // applied on the next update
/// print(ball.position); // read the simulated state back
/// ```
///
/// Positions are in world units with `y` pointing down. [velocity] is the
/// distance moved per engine step and [angle] is in radians. Mirrors
/// `Matter.Body`, with the static functions turned into instance methods
/// (`Body.setPosition(body, p)` becomes `body.setPosition(p)`).
class Body extends MatterObject {
  /// Creates an uninitialised body. Prefer [Body.create] or the `Bodies`
  /// factories, which compute mass, inertia, bounds and axes for you.
  Body() : super(type: 'body');

  static const int _inertiaScale = 4;

  /// The largest speed a body may be integrated at, in world units per 1/60 s
  /// step (25 by default: 1500 units per second).
  ///
  /// The engine has no continuous collision detection, so this cap keeps very
  /// fast bodies from tunnelling through thin walls. It is a speed, not a
  /// distance per engine step: with `Engine.subSteps` of 4 a body at the cap
  /// covers a quarter of the distance between collision checks, which is why
  /// more sub-steps let thinner walls hold. Raise the cap (or set it to
  /// `double.infinity`) if your world needs faster movement, together with a
  /// larger `Engine.subSteps`. For a limit on one body, see [maxSpeed].
  static double maxVelocity = 25;

  /// The largest rotation a body may make, in radians per 1/60 s step.
  static double maxAngularVelocity = 0.4;

  static int _nextCollidingGroupId = 1;
  static int _nextNonCollidingGroupId = -1;
  static int _nextCategory = 0x0001;

  static const List<Color> _defaultFills = [
    Color(0xFFf19648),
    Color(0xFFf5d259),
    Color(0xFFf55a3c),
    Color(0xFF063e7b),
    Color(0xFFececd1),
  ];

  _BodySnapshot? _original;

  // What `setStatic(true)` gives the body instead of the default restitution 0 and friction 1: the values the
  // application chose for it as a static body (in its options, or by assigning them while it was static).
  double? _staticRestitution;
  double? _staticFriction;

  /// Unique identifier, assigned automatically.
  int id = ID.instance.nextID;

  /// A name for the body. Use it to recognise bodies in collision events.
  String label = 'Body';

  /// Arbitrary application data attached to the body (a game entity, a
  /// widget key, a score value, ...). The engine never reads it.
  Object? userData;

  /// The parts of this body. The first entry is always the body itself; a
  /// compound body has further entries. See [setParts].
  List<Body> parts = <Body>[];

  /// Rotation in radians.
  double angle = 0;

  /// The outline of the body in world space, clockwise.
  List<Vertex> vertices = <Vertex>[];

  /// World-space position of the centre of mass.
  ///
  /// Do not assign to it or mutate it directly: use [setPosition].
  Vector position = Vector(0, 0);

  /// Force to apply on the next update. Cleared after every update.
  Vector force = Vector(0, 0);

  /// Torque to apply on the next update. Cleared after every update.
  double torque = 0;

  /// Solver state: accumulated position correction.
  Vector positionImpulse = Vector(0, 0);

  /// Solver state: accumulated constraint correction.
  BodyConstraintImpulse constraintImpulse = BodyConstraintImpulse();

  /// Solver state: number of active contacts this step.
  int totalContacts = 0;

  /// Solver state: whether the position solver moved this body in the last
  /// step, and from where ([preShoveX], [preShoveY]). A circle that is found
  /// inside a static body right afterwards is known to have been pushed in
  /// from there.
  bool wasShoved = false;

  /// Solver state: the x the body was at before the position solver last
  /// moved it; see [wasShoved].
  double preShoveX = 0;

  /// Solver state: the y that goes with [preShoveX].
  double preShoveY = 0;

  /// Solver state, for circles: a contact of the step in progress in which
  /// this circle lies on a face of a static body. Once the solver has moved
  /// the bodies it makes sure the circle's centre is still in front of that
  /// face, whatever its neighbours did to it.
  Collision? heldCollision;

  /// Solver state: a second contact like [heldCollision] (a circle in a
  /// corner lies on two faces).
  Collision? heldCollision2;

  /// Solver state: the [heldCollision] of the last step in which this body's
  /// contacts were looked for. A sleeping circle keeps it, so that it is
  /// still held in front of the face it sleeps on in the step it is woken.
  Collision? restCollision;

  /// Solver state: the [heldCollision2] that goes with [restCollision].
  Collision? restCollision2;

  /// Solver state: `true` for the rest of the step in which a contact woke
  /// this body. Its contacts with static bodies were not looked for in that
  /// step.
  bool wokeInStep = false;

  /// Linear speed (magnitude of [velocity]) after the last update. Read-only.
  double speed = 0;

  /// Angular speed (absolute [angularVelocity]) after the last update. Read-only.
  double angularSpeed = 0;

  /// Linear velocity in world units per step, where a step is 1/60 s
  /// (`Common.baseDelta`) whatever delta or sub-step count the engine runs
  /// at. Multiply by 60 for units per second. Read-only: use [setVelocity].
  ///
  /// Between updates it is the solved velocity: the one the body goes on
  /// with. Inside a collision listener it is the velocity at that point of
  /// the step, in the same units: on impact in `collisionStart`, solved in
  /// `collisionActive` and `collisionEnd`. A body that hangs still on a
  /// damped constraint reads as still.
  Vector velocity = Vector(0, 0);

  /// Angular velocity in radians per 1/60 s step. Read-only: use
  /// [setAngularVelocity].
  double angularVelocity = 0;

  /// If true the body reports collisions but does not physically react.
  ///
  /// On a compound body it makes every part a sensor; a single part can be
  /// made a sensor on its own (a feeler on an otherwise solid body).
  bool isSensor = false;

  /// Whether the body is solid only on its top side: a platform a character
  /// can jump up through and land on.
  ///
  /// ```dart
  /// final ledge = Bodies.rectangle(200, 300, 160, 12, BodyOptions(isStatic: true, isOneWay: true));
  /// ```
  ///
  /// "Top" is the body's own up: towards negative y at angle 0, and it turns
  /// with the body. When a contact with another body starts, that body is
  /// held only if its lowest point (of the part that touches) is then at or
  /// above the top of this body, give or take two units; otherwise the
  /// contact is switched off until the two have separated, so a body that
  /// comes up through the platform, or walks into its side, passes and can
  /// land on it afterwards. Works for static, kinematic and hand-moved
  /// platforms and for dynamic bodies. On a compound body it applies to
  /// every part, each with its own top. May be changed at any time: it is
  /// looked at when a contact starts.
  bool isOneWay = false;

  /// Whether the way this body travels in a step is swept for static bodies
  /// (continuous collision detection), so that it cannot pass through a thin
  /// wall however fast it goes: a shot, a pinball, a fast puck.
  ///
  /// ```dart
  /// final shot = Bodies.circle(40, 300, 4, BodyOptions(isBullet: true, frictionAir: 0));
  /// ```
  ///
  /// In every step (every sub-step) the body is stopped at the first static
  /// or kinematic body in its way, just overlapping it, and the ordinary
  /// contact takes it from there: it bounces with its restitution. A static
  /// body it already touches at the start of the step is left to that
  /// contact, unless the step would drive the bullet deep into it. Sensors, bodies its collision filter
  /// excludes and one-way platforms approached from below are passed. Exact
  /// for a circle; a polygon or compound body is moved along its way in
  /// steps no longer than its inner radius, which is safe against any wall
  /// that spans it, and its spin within the step is not swept. Other dynamic
  /// bodies are not swept for: two bullets can pass each other. Remember
  /// that speed is capped by [maxVelocity] (25 per step) unless that is
  /// raised.
  bool isBullet = false;

  /// Whether the body is static (never moves). Change with [setStatic].
  bool isStatic = false;

  /// Whether the body is currently asleep. Change with `Sleeping.set`.
  ///
  /// A sleeping body wakes by itself when it is moved, given a velocity, a
  /// force or an impulse, or when what it rests on goes away; see `Sleeping`
  /// for the full list.
  bool isSleeping = false;

  /// Smoothed amount of motion, used to decide when to sleep.
  double motion = 0;

  /// Number of calm updates in a row before the body falls asleep (when the
  /// engine has sleeping enabled): 60 by default, one second at 60 updates per
  /// second. 0 disables sleeping for this body.
  ///
  /// An update is calm when the body's motion is below
  /// `Sleeping.motionSleepThreshold` and has not been growing; see `Sleeping`.
  int sleepThreshold = 60;

  /// Mass per unit area. Change with [setDensity].
  double density = 0.001;

  /// Bounciness from 0 (none) to 1 (perfectly elastic). A collision uses the
  /// larger restitution of the two bodies.
  double restitution = 0;

  /// Kinetic friction from 0 (ice) to 1. A collision uses the smaller friction
  /// of the two bodies.
  double friction = 0.1;

  /// Static friction multiplier: how hard it is to start a resting body
  /// sliding.
  double frictionStatic = 0.5;

  /// Air resistance: the fraction of velocity lost each step.
  double frictionAir = 0.01;

  /// Decides which bodies this one may collide with.
  CollisionFilter get collisionFilter => _collisionFilter;
  set collisionFilter(CollisionFilter value) {
    _collisionFilter = value;
    CollisionFilter.changes++;
  }

  CollisionFilter _collisionFilter = CollisionFilter();

  /// How far bodies may sink into each other before being pushed apart.
  double slop = 0.05;

  /// How strongly the engine's gravity pulls this body: 1 (the default) for
  /// the full pull, 0 for a weightless body, a negative value for one that
  /// rises.
  ///
  /// ```dart
  /// final balloon = Bodies.circle(200, 300, 20, BodyOptions(gravityScale: -0.2, frictionAir: 0.05));
  /// final ghost = Bodies.circle(100, 100, 12, BodyOptions(gravityScale: 0)); // floats where it is put
  /// ```
  ///
  /// The body's mass, and with it how it collides, is not affected.
  double gravityScale = 1;

  /// The largest speed this body may have, in world units per 1/60 s step, or
  /// null (the default) for no limit of its own.
  ///
  /// ```dart
  /// final puck = Bodies.circle(200, 200, 18, BodyOptions(maxSpeed: 12)); // however hard it is hit
  /// ```
  ///
  /// The body is never integrated faster than this, and the velocity it is
  /// left with after a collision is cut back to it. The global [maxVelocity]
  /// still applies: of the two limits the lower one counts.
  double? maxSpeed;

  /// Per-body time scale: 0 freezes the body, 0.5 is slow motion.
  ///
  /// At 0 the body is frozen in place (see [isFrozen]): nothing moves it, and
  /// it takes up its movement again when the value is raised. A slowed body
  /// falls, bounces and is carried along as it would in a slowed engine.
  double timeScale = 1;

  /// Old spelling of [timeScale].
  @Deprecated('Use timeScale')
  double get timescale => timeScale;

  @Deprecated('Use timeScale')
  set timescale(double value) => timeScale = value;

  /// Colours and visibility used by `WorldPainter`.
  BodyRenderOptions render = BodyRenderOptions();

  /// The look the body was given because none was asked for: the `fillStyle`, `strokeStyle` and `lineWidth` that
  /// [Body.create] wrote into [render] where the options left them out (null where the options set one).
  ///
  /// `WorldPainter` uses it to tell a body that still has its default colours from one that was given colours of
  /// its own: `defaultFillStyle`, `defaultStrokeStyle` and `strokeWidth` replace exactly the values listed here,
  /// for as long as [render] still holds them.
  BodyRenderOptions? defaultRender;

  /// The axis-aligned bounding box of the body, kept up to date by the engine.
  Bounds bounds = Bounds();

  /// The chamfer the body was created with, if any.
  ChamferOptions? chamfer;

  /// The radius if this body is a true circle, otherwise null.
  ///
  /// Circles collide using exact circle maths instead of their polygon
  /// outline.
  double? circleRadius;

  /// Position at the previous step. Together with [position] this encodes
  /// the velocity for the Verlet integrator.
  Vector positionPrev = Vector(0, 0);

  /// Angle at the previous step.
  double anglePrev = 0;

  /// The compound body this part belongs to, or the body itself.
  late Body parent = this;

  /// The unique edge normals used for SAT collision tests.
  List<Vector> axes = <Vector>[];

  /// Area of the body. Read-only.
  double area = 0;

  /// Mass of the body. Change with [setMass].
  double mass = 0;

  /// `1 / mass`, or 0 for static bodies and for bodies whose mass is not a
  /// positive, finite number.
  double inverseMass = 0;

  /// Moment of inertia. Change with [setInertia]; `double.infinity` stops the
  /// body rotating.
  double inertia = 0;

  /// `1 / inertia`, or 0 for static bodies.
  double inverseInertia = 0;

  /// Sleeping state: number of calm steps so far.
  int sleepCounter = 0;

  /// Sleeping state: whether something other than gravity and resting
  /// contacts has been moving the body in this update: a force or torque
  /// applied by the application, a constraint that pulls, or a body that is
  /// itself driven and pushes it. A driven body that keeps pressing on a
  /// sleeping one wakes it.
  bool isDriven = false;

  /// Sleeping state: the motion (speed squared plus angular speed squared)
  /// measured at the last update.
  double motionPrev = 0;

  /// Sleeping state: for how many updates in a row the motion has grown. A
  /// body that keeps gaining speed (one that is tipping over, say) is not
  /// settling, however slowly it still moves.
  int motionRising = 0;

  /// Broadphase state: the grid cells this body occupies.
  Region? region;

  /// Broadphase state: the collision filter group this body had when it was
  /// last put into the grid, which leaves out pairs that can never collide.
  int gridGroup = 0;

  /// Broadphase state: the collision filter category that goes with
  /// [gridGroup].
  int gridCategory = 0;

  /// Broadphase state: the collision filter mask that goes with [gridGroup].
  int gridMask = 0;

  /// Duration in milliseconds of the last integration step applied to this
  /// body (after time scaling). Used to keep [velocity] independent of the
  /// step size.
  double deltaTime = Common.baseDelta;

  bool _isKinematic = false;

  /// Whether this is a kinematic body: one the engine moves by itself at the
  /// [velocity] and [angularVelocity] you give it, and that nothing else can
  /// move.
  ///
  /// A kinematic body is a static body in every other respect (it has
  /// infinite mass, ignores gravity and forces, is never pushed by a
  /// collision and never sleeps), so [isStatic] is true for it. What it adds
  /// is the movement: every step the engine carries it along by its velocity,
  /// whatever the step length, sub-step count or time scale, and it carries,
  /// pushes and strikes the dynamic bodies it meets, and wakes them if they
  /// sleep. Use it for moving platforms, lifts, doors, spinners and paddles
  /// that follow a set path.
  ///
  /// ```dart
  /// final lift = Bodies.rectangle(200, 400, 120, 20, BodyOptions(isKinematic: true));
  /// lift.setVelocity(Vector(0, -1)); // rises one unit per 1/60 s until told otherwise
  ///
  /// engine.onBeforeUpdate(() {
  ///   if (lift.position.y < 100) lift.setVelocity(Vector(0, 1));
  ///   if (lift.position.y > 400) lift.setVelocity(Vector(0, -1));
  /// });
  /// ```
  ///
  /// `setVelocity(Vector(0, 0))` stops it. Setting this to true makes the
  /// body static; setting it to false leaves a plain static body where it
  /// stands (with a conveyor-belt velocity if it was moving: clear it with
  /// `setVelocity`), and `setStatic(false)` makes it an ordinary dynamic body.
  bool get isKinematic => _isKinematic;

  set isKinematic(bool value) {
    _isKinematic = value;
    if (value && !isStatic) setStatic(true);
  }

  /// Whether the body's own time has stopped ([timeScale] is 0 or less).
  ///
  /// A frozen body stays exactly where it is: it is not integrated, collisions
  /// and constraints do not move it (other bodies meet it as if it were
  /// static), and it reports no velocity. The momentum it had is put aside and
  /// comes back when its time scale is raised again.
  bool get isFrozen => timeScale <= 0;

  /// Whether the body has a velocity as the solver sees it: its position or
  /// angle differs from the previous one.
  ///
  /// For a static body this tells a moving one (kinematic, moved by hand
  /// during this update, or a conveyor belt with a velocity) from one at
  /// rest. A moving static body wakes the sleeping bodies it touches.
  bool get isMoving => position.x != positionPrev.x || position.y != positionPrev.y || angle != anglePrev;

  /// Engine bookkeeping: whether a static body that is not kinematic still
  /// has to be passed to [update], because it is frozen or was until now.
  ///
  /// Not part of the API for applications. @nodoc
  bool get needsUpdate => _momentumHeld || timeScale <= 0;

  /// Solver state: whether the linear velocity of this static body comes from
  /// a move made by hand (`setPosition(..., true)` or `translate(..., true)`).
  /// The engine clears such a velocity at the end of the next update.
  ///
  /// Not part of the API for applications. @nodoc
  bool movedByHand = false;

  /// Solver state: whether the angular velocity of this static body comes
  /// from a turn made by hand (`setAngle(..., true)` or `rotate`). The engine
  /// clears such a velocity at the end of the next update.
  ///
  /// Not part of the API for applications. @nodoc
  bool turnedByHand = false;

  /// Engine bookkeeping: identifies the last engine step this body took part
  /// in. The engine uses it to tell whether a body is still in its world.
  ///
  /// Not part of the API for applications. @nodoc
  int stepStamp = 0;

  /// Engine bookkeeping: the force the application applied for the update in
  /// progress, kept while the later sub-steps of that update run.
  ///
  /// Not part of the API for applications. @nodoc
  final Vector stepForce = Vector(0, 0);

  /// Engine bookkeeping: the torque that goes with [stepForce].
  ///
  /// Not part of the API for applications. @nodoc
  double stepTorque = 0;

  /// Engine bookkeeping: the sleeping state last reported through the
  /// engine's `sleepStart` and `sleepEnd` events.
  ///
  /// Not part of the API for applications. @nodoc
  bool sleepReported = false;

  /// Solver state, for circles: the two ends of the edge of a static body
  /// that this circle last lay on. When the circle reaches the end of that
  /// edge and meets the corner of a static body that carries on flush with
  /// it, the corner is known to be buried and the circle rolls on as over one
  /// surface.
  ///
  /// Not part of the API for applications. @nodoc
  Vertex? supportStart;

  /// Solver state: see [supportStart].
  ///
  /// Not part of the API for applications. @nodoc
  Vertex? supportEnd;

  /// Solver state: how far constraint damping has moved [positionPrev] during
  /// the step [dampingStamp]. Damping slows a body by shifting its previous
  /// position; the engine leaves that shift out of the [velocity] it reports,
  /// so that a body hanging still on a damped spring reads as still.
  ///
  /// Not part of the API for applications. @nodoc
  final Vector dampingShift = Vector(0, 0);

  /// Solver state: the engine step ([stepStamp]) that [dampingShift] belongs to.
  ///
  /// Not part of the API for applications. @nodoc
  int dampingStamp = -1;

  /// Solver state: the sum of the directions in which the bodies that cannot
  /// be moved (static, kinematic, sleeping) push this body in the step in
  /// progress. When they cancel out, the body is squeezed between them.
  ///
  /// Not part of the API for applications. @nodoc
  final Vector pinSum = Vector(0, 0);

  /// Solver state: the number of contacts added up in [pinSum].
  ///
  /// Not part of the API for applications. @nodoc
  int pinCount = 0;

  /// Solver state: the solver pass [pinSum] and [pinCount] belong to.
  ///
  /// Not part of the API for applications. @nodoc
  int pinStamp = 0;

  // The momentum of a frozen body (see [isFrozen]), as the distance and angle per step of [deltaTime] it had.
  bool _momentumHeld = false;
  double _heldX = 0, _heldY = 0, _heldAngle = 0;

  /// Whether this body is a true circle (see [circleRadius]).
  bool get isCircle => circleRadius != null;

  /// Creates a body from [options], computing every derived property (mass,
  /// inertia, bounds, axes, ...).
  ///
  /// Without vertices the body is a 40×40 square, as in Matter.js. Most code
  /// should use the `Bodies` factories instead.
  factory Body.create([BodyOptions? options]) {
    options ??= BodyOptions();
    final Body body = Body();

    // Merge user defined options into the default ones.
    _merge(body, options);

    // Initialises body properties.
    _initProperties(body, options);

    return body;
  }

  /// Initialize body properties (Order is important).
  static void _initProperties(Body body, BodyOptions options) {
    if (body.vertices.isEmpty && body.parts.isEmpty) {
      body.vertices = Vertices.fromPath('L 0 0 L 40 0 L 40 40 L 0 40');
    }

    // The setters used below wake a sleeping body: the body is put (back) to sleep once it is complete.
    final bool startAsleep = body.isSleeping;
    body.isSleeping = false;

    body.bounds = options.bounds?.clone() ?? Bounds.fromVertices(body.vertices);
    body.positionPrev = options.positionPrev?.clone() ?? Vector(body.position.x, body.position.y);
    body.anglePrev = options.anglePrev ?? body.angle;
    body._applyVertices(body.vertices);
    body.setParts(body.parts.isEmpty ? [body] : body.parts);
    if (body.isStatic) {
      // A static body keeps the material it was explicitly given (a bouncy wall, an icy floor).
      body._staticRestitution = options.restitution;
      body._staticFriction = options.friction;
    }
    body.setStatic(body.isStatic);
    Sleeping.set(body, startAsleep);
    body.parent = options.parent ?? body;

    if (body.parts.length > 1 && body.angle != 0) {
      // A compound body turns as a whole: rotate every part about the centre
      // of mass, not just the hull.
      final double angle = body.angle;
      final double anglePrev = body.anglePrev;
      body.angle = 0;
      body.setAngle(angle);
      body.anglePrev = anglePrev;
    } else {
      Vertices.rotate(body.vertices, body.angle, body.position);
      Axes.rotate(body.axes, body.angle);
    }
    body.updateBounds(body.velocity);

    // Allow options to override automatically calculated properties.
    if (options.axes != null) body.axes = [for (final Vector axis in options.axes!) axis.clone()];
    body.area = options.area ?? body.area;
    if (!body.isStatic) {
      body.setMass(options.mass ?? body.mass);
      body.setInertia(options.inertia ?? body.inertia);
    } else {
      // Kept for when the body is made dynamic.
      if (options.mass != null) body.setMass(options.mass!);
      if (options.inertia != null) body.setInertia(options.inertia!);
    }

    // An initial velocity only takes effect through the previous position.
    if (options.velocity != null && options.positionPrev == null) {
      body.setVelocity(options.velocity!);
    }
    if (options.angularVelocity != null && options.anglePrev == null) {
      body.setAngularVelocity(options.angularVelocity!);
    }
    if (startAsleep) {
      body
        ..isSleeping = true
        ..sleepCounter = body.sleepThreshold;
    }

    // Rendering properties.
    final Color defaultFillStyle =
        body.isStatic ? const Color(0xFF14151F) : _defaultFills[body.id % _defaultFills.length];
    final Color defaultStrokeStyle = body.isStatic ? const Color(0xFF555555) : const Color(0xFFCCCCCC);
    final double defaultLineWidth = body.isStatic && body.render.fillStyle == null ? 1 : 0;
    body.defaultRender = BodyRenderOptions(
      fillStyle: body.render.fillStyle == null ? defaultFillStyle : null,
      strokeStyle: body.render.strokeStyle == null ? defaultStrokeStyle : null,
      lineWidth: body.render.lineWidth == null ? defaultLineWidth : null,
    );
    body.render.fillStyle = body.render.fillStyle ?? defaultFillStyle;
    body.render.strokeStyle = body.render.strokeStyle ?? defaultStrokeStyle;
    body.render.lineWidth = body.render.lineWidth ?? defaultLineWidth;
    final double width = body.bounds.max.x - body.bounds.min.x;
    final double height = body.bounds.max.y - body.bounds.min.y;
    if (width > 0 && height > 0 && width.isFinite && height.isFinite) {
      body.render.sprite.xOffset += -(body.bounds.min.x - body.position.x) / width;
      body.render.sprite.yOffset += -(body.bounds.min.y - body.position.y) / height;
    }
  }

  /// Returns the next unique collision group index.
  ///
  /// Bodies sharing a positive group always collide; bodies sharing a
  /// negative group (pass [isNonColliding]) never collide. See
  /// [CollisionFilter.group].
  static int nextGroup([bool isNonColliding = false]) {
    if (isNonColliding) {
      return _nextNonCollidingGroupId--;
    }
    return _nextCollidingGroupId++;
  }

  /// Returns the next unique collision category bit (`0x0002`, `0x0004`, ...).
  ///
  /// There are 32 categories; the default category is `0x0001`. See
  /// [CollisionFilter.category].
  static int nextCategory() {
    _nextCategory = _nextCategory << 1;
    return _nextCategory;
  }

  /// Makes the body static (immovable, infinite mass) or dynamic again.
  ///
  /// A body that becomes static stops (its velocity is cleared, and so is
  /// what the solver had in store for it) and gets the
  /// material of a static body: `restitution` 0 and `friction` 1, as in
  /// Matter.js, unless the application chose other values for it as a static
  /// body, either in its `BodyOptions` or by assigning them while it was
  /// static. Its own mass, inertia, density, restitution and friction are
  /// remembered and come back with `setStatic(false)`.
  ///
  /// ```dart
  /// final wall = Bodies.rectangle(0, 200, 20, 400, BodyOptions(isStatic: true, restitution: 0.9));
  /// wall.setStatic(false); // falls over, with the mass of a 20 x 400 box
  /// wall.setStatic(true); // a bouncy wall again
  /// ```
  void setStatic(bool isStatic) {
    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      part.isStatic = isStatic;

      if (isStatic) {
        if (part._original == null) {
          part._original = _BodySnapshot(part);

          part
            ..restitution = part._staticRestitution ?? 0
            ..friction = part._staticFriction ?? 1;
          part.mass = part.inertia = part.density = double.infinity;
          part.inverseMass = part.inverseInertia = 0;
        }
        part
          ..positionPrev.x = part.position.x
          ..positionPrev.y = part.position.y
          ..anglePrev = part.angle
          ..velocity.x = 0
          ..velocity.y = 0
          ..angularVelocity = 0
          ..speed = 0
          ..angularSpeed = 0
          ..motion = 0;
        // Nothing is left over from the solver either: the corrections it was warming up for the next step (from
        // constraints and from contacts) would otherwise be applied when the body is made dynamic again, as a kick.
        part.constraintImpulse
          ..x = 0
          ..y = 0
          ..angle = 0;
        part.positionImpulse
          ..x = 0
          ..y = 0;
      } else if (part._original != null) {
        final _BodySnapshot original = part._original!;
        // What it was like as a static body, for the next time it is made static.
        part
          .._staticRestitution = part.restitution
          .._staticFriction = part.friction;
        part
          ..restitution = original.restitution
          ..friction = original.friction
          ..mass = original.mass
          ..inertia = original.inertia
          ..density = original.density
          ..inverseMass = original.inverseMass
          ..inverseInertia = original.inverseInertia;

        part._original = null;
      }
    }
    if (isStatic) {
      // A stop is a stop: nothing is left of a move made by hand either.
      movedByHand = false;
      turnedByHand = false;
    } else {
      _isKinematic = false;
    }
  }

  /// Sets the mass. Inverse mass, density and inertia are updated to match.
  ///
  /// On a static body, whose mass is infinite, the value is kept for when the
  /// body is made dynamic with `setStatic(false)`.
  ///
  /// The mass has to be a positive, finite number for forces and collisions
  /// to move the body. With any other value the body has no inverse mass:
  /// it keeps the velocity it has, and neither gravity nor other bodies
  /// change it.
  void setMass(double newMass) {
    final _BodySnapshot? original = isStatic ? _original : null;
    if (original != null) {
      original.setMass(newMass, area);
      return;
    }

    if (mass > 0 && newMass > 0 && newMass.isFinite && mass.isFinite) {
      final double moment = inertia / (mass / 6);
      inertia = moment * (newMass / 6);
    }
    inverseInertia = (inertia > 0 && inertia.isFinite) ? 1 / inertia : 0;

    mass = newMass;
    inverseMass = (mass > 0 && mass.isFinite) ? 1 / mass : 0;
    density = area > 0 ? mass / area : density;
  }

  /// Sets the density. Mass and inertia are updated to match.
  ///
  /// On a static body the value is kept for when it is made dynamic.
  void setDensity(double newDensity) {
    setMass(newDensity * area);
    final _BodySnapshot? original = isStatic ? _original : null;
    if (original != null) {
      original.density = newDensity;
    } else {
      density = newDensity;
    }
  }

  /// Sets the moment of inertia. Pass `double.infinity` to lock rotation.
  ///
  /// On a static body the value is kept for when it is made dynamic.
  void setInertia(double newInertia) {
    final _BodySnapshot? original = isStatic ? _original : null;
    if (original != null) {
      original
        ..inertia = newInertia
        ..inverseInertia = (newInertia > 0 && newInertia.isFinite) ? 1 / newInertia : 0;
      return;
    }
    inertia = newInertia;
    inverseInertia = (inertia > 0 && inertia.isFinite) ? 1 / inertia : 0;
  }

  /// Replaces the body's outline and recomputes area, mass, inertia, axes
  /// and bounds from it (using the current [density]).
  ///
  /// [newVertices] are given relative to each other; the body keeps its
  /// current [position].
  void setVertices(List<Vertex> newVertices) {
    if (newVertices.isEmpty) return;
    if (isSleeping) Sleeping.set(this, false);
    // A new outline replaces whatever shape the body had, including a circle.
    circleRadius = null;
    _applyVertices(newVertices);
  }

  /// Sets the outline and derived properties, keeping [circleRadius]: a
  /// circle's area and inertia come from its radius, not from its outline.
  void _applyVertices(List<Vertex> newVertices) {
    if (newVertices.isEmpty) return;
    // Change vertices.
    if (newVertices[0].body == this) {
      vertices = newVertices;
    } else {
      vertices = Vertices.create(newVertices, this);
    }

    // Update properties.
    axes = Axes.fromVertices(vertices);

    // A static body has infinite mass and density: work with the ones it has as a dynamic body, which setMass
    // and setInertia then keep for it.
    final _BodySnapshot? original = isStatic ? _original : null;

    if (circleRadius != null) {
      // Exact formulas: area = πr², inertia = ½mr² (solid disc).
      final double r = circleRadius!;
      area = math.pi * r * r;
      setMass((original?.density ?? density) * area);
      final Vector centre = Vertices.centre(vertices);
      Vertices.translate(vertices, centre, -1);
      setInertia(0.5 * (original?.mass ?? mass) * r * r);
      Vertices.translate(vertices, position);
    } else {
      area = Vertices.area(vertices);
      setMass((original?.density ?? density) * area);

      // Orient vertices around the centre of mass at origin (0, 0).
      final Vector centre = Vertices.centre(vertices);
      Vertices.translate(vertices, centre, -1);

      // Update inertia while vertices are at origin (0, 0).
      setInertia(Body._inertiaScale * Vertices.inertia(vertices, original?.mass ?? mass));

      // Update geometry.
      Vertices.translate(vertices, position);
    }
    updateBounds(velocity);
  }

  /// Makes this a compound body built from [newParts], updating mass, inertia
  /// and centroid.
  ///
  /// The parts keep their own shapes for collision detection but move as one
  /// rigid body. With [autoHull] the body's own vertices become the convex
  /// hull of all parts.
  ///
  /// ```dart
  /// final cross = Body.create(BodyOptions(parts: [
  ///   Bodies.rectangle(200, 200, 120, 20),
  ///   Bodies.rectangle(200, 200, 20, 120),
  /// ]));
  /// ```
  void setParts(List<Body> newParts, [bool autoHull = true]) {
    final List<Body> parts = [...newParts];

    // Add all the parts, ensuring that the first part is always the body.
    this.parts = <Body>[this];
    parent = this;

    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      if (part != this) {
        part.parent = this;
        this.parts.add(part);
      }
    }

    if (this.parts.length == 1) return;

    // Find the convex hull of all parts to set on the parent body.
    if (autoHull) {
      List<Vertex> vertices = <Vertex>[];
      for (int index = 0; index < parts.length; index++) {
        vertices.addAll(_hullVertices(parts[index]));
      }

      vertices = Vertices.clockwiseSort(vertices);

      final List<Vertex> hull = Vertices.hull(vertices);
      final Vector hullCentre = Vertices.centre(hull);

      // The hull gets vertices of its own: it must not share them with a part.
      setVertices(Vertices.create(hull, this));
      // setVertices centred the hull on the current position: move it back to
      // where the parts are.
      Vertices.translate(this.vertices, Vector(hullCentre.x - position.x, hullCentre.y - position.y));
    }

    // Sum the properties of all compounds parts of the parent body.
    final _TotalProperties total = _totalProperties();

    area = total.area;
    parent = this;
    position.x = total.centreX;
    position.y = total.centreY;
    positionPrev.x = total.centreX;
    positionPrev.y = total.centreY;

    setMass(total.mass);
    setInertia(total.inertia);
    setPosition(Vector(total.centreX, total.centreY));
  }

  /// Sets the centre of mass without moving the body's geometry.
  ///
  /// [centre] is a world-space point, or an offset from the current centre
  /// when [relative] is true. A circle becomes an ordinary polygon body with
  /// the same outline, because circle collisions assume the centre of mass
  /// is the centre of the circle.
  void setCentre(Vector centre, [bool relative = false]) {
    if (isSleeping) Sleeping.set(this, false);

    // True-circle collision assumes the centre of mass is the centre of the
    // circle. Once they differ the body is treated as its polygon outline.
    circleRadius = null;

    if (!relative) {
      positionPrev.x = centre.x - (position.x - positionPrev.x);
      positionPrev.y = centre.y - (position.y - positionPrev.y);
      position.x = centre.x;
      position.y = centre.y;
    } else {
      positionPrev.x += centre.x;
      positionPrev.y += centre.y;
      position.x += centre.x;
      position.y += centre.y;
    }
  }

  /// Moves the body to [newPosition].
  ///
  /// By default this is a teleport: velocity, angle and forces are
  /// unchanged. With [updateVelocity] the move itself becomes the body's
  /// velocity, as if it had travelled there during the last step. Use that
  /// for a static body you move by hand (a lift, a paddle), so that it
  /// carries and strikes the bodies it touches:
  ///
  /// ```dart
  /// platform.setPosition(Vector(platform.position.x + 2, platform.position.y), true);
  /// ```
  ///
  /// The velocity such a move gives a static body lasts for one engine
  /// update (all of its sub-steps) and is then cleared: a paddle that stopped
  /// following the pointer two seconds ago is standing still, and no longer
  /// bats away what touches it. Move it every update for as long as it is
  /// moving; several moves made before one update add up. For a static body
  /// that should keep a velocity, use `setVelocity` (a conveyor belt) or make
  /// it kinematic (see [isKinematic]).
  ///
  /// A sleeping body wakes up when it is moved.
  void setPosition(Vector newPosition, [bool updateVelocity = false]) {
    if (isSleeping) Sleeping.set(this, false);
    wasShoved = false;

    final double deltaX = newPosition.x - position.x;
    final double deltaY = newPosition.y - position.y;
    final Vector delta = Vector(deltaX, deltaY);

    if (updateVelocity) {
      final double timeScale = deltaTime > 0 ? Common.baseDelta / deltaTime : 1;
      if (!(isStatic && movedByHand)) {
        positionPrev.x = position.x;
        positionPrev.y = position.y;
      }
      // (For a static body moved more than once since the last update, the moves add up.)
      velocity.x = (newPosition.x - positionPrev.x) * timeScale;
      velocity.y = (newPosition.y - positionPrev.y) * timeScale;
      speed = velocity.magnitude();
      if (isStatic) movedByHand = true;
    } else {
      positionPrev.x += deltaX;
      positionPrev.y += deltaY;
    }

    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      part.position.x += deltaX;
      part.position.y += deltaY;
      Vertices.translate(part.vertices, delta);
      part.updateBounds(velocity);
    }
  }

  /// Sets the rotation to [newAngle] radians.
  ///
  /// By default angular velocity, position and forces are unchanged. With
  /// [updateVelocity] the turn itself becomes the body's angular velocity
  /// (see [setPosition]); on a static body it lasts for one engine update.
  ///
  /// A sleeping body wakes up when it is turned.
  void setAngle(double newAngle, [bool updateVelocity = false]) {
    if (isSleeping) Sleeping.set(this, false);

    final delta = newAngle - angle;

    if (updateVelocity) {
      final double timeScale = deltaTime > 0 ? Common.baseDelta / deltaTime : 1;
      if (!(isStatic && turnedByHand)) anglePrev = angle;
      angularVelocity = (newAngle - anglePrev) * timeScale;
      angularSpeed = angularVelocity.abs();
      if (isStatic) turnedByHand = true;
    } else {
      anglePrev += delta;
    }

    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      part.angle += delta;
      Vertices.rotate(part.vertices, delta, position);
      Axes.rotate(part.axes, delta);

      if (index > 0) {
        final rotated = part.position.rotateAbout(delta, position);
        part.position.x = rotated.x;
        part.position.y = rotated.y;
      }

      // Last, because the bounds of a circle come from its position.
      part.updateBounds(velocity);
    }
  }

  /// Sets the linear velocity, in world units per 1/60 s step.
  ///
  /// ```dart
  /// ball.setVelocity(Vector(5, -8)); // right and up
  /// ```
  ///
  /// A sleeping body wakes up. On a static body the velocity stays until it
  /// is changed: the body does not move, but drags along what touches it (a
  /// conveyor belt). A kinematic body ([isKinematic]) moves at this velocity.
  void setVelocity(Vector newVelocity) {
    if (isSleeping) Sleeping.set(this, false);
    movedByHand = false;
    if (_momentumHeld) _heldX = _heldY = 0;

    final double timeScale = deltaTime / Common.baseDelta;
    positionPrev.x = position.x - newVelocity.x * timeScale;
    positionPrev.y = position.y - newVelocity.y * timeScale;
    velocity.x = newVelocity.x;
    velocity.y = newVelocity.y;
    speed = velocity.magnitude();
  }

  /// Sets the angular velocity, in radians per 1/60 s step.
  ///
  /// A sleeping body wakes up. On a static body the velocity stays until it
  /// is changed (a spinning surface); a kinematic body turns at this rate.
  void setAngularVelocity(double newAngularVelocity) {
    if (isSleeping) Sleeping.set(this, false);
    turnedByHand = false;
    if (_momentumHeld) _heldAngle = 0;

    final double timeScale = deltaTime / Common.baseDelta;
    anglePrev = angle - newAngularVelocity * timeScale;
    angularVelocity = newAngularVelocity;
    angularSpeed = angularVelocity.abs();
  }

  /// Sets the linear speed, keeping the current direction of travel. A
  /// sleeping body wakes up.
  void setSpeed(double newSpeed) {
    final Vector direction = velocity.normalise();
    setVelocity(Vector(direction.x * newSpeed, direction.y * newSpeed));
  }

  /// Recomputes [velocity], [speed], [angularVelocity] and [angularSpeed]
  /// from the body's current and previous position. The engine calls this at
  /// the end of every update.
  void updateVelocities() {
    final double timeScale = deltaTime > 0 ? Common.baseDelta / deltaTime : 1;
    final double vx = (position.x - positionPrev.x) * timeScale;
    final double vy = (position.y - positionPrev.y) * timeScale;
    velocity.x = vx;
    velocity.y = vy;
    speed = math.sqrt(vx * vx + vy * vy);
    angularVelocity = (angle - anglePrev) * timeScale;
    angularSpeed = angularVelocity.abs();
  }

  /// Moves the body by [translation] without changing its velocity, or
  /// with [updateVelocity] making the move its velocity (see [setPosition]).
  /// A sleeping body wakes up.
  void translate(Vector translation, [bool updateVelocity = false]) {
    setPosition(Vector.add(position, translation), updateVelocity);
  }

  /// Rotates the body by [rotation] radians without changing its angular
  /// velocity. If [point] is given the body orbits about that world point.
  /// With [updateVelocity] the movement becomes the body's velocity (see
  /// [setPosition]). A sleeping body wakes up.
  void rotate(double rotation, [Vector? point, bool updateVelocity = false]) {
    if (point == null) {
      setAngle(angle + rotation, updateVelocity);
    } else {
      final cos = math.cos(rotation);
      final sin = math.sin(rotation);
      final dx = position.x - point.x;
      final dy = position.y - point.y;

      setPosition(Vector(point.x + (dx * cos - dy * sin), point.y + (dx * sin + dy * cos)), updateVelocity);
      setAngle(angle + rotation, updateVelocity);
    }
  }

  /// Scales the body about [point] (default: its centre), updating mass,
  /// area, axes and inertia.
  void scale(double scaleX, double scaleY, [Vector? point]) {
    if (isSleeping) Sleeping.set(this, false);
    wasShoved = false;

    double totalArea = 0, totalInertia = 0;
    point = point ?? Vector(position.x, position.y);
    final double oldX = position.x, oldY = position.y;

    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];

      // Scale vertices.
      Vertices.scale(part.vertices, scaleX, scaleY, point);

      // Scale position.
      part.position
        ..x = point.x + (part.position.x - point.x) * scaleX
        ..y = point.y + (part.position.y - point.y) * scaleY;

      // Update properties.
      part.axes = Axes.fromVertices(part.vertices);

      // A static part has infinite density; use the density it will have
      // once it is made dynamic again.
      final double partDensity = part.isStatic ? (part._original?.density ?? density) : density;
      final double partMass;
      final double partInertia;

      if (part.circleRadius != null && scaleX == scaleY) {
        final double r = part.circleRadius! * scaleX.abs();
        part.circleRadius = r;
        part.area = math.pi * r * r;
        partMass = partDensity * part.area;
        partInertia = 0.5 * partMass * r * r;
      } else {
        // No longer a circle if scaled unevenly.
        part.circleRadius = null;
        part.area = Vertices.area(part.vertices);
        partMass = partDensity * part.area;

        // Inertia requires the vertices to be centred on the origin.
        Vertices.translate(part.vertices, part.position, -1);
        partInertia = Body._inertiaScale * Vertices.inertia(part.vertices, partMass);
        Vertices.translate(part.vertices, part.position);
      }

      // For a static part these are kept for when it is made dynamic again.
      if (!part.isStatic || (partMass.isFinite && partInertia.isFinite)) {
        part.setMass(partMass);
        part.setInertia(partInertia);
      }

      if (index > 0) {
        totalArea += part.area;
        totalInertia += partInertia;
      }

      // Update bounds.
      part.updateBounds(velocity);
    }

    // Handle parent body: it weighs what its parts weigh, not what its hull would.
    if (parts.length > 1) {
      area = totalArea;
      final double parentDensity = isStatic ? (_original?.density ?? density) : density;
      if (!isStatic || (parentDensity.isFinite && totalInertia.isFinite)) {
        setMass(parentDensity * totalArea);
        setInertia(totalInertia);
      }
    }

    // Scaling about another point moves the body; carry the previous
    // position along so that the move does not turn into velocity.
    positionPrev.x += position.x - oldX;
    positionPrev.y += position.y - oldY;
  }

  /// Advances the body by [deltaTime] milliseconds using Verlet integration.
  ///
  /// Called by the engine; you rarely need to call it yourself. [timescale]
  /// is the engine's time scale. [correction] is ignored (the body corrects
  /// for a changing step size by itself) and only kept for source
  /// compatibility.
  ///
  /// A kinematic body ([isKinematic]) is moved by its velocity instead, and a
  /// frozen one ([isFrozen]) is left where it is.
  void update(double deltaTime, [double timescale = 1, double correction = 1]) {
    final double dt = deltaTime * timescale * timeScale;

    // No time passes. A body frozen through its own time scale has its momentum put aside until it thaws, so that
    // meanwhile it stands still for the bodies that meet it.
    if (dt <= 0) {
      if (timeScale <= 0) _holdMomentum();
      return;
    }
    if (_momentumHeld) _releaseMomentum();
    if (isStatic) {
      // A static body is never integrated; a kinematic one moves by its velocity.
      if (_isKinematic) _advanceKinematic(dt);
      return;
    }

    final double deltaTimeSquared = dt * dt;

    // Time-corrected Verlet: rescale the previous displacement if the step
    // size changed since it was made.
    final double stepCorrection = this.deltaTime > 0 ? dt / this.deltaTime : 1;

    // How long this step is compared with the 1/60 s that velocities are expressed in.
    final double stepRatio = dt / Common.baseDelta;

    double frictionAir = 1 - this.frictionAir * stepRatio;
    if (frictionAir < 0) frictionAir = 0;
    final double velocityPrevX = (position.x - positionPrev.x) * stepCorrection;
    final double velocityPrevY = (position.y - positionPrev.y) * stepCorrection;

    // Update velocity with Verlet integration. A body whose mass is not a positive, finite number cannot be
    // accelerated: dividing by it would give NaN (0 / 0, or infinity / infinity once gravity is added).
    final double mass = this.mass;
    double vx = velocityPrevX * frictionAir;
    double vy = velocityPrevY * frictionAir;
    if (mass > 0 && mass < double.infinity) {
      vx += (force.x / mass) * deltaTimeSquared;
      vy += (force.y / mass) * deltaTimeSquared;
    }

    // Cap the speed to mitigate tunnelling (there is no continuous collision
    // detection). The direction of travel is kept. The cap is a speed (a
    // distance per 1/60 s): a shorter step may cover proportionally less.
    final double? ownLimit = maxSpeed;
    final double maxV = (ownLimit != null && ownLimit < maxVelocity ? ownLimit : maxVelocity) * stepRatio;
    final double speedSquared = vx * vx + vy * vy;
    if (speedSquared > maxV * maxV) {
      final double scale = maxV / math.sqrt(speedSquared);
      vx *= scale;
      vy *= scale;
    }

    velocity.x = vx;
    velocity.y = vy;

    positionPrev.x = position.x;
    positionPrev.y = position.y;
    position.x += vx;
    position.y += vy;

    // Update angular velocity with Verlet integration.
    double av = (angle - anglePrev) * frictionAir * stepCorrection;
    if (inertia > 0) av += (torque / inertia) * deltaTimeSquared;

    final double maxAv = maxAngularVelocity * stepRatio;
    if (av > maxAv) av = maxAv;
    if (av < -maxAv) av = -maxAv;
    angularVelocity = av;

    anglePrev = angle;
    angle += av;
    this.deltaTime = dt;

    // Track speed and acceleration.
    speed = math.sqrt(vx * vx + vy * vy);
    angularSpeed = av.abs();

    // Transform the body's geometry.
    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      Vertices.translate(part.vertices, velocity);

      if (index > 0) {
        part.position.x += vx;
        part.position.y += vy;
      }

      if (av != 0) {
        Vertices.rotate(part.vertices, av, position);
        Axes.rotate(part.axes, av);

        if (index > 0) {
          // Keep the part's own angle in step, as setAngle does.
          part.angle += av;
          final rotated = part.position.rotateAbout(av, position);
          part.position.x = rotated.x;
          part.position.y = rotated.y;
        }
      }

      part.updateBounds(velocity);
    }
  }

  /// Puts the momentum of a frozen body aside, including any it was given since it froze.
  void _holdMomentum() {
    if (!_momentumHeld) {
      _momentumHeld = true;
      _heldX = _heldY = _heldAngle = 0;
    }
    _heldX += position.x - positionPrev.x;
    _heldY += position.y - positionPrev.y;
    _heldAngle += angle - anglePrev;
    positionPrev.x = position.x;
    positionPrev.y = position.y;
    anglePrev = angle;
    velocity.x = 0;
    velocity.y = 0;
    speed = 0;
    angularVelocity = 0;
    angularSpeed = 0;
  }

  /// Gives a body that is no longer frozen its momentum back.
  void _releaseMomentum() {
    _momentumHeld = false;
    positionPrev.x -= _heldX;
    positionPrev.y -= _heldY;
    anglePrev -= _heldAngle;
  }

  /// Moves a kinematic body by its velocity for a step of [dt] milliseconds.
  void _advanceKinematic(double dt) {
    // The distance to the previous position stands for a step of `deltaTime`: express it for this one.
    final double ratio = deltaTime > 0 ? dt / deltaTime : 1;
    deltaTime = dt;

    // A move made by hand has already happened: it is not made again, only reported to the solver.
    double vx = 0, vy = 0, av = 0;
    if (movedByHand) {
      positionPrev.x = position.x - (position.x - positionPrev.x) * ratio;
      positionPrev.y = position.y - (position.y - positionPrev.y) * ratio;
    } else {
      vx = (position.x - positionPrev.x) * ratio;
      vy = (position.y - positionPrev.y) * ratio;
      positionPrev.x = position.x;
      positionPrev.y = position.y;
      position.x += vx;
      position.y += vy;
    }
    if (turnedByHand) {
      anglePrev = angle - (angle - anglePrev) * ratio;
    } else {
      av = (angle - anglePrev) * ratio;
      anglePrev = angle;
      angle += av;
    }
    if (vx == 0 && vy == 0 && av == 0) return;

    final Vector step = Vector(vx, vy);
    for (int index = 0; index < parts.length; index++) {
      final Body part = parts[index];
      Vertices.translate(part.vertices, step);

      if (index > 0) {
        part.position.x += vx;
        part.position.y += vy;
      }

      if (av != 0) {
        Vertices.rotate(part.vertices, av, position);
        Axes.rotate(part.axes, av);

        if (index > 0) {
          part.angle += av;
          final rotated = part.position.rotateAbout(av, position);
          part.position.x = rotated.x;
          part.position.y = rotated.y;
        }
      }

      part.updateBounds(step);
    }
  }

  /// Ends a move made by hand: clears the velocity that `setPosition(..., true)`
  /// or `setAngle(..., true)` gave this static body. The engine calls it at
  /// the end of every update for the bodies concerned; see [setPosition].
  void endHandMove() {
    if (movedByHand) {
      movedByHand = false;
      positionPrev.x = position.x;
      positionPrev.y = position.y;
      velocity.x = 0;
      velocity.y = 0;
      speed = 0;
      _heldX = _heldY = 0;
    }
    if (turnedByHand) {
      turnedByHand = false;
      anglePrev = angle;
      angularVelocity = 0;
      angularSpeed = 0;
      _heldAngle = 0;
    }
  }

  /// Recomputes [bounds] from the current geometry, optionally extended along
  /// [velocity]. Circles use their exact radius.
  void updateBounds([Vector? velocity]) {
    final double? radius = circleRadius;
    if (radius != null) {
      bounds.updateCircle(position, radius, velocity);
    } else {
      bounds.update(vertices, velocity);
    }
  }

  /// Applies [force] at the world-space point [position], adding the
  /// resulting torque. The force takes effect on the next engine update and
  /// is then cleared, so call it every step for a continuous push. A force
  /// applied from a collision listener, which runs in the middle of an
  /// update, acts during the update that follows.
  ///
  /// Forces are small numbers: with the default density a 40×40 box has a
  /// mass of 1.6, and a force of `0.05` gives it a noticeable kick. For a
  /// single kick of a known size, [applyImpulse] is simpler.
  ///
  /// ```dart
  /// body.applyForce(body.position, Vector(0, -0.05)); // jump
  /// ```
  ///
  /// A sleeping body wakes up. Static bodies ignore forces.
  void applyForce(Vector position, Vector force) {
    if (isSleeping) Sleeping.set(this, false);
    this.force.x += force.x;
    this.force.y += force.y;
    final double offsetX = position.x - this.position.x;
    final double offsetY = position.y - this.position.y;
    torque += offsetX * force.y - offsetY * force.x;
  }

  /// Changes the body's velocity at once by `impulse / mass`: a kick, a jump,
  /// the recoil of a shot.
  ///
  /// [impulse] is a mass times a velocity in the units of [setVelocity]
  /// (world units per 1/60 s), so `body.applyImpulse(Vector(0, -8) * body.mass)`
  /// adds 8 units per step of upward speed to a body of any mass, whatever
  /// step length or sub-step count the engine runs at. If [point] (in world
  /// space) is given and is not the centre of mass, the body is also set
  /// spinning, as it would be by a blow struck there.
  ///
  /// ```dart
  /// ball.applyImpulse(Vector(3, -6) * ball.mass); // up and to the right
  /// crate.applyImpulse(Vector(0.4, 0), Vector(crate.position.x, crate.bounds.min.y)); // a shove at its top edge
  /// ```
  ///
  /// It works anywhere, including inside collision listeners. A sleeping body
  /// wakes up; a static body is not affected.
  void applyImpulse(Vector impulse, [Vector? point]) {
    if (isStatic) return;
    if (isSleeping) Sleeping.set(this, false);

    final double step = deltaTime / Common.baseDelta;
    final double changeX = impulse.x * inverseMass;
    final double changeY = impulse.y * inverseMass;
    positionPrev.x -= changeX * step;
    positionPrev.y -= changeY * step;
    velocity.x += changeX;
    velocity.y += changeY;
    speed = velocity.magnitude();

    if (point != null) {
      final double spin = ((point.x - position.x) * impulse.y - (point.y - position.y) * impulse.x) * inverseInertia;
      anglePrev -= spin * step;
      angularVelocity += spin;
      angularSpeed = angularVelocity.abs();
    }
  }

  /// Returns the sums of the properties of all compound parts of the parent body.
  _TotalProperties _totalProperties() {
    final _TotalProperties properties = _TotalProperties();

    // Sum the properties of all compound parts of the parent body.
    for (int index = parts.length == 1 ? 0 : 1; index < parts.length; index++) {
      final Body part = parts[index];
      // A static part has infinite mass and inertia: count what it weighs as
      // a dynamic body, so the centre of mass stays the true centroid.
      final _BodySnapshot? original = part.isStatic ? part._original : null;
      final double partMass = original?.mass ?? part.mass;
      final double mass = partMass.isFinite ? partMass : 1;

      properties
        ..mass += mass
        ..area += part.area
        ..inertia += original?.inertia ?? part.inertia
        ..centreX += part.position.x * mass
        ..centreY += part.position.y * mass;
    }

    properties.centreX /= properties.mass;
    properties.centreY /= properties.mass;

    return properties;
  }

  /// Returns the points [part] contributes to the convex hull of its parent.
  ///
  /// A true circle is wider than the polygon inscribed in it, so it is
  /// replaced by a polygon drawn around it. The hull, and with it the bounds
  /// of the parent, then encloses the whole circle.
  static List<Vertex> _hullVertices(Body part) {
    final double? radius = part.circleRadius;
    if (radius == null) return part.vertices;

    const int sides = 16;
    const double step = 2 * math.pi / sides;
    final double reach = radius / math.cos(step / 2);
    return <Vertex>[
      for (int index = 0; index < sides; index++)
        Vertex(
          x: part.position.x + math.cos((index + 0.5) * step) * reach,
          y: part.position.y + math.sin((index + 0.5) * step) * reach,
          index: index,
          body: part,
        ),
    ];
  }

  /// Merge user defined options with the default ones.
  ///
  /// Mutable values are copied so that an options object (or a vector inside
  /// it) can be reused for several bodies without them sharing state.
  static void _merge(Body body, BodyOptions options) {
    body.label = options.label ?? body.label;
    body.userData = options.userData ?? body.userData;
    body.parts = options.parts != null ? List<Body>.of(options.parts!) : body.parts;
    body.angle = options.angle ?? body.angle;
    body.vertices = options.vertices ?? body.vertices;
    body.position = options.position?.clone() ?? body.position;
    body.force = options.force?.clone() ?? body.force;
    body.torque = options.torque ?? body.torque;
    body.positionImpulse = options.positionImpulse?.clone() ?? body.positionImpulse;
    if (options.constraintImpulse != null) {
      final impulse = options.constraintImpulse!;
      body.constraintImpulse = BodyConstraintImpulse(x: impulse.x, y: impulse.y, angle: impulse.angle);
    }
    body.totalContacts = options.totalContacts ?? body.totalContacts;
    body.speed = options.speed ?? body.speed;
    body.angularSpeed = options.angularSpeed ?? body.angularSpeed;
    body.velocity = options.velocity?.clone() ?? body.velocity;
    body.angularVelocity = options.angularVelocity ?? body.angularVelocity;
    body.isSensor = options.isSensor ?? body.isSensor;
    body.isOneWay = options.isOneWay ?? body.isOneWay;
    body.isBullet = options.isBullet ?? body.isBullet;
    body._isKinematic = options.isKinematic ?? false;
    body.isStatic = body._isKinematic || (options.isStatic ?? body.isStatic);
    body.isSleeping = options.isSleeping ?? body.isSleeping;
    body.motion = options.motion ?? body.motion;
    body.sleepThreshold = options.sleepThreshold ?? body.sleepThreshold;
    body.density = options.density ?? body.density;
    body.restitution = options.restitution ?? body.restitution;
    body.friction = options.friction ?? body.friction;
    body.frictionStatic = options.frictionStatic ?? body.frictionStatic;
    body.frictionAir = options.frictionAir ?? body.frictionAir;
    body.collisionFilter = options.collisionFilter?.copy() ?? body.collisionFilter;
    body.slop = options.slop ?? body.slop;
    body.timeScale = options.timeScale ?? body.timeScale;
    body.gravityScale = options.gravityScale ?? body.gravityScale;
    body.maxSpeed = options.maxSpeed ?? body.maxSpeed;
    body.render = options.render?.copy() ?? body.render;
    body.chamfer = options.chamfer ?? body.chamfer;
    body.circleRadius = options.circleRadius ?? body.circleRadius;
    if (options.axes != null) body.axes = [for (final Vector axis in options.axes!) axis.clone()];
    body.area = options.area ?? body.area;
    body.mass = options.mass ?? body.mass;
    body.inverseMass = options.inverseMass ?? body.inverseMass;
    body.inertia = options.inertia ?? body.inertia;
    body.inverseInertia = options.inverseInertia ?? body.inverseInertia;
    body.sleepCounter = options.sleepCounter ?? body.sleepCounter;
    body.region = options.region ?? body.region;
  }

  @override
  String toString() => 'Body(id: $id, label: $label, position: $position)';
}

/// The dynamic properties of a body, remembered while it is static.
class _BodySnapshot {
  _BodySnapshot(Body body)
    : restitution = body.restitution,
      friction = body.friction,
      mass = body.mass,
      inertia = body.inertia,
      density = body.density,
      inverseMass = body.inverseMass,
      inverseInertia = body.inverseInertia;

  double restitution;
  double friction;
  double mass;
  double inertia;
  double density;
  double inverseMass;
  double inverseInertia;

  /// The equivalent of [Body.setMass] for the remembered values; [area] is the body's current area.
  void setMass(double newMass, double area) {
    if (mass > 0 && newMass > 0 && newMass.isFinite && mass.isFinite) {
      final double moment = inertia / (mass / 6);
      inertia = moment * (newMass / 6);
    }
    inverseInertia = (inertia > 0 && inertia.isFinite) ? 1 / inertia : 0;

    mass = newMass;
    inverseMass = (mass > 0 && mass.isFinite) ? 1 / mass : 0;
    density = area > 0 ? mass / area : density;
  }
}

class _TotalProperties {
  double mass = 0;
  double area = 0;
  double inertia = 0;
  double centreX = 0;
  double centreY = 0;
}
