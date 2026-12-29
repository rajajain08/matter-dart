import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/collision/models/contact.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/utils/common.dart';

/// Puts resting bodies to sleep and wakes them again, so piles that have
/// settled stop costing CPU. Mirrors `Matter.Sleeping`.
///
/// Turn it on with `Engine.create(EngineOptions(enableSleeping: true))`.
/// A sleeping body is skipped by integration and collision detection, and
/// nothing moves it, until one of these wakes it:
///
/// - a body hits it or brushes past it faster than about 0.4 units per step;
/// - something that is being driven (by a force, a torque or a constraint,
///   directly or through the bodies it pushes) keeps pressing on it harder
///   than when it fell asleep: a vehicle pushing a crate;
/// - a static body that is moving touches it or carries it (a kinematic
///   body, a static body moved by hand, a conveyor belt);
/// - what it rested on or leaned against moves out of reach or leaves the
///   world;
/// - a constraint attached to it pulls on it;
/// - the application moves it, changes its velocity, applies a force or an
///   impulse to it, or changes the engine's gravity;
/// - `Sleeping.set(body, false)`.
///
/// ```dart
/// Sleeping.set(body, false); // wake a body up by hand
/// ```
///
/// A body falls asleep after `Body.sleepThreshold` updates in a row (60 by
/// default) during which it hardly moved (its motion stayed below
/// [motionSleepThreshold]) and was not gaining speed. Static, kinematic and
/// frozen bodies never do, and neither does a body held by a constraint that is
/// under tension, because the constraint moves it a little every step.
/// `Sleeping.set(body, true)` puts a body to sleep at once, whether or not
/// the engine has sleeping enabled; it stays asleep until one of the events
/// above (with sleeping disabled: only the last four).
abstract final class Sleeping {
  /// How little a body has to move to count as calm: its motion, the square
  /// of its speed plus the square of its angular speed (in world units and
  /// radians per 1/60 s step, smoothed over a few updates), has to stay below
  /// this for `Body.sleepThreshold` updates in a row before it falls asleep.
  /// Default 0.08, as in Matter.js: a speed of about 0.28 units per step, 17
  /// units per second.
  ///
  /// That is generous: something creeping along slower than that dozes off
  /// after a second, which is what stops a box sliding slowly down a slope.
  /// Lower it for a game in which slow movement matters (a tower that sags
  /// before it falls):
  ///
  /// ```dart
  /// Sleeping.motionSleepThreshold = 0.005; // calm below 0.07 units per step
  /// ```
  ///
  /// The value applies to every engine. A body that is still gaining speed
  /// is never calm, whatever the threshold.
  static double motionSleepThreshold = 0.08;

  /// How much a body has to move to wake a sleeping body it touches: its
  /// motion (see [motionSleepThreshold]) has to exceed this. Default 0.18, as
  /// in Matter.js: a speed of about 0.42 units per step.
  ///
  /// Keep it above [motionSleepThreshold], or bodies that have just calmed
  /// down keep waking their neighbours.
  ///
  /// ```dart
  /// Sleeping.motionWakeThreshold = 0.05; // a light touch wakes
  /// ```
  static double motionWakeThreshold = 0.18;

  static const double _minBias = 0.9;

  // A body is speeding up when its motion has grown by more than this factor per update, ...
  static const double _risingFactor = 1.02;

  // ... for this many updates in a row, ...
  static const int _risingUpdates = 16;

  // ... not counting motion too small to tell from rounding.
  static const double _risingFloor = 1e-7;

  // A sleeper is woken by a steady push when the push would accelerate it by more than this many world units per
  // 1/60 s step, every step, if it were awake (gravity is 0.28 with the default settings), ...
  static const double _pressWakeThreshold = 0.02;

  // ... for this many steps in a row.
  static const int _pressWakeSteps = 5;

