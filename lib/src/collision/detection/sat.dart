import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// Polygon versus polygon collision detection using the Separating Axis
/// Theorem.
///
/// Circles are handled exactly by `CircleCollision`; `Detector.collides`
/// picks the right test for any two bodies.
abstract final class SAT {
  // Scratch results, reused to keep the narrow phase allocation-free.
  static final _OverlapResult _overlapAB = _OverlapResult();
  static final _OverlapResult _overlapBA = _OverlapResult();

  /// Tests two convex bodies (or compound parts) for collision.
  ///
  /// Pass the [previousCollision] of the same two bodies to let resting
  /// contacts reuse their separating axis.
  static Collision collides(Body bodyA, Body bodyB, [Collision? previousCollision]) {
    _OverlapResult minOverlap;
    Collision collision;
    bool canReusePrevCollision = false;

    if (previousCollision != null) {
      // Estimate total motion.
      final Body parentA = bodyA.parent, parentB = bodyB.parent;
      final double motion =
          parentA.speed * parentA.speed +
          parentA.angularSpeed * parentA.angularSpeed +
          parentB.speed * parentB.speed +
          parentB.angularSpeed * parentB.angularSpeed;

      // We may be able to (partially) reuse collision result but only safe if collision was resting.
      canReusePrevCollision = previousCollision.collided && motion < 0.2 && previousCollision.axisBody != null;
      collision = previousCollision;
    } else {
      collision = Collision(collided: false, bodyA: bodyA, bodyB: bodyB);
    }

    if (previousCollision != null && canReusePrevCollision) {
      // We only need to test the previously found axis.
      final Body axisBodyA = collision.axisBody!;
      final Body axisBodyB = identical(axisBodyA, bodyA) ? bodyB : bodyA;
      final int axisNumber = previousCollision.axisNumber!;

      minOverlap = _overlapAB;
      _overlapAxis(minOverlap, axisBodyA.vertices, axisBodyB.vertices, axisBodyA.axes, axisNumber, axisNumber + 1);
      collision.reused = true;

      if (minOverlap.overlap <= 0) {
        collision.collided = false;
        return collision;
      }
    }
    // If we can't reuse a result, perform a full SAT test.
    else {
      final _OverlapResult overlapAB = _overlapAB;
      _overlapAxis(overlapAB, bodyA.vertices, bodyB.vertices, bodyA.axes, 0, bodyA.axes.length);
      if (overlapAB.overlap <= 0) {
        collision.collided = false;
        return collision;
      }

      final _OverlapResult overlapBA = _overlapBA;
      _overlapAxis(overlapBA, bodyB.vertices, bodyA.vertices, bodyB.axes, 0, bodyB.axes.length);
      if (overlapBA.overlap <= 0) {
        collision.collided = false;
        return collision;
      }

      if (overlapAB.overlap < overlapBA.overlap) {
        minOverlap = overlapAB;
        collision.axisBody = bodyA;
      } else {
        minOverlap = overlapBA;
        collision.axisBody = bodyB;
      }

      collision.axisNumber = minOverlap.axisNumber;
      collision.reused = false;
    }

    collision
      ..bodyA = bodyA.id < bodyB.id ? bodyA : bodyB
      ..bodyB = bodyA.id < bodyB.id ? bodyB : bodyA
      ..collided = true
      // The record may be one left by the circle code, for a body that was a circle until a moment ago.
      ..isCircleContact = false
      ..depth = minOverlap.overlap;
    collision
      ..parentA = collision.bodyA.parent
      ..parentB = collision.bodyB.parent;

    bodyA = collision.bodyA;
    bodyB = collision.bodyB;

    // Ensure normal is facing away from bodyA.
    final Vector axis = minOverlap.axis!;
    final Vector normal = collision.normal ??= Vector(0, 0);
    if (axis.x * (bodyB.position.x - bodyA.position.x) + axis.y * (bodyB.position.y - bodyA.position.y) < 0) {
      normal.x = axis.x;
      normal.y = axis.y;
    } else {
      normal.x = -axis.x;
      normal.y = -axis.y;
    }

    // A new contact whose normal would push bodyA the way it was already
    // travelling means a fast body has gone past the middle of the other one
    // within a single step: pushed that way it would pass right through.
    // Send it back out through the side it came in by instead.
    if (previousCollision == null) {
      final Body parentA = bodyA.parent, parentB = bodyB.parent;
      final double moveX =
          (parentA.position.x - parentA.positionPrev.x) - (parentB.position.x - parentB.positionPrev.x);
      final double moveY =
          (parentA.position.y - parentA.positionPrev.y) - (parentB.position.y - parentB.positionPrev.y);
      if (normal.x * moveX + normal.y * moveY > 0) {
        _useEntrySide(collision, bodyA, bodyB, moveX, moveY);
      }
    }

    final double depth = collision.depth!;
    final Vector tangent = collision.tangent ??= Vector(0, 0);
    tangent.x = -normal.y;
    tangent.y = normal.x;

    final Vector penetration = collision.penetration ??= Vector(0, 0);
    penetration.x = normal.x * depth;
    penetration.y = normal.y * depth;

    // Find support points, there is always either exactly one or two.
    final List<Vertex> verticesB = SAT._findSupports(bodyA, bodyB, normal, 1);
    final List<Vector> supports = <Vector>[];

    // Find the supports from bodyB that are inside bodyA.
    if (Vertices.contains(bodyA.vertices, verticesB[0])) {
      supports.add(verticesB[0]);
    }
    if (Vertices.contains(bodyA.vertices, verticesB[1])) {
      supports.add(verticesB[1]);
    }

    // Find the supports from bodyA that are inside bodyB.
    if (supports.length < 2) {
      final List<Vertex> verticesA = SAT._findSupports(bodyB, bodyA, normal, -1);

      if (Vertices.contains(bodyB.vertices, verticesA[0])) {
        supports.add(verticesA[0]);
      }
      if (supports.length < 2 && Vertices.contains(bodyB.vertices, verticesA[1])) {
        supports.add(verticesA[1]);
      }
    }

    // Account for the edge case of overlapping but no vertex containment.
    if (supports.isEmpty) {
      supports.add(verticesB[0]);
    }
    collision.supports = supports;
    return collision;
  }

