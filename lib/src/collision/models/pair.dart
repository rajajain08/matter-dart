import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/contact.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';
import 'package:matter_dart/src/utils/common.dart';

/// Two bodies that are (or recently were) colliding, with their contacts and
/// combined material properties.
///
/// Pairs are what collision events deliver:
///
/// ```dart
/// engine.onCollisionStart((pairs) {
///   for (final pair in pairs) {
///     if (pair.involves(player)) {
///       final other = pair.other(player);
///       print('player touched ${other?.label}');
///     }
///   }
/// });
/// ```
class Pair {
  /// The latest narrow-phase result for the two bodies.
  Collision collision;

  /// The first body (or compound part); always the one with the lower id.
  final Body bodyA;

  /// The second body (or compound part).
  final Body bodyB;

  /// The compound body [bodyA] belongs to (or [bodyA] itself).
  ///
  /// Refreshed every time the pair collides, so it stays right when a body is
  /// welded into a compound body or released from one while it is touching.
  Body parentA;

  /// The compound body [bodyB] belongs to (or [bodyB] itself). See [parentA].
  Body parentB;

  /// Whether either body (or the compound body it is a part of) is a sensor.
  /// Sensor pairs raise events but are not physically resolved.
  bool get isSensor => _isSensor;
  set isSensor(bool value) {
    _isSensor = value;
    skipsSolver = value || !_isEnabled;
  }

  bool _isSensor;

  /// Solver bookkeeping: whether the solver leaves this pair alone, because
  /// it [isSensor] or is not [isEnabled].
  bool skipsSolver;

  /// Engine timestamp at which the pair was created.
  final double timeCreated;

  /// Engine timestamp at which the pair was last colliding.
  double timeUpdated;

  /// Sum of the two bodies' inverse masses.
  double inverseMass;

  /// Combined friction (the smaller of the two bodies' values).
  double friction;

  /// Combined static friction (the larger of the two bodies' values).
  double frictionStatic;

  /// Combined restitution (the larger of the two bodies' values).
  double restitution;

  /// Combined slop (the larger of the two bodies' values).
  double slop;

  /// Current penetration along the collision normal.
  double separation;

  /// Every contact seen for this pair, by [Contact.key].
  Map<int, Contact> contacts = {};

  /// The contacts that are touching this step.
  List<Contact> activeContacts = [];

  /// Whether the bodies are colliding this step.
  bool isActive = true;

  /// Solver bookkeeping: whether the pair was seen during this update.
  bool confirmedActive = true;

  /// Whether the contact is on hold because both bodies are at rest (asleep,
  /// or static and not moving), so that the engine no longer tests them.
  ///
  /// A suspended pair is not [isActive] and is not reported in
  /// `collisionActive`, but it has not ended either: no `collisionEnd` is
  /// fired when the bodies doze off, and no `collisionStart` when they wake
  /// up still touching.
  bool isSuspended = false;

  /// Whether the solver handles this contact. Set it to `false` in an
  /// [Engine.onBeforeSolve] listener to let the two bodies pass through each
  /// other in this step: the pair is still reported in the collision events,
  /// as a sensor pair is, but nothing is pushed apart and nothing bounces.
  ///
  /// It is `true` again at the next step, so a listener decides every step;
  /// use [disableUntilSeparated] to switch the contact off for as long as
  /// the bodies overlap.
  ///
  /// ```dart
  /// engine.onBeforeSolve((pairs) {
  ///   for (final pair in pairs) {
  ///     if (pair.involves(ghost)) pair.isEnabled = false;
  ///   }
  /// });
  /// ```
  bool get isEnabled => _isEnabled;
  set isEnabled(bool value) {
    _isEnabled = value;
    skipsSolver = _isSensor || !value;
  }

  bool _isEnabled = true;

  /// Whether [disableUntilSeparated] was called for the contact in progress.
  bool isDisabledUntilSeparated = false;

  /// Solver bookkeeping: the solver pass in which the pair last collided.
  int solverPass = 0;

  /// Sleeping bookkeeping: for how many steps in a row the awake body of the
  /// pair has pressed on the sleeping one harder than when the sleeper was
  /// first seen asleep ([restLoad]); -1 when that is not being watched.
  int pressSteps = -1;

  /// Sleeping bookkeeping: the load (total normal impulse per step) the
  /// contact carried when its sleeping body was first seen asleep.
  double restLoad = 0;

