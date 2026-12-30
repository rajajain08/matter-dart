import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/contact.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// The collision solver: pushes overlapping bodies apart (position pass) and
/// applies bounce and friction impulses (velocity pass).
///
/// The engine calls these in order every step; you only need them when
/// building a custom step loop.
abstract final class Resolver {
  /// The square of the closing speed, in world units per 1/60 s step, below
  /// which a contact counts as resting. Default 4, as in Matter.js
  /// (`Resolver._restingThresh`).
  ///
  /// Two bodies that meet slower than `sqrt(restingThresh)` (2 units per
  /// step, 120 per second) are held together like a body lying on the floor:
  /// the solver removes their closing speed and their `restitution` does not
  /// apply, which is what lets a pile of bouncy bodies settle instead of
  /// jittering for ever. Faster impacts bounce with the full restitution.
  ///
  /// A top-down or zero-gravity game in which slow pucks must still bounce
  /// off the rails lowers it:
  ///
  /// ```dart
  /// final engine = Engine.create(EngineOptions(restingThreshold: 0.01)); // bounce down to 0.1 units per step
  /// ```
  ///
  /// This is the default for every engine that has no `restingThreshold` of
  /// its own. With gravity, a low threshold makes resting stacks of bouncy
  /// bodies restless.
  static double restingThresh = 4;

  /// The square of the sliding speed, in world units per 1/60 s step, below
  /// which the friction of a polygon contact is solved as resting (sticking)
  /// friction. Default 6, as in Matter.js (`Resolver._restingThreshTangent`).
  ///
  /// The default for every engine that has no `restingThresholdTangent` of
  /// its own:
  ///
  /// ```dart
  /// final engine = Engine.create(EngineOptions(restingThresholdTangent: 1));
  /// ```
  static double restingThreshTangent = 6;
  static const double _positionDampen = 0.9;
  static const double _positionWarming = 0.8;
  static const double _frictionNormalMultiplier = 5;

  // Identifies the solver pass the bodies' `pinSum` belongs to.
  static int _pass = 0;

  /// Prepare pairs for position solving.
  static void preSolvePosition(List<Pair> pairs) {
    final int pass = ++Resolver._pass;

    for (int index = 0; index < pairs.length; index++) {
      final Pair pair = pairs[index];
      final Body bodyA, bodyB;

      if (pair.isActive) {
        bodyA = pair.parentA;
        bodyB = pair.parentB;
        final int activeCount = pair.activeContacts.length;
        bodyA.totalContacts += activeCount;
        bodyB.totalContacts += activeCount;
        pair.solverPass = pass;
      } else if (pass - pair.solverPass > 2) {
        continue;
      } else {
        bodyA = pair.parentA;
        bodyB = pair.parentB;
      }

      // Note from which sides a body is held by bodies that cannot give way (see preSolveVelocity). A contact of
      // the last two steps still counts: a body knocked to and fro in a closing gap touches the two sides in turn.
      final bool fixedA = bodyA.isStatic || bodyA.isSleeping;
      if (fixedA != (bodyB.isStatic || bodyB.isSleeping) && !pair.skipsSolver) {
        final Body free = fixedA ? bodyB : bodyA;
        final Vector normal = pair.collision.normal!;
        // The normal points from bodyB towards bodyA: that is the way bodyA is pushed.
        final double sign = fixedA ? -1 : 1;
        if (free.pinStamp != pass) {
          free
            ..pinStamp = pass
            ..pinCount = 0;
          free.pinSum
            ..x = 0
            ..y = 0;
        }
        free.pinCount += 1;
        free.pinSum
          ..x += normal.x * sign
          ..y += normal.y * sign;
      }
    }
  }