  /// Replaces the collision normal and depth with those of the side through
  /// which [bodyA] entered [bodyB].
  ///
  /// ([moveX], [moveY]) is how far bodyA moved relative to bodyB during the
  /// last step. Undoing that movement, the axis along which the bodies were
  /// furthest apart is the one they came together on; if they were already
  /// overlapping one step ago, nothing is changed.
  static void _useEntrySide(Collision collision, Body bodyA, Body bodyB, double moveX, double moveY) {
    // A hair below zero, so that bodies which were exactly touching one step
    // ago (not yet overlapping) count as having been apart.
    double bestGap = -1e-6;
    Vector? bestAxis;
    Body? bestBody;
    int bestNumber = 0;
    double bestSign = 1;
    double bestDepth = 0;

    for (int pass = 0; pass < 2; pass++) {
      final Body axisBody = pass == 0 ? bodyA : bodyB;
      final List<Vector> axes = axisBody.axes;

      for (int index = 0; index < axes.length; index++) {
        final Vector axis = axes[index];
        final double axisX = axis.x, axisY = axis.y;

        double minA = double.infinity, maxA = double.negativeInfinity;
        for (final Vertex vertex in bodyA.vertices) {
          final double dot = vertex.x * axisX + vertex.y * axisY;
          if (dot < minA) minA = dot;
          if (dot > maxA) maxA = dot;
        }
        double minB = double.infinity, maxB = double.negativeInfinity;
        for (final Vertex vertex in bodyB.vertices) {
          final double dot = vertex.x * axisX + vertex.y * axisY;
          if (dot < minB) minB = dot;
          if (dot > maxB) maxB = dot;
        }

        // Where bodyA's projection was one step ago.
        final double shift = moveX * axisX + moveY * axisY;
        final double gapAbove = (minA - shift) - maxB; // bodyA was on the + side of bodyB
        final double gapBelow = minB - (maxA - shift); // bodyA was on the - side

        if (gapAbove > bestGap) {
          bestGap = gapAbove;
          bestAxis = axis;
          bestBody = axisBody;
          bestNumber = index;
          bestSign = 1;
          bestDepth = maxB - minA;
        }
        if (gapBelow > bestGap) {
          bestGap = gapBelow;
          bestAxis = axis;
          bestBody = axisBody;
          bestNumber = index;
          bestSign = -1;
          bestDepth = maxA - minB;
        }
      }
    }

    if (bestAxis == null || bestDepth <= 0) return;

    // Only step in when bodyA really came from the opposite side to the one
    // the usual normal would push it to. Glancing and corner contacts, where
    // the two merely differ a little, are left exactly as Matter.js has them.
    final Vector current = collision.normal!;
    if ((bestAxis.x * current.x + bestAxis.y * current.y) * bestSign > -0.5) return;

    // The normal points from bodyB towards bodyA: back to the side A came from.
    collision
      ..normal!.x = bestAxis.x * bestSign
      ..normal!.y = bestAxis.y * bestSign
      ..depth = bestDepth
      ..axisBody = bestBody
      ..axisNumber = bestNumber;
  }