  /// Puts bodies to sleep or wakes them up depending on their motion.
  static void update(List<Body> bodies, double timescale) {
    final double timeFactor = timescale * timescale * timescale;

    // Update bodies sleeping status.
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];

      // Static bodies never move, so there is nothing to put to sleep. A frozen body is not asleep either: it takes
      // up its movement again when its time scale is raised.
      if (body.isStatic || body.isFrozen) continue;

      final double motion = body.speed * body.speed + body.angularSpeed * body.angularSpeed;

      // Wake up bodies if they have a force applied.
      if (body.force.x != 0 || body.force.y != 0) {
        body.isDriven = true;
        Sleeping.set(body, false);
        continue;
      }
      // Is something other than gravity and contacts moving it: a torque, or a constraint that is pulling?
      final BodyConstraintImpulse pull = body.constraintImpulse;
      body.isDriven = body.torque != 0 || pull.x != 0 || pull.y != 0 || pull.angle != 0;

      final double minMotion = math.min(body.motion, motion);
      final double maxMotion = math.max(body.motion, motion);

      // Biased average motion estimation between frames.
      body.motion = Sleeping._minBias * minMotion + (1 - Sleeping._minBias) * maxMotion;

      // Is it gaining speed, update after update? Then it is on its way somewhere (tipping over, starting to
      // slide), however slow it still is, and must not doze off half way. (Matter.js lets it.)
      if (motion > body.motionPrev * Sleeping._risingFactor && motion > Sleeping._risingFloor) {
        body.motionRising += 1;
      } else {
        body.motionRising = 0;
      }
      body.motionPrev = motion;

