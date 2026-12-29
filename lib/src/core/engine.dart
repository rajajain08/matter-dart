import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/composite.dart';
import 'package:matter_dart/src/collision/broadphase/grid.dart';
import 'package:matter_dart/src/collision/detector.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/collision/models/pairs.dart';
import 'package:matter_dart/src/collision/query.dart';
import 'package:matter_dart/src/collision/response/resolver.dart';
import 'package:matter_dart/src/constraint/constraint.dart';
import 'package:matter_dart/src/core/events.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';
import 'package:matter_dart/src/utils/common.dart';

/// The physics simulation: owns a [world] of bodies and constraints and
/// advances it in time with [update].
///
/// ```dart
/// final engine = Engine.create();
///
/// final ball = Bodies.circle(200, 40, 24, BodyOptions(restitution: 0.8));
/// final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true));
/// engine.world.add([ball, floor]);
///
/// engine.onCollisionStart((pairs) => print('${pairs.length} new contacts'));
///
/// // Advance one 60 Hz step. In an app, let a Runner or a PhysicsView call
/// // this every frame instead.
/// engine.update();
/// ```
///
/// Mirrors `Matter.Engine` (`Engine.update(engine, delta)` becomes
/// `engine.update(delta)`).
///
/// ## Events
///
/// Subscribe with the typed helpers ([onCollisionStart], [onCollisionActive],
/// [onCollisionEnd], [onBeforeSolve], [onBeforeUpdate], [onAfterUpdate],
/// [onSleepStart], [onSleepEnd]) or by name with [on]: `beforeUpdate`,
/// `afterUpdate`, `collisionStart`, `collisionActive`, `collisionEnd`,
/// `beforeSolve`, `sleepStart`, `sleepEnd`.
class Engine with Eventful {
  /// Number of position solver iterations per step. Higher values make
  /// stacks firmer at more CPU cost.
  int positionIterations;

  /// Number of velocity solver iterations per step.
  int velocityIterations;

  /// Number of constraint solver iterations per step. Raise it for long
  /// chains or stiff ropes.
  int constraintIterations;

  /// Number of equal sub-steps each [update] is divided into.
  ///
  /// Sub-stepping is the engine's answer to tunnelling and to dense piles
  /// sinking into each other: with 2–4 sub-steps fast bodies travel a
  /// fraction of the distance between collision checks. Cost scales
  /// linearly, and the simulated time per [update] stays the same.
  int subSteps;

  /// Whether resting bodies may fall asleep (see `Sleeping`). Greatly
  /// reduces the cost of large settled piles.
  bool enableSleeping;

  /// The square of the closing speed, in world units per 1/60 s step, below
  /// which a contact counts as resting in this engine; null (the default)
  /// for `Resolver.restingThresh`, which is 4 as in Matter.js.
  ///
  /// Two bodies that meet slower than the square root of it (2 units per
  /// step by default) are held together like a body lying on the floor, and
  /// their `restitution` does not apply: that is what lets a pile of bouncy
  /// bodies come to rest. A top-down or zero-gravity game in which a slow
  /// ball must still bounce off the walls lowers it:
  ///
  /// ```dart
  /// final engine = Engine.create(EngineOptions(restingThreshold: 0.01)); // bounce down to 0.1 units per step
  /// ```
  double? restingThreshold;

  /// The square of the sliding speed, in world units per 1/60 s step, below
  /// which the friction of a polygon contact is solved as resting (sticking)
  /// friction in this engine; null (the default) for
  /// `Resolver.restingThreshTangent`, which is 6 as in Matter.js.
  ///
  /// ```dart
  /// engine.restingThresholdTangent = 1;
  /// ```
  double? restingThresholdTangent;

  /// The collision broadphase.
  Grid grid;

  /// Gravity applied to every dynamic body. Defaults to `(0, 1)` with scale
  /// `0.001`: downwards on screen.
  ///
  /// ```dart
  /// engine.gravity.y = 0; // top-down game, no gravity
  /// engine.gravity.x = 0.5; // add a sideways wind
  /// ```
  EngineGravityOptions gravity;

  /// Timing state, including [EngineTimingOptions.timeScale] for slow motion.
  EngineTimingOptions timing;

  /// The root composite: add bodies and constraints here.
  Composite world;

  /// The collision pairs tracked across steps.
  Pairs pairs;

  // Stamps are unique across engines, so that a body moved from one engine to another is not taken for a member of
  // the first.
  static int _nextStamp = 0;

  // The gravity the bodies last fell asleep under.
  bool _gravityKnown = false;
  double _gravityX = 0, _gravityY = 0, _gravityScale = 0;

  // Whether sleepStart / sleepEnd are being reported (somebody listens).
  bool _reportsSleep = false;

  // The bodies whose velocities are shown to collision listeners in per-1/60 s units, and what the solver had in
  // them: velocity x and y, speed, angular velocity, angular speed, previous position x and y, previous angle.
  final List<Body> _shown = <Body>[];
  final List<double> _shownRaw = <double>[];

  /// Creates an engine with an empty world.
  ///
  /// ```dart
  /// final engine = Engine(enableSleeping: true, gravity: EngineGravityOptions(y: 0.5));
  /// ```
  Engine({
    this.positionIterations = 6,
    this.velocityIterations = 4,
    this.constraintIterations = 2,
    this.subSteps = 1,
    this.enableSleeping = false,
    this.restingThreshold,
    this.restingThresholdTangent,
    EngineGravityOptions? gravity,
    EngineTimingOptions? timing,
    Composite? world,
    Grid? grid,
    Pairs? pairs,
  }) : gravity = gravity ?? EngineGravityOptions(),
       timing = timing ?? EngineTimingOptions(),
       world = world ?? Composite(label: 'World'),
       grid = grid ?? Grid(),
       pairs = pairs ?? Pairs();

  /// Creates an engine from [options], Matter.js style.
  ///
  /// ```dart
  /// final engine = Engine.create(EngineOptions(enableSleeping: true));
  /// ```
  factory Engine.create([EngineOptions? options]) {
    options ??= EngineOptions();
    return Engine(
      positionIterations: options.positionIterations ?? 6,
      velocityIterations: options.velocityIterations ?? 4,
      constraintIterations: options.constraintIterations ?? 2,
      subSteps: options.subSteps ?? 1,
      enableSleeping: options.enableSleeping ?? false,
      restingThreshold: options.restingThreshold,
      restingThresholdTangent: options.restingThresholdTangent,
      gravity: options.gravity,
      timing: options.timing,
      world: options.world,
      grid: options.grid ?? options.broadphase,
      pairs: options.pairs,
    );
  }

  /// Alias of [grid], kept for Matter.js parity.
  Grid get broadphase => grid;