  /// Finds the smallest overlap of two vertex sets along axes
  /// `[start, end)` and writes it to [result]. Stops early at the first
  /// separating axis.
  static void _overlapAxis(
    _OverlapResult result,
    List<Vertex> verticesA,
    List<Vertex> verticesB,
    List<Vector> axes,
    int start,
    int end,
  ) {
    result
      ..overlap = double.maxFinite
      ..axis = null
      ..axisNumber = null;

    final int lengthA = verticesA.length;
    final int lengthB = verticesB.length;

    for (int index = start; index < end; index++) {
      final Vector axis = axes[index];
      final double axisX = axis.x;
      final double axisY = axis.y;

      double minA = verticesA[0].x * axisX + verticesA[0].y * axisY;
      double maxA = minA;
      for (int i = 1; i < lengthA; i++) {
        final Vertex vertex = verticesA[i];
        final double dot = vertex.x * axisX + vertex.y * axisY;
        if (dot > maxA) {
          maxA = dot;
        } else if (dot < minA) {
          minA = dot;
        }
      }

      double minB = verticesB[0].x * axisX + verticesB[0].y * axisY;
      double maxB = minB;
      for (int i = 1; i < lengthB; i++) {
        final Vertex vertex = verticesB[i];
        final double dot = vertex.x * axisX + vertex.y * axisY;
        if (dot > maxB) {
          maxB = dot;
        } else if (dot < minB) {
          minB = dot;
        }
      }

      final double overlapAB = maxA - minB;
      final double overlapBA = maxB - minA;
      final double overlap = overlapAB < overlapBA ? overlapAB : overlapBA;

      if (overlap <= 0) {
        result.overlap = overlap;
        return;
      }

      if (overlap < result.overlap) {
        result
          ..overlap = overlap
          ..axis = axis
          ..axisNumber = index;
      }
    }
  }

  /// Finds the two vertices of [bodyB] that are deepest inside [bodyA] along
  /// `normal * direction`, by hill-climbing from the nearest vertex.
  static List<Vertex> _findSupports(Body bodyA, Body bodyB, Vector normal, double direction) {
    final List<Vertex> vertices = bodyB.vertices;
    final int length = vertices.length;
    final double positionX = bodyA.position.x;
    final double positionY = bodyA.position.y;
    final double normalX = normal.x * direction;
    final double normalY = normal.y * direction;
    double nearestDistance = double.maxFinite;
    int nearestIndex = 0;

    // Find closest vertex on bodyB.
    for (int i = 0; i < length; i++) {
      final Vertex vertex = vertices[i];
      final double distance = -(normalX * (vertex.x - positionX) + normalY * (vertex.y - positionY));

      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }

    final Vertex vertexA = vertices[nearestIndex];

    // Find next closest vertex using the two connected to it.
    final Vertex prev = vertices[nearestIndex - 1 >= 0 ? nearestIndex - 1 : length - 1];
    final Vertex next = vertices[(nearestIndex + 1) % length];
    final double prevDistance = -(normalX * (prev.x - positionX) + normalY * (prev.y - positionY));
    final double nextDistance = -(normalX * (next.x - positionX) + normalY * (next.y - positionY));

    return [vertexA, nextDistance < prevDistance ? next : prev];
  }
}

class _OverlapResult {
  double overlap = double.maxFinite;
  Vector? axis;
  int? axisNumber;
}