      if (body.sleepThreshold > 0 && body.motion < Sleeping.motionSleepThreshold * timeFactor) {
        if (body.motionRising >= Sleeping._risingUpdates) {
          body.sleepCounter = 0;
        } else {
          body.sleepCounter += 1;
          if (body.sleepCounter >= body.sleepThreshold) {
            Sleeping.set(body, true);
          }
        }
      } else if (body.sleepCounter > 0) {
        body.sleepCounter -= 1;
      }
    }
  }

  /// Given the engine's pairs, wakes the sleeping bodies that have to react
  /// to what an awake body is doing to them.
  ///
  /// For the pairs that collide this step, a sleeper wakes when the other
  /// body is moving faster than the wake threshold, when the other body is a
  /// static body on the move (kinematic, moved by hand, or a conveyor belt),
  /// or when the other body has pressed on it for several steps harder than
  /// it did when the sleeper was first seen asleep.
  ///
  /// For the pairs that are on hold (`Pair.isSuspended`), a sleeper wakes
  /// when the body it was touching moves again within reach, or has moved
  /// out of reach: it may have been the sleeper's support.
  ///
  /// [gravity] is the direction things fall in, if any (the engine passes its
  /// own). With it, a body that lay on top of a sleeper is not taken for its
  /// support, and the weight of a body resting on a sleeper is not taken for
  /// a push.
  static void afterCollisions(List<Pair> pairs, double timescale, [Vector? gravity]) {
    final double timeFactor = timescale * timescale * timescale;
    final double wakeMotion = Sleeping.motionWakeThreshold * timeFactor;

    // The unit vector pointing down, or zero without gravity.
    double downX = 0, downY = 0;
    if (gravity != null) {
      final double length = math.sqrt(gravity.x * gravity.x + gravity.y * gravity.y);
      if (length > 0) {
        downX = gravity.x / length;
        downY = gravity.y / length;
      }
    }

    // Wake up bodies involved in collisions.
    for (int index = 0; index < pairs.length; index++) {
      final Pair pair = pairs[index];
      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;

      if (!pair.isActive) {
        // A contact on hold: one of the bodies sleeps, so it is frozen in place, while the other, if it is awake,
        // sags by a step of gravity before contacts are looked for. The two then no longer overlap although nothing
        // has come apart, and the contact itself cannot be relied on to say whether the sleeper is still supported.
        if (!pair.isSuspended) continue;
        final bool sleepsA = bodyA.isSleeping;
        if (sleepsA == bodyB.isSleeping) continue;
        final Body sleeper = sleepsA ? bodyA : bodyB;
        final Body mover = sleepsA ? bodyB : bodyA;
        // (A static body on the move is tested by the detector: its pairs are active, or have ended.)
        if (mover.isStatic) continue;

        final Bounds resting = sleeper.bounds, moving = mover.bounds;
        if (mover.motion > wakeMotion && resting.overlaps(moving)) {
          // On the move again and still within reach.
          _wakeInStep(sleeper);
          continue;
        }

        // Out of reach: further away than a body lying still could have sagged. Its speed here is the distance it
        // covered in this step, which for a body at rest is that sag.
        final double gapX = math.max(moving.min.x - resting.max.x, resting.min.x - moving.max.x);
        final double gapY = math.max(moving.min.y - resting.max.y, resting.min.y - moving.max.y);
        if (math.max(gapX, gapY) > 2 * mover.speed + pair.slop) {
          // It only matters if the body that left may have held the sleeper up or in place: one that lay on top
          // of it (it pressed the sleeper mostly downwards) did not.
          final Vector? normal = pair.collision.normal;
          final double pressedDown = normal == null ? 0 : (sleepsA ? 1 : -1) * (normal.x * downX + normal.y * downY);
          if (pressedDown <= 0.5) _wakeInStep(sleeper);
        }
        continue;
      }

      if (bodyA.isStatic || bodyB.isStatic) {
        // A static body at rest wakes nothing. One on the move takes along, or pushes, the sleeper it touches.
        final Body fixed = bodyA.isStatic ? bodyA : bodyB;
        final Body other = bodyA.isStatic ? bodyB : bodyA;
        if (other.isSleeping && !other.isStatic && fixed.isMoving) _wakeInStep(other);
        continue;
      }

      final bool sleepsA = bodyA.isSleeping, sleepsB = bodyB.isSleeping;
      if (sleepsA == sleepsB) {
        // Both awake (or, for a pair made by hand, both asleep): nothing to wake, nothing to watch.
        if (pair.pressSteps >= 0) pair.pressSteps = -1;
        // What is pushed by a driven body pushes in its turn: a crate between a vehicle and the next crate.
        if (bodyA.isDriven != bodyB.isDriven && !pair.skipsSolver) {
          bodyA.isDriven = true;
          bodyB.isDriven = true;
        }
        continue;
      }

      final Body sleepingBody = sleepsA ? bodyA : bodyB;
      final Body movingBody = sleepsA ? bodyB : bodyA;

      if (movingBody.motion > wakeMotion) {
        _wakeInStep(sleepingBody);
        continue;
      }

      // A steady push. The awake body may be standing still (it is blocked by the sleeper, which nothing can move)
      // and yet be driven into it by a force, a motor or a constraint, directly or through the bodies between. What
      // tells that apart from a body that just lies against the sleeper is, first, that something is driving it (in
      // a pile that settles under its own weight nothing is), and then the load on the contact: it is larger than
      // it was when the sleeper dozed off. Should the sleeper not move once it is awake, it falls asleep again with
      // the new load as its measure, so it is not woken over and over.
      if (!movingBody.isDriven || pair.skipsSolver) {
        if (pair.pressSteps >= 0) pair.pressSteps = -1;
        continue;
      }
      final List<Contact> contacts = pair.activeContacts;
      double load = 0;
      for (int i = 0; i < contacts.length; i++) {
        load -= contacts[i].normalImpulse;
      }
      if (pair.pressSteps < 0) {
        pair
          ..restLoad = load
          ..pressSteps = 0;
        continue;
      }
      // Weight does not count: a body resting on a sleeper presses it downwards, onto whatever the sleeper itself
      // rests on. Only the part of the load that pushes sideways or upwards does.
      double extra = load - pair.restLoad;
      if (extra > 0 && (downX != 0 || downY != 0)) {
        final Vector normal = pair.collision.normal!;
        final double pressedDown = (sleepsA ? 1 : -1) * (normal.x * downX + normal.y * downY);
        if (pressedDown > 0) extra *= math.sqrt(pressedDown < 1 ? 1 - pressedDown * pressedDown : 0);
      }
      // The load is an impulse per step, and that of a steady force goes with the square of the step length.
      final double stepRatio = movingBody.deltaTime / Common.baseDelta;
      if (extra * sleepingBody.inverseMass > Sleeping._pressWakeThreshold * stepRatio * stepRatio) {
        pair.pressSteps += 1;
        if (pair.pressSteps >= Sleeping._pressWakeSteps) {
          pair.pressSteps = -1;
          _wakeInStep(sleepingBody);
        }
      } else {
        pair.pressSteps = 0;
      }
    }
  }

  /// Wakes [body] in the middle of a step, after contacts were looked for. Its contacts with static bodies were not
  /// looked for in this step (they are on hold), so the solver pushes it out of the body that woke it with nothing
  /// to hold it on the other side. The flag tells the solver to keep a circle in front of the faces it slept on.
  static void _wakeInStep(Body body) {
    Sleeping.set(body, false);
    body.wokeInStep = true;
  }

  /// Wakes sleeping bodies that have just lost a contact.
  ///
  /// [endedPairs] are the pairs whose contact ended this step. A sleeper
  /// whose static support has moved away (a lift going down, a platform
  /// pulled out from under it) wakes up, and so does one whose neighbour
  /// moved away fast.
  ///
  /// A contact between a sleeper and an awake dynamic body is normally not
  /// among them: the engine puts it on hold instead (`Pair.isSuspended`)
  /// and [afterCollisions] watches it.
  static void afterSeparations(List<Pair> endedPairs, double timescale) {
    final double timeFactor = timescale * timescale * timescale;

    for (int index = 0; index < endedPairs.length; index++) {
      final Pair pair = endedPairs[index];
      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;

      if (bodyA.isStatic || bodyB.isStatic) {
        final Body fixed = bodyA.isStatic ? bodyA : bodyB;
        final Body other = bodyA.isStatic ? bodyB : bodyA;
        if (other.isSleeping && !other.isStatic && fixed.isMoving) Sleeping.set(other, false);
        continue;
      }
      if (bodyA.isSleeping == bodyB.isSleeping) continue;

      final Body sleeper = bodyA.isSleeping ? bodyA : bodyB;
      final Body mover = bodyA.isSleeping ? bodyB : bodyA;

      // The mover's speed is per (sub-)step here: express it per 1/60 s.
      final double perStep = mover.deltaTime > 0 ? Common.baseDelta / mover.deltaTime : 1;
      final double motion = (mover.speed * mover.speed + mover.angularSpeed * mover.angularSpeed) * perStep * perStep;
      if (motion > Sleeping.motionWakeThreshold * timeFactor) Sleeping.set(sleeper, false);
    }
  }

  /// Puts [body] to sleep, or wakes it up.
  ///
  /// A body put to sleep stops where it is (its velocity is cleared) and is
  /// then left alone by the engine until something wakes it: see the list at
  /// the top of this class. The engine reports the change through its
  /// `sleepStart` and `sleepEnd` events at the end of the next update.
  static void set(Body body, bool isSleeping) {
    if (isSleeping) {
      body.isSleeping = true;
      body.sleepCounter = body.sleepThreshold;

      body.positionImpulse.x = 0;
      body.positionImpulse.y = 0;

      body.positionPrev.x = body.position.x;
      body.positionPrev.y = body.position.y;

      body.anglePrev = body.angle;
      body.speed = 0;
      body.angularSpeed = 0;
      body.motion = 0;
    } else {
      body.isSleeping = false;
      body.sleepCounter = 0;
    }
  }
}