  /// Calls [callback] with the pairs that started colliding this step.
  ///
  /// Returns a function that removes the listener.
  ///
  /// ```dart
  /// final cancel = engine.onCollisionStart((pairs) {
  ///   for (final pair in pairs) {
  ///     if (pair.involves(coin)) collect(coin);
  ///   }
  /// });
  /// // later
  /// cancel();
  /// ```
  ///
  /// Inside the callback the bodies' `velocity`, `speed`, `angularVelocity`
  /// and `angularSpeed` are those they had on impact, in the usual per-1/60 s
  /// units whatever the sub-step count; `Pair.impactSpeed` is the speed at
  /// which the two closed. To kick a body from here use `Body.applyImpulse`
  /// or `setVelocity`; a force applied here acts during the next update.
  ///
  /// With sleeping enabled, two bodies that fall asleep touching keep their
  /// contact: nothing is reported when they doze off or when they wake up
  /// still touching.
  ///
  /// Do not add or remove bodies' geometry inside the callback while the
  /// step is running; removing a body from the world is fine.
  void Function() onCollisionStart(void Function(List<Pair> pairs) callback) {
    return _listenPairs('collisionStart', callback);
  }

  /// Calls [callback] every step with the pairs that are still colliding:
  /// once per sub-step, from the step after the one in which they started.
  ///
  /// The bodies' velocities are the solved ones, in per-1/60 s units. Pairs
  /// whose bodies are asleep are not reported until they wake.
  ///
  /// Returns a function that removes the listener.
  void Function() onCollisionActive(void Function(List<Pair> pairs) callback) {
    return _listenPairs('collisionActive', callback);
  }