  /// Find a solution for pair positions.
  ///
  /// [timescale] is the engine's time scale (`engine.timing.timeScale`).
  static void solvePosition(List<Pair> pairs, double timescale) {
    final int pairsLength = pairs.length;

    // Find impulses required to resolve penetration.
    for (int index = 0; index < pairsLength; index++) {
      final Pair pair = pairs[index];
      if (!pair.isActive || pair.skipsSolver) continue;

      final Collision collision = pair.collision;
      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;
      final Vector normal = collision.normal!;
      final Vector penetration = collision.penetration!;

      // Get current separation between body edges involved in collision.
      pair.separation =
          normal.x * (bodyB.positionImpulse.x + penetration.x - bodyA.positionImpulse.x) +
          normal.y * (bodyB.positionImpulse.y + penetration.y - bodyA.positionImpulse.y);
    }

    for (int index = 0; index < pairsLength; index++) {
      final Pair pair = pairs[index];
      if (!pair.isActive || pair.skipsSolver) continue;

      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;
      final Vector normal = pair.collision.normal!;
      double positionImpulse = (pair.separation - pair.slop) * timescale;

      if (bodyA.isStatic || bodyB.isStatic) {
        positionImpulse *= 2;
      }

      if (!(bodyA.isStatic || bodyA.isSleeping)) {
        final double contactShare = Resolver._positionDampen / bodyA.totalContacts;
        bodyA.positionImpulse.x += normal.x * positionImpulse * contactShare;
        bodyA.positionImpulse.y += normal.y * positionImpulse * contactShare;
      }

      if (!(bodyB.isStatic || bodyB.isSleeping)) {
        final double contactShare = Resolver._positionDampen / bodyB.totalContacts;
        bodyB.positionImpulse.x -= normal.x * positionImpulse * contactShare;
        bodyB.positionImpulse.y -= normal.y * positionImpulse * contactShare;
      }
    }
  }