  /// The speed at which the two bodies were closing along the collision
  /// normal when this contact started, in world units per 1/60 s step
  /// whatever step length or sub-step count the engine runs at.
  ///
  /// It is what a game compares with a threshold to decide on damage, a
  /// sound or a particle burst:
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) {
  ///   for (final pair in pairs) {
  ///     if (pair.impactSpeed > 6) playCrash(volume: pair.impactSpeed / 20);
  ///   }
  /// });
  /// ```
  ///
  /// Measured at the contact point, so the spin of the bodies counts. It is
  /// set when the pair is reported in `collisionStart` and keeps that value
  /// afterwards (in `collisionActive` and `collisionEnd` it still tells how
  /// hard the contact began) until the bodies part and meet again. Never
  /// negative: 0 for bodies that were not approaching.
  double impactSpeed = 0;

  /// Creates a pair from [collision] at engine time [timeStamp].
  Pair(this.collision, double timeStamp)
    : bodyA = collision.bodyA,
      bodyB = collision.bodyB,
      parentA = collision.parentA ?? collision.bodyA.parent,
      parentB = collision.parentB ?? collision.bodyB.parent,
      key = keyOf(collision.bodyA, collision.bodyB),
      separation = 0.0,
      _isSensor = collision.bodyA.isSensor || collision.bodyB.isSensor,
      skipsSolver = collision.bodyA.isSensor || collision.bodyB.isSensor,
      timeCreated = timeStamp,
      timeUpdated = timeStamp,
      inverseMass = 0,
      friction = 0,
      frictionStatic = 0,
      restitution = 0,
      slop = 0 {
    collision.pair = this;
    _refreshMaterial();
  }

  /// Engine timestamp at which the pair was created. Same as [timeCreated].
  double get timeStamp => timeCreated;

  /// Misspelt alias of [separation].
  @Deprecated('Use separation')
  double get sepration => separation;

  void _refreshMaterial() {
    // The parents are read again every time: a body can join or leave a compound body while it is touching.
    final Body parentA = this.parentA = collision.parentA ?? bodyA.parent;
    final Body parentB = this.parentB = collision.parentB ?? bodyB.parent;
    inverseMass = parentA.inverseMass + parentB.inverseMass;
    friction = math.min(parentA.friction, parentB.friction);
    frictionStatic = math.max(parentA.frictionStatic, parentB.frictionStatic);
    restitution = math.max(parentA.restitution, parentB.restitution);
    slop = math.max(parentA.slop, parentB.slop);
    // A compound body is a sensor when it says so itself, or part by part.
    final bool sensor = _isSensor = bodyA.isSensor || bodyB.isSensor || parentA.isSensor || parentB.isSensor;
    skipsSolver = sensor || !_isEnabled;
  }

  /// Switches the contact off until the two bodies no longer touch: they
  /// pass through each other, and collide normally the next time they meet.
  /// The pair is still reported in the collision events meanwhile.
  ///
  /// Call it from an [Engine.onBeforeSolve] or `collisionStart` listener.
  /// This is what a one-way platform ([Body.isOneWay]) does to a body that
  /// comes up through it.
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) {
  ///   for (final pair in pairs) {
  ///     if (pair.involves(player) && pair.other(player)!.label == 'curtain') pair.disableUntilSeparated();
  ///   }
  /// });
  /// ```
  void disableUntilSeparated() {
    isEnabled = false;
    isDisabledUntilSeparated = true;
  }

  /// Called when the pair is about to be reported in `collisionStart`:
  /// records [impactSpeed] and resets the per-contact bookkeeping.
  void startContact() {
    pressSteps = -1;
    isEnabled = true;
    isDisabledUntilSeparated = false;

    final Vector? normal = collision.normal;
    if (normal == null) {
      impactSpeed = 0;
      return;
    }
    // The mean contact point.
    final List<Contact> contacts = activeContacts;
    double pointX = 0, pointY = 0;
    for (int i = 0; i < contacts.length; i++) {
      pointX += contacts[i].vertex.x;
      pointY += contacts[i].vertex.y;
    }
    if (contacts.isNotEmpty) {
      pointX /= contacts.length;
      pointY /= contacts.length;
    }

    // Each body's velocity at that point, per 1/60 s: the distance it covered in its last step, scaled.
    final Body a = parentA, b = parentB;
    final double scaleA = a.deltaTime > 0 ? Common.baseDelta / a.deltaTime : 1;
    final double scaleB = b.deltaTime > 0 ? Common.baseDelta / b.deltaTime : 1;
    final double spinA = a.angle - a.anglePrev, spinB = b.angle - b.anglePrev;
    final double velocityAX = ((a.position.x - a.positionPrev.x) - (pointY - a.position.y) * spinA) * scaleA;
    final double velocityAY = ((a.position.y - a.positionPrev.y) + (pointX - a.position.x) * spinA) * scaleA;
    final double velocityBX = ((b.position.x - b.positionPrev.x) - (pointY - b.position.y) * spinB) * scaleB;
    final double velocityBY = ((b.position.y - b.positionPrev.y) + (pointX - b.position.x) * spinB) * scaleB;

    // The normal points from bodyB towards bodyA: they close when A moves against it relative to B.
    final double closing = -((velocityAX - velocityBX) * normal.x + (velocityAY - velocityBY) * normal.y);
    impactSpeed = closing > 0 ? closing : 0;
  }

  /// Marks the pair as colliding or no longer colliding.
  void setActive(bool isActive, double timeStamp) {
    if (isActive) {
      this.isActive = true;
      timeUpdated = timeStamp;
    } else {
      this.isActive = false;
      activeContacts.clear();
      collision.carriedLoad = false;
    }
  }

  /// Refreshes the pair from a new narrow-phase result.
  void update(Collision updatedCollision, double timestamp) {
    collision = updatedCollision;
    if (!identical(updatedCollision.pair, this)) updatedCollision.pair = this;
    // A contact switched off for one step is on again, unless it was switched off until the bodies part.
    if (!_isEnabled && !isDisabledUntilSeparated) _isEnabled = true;
    _refreshMaterial();
    activeContacts.clear();

    if (collision.collided) {
      final List<Vector> supports = updatedCollision.supports;
      for (var i = 0; i < supports.length; i++) {
        final Vertex support = supports[i] as Vertex;
        final int contactKey = Contact.keyOf(support);
        Contact? contact = contacts[contactKey];

        if (contact != null) {
          // Keep the cached impulses but track the current contact point.
          contact.vertex = support;
        } else {
          contact = contacts[contactKey] = Contact(support);
        }
        activeContacts.add(contact);
      }

      separation = collision.depth ?? 0;
      setActive(true, timestamp);
    } else {
      if (isActive == true) setActive(false, timestamp);
    }
  }

  /// The unit collision normal pointing towards [body]: the direction in
  /// which the other body pushes it.
  ///
  /// [body] may be either body of the pair, a compound part or its parent.
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) {
  ///   for (final pair in pairs.where((pair) => pair.involves(player))) {
  ///     // In screen coordinates y points down: pushed upwards means standing on something.
  ///     if (pair.normalFor(player).y < -0.7) canJump = true;
  ///   }
  /// });
  /// ```
  ///
  /// Throws an [ArgumentError] if [body] is not part of this pair.
  Vector normalFor(Body body) {
    // The collision normal points from bodyB towards bodyA.
    final Vector normal = collision.normal ?? Vector(0, 0);
    if (identical(bodyA, body) || identical(parentA, body)) return Vector(normal.x, normal.y);
    if (identical(bodyB, body) || identical(parentB, body)) return Vector(-normal.x, -normal.y);
    throw ArgumentError.value(body, 'body', 'Not one of the bodies of this pair');
  }

  /// Where the two bodies touch, in world space: the mean of the contact
  /// points. Use it to place a spark, a dust puff or a decal.
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) {
  ///   for (final pair in pairs) {
  ///     if (pair.impactSpeed > 4) spawnSparks(pair.contactPoint!);
  ///   }
  /// });
  /// ```
  ///
  /// After the contact has ended it is where the bodies last touched. Null
  /// only for a pair that never had a contact point.
  Vector? get contactPoint {
    final List<Vector> points = collision.supports;
    if (points.isEmpty) return null;
    double x = 0, y = 0;
    for (int i = 0; i < points.length; i++) {
      x += points[i].x;
      y += points[i].y;
    }
    return Vector(x / points.length, y / points.length);
  }

  /// Whether [body] is one of the two bodies (or the parent of one of the
  /// two parts) in this pair.
  bool involves(Body body) {
    return identical(bodyA, body) || identical(bodyB, body) || identical(parentA, body) || identical(parentB, body);
  }

  /// Returns the body on the other side of the pair from [body], or null if
  /// [body] is not part of this pair.
  ///
  /// For compound bodies the parent body is returned.
  Body? other(Body body) {
    if (identical(bodyA, body) || identical(parentA, body)) return parentB;
    if (identical(bodyB, body) || identical(parentB, body)) return parentA;
    return null;
  }

  /// Integer key identifying this pair of bodies in `Pairs.table`.
  ///
  /// Fixed when the pair is created: it does not follow a later change of the
  /// bodies' ids (`Composite.rebase`), so the pair can always be found, and
  /// removed, under the key it was stored with.
  final int key;

  /// A string identifying this pair of bodies, e.g. `"A3B7"`.
  String get id => getPairId(bodyA, bodyB);

  /// Returns the integer key for the pair made of [bodyA] and [bodyB],
  /// independent of argument order.
  static int keyOf(Body bodyA, Body bodyB) {
    final int a = bodyA.id;
    final int b = bodyB.id;
    return a < b ? a * idSpan + b : b * idSpan + a;
  }

  /// How many distinct body ids a pair key can tell apart: about 4 billion
  /// natively, and 67 million on the web, where integers are doubles and a
  /// key must stay below 2^53. Ids are handed out consecutively.
  static const int idSpan = identical(0, 0.0) ? 0x4000000 : 0x100000000;

  /// Returns the string id for the pair made of [bodyA] and [bodyB],
  /// independent of argument order.
  static String getPairId(Body bodyA, Body bodyB) {
    return (bodyA.id < bodyB.id) ? 'A${bodyA.id}B${bodyB.id}' : 'A${bodyB.id}B${bodyA.id}';
  }
}