  /// Calls [callback] with the pairs that stopped colliding this step.
  ///
  /// A contact does not end because its bodies fall asleep: a body resting
  /// in a sensor zone is still in it while it sleeps, and the end is
  /// reported when it really leaves (or is removed from the world).
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) => inside.addAll(pairs.where((p) => p.involves(zone)).map((p) => p.other(zone)!)));
  /// engine.onCollisionEnd((pairs) => inside.removeAll(pairs.where((p) => p.involves(zone)).map((p) => p.other(zone)!)));
  /// ```
  ///
  /// Returns a function that removes the listener.
  void Function() onCollisionEnd(void Function(List<Pair> pairs) callback) {
    return _listenPairs('collisionEnd', callback);
  }

  /// Calls [callback] in every step (once per sub-step) with the pairs that
  /// are colliding, after contacts have been found and before they are
  /// solved. This is the place to switch a contact off: set
  /// [Pair.isEnabled] to `false` for this step, or call
  /// [Pair.disableUntilSeparated].
  ///
  /// ```dart
  /// // The player falls through thin floors while "down" is held.
  /// engine.onBeforeSolve((pairs) {
  ///   for (final pair in pairs) {
  ///     if (dropping && pair.involves(player) && pair.other(player)!.label == 'thin floor') {
  ///       pair.disableUntilSeparated();
  ///     }
  ///   }
  /// });
  /// ```
  ///
  /// A pair that is switched off is still reported in `collisionStart`,
  /// `collisionActive` and `collisionEnd`. The named event is `beforeSolve`.
  /// Costs nothing while nobody listens. Returns a function that removes the
  /// listener.
  void Function() onBeforeSolve(void Function(List<Pair> pairs) callback) {
    return _listenPairs('beforeSolve', callback);
  }

  /// Calls [callback] at the start of every [update], before anything moves.
  /// This is the place to apply forces. Returns a function that removes the
  /// listener.
  ///
  /// ```dart
  /// engine.onBeforeUpdate(() => rocket.applyForce(rocket.position, Vector(0, -0.01)));
  /// ```
  void Function() onBeforeUpdate(void Function() callback) {
    void listener(Map<String, dynamic> event) => callback();
    on('beforeUpdate', listener);
    return () => off('beforeUpdate', listener);
  }

  /// Calls [callback] at the end of every [update], once all bodies are in
  /// their new positions. Returns a function that removes the listener.
  void Function() onAfterUpdate(void Function() callback) {
    void listener(Map<String, dynamic> event) => callback();
    on('afterUpdate', listener);
    return () => off('afterUpdate', listener);
  }

  /// Calls [callback] with each body that has fallen asleep, at the end of
  /// the update in which it did. Returns a function that removes the
  /// listener.
  ///
  /// ```dart
  /// engine.onSleepStart((body) => body.render.opacity = 0.5);
  /// engine.onSleepEnd((body) => body.render.opacity = 1);
  /// ```
  ///
  /// Bodies put to sleep by hand with `Sleeping.set` are reported too, at the
  /// end of the next update. The named event is `sleepStart`, with the body
  /// under `'body'`. Listening costs one pass over the bodies per update;
  /// without a listener nothing is done.
  void Function() onSleepStart(void Function(Body body) callback) {
    void listener(Map<String, dynamic> event) => callback(event['body'] as Body);
    on('sleepStart', listener);
    return () => off('sleepStart', listener);
  }

  /// Calls [callback] with each body that has woken up, at the end of the
  /// update in which it did. Returns a function that removes the listener.
  /// See [onSleepStart]; the named event is `sleepEnd`.
  void Function() onSleepEnd(void Function(Body body) callback) {
    void listener(Map<String, dynamic> event) => callback(event['body'] as Body);
    on('sleepEnd', listener);
    return () => off('sleepEnd', listener);
  }

  @override
  void on(String eventNames, EventCallback callback) {
    super.on(eventNames, callback);
    // From now on changes are reported: note how things stand.
    if (!_reportsSleep && (hasListeners('sleepStart') || hasListeners('sleepEnd'))) {
      _reportsSleep = true;
      final List<Body> bodies = world.allBodies();
      for (int i = 0; i < bodies.length; i++) {
        bodies[i].sleepReported = bodies[i].isSleeping;
      }
    }
  }

  void Function() _listenPairs(String name, void Function(List<Pair> pairs) callback) {
    void listener(Map<String, dynamic> event) => callback(event['pairs'] as List<Pair>);
    on(name, listener);
    return () => off(name, listener);
  }

  /// Advances the simulation by [delta] milliseconds (default `1000 / 60`).
  ///
  /// Call it once per frame, or let a `Runner` / `PhysicsView` do so. For a
  /// stable simulation keep [delta] constant and no larger than about 33 ms.
  ///
  /// [correction] is ignored: bodies now correct for a changing [delta]
  /// themselves. It remains only for source compatibility.
  ///
  /// With a time scale (or a [delta]) of zero nothing moves and nothing is
  /// lost: every body keeps its place and its momentum.
  void update([double? delta, double? correction]) {
    delta = delta ?? Common.baseDelta;
    final double timeScale = timing.timeScale;
    timing.timestamp += delta * timeScale;
    timing.lastDelta = delta * timeScale;

    trigger('beforeUpdate', {'timestamp': timing.timestamp, 'delta': delta});

    // A frozen engine (zero delta or time scale) keeps everything in place,
    // momentum included.
    if (delta * timeScale > 0) {
      final int n = subSteps < 1 ? 1 : subSteps;
      final double stepDelta = delta / n;

      // Sleepers settled under the old gravity; under a new one they may have to move.
      final EngineGravityOptions gravity = this.gravity;
      if (gravity.x != _gravityX || gravity.y != _gravityY || gravity.scale != _gravityScale) {
        if (_gravityKnown) _wakeEveryBody();
        _gravityKnown = true;
        _gravityX = gravity.x;
        _gravityY = gravity.y;
        _gravityScale = gravity.scale;
      }

      if (enableSleeping) {
        Sleeping.update(world.allBodies(), timeScale);
      }

      for (int s = 0; s < n; s++) {
        _step(stepDelta, delta, s, n);
      }

      _bodiesUpdateVelocities(world.allBodies(), delta * timeScale);
    } else {
      _bodiesClearForces(world.allBodies());
    }

    if (_reportsSleep) _reportSleep();

    trigger('afterUpdate', {'timestamp': timing.timestamp, 'delta': delta});
  }

  /// Whether everything has come to rest: every body in the world is static,
  /// asleep, frozen, or moving slower than [restSpeed] and turning slower
  /// than [restAngularSpeed].
  ///
  /// Use it to wait for a scene to settle, for example before the next turn
  /// of a turn-based game:
  ///
  /// ```dart
  /// engine.onAfterUpdate(() {
  ///   if (shotFired && engine.isAtRest) startNextTurn();
  /// });
  /// ```
  ///
  /// Kinematic bodies are static and do not count. Each call looks at every
  /// body, so ask once per update, not once per body.
  bool get isAtRest {
    final List<Body> bodies = world.allBodies();
    for (int i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      if (body.isStatic || body.isSleeping) continue;
      if (body.speed > restSpeed || body.angularSpeed > restAngularSpeed) return false;
    }
    return true;
  }

  /// Whether [a] and [b] are touching right now, according to the engine's
  /// own collision pairs: their contact was found in the last step. Sensors
  /// count, and so does a contact that is on hold because the bodies are
  /// asleep.
  ///
  /// Either argument may be a compound body or one of its parts.
  ///
  /// ```dart
  /// final bool onGround = engine.areTouching(player, ground);
  /// if (jumpPressed && onGround) player.applyImpulse(Vector(0, -9) * player.mass);
  /// ```
  ///
  /// This is a table lookup (one per pair of parts), cheap enough to ask
  /// every frame. It saves keeping your own bookkeeping from `collisionStart`
  /// and `collisionEnd`.
  bool areTouching(Body a, Body b) {
    final List<Body> partsA = a.parts, partsB = b.parts;
    final Map<int, Pair> table = pairs.table;
    for (int i = partsA.length > 1 ? 1 : 0; i < partsA.length; i++) {
      for (int j = partsB.length > 1 ? 1 : 0; j < partsB.length; j++) {
        final Pair? pair = table[Pair.keyOf(partsA[i], partsB[j])];
        if (pair != null && (pair.isActive || pair.isSuspended)) return true;
      }
    }
    return false;
  }

  /// The bodies that are touching [body] right now (see [areTouching]):
  /// each one once, compound bodies as a whole.
  ///
  /// [body] may be a compound body or one of its parts; for a part, only what
  /// touches that part is returned.
  ///
  /// ```dart
  /// // Is the player standing on anything?
  /// final bool supported = engine.bodiesTouching(feet).any((other) => !other.isSensor);
  /// ```
  ///
  /// This looks through the engine's whole pair list, so its cost grows with
  /// the number of contacts in the world: fine for a few bodies per frame,
  /// not for every body. For one known pair use [areTouching].
  List<Body> bodiesTouching(Body body) {
    final List<Body> touching = <Body>[];
    final List<Pair> list = pairs.list;
    for (int i = 0; i < list.length; i++) {
      final Pair pair = list[i];
      if (!pair.isActive && !pair.isSuspended) continue;
      final Body other;
      if (identical(pair.bodyA, body) || identical(pair.parentA, body)) {
        other = pair.parentB;
      } else if (identical(pair.bodyB, body) || identical(pair.parentB, body)) {
        other = pair.parentA;
      } else {
        continue;
      }
      if (!touching.contains(other)) touching.add(other);
    }
    return touching;
  }

  /// The speed, in world units per 1/60 s step, below which a body counts as
  /// resting for [isAtRest]. Default 0.05 (3 units per second).
  double restSpeed = 0.05;

  /// The angular speed, in radians per 1/60 s step, below which a body counts
  /// as resting for [isAtRest]. Default 0.005.
  double restAngularSpeed = 0.005;

  /// Removes every collision pair and resets the broadphase. Call it after
  /// replacing the contents of [world] wholesale.
  void clear() {
    pairs.clear();
    grid.clear();
    world.setModified(true, false, true);
  }

  /// Runs one integration + collision + solve pass of [delta] milliseconds: sub-step [subStep] of the [subSteps]
  /// that make up an update of [updateDelta] milliseconds.
  void _step(double delta, double updateDelta, int subStep, int subSteps) {
    final double timeScale = timing.timeScale;
    final List<Body> allBodies = world.allBodies();
    final List<Constraint> allConstraints = world.allConstraints();
    final int stamp = ++_nextStamp;

    // How long this step is compared with the 1/60 s the solver constants are
    // tuned for. Scaling by it keeps springs, bounces and friction the same
    // whatever delta, sub-step count or time scale the engine runs at.
    final double stepScale = delta * timeScale / Common.baseDelta;
    final double constraintScale = stepScale > 1 ? 1 : stepScale;

    _bodiesUpdate(allBodies, delta, updateDelta, timeScale, subStep, subSteps, stamp);

    // Update all constraints (first pass).
    if (allConstraints.isNotEmpty) {
      _dropConstraintsOfAbsentBodies(allConstraints, stamp);
      Constraint.preSolveAll(allBodies);
      for (int i = 0; i < constraintIterations; i++) {
        Constraint.solveAll(allConstraints, constraintScale);
      }
      Constraint.postSolveAll(allBodies);
    }

    // Bodies marked as bullets are stopped at the first static body in their way.
    final List<Body>? bullets = _bullets;
    if (bullets != null) {
      _bullets = null;
      _sweepBullets(bullets, allBodies);
    }

    // Broadphase pass: find potential collision pairs.
    final bool worldModified = world.isModified;
    if (worldModified && enableSleeping) _wakeBodiesThatLostContact(stamp);
    grid.update(allBodies, this, worldModified);
    if (worldModified) {
      world.setModified(false, false, true);
    }

    // Narrowphase pass: find actual collisions, then create or update pairs.
    final List<Collision> collisions = Detector.collisions(grid.pairsList, this);

    final double timestamp = timing.timestamp;
    pairs.update(collisions, timestamp, stamp);
    pairs.removeOld(timestamp, stamp);

    // Wake up bodies involved in collisions.
    if (enableSleeping) {
      Sleeping.afterCollisions(pairs.list, timeScale, gravity.scale != 0 ? gravity : null);
      Sleeping.afterSeparations(pairs.collisionEnd, timeScale);
    }

    // One-way bodies let through what does not come down onto their top.
    if (pairs.collisionStart.isNotEmpty) _checkOneWay(pairs.collisionStart);

    _triggerPairs('collisionStart', pairs.collisionStart);
    if (hasListeners('beforeSolve')) {
      final List<Pair> all = pairs.list;
      _triggerPairs('beforeSolve', <Pair>[
        for (int i = 0; i < all.length; i++)
          if (all[i].isActive) all[i],
      ]);
    }

    // Iteratively resolve position between collisions.
    Resolver.preSolvePosition(pairs.list);
    for (int i = 0; i < positionIterations; i++) {
      Resolver.solvePosition(pairs.list, timeScale);
    }
    Resolver.postSolvePosition(allBodies);

    // Update all constraints (second pass).
    if (allConstraints.isNotEmpty) {
      Constraint.preSolveAll(allBodies);
      for (int i = 0; i < constraintIterations; i++) {
        Constraint.solveAll(allConstraints, constraintScale);
      }
      Constraint.postSolveAll(allBodies);
    }

    // Iteratively resolve velocity between collisions.
    Resolver.preSolveVelocity(pairs.list);
    for (int i = 0; i < velocityIterations; i++) {
      Resolver.solveVelocity(pairs.list, stepScale, restingThreshold, restingThresholdTangent);
    }

    _triggerPairs('collisionActive', pairs.collisionActive);
    _triggerPairs('collisionEnd', pairs.collisionEnd);
  }

  /// How deep a bullet is left in the body it was stopped at, for the ordinary contact to take over.
  static const double _bulletOverlap = 0.5;

  // The bullets met while the bodies were integrated in this step, if any.
  List<Body>? _bullets;

  /// Sweeps the way each bullet ([Body.isBullet]) travelled in this step for static bodies, and moves it back to
  /// the first one it met.
  void _sweepBullets(List<Body> bullets, List<Body> bodies) {
    for (int i = 0; i < bullets.length; i++) {
      final Body body = bullets[i];
      if (body.isStatic || body.isSleeping || body.isSensor || body.isFrozen) continue;
      final double moveX = body.position.x - body.positionPrev.x, moveY = body.position.y - body.positionPrev.y;
      final double? radius = body.circleRadius;
      if (radius != null) {
        _sweepCircle(body, radius, bodies, moveX, moveY);
      } else {
        _sweepPolygon(body, bodies, moveX, moveY);
      }
    }
  }

  /// Whether a bullet that moves by ([moveX], [moveY]) is stopped by [other] at all.
  static bool _stopsBullet(Body bullet, Body other, double moveX, double moveY) {
    if (!other.isStatic || other.isSensor) return false;
    if (!Detector.canCollide(bullet.collisionFilter, other.collisionFilter)) return false;
    if (other.isOneWay) {
      // Only what comes down onto its top.
      final double upX = math.sin(other.angle), upY = -math.cos(other.angle);
      final double rise =
          (moveX - (other.position.x - other.positionPrev.x)) * upX +
          (moveY - (other.position.y - other.positionPrev.y)) * upY;
      if (rise >= 0) return false;
    }
    return true;
  }

  /// Moves [body] and everything that belongs to it by ([x], [y]) without changing its velocity.
  static void _shiftBody(Body body, double x, double y, [Vector? velocity]) {
    final Vector by = Vector(x, y);
    final List<Body> parts = body.parts;
    for (int j = 0; j < parts.length; j++) {
      final Body part = parts[j];
      Vertices.translate(part.vertices, by);
      part.position.x += x;
      part.position.y += y;
      part.updateBounds(velocity);
    }
    body.positionPrev.x += x;
    body.positionPrev.y += y;
  }

  /// The sweep of a circle: exact, also against a static body that itself moved in this step.
  void _sweepCircle(Body body, double radius, List<Body> bodies, double moveX, double moveY) {
    final Vector end = Vector(body.position.x, body.position.y);
    final double overlap = radius < 2 * _bulletOverlap ? radius / 2 : _bulletOverlap;
    // How far along its way (from the start of the cast that found it) the circle may go.
    double bestPlace = double.infinity, bestStartX = 0, bestStartY = 0;
    Set<Body>? touching;

    // One cast against a list of parts, from where the circle was (as seen from them) to where it is.
    void cast(List<Body> against, Vector start) {
      final double travelX = end.x - start.x, travelY = end.y - start.y;
      final double travel = math.sqrt(travelX * travelX + travelY * travelY);
      if (travel < 1e-9) return;
      for (int attempt = 0; attempt < 16; attempt++) {
        final RaycastHit? hit = Query.circleCast(
          against,
          start,
          end,
          radius,
          where: (Body part) => !(touching?.contains(part) ?? false),
        );
        if (hit == null) return;

        double place;
        final double gapX = start.x - hit.point.x, gapY = start.y - hit.point.y;
        final double gapSq = gapX * gapX + gapY * gapY;
        if (hit.fraction <= 0 && gapSq < radius * radius * (1 - 1e-6)) {
          // Already overlapping at the start, as the narrow phase sees it: that is a contact, and the contact
          // deals with it; unless this step takes the centre more than half of what is left of the way to the
          // surface, which the contact cannot be relied on to survive (a bullet lying against a thin wall that
          // is hit from behind would be carried clean across). Then it goes no deeper than a bullet is left.
          final double gap = math.sqrt(gapSq);
          final double inward = gap < 1e-9 ? 0 : -(travelX * gapX + travelY * gapY) / gap;
          if (inward <= gap / 2) {
            (touching ??= <Body>{}).add(hit.body);
            continue;
          }
          final double deeper = overlap - (radius - gap);
          place = deeper > 0 ? deeper / inward : 0;
        } else {
          // A little further than the touch, so that the two overlap by [_bulletOverlap] along the normal.
          final double into = -(travelX * hit.normal.x + travelY * hit.normal.y) / travel;
          if (into <= 1e-9) {
            // It only just touches this one, and moves along it or away from it.
            (touching ??= <Body>{}).add(hit.body);
            continue;
          }
          place = hit.fraction + overlap / (into > 0.1 ? into : 0.1) / travel;
        }
        if (place < bestPlace) {
          bestPlace = place;
          bestStartX = start.x;
          bestStartY = start.y;
        }
        return;
      }
    }

    // Slower than its radius per step it cannot get its centre past a face of a body that stands still unseen.
    final bool fast = moveX * moveX + moveY * moveY > radius * radius;
    final Bounds swept = Bounds.fromLTRB(
      math.min(end.x, body.positionPrev.x) - radius,
      math.min(end.y, body.positionPrev.y) - radius,
      math.max(end.x, body.positionPrev.x) + radius,
      math.max(end.y, body.positionPrev.y) + radius,
    );
    List<Body>? still;
    for (int i = 0; i < bodies.length; i++) {
      final Body other = bodies[i];
      if (!other.isStatic) continue;
      final bool moving = other.isMoving;
      if (!moving && (!fast || !other.bounds.overlaps(swept))) continue;
      if (!_stopsBullet(body, other, moveX, moveY)) continue;
      final List<Body> parts = other.parts;
      final List<Body> solid = parts.length == 1 ? parts : parts.sublist(1);
      if (moving) {
        // A static body that moved (a kinematic paddle, a wall moved by hand) is swept for in its own frame.
        cast(
          solid,
          Vector(
            body.positionPrev.x + other.position.x - other.positionPrev.x,
            body.positionPrev.y + other.position.y - other.positionPrev.y,
          ),
        );
      } else {
        (still ??= <Body>[]).addAll(solid);
      }
    }
    if (still != null) cast(still, Vector(body.positionPrev.x, body.positionPrev.y));

    if (bestPlace >= 1) return;
    _shiftBody(
      body,
      bestStartX + (end.x - bestStartX) * bestPlace - end.x,
      bestStartY + (end.y - bestStartY) * bestPlace - end.y,
      body.velocity,
    );
  }

  /// The sweep of a polygon or a compound body: it is put back where it started and moved along its way in steps
  /// no longer than its inner radius, until it overlaps a static body that it did not overlap at the start; then
  /// the place where they first overlap is narrowed down to [_bulletOverlap].
  void _sweepPolygon(Body body, List<Body> bodies, double moveX, double moveY) {
    // The inner radius: the smallest distance from the centre of a part to one of its sides.
    double inner = double.infinity;
    final List<Body> parts = body.parts;
    for (int p = parts.length == 1 ? 0 : 1; p < parts.length; p++) {
      final Body part = parts[p];
      final double? radius = part.circleRadius;
      if (radius != null) {
        if (radius < inner) inner = radius;
        continue;
      }
      final List<Vertex> vertices = part.vertices;
      Vertex a = vertices[vertices.length - 1];
      for (int i = 0; i < vertices.length; i++) {
        final Vertex b = vertices[i];
        final double edgeX = b.x - a.x, edgeY = b.y - a.y;
        final double length = math.sqrt(edgeX * edgeX + edgeY * edgeY);
        if (length > 1e-9) {
          final double distance = ((part.position.x - a.x) * edgeY - (part.position.y - a.y) * edgeX).abs() / length;
          if (distance < inner) inner = distance;
        }
        a = b;
      }
    }
    if (!(inner >= 0.5)) inner = 0.5;
    final double travelSq = moveX * moveX + moveY * moveY;
    if (travelSq <= inner * inner) return;

    // The parts of static bodies near its way.
    final Bounds bounds = body.bounds;
    final Bounds swept = Bounds.fromLTRB(
      math.min(bounds.min.x, bounds.min.x - moveX),
      math.min(bounds.min.y, bounds.min.y - moveY),
      math.max(bounds.max.x, bounds.max.x - moveX),
      math.max(bounds.max.y, bounds.max.y - moveY),
    );
    final List<Body> candidates = <Body>[];
    for (int i = 0; i < bodies.length; i++) {
      final Body other = bodies[i];
      if (!other.isStatic || !other.bounds.overlaps(swept) || !_stopsBullet(body, other, moveX, moveY)) continue;
      final List<Body> otherParts = other.parts;
      for (int j = otherParts.length == 1 ? 0 : 1; j < otherParts.length; j++) {
        if (otherParts[j].bounds.overlaps(swept)) candidates.add(otherParts[j]);
      }
    }
    if (candidates.isEmpty) return;

    final double endX = body.position.x, endY = body.position.y;
    _shiftBody(body, -moveX, -moveY);
    // What it overlapped at the start is left to its ordinary contact; unless it is being driven into it by more
    // than half its inner radius in this step, which the contact cannot be relied on to survive. Then it stays
    // where it started.
    final List<Collision> atStart = Query.collides(body, candidates);
    for (int i = 0; i < atStart.length; i++) {
      final Collision touch = atStart[i];
      final bool ours = identical(touch.bodyA.parent, body);
      final Vector? normal = touch.normal;
      if (normal != null) {
        // The normal points from bodyB towards bodyA.
        final double inward = (moveX * normal.x + moveY * normal.y) * (ours ? -1 : 1);
        if (inward > inner / 2) {
          _shiftBody(body, 0, 0, body.velocity);
          return;
        }
      }
      candidates.remove(ours ? touch.bodyB : touch.bodyA);
    }

    if (candidates.isNotEmpty) {
      final double travel = math.sqrt(travelSq);
      final int steps = (travel / inner).ceil();
      final double stepLength = travel / steps;
      final double wayX = moveX / travel, wayY = moveY / travel;
      for (int k = 1; k < steps; k++) {
        _shiftBody(body, wayX * stepLength, wayY * stepLength);
        if (Query.collides(body, candidates).isEmpty) continue;

        // Between the last place and this one: halve the stretch until the overlap is small. Left any deeper, a
        // box could straddle a thin wall with none of its corners inside it, and the contact would have nothing
        // to hold on to.
        double free = 0, blocked = stepLength, at = stepLength;
        while (blocked - free > _bulletOverlap) {
          final double middle = (free + blocked) / 2;
          _shiftBody(body, wayX * (middle - at), wayY * (middle - at));
          at = middle;
          if (Query.collides(body, candidates).isEmpty) {
            free = middle;
          } else {
            blocked = middle;
          }
        }
        _shiftBody(body, wayX * (blocked - at), wayY * (blocked - at), body.velocity);
        return;
      }
    }
    // Nothing in the way: exactly where it was.
    _shiftBody(body, endX - body.position.x, endY - body.position.y, body.velocity);
  }

  /// How far below the top of a one-way body the lowest point of another body may be, when their contact starts,
  /// for it to count as landing on it: a resting body sags this much at most, and a body that comes in from the
  /// side this little below the top is lifted onto it.
  static const double _oneWayTolerance = 2;

  /// Switches off, until the bodies have separated, each contact in [started] with a one-way body
  /// ([Body.isOneWay]) that did not start on the top of it.
  void _checkOneWay(List<Pair> started) {
    for (int i = 0; i < started.length; i++) {
      final Pair pair = started[i];
      final Body partA = pair.bodyA, partB = pair.bodyB;
      final Body parentA = pair.parentA, parentB = pair.parentB;
      final bool oneWayA = partA.isOneWay || parentA.isOneWay;
      final bool oneWayB = partB.isOneWay || parentB.isOneWay;
      if (!oneWayA && !oneWayB) continue;
      if ((oneWayA && !_landsOnTop(partA, parentA, partB, parentB)) ||
          (oneWayB && !_landsOnTop(partB, parentB, partA, parentA))) {
        pair.disableUntilSeparated();
      }
    }
  }

  /// Whether [riderPart] (of [rider]), whose contact with [platformPart] (of [platform]) starts in this step,
  /// came down onto the top of it.
  static bool _landsOnTop(Body platformPart, Body platform, Body riderPart, Body rider) {
    // The platform's own up: negative y at angle 0.
    final double angle = platform.angle;
    final double upX = math.sin(angle), upY = -math.cos(angle);

    // The top of the platform and the lowest point of the rider, measured along up.
    double top;
    final double? platformRadius = platformPart.circleRadius;
    if (platformRadius != null) {
      top = platformPart.position.x * upX + platformPart.position.y * upY + platformRadius;
    } else {
      top = double.negativeInfinity;
      final List<Vertex> vertices = platformPart.vertices;
      for (int i = 0; i < vertices.length; i++) {
        final double level = vertices[i].x * upX + vertices[i].y * upY;
        if (level > top) top = level;
      }
    }
    double low;
    final double? riderRadius = riderPart.circleRadius;
    if (riderRadius != null) {
      low = riderPart.position.x * upX + riderPart.position.y * upY - riderRadius;
    } else {
      low = double.infinity;
      final List<Vertex> vertices = riderPart.vertices;
      for (int i = 0; i < vertices.length; i++) {
        final double level = vertices[i].x * upX + vertices[i].y * upY;
        if (level < low) low = level;
      }
    }

    // A body on its way down has already sunk in by the distance it covered in this step: where it was before
    // counts. (These are distances per step here, whatever units the fields show outside the step.)
    final double rise = (rider.velocity.x - platform.velocity.x) * upX + (rider.velocity.y - platform.velocity.y) * upY;
    if (rise < 0) low -= rise;
    if (low < top - _oneWayTolerance) return false;

    // A compound body: one part may come down onto the top while the rest of the body is still inside the
    // platform, on its way up through it.
    if (rider.parts.length > 1 && rider.position.x * upX + rider.position.y * upY < top - _oneWayTolerance) {
      return false;
    }
    return true;
  }

  /// Fires a collision event with a copy of [list], so that a listener may
  /// keep the list it was given: the engine reuses its own lists every step.
  ///
  /// While the listeners run, the bodies of the pairs show their velocities in the documented units (per 1/60 s).
  /// In the middle of a step the solver keeps the distance per sub-step in those fields, and gets it back
  /// afterwards.
  void _triggerPairs(String name, List<Pair> list) {
    if (list.isEmpty || !hasListeners(name)) return;
    final List<Pair> copy = List<Pair>.of(list);

    final List<Body> shown = _shown;
    final List<double> raw = _shownRaw;
    for (int i = 0; i < copy.length; i++) {
      _showVelocity(copy[i].parentA, shown, raw);
      _showVelocity(copy[i].parentB, shown, raw);
    }

    trigger(name, {'pairs': copy});

    // Backwards: a body in several pairs was saved more than once, and the first save holds the solver's values.
    for (int i = shown.length - 1; i >= 0; i--) {
      final Body body = shown[i];
      final int at = i * 8;
      if (body.positionPrev.x == raw[at + 5] && body.positionPrev.y == raw[at + 6] && body.anglePrev == raw[at + 7]) {
        body.velocity
          ..x = raw[at]
          ..y = raw[at + 1];
        body
          ..speed = raw[at + 2]
          ..angularVelocity = raw[at + 3]
          ..angularSpeed = raw[at + 4];
      } else {
        // A listener gave the body another velocity: that is what the solver goes on with.
        final double vx = body.position.x - body.positionPrev.x;
        final double vy = body.position.y - body.positionPrev.y;
        body.velocity
          ..x = vx
          ..y = vy;
        body
          ..speed = math.sqrt(vx * vx + vy * vy)
          ..angularVelocity = body.angle - body.anglePrev
          ..angularSpeed = (body.angle - body.anglePrev).abs();
      }
    }
    shown.clear();
    raw.clear();
  }

  static void _showVelocity(Body body, List<Body> shown, List<double> raw) {
    shown.add(body);
    raw
      ..add(body.velocity.x)
      ..add(body.velocity.y)
      ..add(body.speed)
      ..add(body.angularVelocity)
      ..add(body.angularSpeed)
      ..add(body.positionPrev.x)
      ..add(body.positionPrev.y)
      ..add(body.anglePrev);
    body.updateVelocities();
  }

  /// Fires `sleepStart` / `sleepEnd` for the bodies whose sleeping state changed since it was last reported.
  void _reportSleep() {
    final bool wantsStart = hasListeners('sleepStart'), wantsEnd = hasListeners('sleepEnd');
    if (!wantsStart && !wantsEnd) {
      _reportsSleep = false;
      return;
    }
    final List<Body> bodies = world.allBodies();
    for (int i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      final bool isSleeping = body.isSleeping;
      if (isSleeping == body.sleepReported) continue;
      body.sleepReported = isSleeping;
      if (isSleeping ? wantsStart : wantsEnd) trigger(isSleeping ? 'sleepStart' : 'sleepEnd', {'body': body});
    }
  }

  void _wakeEveryBody() {
    final List<Body> bodies = world.allBodies();
    for (int i = 0; i < bodies.length; i++) {
      if (bodies[i].isSleeping) Sleeping.set(bodies[i], false);
    }
  }

  /// Takes out of [constraints] those attached to a dynamic body that is not in the world (it was removed and the
  /// constraint forgotten). Solving them would drag the absent body's position about, behind the back of its
  /// vertices, and hold the body at the other end to an invisible partner.
  static void _dropConstraintsOfAbsentBodies(List<Constraint> constraints, int stamp) {
    int kept = 0;
    for (int i = 0; i < constraints.length; i++) {
      final Constraint constraint = constraints[i];
      final Body? bodyA = constraint.bodyA, bodyB = constraint.bodyB;
      if ((bodyA != null && !bodyA.isStatic && bodyA.parent.stepStamp != stamp) ||
          (bodyB != null && !bodyB.isStatic && bodyB.parent.stepStamp != stamp)) {
        continue;
      }
      if (kept != i) constraints[kept] = constraint;
      kept++;
    }
    if (kept != constraints.length) constraints.length = kept;
  }

  /// Wakes sleeping bodies that were touching a body which has since been
  /// removed from the world, and whatever was resting on top of them, so that
  /// nothing stays hovering where its support used to be. [stamp] marks the bodies that are in the world.
  void _wakeBodiesThatLostContact(int stamp) {
    final List<Pair> list = pairs.list;
    final List<Body> woken = <Body>[];

    for (int i = 0; i < list.length; i++) {
      final Pair pair = list[i];
      final bool hasA = pair.parentA.stepStamp == stamp;
      final bool hasB = pair.parentB.stepStamp == stamp;
      if (hasA && hasB) continue;

      // A pair with a removed body can never collide again: wake the body that left (it must not come back
      // asleep) and let the pair expire at the end of this step.
      if (!hasA && pair.parentA.isSleeping) Sleeping.set(pair.parentA, false);
      if (!hasB && pair.parentB.isSleeping) Sleeping.set(pair.parentB, false);
      pair.timeUpdated = double.negativeInfinity;
      if (hasA == hasB) continue;

      final Body remaining = hasA ? pair.parentA : pair.parentB;
      if (remaining.isSleeping) {
        Sleeping.set(remaining, false);
        woken.add(remaining);
      }
    }

    // Pass the wake-up on to the sleepers stacked on the woken bodies: each
    // one is about to lose its support as well.
    final double gx = gravity.x, gy = gravity.y;
    if (gx == 0 && gy == 0) return;

    for (int next = 0; next < woken.length; next++) {
      final Body support = woken[next];

      for (int i = 0; i < list.length; i++) {
        final Pair pair = list[i];
        final Body sleeper;
        if (identical(pair.parentA, support)) {
          sleeper = pair.parentB;
        } else if (identical(pair.parentB, support)) {
          sleeper = pair.parentA;
        } else {
          continue;
        }
        if (!sleeper.isSleeping || sleeper.isStatic || sleeper.stepStamp != stamp) continue;

        // Still neighbours (pairs of sleeping bodies are kept indefinitely),
        // and the sleeper is on the uphill side of the support?
        if (!sleeper.bounds.overlaps(support.bounds)) continue;
        final double above =
            (sleeper.position.x - support.position.x) * gx + (sleeper.position.y - support.position.y) * gy;
        if (above >= 0) continue;

        Sleeping.set(sleeper, false);
        woken.add(sleeper);
      }
    }
  }

  /// Integrates the awake dynamic bodies, moves the kinematic ones, and looks after the forces.
  ///
  /// The force found on a body at the start of an update is the application's: it acts, with gravity, in every
  /// sub-step of that update and is then gone. A force that appears later (applied from a collision listener,
  /// which runs between two integrations) waits for the next update, where it is treated the same way.
  void _bodiesUpdate(
    List<Body> bodies,
    double deltaTime,
    double updateDelta,
    double timeScale,
    int subStep,
    int subSteps,
    int stamp,
  ) {
    final double gravityScale = gravity.scale;
    final bool hasGravity = !((gravity.x == 0 && gravity.y == 0) || gravityScale == 0);
    final double gx = gravity.x * gravityScale;
    final double gy = gravity.y * gravityScale;
    final bool isFirst = subStep == 0;
    final bool isOnly = subSteps == 1;
    final bool isLast = subStep == subSteps - 1;

    for (var i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      final int lastStamp = body.stepStamp;
      body.stepStamp = stamp;
      if (body.isBullet) (_bullets ??= <Body>[]).add(body);

      if (body.isStatic || body.isSleeping) {
        if (isFirst) {
          // Nothing accelerates these: whatever force they were given is dropped.
          body.force.x = 0;
          body.force.y = 0;
          body.torque = 0;
          if (!isOnly) {
            body.stepForce
              ..x = 0
              ..y = 0;
            body.stepTorque = 0;
          }
        }
        if (body.isStatic) _stepStatic(body, deltaTime, updateDelta, timeScale, isFirst);
        continue;
      }

      final Vector force = body.force;
      if (isOnly) {
        if (hasGravity) {
          final double weight = body.mass * body.gravityScale;
          force.y += weight * gy;
          force.x += weight * gx;
        }
        body.update(deltaTime, timeScale);
        force.x = 0;
        force.y = 0;
        body.torque = 0;
        continue;
      }

      final Vector held = body.stepForce;
      if (isFirst) {
        held
          ..x = force.x
          ..y = force.y;
        body.stepTorque = body.torque;
        if (hasGravity) {
          final double weight = body.mass * body.gravityScale;
          force.y += weight * gy;
          force.x += weight * gx;
        }
        body.update(deltaTime, timeScale);
        force.x = 0;
        force.y = 0;
        body.torque = 0;
      } else {
        if (lastStamp != stamp - 1) {
          // It was not there for the sub-step before this one (it has just been added): it carries no force.
          held
            ..x = 0
            ..y = 0;
          body.stepTorque = 0;
        }
        // What the listeners applied since waits its turn.
        final double laterX = force.x, laterY = force.y, laterTorque = body.torque;
        force.x = held.x;
        force.y = held.y;
        body.torque = body.stepTorque;
        if (hasGravity) {
          final double weight = body.mass * body.gravityScale;
          force.y += weight * gy;
          force.x += weight * gx;
        }
        body.update(deltaTime, timeScale);
        force.x = laterX;
        force.y = laterY;
        body.torque = laterTorque;
      }
      if (isLast) {
        held
          ..x = 0
          ..y = 0;
        body.stepTorque = 0;
      }
    }
  }

  /// Looks after a static body for one step: it is not integrated, but the velocity it may have (a conveyor
  /// belt, a platform moved by hand, a kinematic body) has to be right for the length of this step.
  void _stepStatic(Body body, double deltaTime, double updateDelta, double timeScale, bool isFirst) {
    final double scale = timeScale * body.timeScale;

    if (isFirst && (body.movedByHand || body.turnedByHand)) {
      // A move made by hand is the distance for this whole update, however long the update is.
      final double updateLength = updateDelta * scale;
      if (body.deltaTime != updateLength) {
        _rescaleStaticVelocity(body, updateLength, body.movedByHand, body.turnedByHand);
      }
    }

    // A kinematic body moves by its velocity; a frozen one has its velocity put aside.
    if (body.isKinematic || body.needsUpdate) body.update(deltaTime, timeScale);

    // Its velocity, if it has one, has to be expressed in the length of this step.
    final double stepLength = deltaTime * scale;
    if (body.deltaTime != stepLength) _rescaleStaticVelocity(body, stepLength, false, false);
  }

  /// Re-expresses the velocity of a static body for a step (or an update) of [length] milliseconds.
  ///
  /// A static body is never integrated, but the velocity given to it (a conveyor belt, a platform moved by hand) is
  /// what the bodies touching it feel, and the solver reads it as the distance to `positionPrev`: a distance per
  /// step. Left alone, a belt would carry its cargo four times as far per second at a quarter of the time scale, and
  /// twice as far with two sub-steps. `deltaTime` records which length the distance currently stands for.
  ///
  /// With [keepLinear] (or [keepAngular]) that part is declared to stand for the new length as it is.
  void _rescaleStaticVelocity(Body body, double length, bool keepLinear, bool keepAngular) {
    if (length <= 0) return;
    final double previous = body.deltaTime;
    body.deltaTime = length;
    if (previous <= 0) return;

    final double ratio = length / previous;
    if (!keepLinear) {
      final double offsetX = body.position.x - body.positionPrev.x;
      final double offsetY = body.position.y - body.positionPrev.y;
      if (offsetX != 0 || offsetY != 0) {
        body.positionPrev.x = body.position.x - offsetX * ratio;
        body.positionPrev.y = body.position.y - offsetY * ratio;
      }
    }
    if (!keepAngular) {
      final double turn = body.angle - body.anglePrev;
      if (turn != 0) body.anglePrev = body.angle - turn * ratio;
    }
  }

  /// Brings every body's reported velocity up to date with the solver's
  /// final result for this update.
  void _bodiesUpdateVelocities(List<Body> bodies, double updateDelta) {
    for (var i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      if (body.isStatic) {
        // A move made by hand lasted for this update: the body now stands still, unless it is moved again.
        if (body.movedByHand || body.turnedByHand) body.endHandMove();
        // Between updates the velocity of a static body stands for a whole update, however many sub-steps the
        // update was cut into.
        final double updateLength = updateDelta * body.timeScale;
        if (body.deltaTime != updateLength) _rescaleStaticVelocity(body, updateLength, false, false);
        if (body.position.x != body.positionPrev.x ||
            body.position.y != body.positionPrev.y ||
            body.angle != body.anglePrev) {
          // The solver left the raw per-step distance in here.
          body.updateVelocities();
        }
        continue;
      }
      if (body.isSleeping) continue;
      body.updateVelocities();

      // A body with a speed limit of its own keeps to it after a collision too.
      final double? limit = body.maxSpeed;
      if (limit != null && body.speed > limit) body.setSpeed(limit);

      if (body.dampingStamp == body.stepStamp) {
        // A damped constraint slowed the body in this step by moving its previous position. It does so going by
        // the velocity the body has in the middle of the step, which includes the pull that the constraint itself
        // takes back, so a body hanging quite still on a damped spring is left with a little "velocity" that the
        // spring removes again in every step. Damping never makes a body faster: where the velocity shows more
        // speed than the body moved with, the body's actual movement is reported instead.
        final Vector shift = body.dampingShift;
        final double perStep = body.deltaTime > 0 ? Common.baseDelta / body.deltaTime : 1;
        final double movedX = body.velocity.x + shift.x * perStep;
        final double movedY = body.velocity.y + shift.y * perStep;
        final double moved = movedX * movedX + movedY * movedY;
        if (moved < body.speed * body.speed) {
          body.velocity
            ..x = movedX
            ..y = movedY;
          body.speed = math.sqrt(moved);
        }
      }
    }
  }

  void _bodiesClearForces(List<Body> bodies) {
    for (var i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];

      // Reset force buffers.
      body.force.x = 0;
      body.force.y = 0;
      body.torque = 0;
    }
  }
}

