import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/broadphase/grid.dart';
import 'package:matter_dart/src/collision/detection/circle.dart';
import 'package:matter_dart/src/collision/detection/sat.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/core/engine.dart';

/// The collision mid and narrow phase: turns broadphase candidates into
/// actual [Collision]s.
abstract final class Detector {
  /// Returns the collisions among the candidate [broadphasePairs].
  ///
  /// Pairs excluded by their [CollisionFilter]s are skipped, and so are pairs
  /// in which neither body can be moved (static or sleeping), with one
  /// exception: a static body that is moving (a kinematic body, a static body
  /// moved by hand, a conveyor belt) is tested against sleeping bodies, so
  /// that it wakes and pushes them.
  static List<Collision> collisions(List<GridPair> broadphasePairs, Engine engine) {
    final List<Collision> collisions = [];
    final Map<int, Pair> pairsTable = engine.pairs.table;
    CircleCollision.inStep = true;

    for (int index = 0; index < broadphasePairs.length; index++) {
      final Body bodyA = broadphasePairs[index].body1;
      final Body bodyB = broadphasePairs[index].body2;

      final bool staticA = bodyA.isStatic, staticB = bodyB.isStatic;
      if ((staticA || bodyA.isSleeping) && (staticB || bodyB.isSleeping)) {
        // Neither can be moved, so there is nothing to resolve; unless one is a static body on the move, which has
        // to wake the sleeper it runs into.
        if (staticA == staticB || !(staticA ? bodyA : bodyB).isMoving) continue;
      }

      if (!Detector.canCollide(bodyA.collisionFilter, bodyB.collisionFilter)) continue;

      // Mid phase.
      if (!bodyA.bounds.overlaps(bodyB.bounds)) continue;

      final int partsALength = bodyA.parts.length;
      final int partsBLength = bodyB.parts.length;

      if (partsALength == 1 && partsBLength == 1) {
        final Collision? collision = _narrowPhase(bodyA, bodyB, pairsTable);
        if (collision != null) collisions.add(collision);
        continue;
      }

      for (int j = partsALength > 1 ? 1 : 0; j < partsALength; j++) {
        final Body partA = bodyA.parts[j];

        for (int k = partsBLength > 1 ? 1 : 0; k < partsBLength; k++) {
          final Body partB = bodyB.parts[k];

          if (!partA.bounds.overlaps(partB.bounds)) continue;
          final Collision? collision = _narrowPhase(partA, partB, pairsTable);
          if (collision != null) collisions.add(collision);
        }
      }
    }

    CircleCollision.inStep = false;
    return collisions;
  }

  static Collision? _narrowPhase(Body partA, Body partB, Map<int, Pair> pairsTable) {
    // Find a previous collision we could reuse: that of a contact that is still going on, or, for a circle, of
    // one that was on hold while a body slept (the record remembers which face of a static body the circle lay on).
    final Pair? pair = pairsTable[Pair.keyOf(partA, partB)];
    final Collision? previousCollision =
        (pair != null &&
                (pair.isActive || (pair.isSuspended && (partA.circleRadius != null || partB.circleRadius != null))))
            ? pair.collision
            : null;

    final Collision collision = collides(partA, partB, previousCollision);
    return collision.collided ? collision : null;
  }

  /// Runs the narrow phase for two convex bodies (or compound parts), picking
  /// exact circle maths or SAT depending on their shapes.
  ///
  /// Pass the [previousCollision] of the same two bodies, if any, so the
  /// result can be partially reused.
  static Collision collides(Body partA, Body partB, [Collision? previousCollision]) {
    final bool aIsCircle = partA.circleRadius != null;
    final bool bIsCircle = partB.circleRadius != null;
    if (aIsCircle && bIsCircle) {
      return CircleCollision.circleCircle(partA, partB, previousCollision);
    } else if (aIsCircle || bIsCircle) {
      return CircleCollision.circlePolygon(partA, partB, previousCollision);
    }
    return SAT.collides(partA, partB, previousCollision);
  }

  /// Returns true if two collision filters allow their bodies to collide.
  static bool canCollide(CollisionFilter filterA, CollisionFilter filterB) {
    if (filterA.group == filterB.group && filterA.group != 0) {
      return filterA.group > 0;
    }
    return (filterA.mask & filterB.category) != 0 && (filterB.mask & filterA.category) != 0;
  }
}