  /// Apply position resolution.
  static void postSolvePosition(List<Body> bodies) {
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      final Vector positionImpulse = body.positionImpulse;
      double impulseX = positionImpulse.x;
      double impulseY = positionImpulse.y;

      // Reset contact count.
      body.totalContacts = 0;

      if (body.wasShoved) body.wasShoved = false;

      // The faces of static bodies this circle lies on (see Circle.circlePolygon). A body that a contact woke in
      // this step was asleep when contacts were looked for, so those with static bodies were left out: it still
      // lies on the faces it fell asleep on.
      Collision? held = body.heldCollision;
      Collision? held2 = body.heldCollision2;
      if (held != null) {
        body
          ..heldCollision = null
          ..heldCollision2 = null
          ..restCollision = held
          ..restCollision2 = held2;
      } else if (body.restCollision != null) {
        if (body.wokeInStep) {
          held = body.restCollision;
          held2 = body.restCollision2;
        } else if (!body.isSleeping) {
          body
            ..restCollision = null
            ..restCollision2 = null;
        }
      }
      if (body.wokeInStep) body.wokeInStep = false;

      if (impulseX != 0 || impulseY != 0) {
        if (body.inverseMass == 0 || body.isFrozen) {
          // A frozen body, or one without a usable mass, stays where it is: the other body gives way. (Static
          // bodies never get here: nothing is added to their position impulse.)
          positionImpulse.x = 0;
          positionImpulse.y = 0;
          continue;
        }
        // A circle is never pushed further in one step than its radius less a unit. Pushed out of several bodies
        // at once (one that wakes among sleepers in a deep pile is), it could otherwise be thrown, centre first,
        // into a wall it was not even touching when contacts were looked for.
        final double? radius = body.circleRadius;
        if (radius != null) {
          final double limit = radius < 2 ? radius / 2 : radius - 1;
          final double lengthSq = impulseX * impulseX + impulseY * impulseY;
          if (lengthSq > limit * limit) {
            final double scale = limit / math.sqrt(lengthSq);
            impulseX *= scale;
            impulseY *= scale;
            positionImpulse.x = impulseX;
            positionImpulse.y = impulseY;
          }
        }

        final Vector velocity = body.velocity;
        body
          ..wasShoved = true
          ..preShoveX = body.position.x
          ..preShoveY = body.position.y;

        // Update body geometry.
        for (int j = 0; j < body.parts.length; j++) {
          final Body part = body.parts[j];
          Vertices.translate(part.vertices, positionImpulse);
          part.position.x += impulseX;
          part.position.y += impulseY;
          part.updateBounds(velocity);
        }

        // Move the body without changing velocity.
        body.positionPrev.x += impulseX;
        body.positionPrev.y += impulseY;

        if (impulseX * velocity.x + impulseY * velocity.y < 0) {
          // Reset cached impulse if the body has velocity along it.
          positionImpulse.x = 0;
          positionImpulse.y = 0;
        } else {
          // Warm the next iteration.
          positionImpulse.x *= Resolver._positionWarming;
          positionImpulse.y *= Resolver._positionWarming;
        }
      }

      if (held != null) {
        _putBackInFront(body, held);
        if (held2 != null) {
          _putBackInFront(body, held2);
          if (_heightInFront(held) < -1e-9) {
            // It cannot be in front of both: one of the two faces is buried in the other body (the foot of a wall
            // that stands on a floor), and the circle got "onto" it from inside. The face it really lay on counts.
            final Collision buried = (held.faceFront && !held2.faceFront) ? held2 : held;
            final Collision real = identical(buried, held) ? held2 : held;
            _putBackInFront(body, real);
            _leaveByAnotherFace(body, buried, real);
          }
        }
      }
    }
  }

  /// How far the centre of the circle of [held] is in front of the face on record, or infinity without one.
  static double _heightInFront(Collision held) {
    final Vertex? start = held.faceStart, end = held.faceEnd;
    if (start == null || end == null) return double.infinity;
    final Body circle = held.bodyA.circleRadius != null ? held.bodyA : held.bodyB;
    final double faceX = end.x - start.x, faceY = end.y - start.y;
    final double faceLength = math.sqrt(faceX * faceX + faceY * faceY);
    if (faceLength < 1e-9) return double.infinity;
    return ((circle.position.x - start.x) * faceY - (circle.position.y - start.y) * faceX) / faceLength;
  }

  /// The face on record in [buried] turned out to lead into another static body (see [postSolvePosition]). If the
  /// circle's centre is inside the polygon of [buried], this picks the nearest other face of it whose front is
  /// also in front of the face of [real], records that one and puts the circle in front of it.
  static void _leaveByAnotherFace(Body body, Collision buried, Collision real) {
    final Vertex? wrongStart = buried.faceStart;
    final Body? polygon = wrongStart?.body;
    buried
      ..faceStart = null
      ..faceEnd = null
      ..faceFront = false;
    if (polygon == null) return;
    final Vertex? realStart = real.faceStart, realEnd = real.faceEnd;
    if (realStart == null || realEnd == null) return;
    final Body circle = buried.bodyA.circleRadius != null ? buried.bodyA : buried.bodyB;
    final double? radius = circle.circleRadius;
    if (radius == null) return;
    final double wanted = radius < 2 ? radius / 2 : 1;
    final double cx = circle.position.x, cy = circle.position.y;
    final double realX = realEnd.x - realStart.x, realY = realEnd.y - realStart.y;
    final double realLength = math.sqrt(realX * realX + realY * realY);
    if (realLength < 1e-9) return;

    final List<Vertex> vertices = polygon.vertices;
    Vertex? bestStart, bestEnd;
    double bestDepth = double.infinity;
    Vertex a = vertices[vertices.length - 1];
    for (int i = 0; i < vertices.length; i++) {
      final Vertex b = vertices[i];
      final double edgeX = b.x - a.x, edgeY = b.y - a.y;
      final double edgeLength = math.sqrt(edgeX * edgeX + edgeY * edgeY);
      if (edgeLength >= 1e-9) {
        final double normalX = edgeY / edgeLength, normalY = -edgeX / edgeLength;
        final double height = (cx - a.x) * normalX + (cy - a.y) * normalY;
        // Outside this face: the centre is not inside the polygon, and there is nothing to leave.
        if (height > 0) return;
        if (!identical(a, wrongStart) && -height < bestDepth) {
          // Where it would come out, and whether that is in front of the face it really lies on.
          final double outX = cx + normalX * (wanted - height), outY = cy + normalY * (wanted - height);
          if (((outX - realStart.x) * realY - (outY - realStart.y) * realX) / realLength >= 0) {
            bestDepth = -height;
            bestStart = a;
            bestEnd = b;
          }
        }
      }
      a = b;
    }
    if (bestStart == null) return;
    buried
      ..faceStart = bestStart
      ..faceEnd = bestEnd;
    _putBackInFront(body, buried);
  }

  /// Moves a circle whose centre was found behind the face of a static body that it had been lying on (pressed
  /// in by a pile, or thrown in when one came apart) back in front of that face, if the position solver has not
  /// already done so. A static body gives way to nothing: whatever is left of the squeeze stays between the circle
  /// and its neighbours.
  static void _putBackInFront(Body body, Collision held) {
    final Vertex? start = held.faceStart, end = held.faceEnd;
    if (start == null || end == null || body.isStatic) return;
    // A contact that is switched off holds nothing.
    final Pair? pair = held.pair;
    if (pair != null && !pair.isEnabled) return;
    final Body circle = held.bodyA.circleRadius != null ? held.bodyA : held.bodyB;
    final double? radius = circle.circleRadius;
    if (radius == null) return;

    final double faceX = end.x - start.x, faceY = end.y - start.y;
    final double faceLength = math.sqrt(faceX * faceX + faceY * faceY);
    if (faceLength < 1e-9) return;
    final double normalX = faceY / faceLength, normalY = -faceX / faceLength;
    final double height = (circle.position.x - start.x) * normalX + (circle.position.y - start.y) * normalY;
    // In front of the face by a unit (less for a very small circle).
    final double wanted = radius < 2 ? radius / 2 : 1;
    if (height >= wanted) return;

    final double moveX = normalX * (wanted - height), moveY = normalY * (wanted - height);
    final Vector move = Vector(moveX, moveY);
    for (int j = 0; j < body.parts.length; j++) {
      final Body part = body.parts[j];
      Vertices.translate(part.vertices, move);
      part.position.x += moveX;
      part.position.y += moveY;
      part.updateBounds(body.velocity);
    }
    body.positionPrev.x += moveX;
    body.positionPrev.y += moveY;
  }

  /// Prepare pairs for velocity solving.
  static void preSolveVelocity(List<Pair> pairs) {
    for (int index = 0; index < pairs.length; index++) {
      final Pair pair = pairs[index];
      if (!pair.isActive || pair.skipsSolver) continue;

      final List<Contact> contacts = pair.activeContacts;
      final Collision collision = pair.collision;
      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;
      final Vector normal = collision.normal!;
      final Vector tangent = collision.tangent!;
      final bool moveA = !(bodyA.isStatic || bodyA.isSleeping || bodyA.isFrozen);
      final bool moveB = !(bodyB.isStatic || bodyB.isSleeping || bodyB.isFrozen);

      // A body squeezed between bodies that cannot give way (a puck between a paddle and a wall) does not bounce
      // off them. Each bounce off one would be an impact on the other within the same step, and with a paddle that
      // is closing in the speed would multiply without the body going anywhere, until it is shot through the wall.
      // It counts as squeezed when the directions in which they push it largely cancel out.
      if (moveA != moveB && pair.restitution != 0) {
        final Body free = moveA ? bodyA : bodyB;
        final int count = free.pinCount;
        if (count >= 2 && free.pinStamp == Resolver._pass) {
          final Vector sum = free.pinSum;
          if (sum.x * sum.x + sum.y * sum.y < 0.25 * count * count) pair.restitution = 0;
        }
      }

      // Resolve each contact.
      for (int j = 0; j < contacts.length; j++) {
        final Contact contact = contacts[j];
        final Vertex contactVertex = contact.vertex;
        final double normalImpulse = contact.normalImpulse;
        final double tangentImpulse = contact.tangentImpulse;

        // The cached normal impulse is about to be re-applied (warm start).
        contact.normalLoad = -normalImpulse;

        if (normalImpulse != 0 || tangentImpulse != 0) {
          // Total impulse from contact.
          final double impulseX = (normal.x * normalImpulse) + (tangent.x * tangentImpulse);
          final double impulseY = (normal.y * normalImpulse) + (tangent.y * tangentImpulse);

          // Apply impulse from contact.
          if (moveA) {
            final double offsetX = contactVertex.x - bodyA.position.x;
            final double offsetY = contactVertex.y - bodyA.position.y;
            bodyA.positionPrev.x += impulseX * bodyA.inverseMass;
            bodyA.positionPrev.y += impulseY * bodyA.inverseMass;
            bodyA.anglePrev += (offsetX * impulseY - offsetY * impulseX) * bodyA.inverseInertia;
          }

          if (moveB) {
            final double offsetX = contactVertex.x - bodyB.position.x;
            final double offsetY = contactVertex.y - bodyB.position.y;
            bodyB.positionPrev.x -= impulseX * bodyB.inverseMass;
            bodyB.positionPrev.y -= impulseY * bodyB.inverseMass;
            bodyB.anglePrev -= (offsetX * impulseY - offsetY * impulseX) * bodyB.inverseInertia;
          }
        }
      }
    }
  }

  /// Find a solution for pair velocities.
  ///
  /// [timescale] is the length of the step relative to 1/60 s (the engine
  /// passes `delta * timeScale / Common.baseDelta`). The resting thresholds
  /// and polygon friction scale with it, and with the time scale of the
  /// bodies themselves (`Body.timeScale`), so bounces and friction do not
  /// depend on how finely an update is sub-stepped, nor on whether a body
  /// was slowed through the engine or on its own.
  ///
  /// [restingThreshold] and [restingThresholdTangent] replace
  /// [Resolver.restingThresh] and [Resolver.restingThreshTangent] for this
  /// call; an engine passes its own (`Engine.restingThreshold`).
  static void solveVelocity(
    List<Pair> pairs,
    double timescale, [
    double? restingThreshold,
    double? restingThresholdTangent,
  ]) {
    final double engineScaleSquared = timescale * timescale;
    final double engineRestingThresh = (restingThreshold ?? Resolver.restingThresh) * engineScaleSquared;
    final double engineRestingThreshTangent =
        (restingThresholdTangent ?? Resolver.restingThreshTangent) * engineScaleSquared;

    for (int index = 0; index < pairs.length; index++) {
      final Pair pair = pairs[index];

      if (!pair.isActive || pair.skipsSolver) continue;

      final Collision collision = pair.collision;
      final Body bodyA = pair.parentA;
      final Body bodyB = pair.parentB;
      final Vector bodyAVelocity = bodyA.velocity;
      final Vector bodyBVelocity = bodyB.velocity;
      final double normalX = collision.normal!.x;
      final double normalY = collision.normal!.y;
      final double tangentX = collision.tangent!.x;
      final double tangentY = collision.tangent!.y;
      final List<Contact> contacts = pair.activeContacts;
      final int contactsLength = contacts.length;
      final double contactShare = 1 / contactsLength;
      final bool circleContact = collision.isCircleContact;
      bool moveA = !(bodyA.isStatic || bodyA.isSleeping);
      bool moveB = !(bodyB.isStatic || bodyB.isSleeping);
      double inverseMassA = bodyA.inverseMass, inverseMassB = bodyB.inverseMass;
      double inverseInertiaA = bodyA.inverseInertia, inverseInertiaB = bodyB.inverseInertia;
      double timescaleSquared = engineScaleSquared;
      double restingThresh = engineRestingThresh;
      double restingThreshTangent = engineRestingThreshTangent;

      final double timeScaleA = bodyA.timeScale, timeScaleB = bodyB.timeScale;
      if (timeScaleA != 1 || timeScaleB != 1) {
        // The unusual case: a body with a time scale of its own.
        //
        // A frozen one (time scale 0) is met like a static body: it is not moved and has no share in the impulse.
        if (timeScaleA <= 0) {
          moveA = false;
          inverseMassA = 0;
          inverseInertiaA = 0;
        }
        if (timeScaleB <= 0) {
          moveB = false;
          inverseMassB = 0;
          inverseInertiaB = 0;
        }
        // A slowed one covers less ground per step, exactly as every body does when the engine is slowed: what
        // counts as resting, and how hard friction grips, scales with it in the same way. The faster of the two
        // bodies that can move sets the scale.
        final double bodyScale =
            moveA ? (moveB && timeScaleB > timeScaleA ? timeScaleB : timeScaleA) : (moveB ? timeScaleB : 1);
        final double bodyScaleSquared = bodyScale * bodyScale;
        timescaleSquared *= bodyScaleSquared;
        restingThresh *= bodyScaleSquared;
        restingThreshTangent *= bodyScaleSquared;
      }

      final double inverseMassTotal = inverseMassA + inverseMassB;
      final double friction =
          pair.friction * pair.frictionStatic * Resolver._frictionNormalMultiplier * timescaleSquared;

      // Nothing to solve when neither body can be moved (a body made static in a collisionStart listener while it
      // touches a static one, or two bodies of infinite mass and inertia). Going on would divide by a total
      // inverse mass of zero and leave NaN in the contacts, to be applied when one of the bodies is released.
      if ((!moveA && !moveB) || (inverseMassTotal == 0 && inverseInertiaA == 0 && inverseInertiaB == 0)) {
        continue;
      }

      // Update body velocities.
      bodyAVelocity.x = bodyA.position.x - bodyA.positionPrev.x;
      bodyAVelocity.y = bodyA.position.y - bodyA.positionPrev.y;
      bodyBVelocity.x = bodyB.position.x - bodyB.positionPrev.x;
      bodyBVelocity.y = bodyB.position.y - bodyB.positionPrev.y;
      bodyA.angularVelocity = bodyA.angle - bodyA.anglePrev;
      bodyB.angularVelocity = bodyB.angle - bodyB.anglePrev;

      // Resolve each contact.
      for (int j = 0; j < contactsLength; j++) {
        final Contact contact = contacts[j];
        final Vertex contactVertex = contact.vertex;

        final double offsetAX = contactVertex.x - bodyA.position.x;
        final double offsetAY = contactVertex.y - bodyA.position.y;
        final double offsetBX = contactVertex.x - bodyB.position.x;
        final double offsetBY = contactVertex.y - bodyB.position.y;

        final double velocityPointAX = bodyAVelocity.x - offsetAY * bodyA.angularVelocity;
        final double velocityPointAY = bodyAVelocity.y + offsetAX * bodyA.angularVelocity;
        final double velocityPointBX = bodyBVelocity.x - offsetBY * bodyB.angularVelocity;
        final double velocityPointBY = bodyBVelocity.y + offsetBX * bodyB.angularVelocity;

        final double relativeVelocityX = velocityPointAX - velocityPointBX;
        final double relativeVelocityY = velocityPointAY - velocityPointBY;

        final double normalVelocity = normalX * relativeVelocityX + normalY * relativeVelocityY;
        final double tangentVelocity = tangentX * relativeVelocityX + tangentY * relativeVelocityY;

        // Account for mass, inertia and contact offset.
        final double oAcN = offsetAX * normalY - offsetAY * normalX;
        final double oBcN = offsetBX * normalY - offsetBY * normalX;
        final double share =
            contactShare / (inverseMassTotal + inverseInertiaA * oAcN * oAcN + inverseInertiaB * oBcN * oBcN);

        // Raw normal impulse.
        double normalImpulse = (1 + pair.restitution) * normalVelocity * share;
        double tangentImpulse;

        if (circleContact) {
          // Handle high velocity and resting collisions separately.
          if (normalVelocity < 0 && normalVelocity * normalVelocity > restingThresh) {
            // High normal velocity so clear cached contact normal impulse.
            contact.normalImpulse = 0;
          } else {
            // A resting contact is held together: the closing speed is taken out and nothing is added for the
            // bounce. (Matter.js keeps the restitution in this impulse; with the exact effective mass of a
            // single-point contact that makes the speed swing from closing to parting and back with every
            // iteration, and what is left at the end is an accident of the iteration count: a slow ball kept 15%
            // of its speed where a slow box keeps none.)
            final double contactNormalImpulse = contact.normalImpulse;
            contact.normalImpulse = math.min(contactNormalImpulse + normalVelocity * share, 0);
            normalImpulse = contact.normalImpulse - contactNormalImpulse;
          }
          contact.normalLoad -= normalImpulse;
          if (contact.normalLoad < 0) contact.normalLoad = 0;
          // (Read by the narrow phase in the next step, which has this record at hand but not the contact.)
          collision.carriedLoad = contact.normalImpulse < 0;

          // A circle touches at a single point whose lever arm is parallel to
          // the normal, so Matter.js's shared impulse share and its
          // velocity-based friction clamp (tuned for polygon contacts) make a
          // circle skid instead of roll. Use Coulomb friction with the exact
          // effective mass along the tangent: the friction impulse cancels
          // the sliding velocity, limited to friction x normal impulse.
          final double oAcT = offsetAX * tangentY - offsetAY * tangentX;
          final double oBcT = offsetBX * tangentY - offsetBY * tangentX;
          final double tangentShare =
              contactShare / (inverseMassTotal + inverseInertiaA * oAcT * oAcT + inverseInertiaB * oBcT * oBcT);
          final double frictionLimit = pair.friction * contact.normalLoad;

          final double contactTangentImpulse = contact.tangentImpulse;
          double total = contactTangentImpulse + tangentVelocity * tangentShare;
          if (total < -frictionLimit) total = -frictionLimit;
          if (total > frictionLimit) total = frictionLimit;
          contact.tangentImpulse = total;
          tangentImpulse = total - contactTangentImpulse;
        } else {
          // Coulomb friction, as in Matter.js.
          final double normalOverlap = pair.separation + normalVelocity;
          final double normalForce = normalOverlap < 0 ? 0 : math.min(normalOverlap, 1);
          final double frictionLimit = normalForce * friction;
          double maxFriction;

          if (tangentVelocity > frictionLimit || -tangentVelocity > frictionLimit) {
            maxFriction = tangentVelocity > 0 ? tangentVelocity : -tangentVelocity;
            tangentImpulse = pair.friction * (tangentVelocity > 0 ? 1 : -1) * timescaleSquared;

            if (tangentImpulse < -maxFriction) {
              tangentImpulse = -maxFriction;
            } else if (tangentImpulse > maxFriction) {
              tangentImpulse = maxFriction;
            }
          } else {
            tangentImpulse = tangentVelocity;
            maxFriction = double.maxFinite;
          }

          tangentImpulse *= share;

          // Handle high velocity and resting collisions separately.
          if (normalVelocity < 0 && normalVelocity * normalVelocity > restingThresh) {
            // High normal velocity so clear cached contact normal impulse.
            contact.normalImpulse = 0;
          } else {
            // Solve resting collision constraints using Erin Catto's method (GDC08).
            // Impulse constraint tends to 0.
            final double contactNormalImpulse = contact.normalImpulse;
            contact.normalImpulse = math.min(contact.normalImpulse + normalImpulse, 0);
            normalImpulse = contact.normalImpulse - contactNormalImpulse;
          }

          // Handle high velocity and resting collisions separately.
          if (tangentVelocity * tangentVelocity > restingThreshTangent) {
            // High tangent velocity so clear cached contact tangent impulse.
            contact.tangentImpulse = 0;
          } else {
            // Solve resting collision constraints using Erin Catto's method (GDC08).
            // Tangent impulse tends to -tangentSpeed or +tangentSpeed.
            final double contactTangentImpulse = contact.tangentImpulse;
            double total = contact.tangentImpulse + tangentImpulse;
            if (total < -maxFriction) total = -maxFriction;
            if (total > maxFriction) total = maxFriction;
            contact.tangentImpulse = total;
            tangentImpulse = total - contactTangentImpulse;
          }
        }

        // Total impulse from contact.
        final double impulseX = (normalX * normalImpulse) + (tangentX * tangentImpulse);
        final double impulseY = (normalY * normalImpulse) + (tangentY * tangentImpulse);

        // Apply impulse from contact.
        if (moveA) {
          bodyA.positionPrev.x += impulseX * inverseMassA;
          bodyA.positionPrev.y += impulseY * inverseMassA;
          bodyA.anglePrev += (offsetAX * impulseY - offsetAY * impulseX) * inverseInertiaA;
        }

        if (moveB) {
          bodyB.positionPrev.x -= impulseX * inverseMassB;
          bodyB.positionPrev.y -= impulseY * inverseMassB;
          bodyB.anglePrev -= (offsetBX * impulseY - offsetBY * impulseX) * inverseInertiaB;
        }
      }
    }
  }
}