/// Timing state of an [Engine].
class EngineTimingOptions {
  /// Scales the passage of time: 0 freezes the simulation, 0.5 is slow
  /// motion.
  ///
  /// Values above 1 make every step longer, which costs accuracy (fast
  /// bodies tunnel, stacks soften). To fast-forward, call `engine.update()`
  /// more than once per frame instead.
  double timeScale;

  /// Total simulated time in milliseconds.
  double timestamp;

  /// The (time-scaled) delta of the last update, in milliseconds.
  double lastDelta;

  /// Wall-clock duration of the last update in milliseconds, when measured
  /// by a `Runner`.
  double lastElapsed;

  /// Creates timing options.
  EngineTimingOptions({this.timeScale = 1, this.timestamp = 0, this.lastDelta = 0, this.lastElapsed = 0});

  /// Sets [timeScale].
  void updateTimeScale(double timeScale) {
    this.timeScale = timeScale;
  }
}

/// The gravity of an [Engine]: a direction ([x], [y]) and a [scale].
///
/// The acceleration applied to bodies is `direction * scale`, in world units
/// per millisecond squared.
class EngineGravityOptions extends Vector {
  /// Multiplier applied to the direction. Default `0.001`.
  double scale;

  /// Creates gravity. The default points down the screen.
  EngineGravityOptions({this.scale = 0.001, double x = 0, double y = 1}) : super(x, y);
}

/// Configuration for [Engine.create]. Every field is optional.
class EngineOptions {
  /// See [Engine.positionIterations]. Default 6.
  int? positionIterations;

  /// See [Engine.velocityIterations]. Default 4.
  int? velocityIterations;

  /// See [Engine.constraintIterations]. Default 2.
  int? constraintIterations;

  /// See [Engine.subSteps]. Default 1.
  int? subSteps;

  /// See [Engine.enableSleeping]. Default false.
  bool? enableSleeping;

  /// See [Engine.restingThreshold]. Default null: `Resolver.restingThresh` (4).
  double? restingThreshold;

  /// See [Engine.restingThresholdTangent]. Default null:
  /// `Resolver.restingThreshTangent` (6).
  double? restingThresholdTangent;

  /// A custom broadphase grid.
  Grid? grid;

  /// Alias of [grid].
  Grid? broadphase;

  /// See [Engine.gravity].
  EngineGravityOptions? gravity;

  /// See [Engine.timing].
  EngineTimingOptions? timing;

  /// A pre-built world to simulate.
  Composite? world;

  /// A pre-built pair set; rarely needed.
  Pairs? pairs;

  /// Creates engine options.
  EngineOptions({
    this.positionIterations,
    this.velocityIterations,
    this.constraintIterations,
    this.subSteps,
    this.enableSleeping,
    this.restingThreshold,
    this.restingThresholdTangent,
    this.grid,
    this.broadphase,
    this.gravity,
    this.timing,
    this.world,
    this.pairs,
  });
}
