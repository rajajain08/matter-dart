import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/contact.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// Exact collision detection for bodies that carry a [Body.circleRadius].
///
/// Matter.js approximates circles with polygons; matter_dart instead treats
/// them as true circles, which is both faster and smoother (balls roll
/// without the faint "cogwheel" bumps of a polygon).
///
/// Two dispatch paths:
///   - [circleCircle]   — both bodies are circles (pure distance maths)
///   - [circlePolygon]  — one circle, one polygon (closest point on the outline)
abstract final class CircleCollision {
  // How far the corner of one static body may be from the end of the face of another for the two to count as
  // flush: twice the default slop.
  static const double _seamTolerance = 0.1;

  /// Solver bookkeeping: `true` while the engine looks for the contacts of a step. Only then does a circle found
  /// on a face of a static body ask the solver to keep it in front of that face; a one-off test
  /// (`Query.collides`, a sweep) asks for nothing.
  static bool inStep = false;

  /// Whether the contact [previous] belongs to was there a step ago and carried a load then: the solver had to
  /// push the two bodies apart.
  static bool _carriedLoad(Collision? previous) {
    if (previous == null || !previous.collided) return false;
    final Pair? pair = previous.pair;
    if (pair == null) return false;
    final List<Contact> contacts = pair.activeContacts;
    return contacts.isNotEmpty && contacts[0].normalImpulse < 0;
  }

  /// Circle versus circle collision.
  ///
  /// The contact point lies on the surface of the lower-id body, facing the
  /// other circle.
  static Collision circleCircle(Body bodyA, Body bodyB, [Collision? previousCollision]) {
    final bool wasTouching = _carriedLoad(previousCollision);
    final collision = previousCollision ?? Collision(collided: false, bodyA: bodyA, bodyB: bodyB);
    collision
      ..bodyA = bodyA.id < bodyB.id ? bodyA : bodyB
      ..bodyB = bodyA.id < bodyB.id ? bodyB : bodyA
      ..reused = false;

    final Body a = collision.bodyA;
    final Body b = collision.bodyB;
    final double rA = a.circleRadius!;
    final double rB = b.circleRadius!;

    final double dx = b.position.x - a.position.x;
    final double dy = b.position.y - a.position.y;
    final double distSq = dx * dx + dy * dy;
    final double radiiSum = rA + rB;

    // Two that pressed on each other a step ago still touch while the gap between them is within the slop. The
    // position solver leaves resting bodies overlapping by about the slop, give or take what its few iterations
    // do not settle; with a single contact point that is sometimes a hair of daylight, and without this the
    // contact of a body resting on a ball would end and start again every few steps (the body dropping a step of
    // gravity each time). The depth is then negative, which the solver takes as "closer together, up to the
    // slop". Bodies that merely drift side by side, with no load between them, part as before.
    final double reach = wasTouching ? radiiSum + math.max(a.parent.slop, b.parent.slop) : radiiSum;
    if (distSq >= reach * reach) {
      collision.collided = false;
      return collision;
    }

    final double dist = math.sqrt(distSq);
    final double depth = radiiSum - dist;

    // Engine convention (see SAT.collides): the normal points from bodyB
    // towards bodyA, i.e. dot(normal, B − A) < 0. The solver relies on it.
    final double normalX = dist < 1e-9 ? 0 : -dx / dist;
    final double normalY = dist < 1e-9 ? -1 : -dy / dist;

    final Vector normal = collision.normal ??= Vector(0, 0);
    normal.x = normalX;
    normal.y = normalY;
    final Vector tangent = collision.tangent ??= Vector(0, 0);
    tangent.x = -normalY;
    tangent.y = normalX;
    final Vector penetration = collision.penetration ??= Vector(0, 0);
    penetration.x = normalX * depth;
    penetration.y = normalY * depth;

    // Contact point: surface of bodyA toward bodyB. The normal points B→A, so
    // step from A against it.
    collision
      ..collided = true
      ..depth = depth
      ..axisBody = null
      ..axisNumber = null
      ..isCircleContact = true
      ..supports = [Vertex(x: a.position.x - normalX * rA, y: a.position.y - normalY * rA, index: b.id, body: a)]
      ..parentA = a.parent
      ..parentB = b.parent;

    return collision;
  }

  /// Circle versus convex polygon collision.
  ///
  /// The circle may be either [bodyA] or [bodyB].
  static Collision circlePolygon(Body bodyA, Body bodyB, [Collision? previousCollision]) {
    final bool wasTouching = _carriedLoad(previousCollision);
    final collision = previousCollision ?? Collision(collided: false, bodyA: bodyA, bodyB: bodyB);
    collision
      ..bodyA = bodyA.id < bodyB.id ? bodyA : bodyB
      ..bodyB = bodyA.id < bodyB.id ? bodyB : bodyA
      ..reused = false;

    // Identify which body is the circle.
    final bool aIsCircle = collision.bodyA.circleRadius != null;
    final Body circle = aIsCircle ? collision.bodyA : collision.bodyB;
    final Body poly = aIsCircle ? collision.bodyB : collision.bodyA;
    final double r = circle.circleRadius!;
    final double cx = circle.position.x;
    final double cy = circle.position.y;

    final List<Vertex> verts = poly.vertices;
    final int length = verts.length;
    double minDistSq = double.maxFinite;
    double closestX = 0;
    double closestY = 0;
    double closestEdgeX = 0;
    double closestEdgeY = 0;
    double closestT = 0;
    Vertex closestStart = verts[length - 1];
    Vertex closestEnd = closestStart;
    bool centerInside = true;

    Vertex v1 = verts[length - 1];
    for (int i = 0; i < length; i++) {
      final Vertex v2 = verts[i];

      final double edgeX = v2.x - v1.x;
      final double edgeY = v2.y - v1.y;

      // Same half-plane test as Vertices.contains.
      if ((cx - v1.x) * edgeY + (cy - v1.y) * -edgeX > 0) centerInside = false;

      final double edgeLenSq = edgeX * edgeX + edgeY * edgeY;
      if (edgeLenSq >= 1e-9) {
        // Closest point on edge segment to circle center.
        double t = ((cx - v1.x) * edgeX + (cy - v1.y) * edgeY) / edgeLenSq;
        if (t < 0) {
          t = 0;
        } else if (t > 1) {
          t = 1;
        }
        final double cpX = v1.x + t * edgeX;
        final double cpY = v1.y + t * edgeY;

        final double dxC = cx - cpX;
        final double dyC = cy - cpY;
        final double distSq = dxC * dxC + dyC * dyC;

        if (distSq < minDistSq) {
          minDistSq = distSq;
          closestX = cpX;
          closestY = cpY;
          closestEdgeX = edgeX;
          closestEdgeY = edgeY;
          closestT = t;
          closestStart = v1;
          closestEnd = v2;
        }
      }

      v1 = v2;
    }

    // Outward normal of the polygon at the contact (away from its interior).
    double normalX = 0;
    double normalY = 0;
    bool resolved = false;
    double minDist = 0;

    // A circle that lay on a face of a static body a step ago, and whose centre is now behind that face, did not get
    // there by itself: the bodies around it pressed it in, or threw it in when a pile came apart, and it may be
    // anywhere inside the body or even beyond its far side. The nearest way out would then often be the far side.
    // It goes back out through the face it was lying on.
    final Vertex? faceStart = collision.faceStart, faceEnd = collision.faceEnd;
    if (faceStart != null && faceEnd != null && identical(faceStart.body, poly) && poly.parent.isStatic) {
      final double faceX = faceEnd.x - faceStart.x, faceY = faceEnd.y - faceStart.y;
      final double faceLengthSq = faceX * faceX + faceY * faceY;
      if (faceLengthSq >= 1e-9) {
        final double faceLength = math.sqrt(faceLengthSq);
        final double faceNormalX = faceY / faceLength, faceNormalY = -faceX / faceLength;
        final double height = (cx - faceStart.x) * faceNormalX + (cy - faceStart.y) * faceNormalY;
        if (height <= 0) {
          // Straight behind the face, or, for a face it really lay on, also a little past its ends: pressed into
          // the corner between a wall and the floor it stands on, the centre is behind the wall's face and below
          // its foot at once.
          final double along = ((cx - faceStart.x) * faceX + (cy - faceStart.y) * faceY) / faceLength;
          final double reach = collision.faceFront ? r : 0;
          if (along >= -reach && along <= faceLength + reach) {
            normalX = faceNormalX;
            normalY = faceNormalY;
            minDist = -height;
            closestX = cx - faceNormalX * height;
            closestY = cy - faceNormalY * height;
            centerInside = true;
            resolved = true;
          }
        }
      }
    }

    if (!resolved) {
      // No overlap: center outside AND nearest edge farther than r. (Or, for two that pressed on each other a step
      // ago, than r and the slop: see circleCircle.)
      final double reach = wasTouching ? r + math.max(circle.parent.slop, poly.parent.slop) : r;
      if (!centerInside && minDistSq >= reach * reach) {
        collision.collided = false;
        return collision;
      }
      minDist = math.sqrt(minDistSq);
    }

    // Where the centre was one step ago, relative to the polygon. If it was
    // outside then and has since gone into (or right through) the polygon,
    // the nearest edge is the wrong way out: a fast circle that has passed
    // the middle of a thin wall would be pushed on through to the far side.
    // Leave through the edge it came in by instead.
    final Body circleParent = circle.parent;
    final Body polyParent = poly.parent;
    double moveX =
        (circleParent.position.x - circleParent.positionPrev.x) - (polyParent.position.x - polyParent.positionPrev.x);
    double moveY =
        (circleParent.position.y - circleParent.positionPrev.y) - (polyParent.position.y - polyParent.positionPrev.y);
    if (circleParent.wasShoved && polyParent.isStatic) {
      // Since contacts were last looked for it has also been moved by the position solver (pushed out of its
      // neighbours), possibly a long way when a pile comes apart: that is part of how it got here.
      moveX = (circleParent.position.x - circleParent.preShove.x) - (polyParent.position.x - polyParent.positionPrev.x);
      moveY = (circleParent.position.y - circleParent.preShove.y) - (polyParent.position.y - polyParent.positionPrev.y);
    }

    if (!resolved && (moveX != 0 || moveY != 0)) {
      final double previousX = cx - moveX;
      final double previousY = cy - moveY;

      // Clip the centre's path against the polygon's edges (Cyrus-Beck).
      double entryTime = -1;
      double exitTime = 1;
      bool missed = false;
      double entryEdgeX = 0, entryEdgeY = 0, entryStartX = 0, entryStartY = 0, entryInside = 0;
      Vertex entryStart = verts[length - 1], entryEnd = entryStart;
      Vertex a = verts[length - 1];
      for (int i = 0; i < length; i++) {
        final Vertex b = verts[i];
        final double edgeX = b.x - a.x;
        final double edgeY = b.y - a.y;
        // Signed distances from the edge's line (unnormalised; positive is outside).
        final double before = (previousX - a.x) * edgeY - (previousY - a.y) * edgeX;
        final double now = (cx - a.x) * edgeY - (cy - a.y) * edgeX;
        if (before > 0) {
          if (now > 0) {
            // The whole path is outside this edge: it never entered.
            missed = true;
            break;
          }
          // Crossing inwards. The edge crossed last is the way in.
          final double time = before / (before - now);
          if (time > entryTime) {
            entryTime = time;
            entryEdgeX = edgeX;
            entryEdgeY = edgeY;
            entryStartX = a.x;
            entryStartY = a.y;
            entryInside = -now;
            entryStart = a;
            entryEnd = b;
          }
        } else if (now > 0) {
          // Crossing outwards.
          final double time = before / (before - now);
          if (time < exitTime) exitTime = time;
        }
        a = b;
      }

      final double entryLengthSq = entryEdgeX * entryEdgeX + entryEdgeY * entryEdgeY;
      if (!missed && entryTime >= 0 && entryTime <= exitTime && entryLengthSq >= 1e-9) {
        final double entryLength = math.sqrt(entryLengthSq);
        normalX = entryEdgeY / entryLength;
        normalY = -entryEdgeX / entryLength;
        minDist = entryInside / entryLength;

        // Contact point: the centre projected onto the entry edge.
        double along = ((cx - entryStartX) * entryEdgeX + (cy - entryStartY) * entryEdgeY) / entryLengthSq;
        if (along < 0) {
          along = 0;
        } else if (along > 1) {
          along = 1;
        }
        closestX = entryStartX + along * entryEdgeX;
        closestY = entryStartY + along * entryEdgeY;

        // The centre is on the inner side of the entry edge, however far it got.
        centerInside = true;
        resolved = true;
        if (polyParent.isStatic) {
          collision
            ..faceStart = entryStart
            ..faceEnd = entryEnd
            ..faceFront = false;
        }
      }
    }

    if (!resolved) {
      if (minDist > 1e-9) {
        if (centerInside) {
          normalX = (closestX - cx) / minDist;
          normalY = (closestY - cy) / minDist;
          // Just inside a static body: this is the way out, and it stays the way out however far it is pushed in.
          if (polyParent.isStatic && closestT > 0 && closestT < 1) {
            collision
              ..faceStart = closestStart
              ..faceEnd = closestEnd
              ..faceFront = false;
          }
        } else {
          normalX = (cx - closestX) / minDist;
          normalY = (cy - closestY) / minDist;

          if (polyParent.isStatic) {
            if (closestT > 0 && closestT < 1) {
              // Lying on a face of a static body: remember which.
              circle
                ..supportStart = closestStart
                ..supportEnd = closestEnd;
              // (Only if it came to the face from the front. A circle that was thrown into a floor next to a wall
              // is below the foot of the wall, which is no surface at all.)
              if (minDist - (moveX * normalX + moveY * normalY) > 0) {
                collision
                  ..faceStart = closestStart
                  ..faceEnd = closestEnd
                  ..faceFront = true;
              }
            } else {
              // At a corner of a static body, from outside: it is no longer on a face of it (a ball that rolls
              // off a ledge and round its corner is free to go below the level of the ledge).
              collision
                ..faceStart = null
                ..faceEnd = null
                ..faceFront = false;
              // If the face the circle has been lying on ends right here and is
              // level with this corner, the corner is the buried one of a seam between two flush bodies (two
              // boxes of a floor, two parts of a piece of terrain): the surface carries straight on. Taken as a
              // corner it would push the circle back and up at every seam, and a ball rolling over a tiled floor
              // would hop and lose speed.
              final Vertex? start = circle.supportStart, end = circle.supportEnd;
              if (start != null && end != null && !identical(start.body, poly)) {
                final double faceX = end.x - start.x, faceY = end.y - start.y;
                final double faceLength = math.sqrt(faceX * faceX + faceY * faceY);
                if (faceLength > 1e-9 && (start.body?.parent.isStatic ?? false)) {
                  final double faceNormalX = faceY / faceLength, faceNormalY = -faceX / faceLength;
                  final double offLine = (closestX - start.x) * faceNormalX + (closestY - start.y) * faceNormalY;
                  final double along = ((closestX - start.x) * faceX + (closestY - start.y) * faceY) / faceLength;
                  if (offLine.abs() <= _seamTolerance &&
                      (along.abs() <= _seamTolerance || (along - faceLength).abs() <= _seamTolerance)) {
                    final double height = (cx - closestX) * faceNormalX + (cy - closestY) * faceNormalY;
                    if (height >= r) {
                      // Clear of the surface: it only reached the corner, which is not there.
                      collision.collided = false;
                      return collision;
                    }
                    if (height > 0) {
                      normalX = faceNormalX;
                      normalY = faceNormalY;
                      minDist = height;
                      closestX = cx - faceNormalX * height;
                      closestY = cy - faceNormalY * height;
                    }
                  }
                }
              }
            }
          }
        }
      } else {
        // The centre sits exactly on an edge: use that edge's outward normal
        // (vertices are clockwise, so it is the edge rotated a quarter turn).
        final double edgeLength = math.sqrt(closestEdgeX * closestEdgeX + closestEdgeY * closestEdgeY);
        if (edgeLength > 1e-9) {
          normalX = closestEdgeY / edgeLength;
          normalY = -closestEdgeX / edgeLength;
        } else {
          normalX = 0;
          normalY = -1;
        }
      }
    }

    // With the centre inside, the circle has to travel its radius plus the
    // centre's distance to the edge to get out.
    // (Negative across the hair of daylight that is still a contact: see circleCircle.)
    final double depth = centerInside ? r + minDist : r - minDist;

    // Engine convention (see SAT.collides): the normal points from bodyB
    // towards bodyA. The outward normal pushes the circle out of the polygon,
    // so it is already right when the circle is bodyA, and reversed otherwise.
    // (Comparing body centres instead would pick the wrong side for a circle
    // deep inside an asymmetric polygon.)
    if (!aIsCircle) {
      normalX = -normalX;
      normalY = -normalY;
    }

    final Vector normal = collision.normal ??= Vector(0, 0);
    normal.x = normalX;
    normal.y = normalY;
    final Vector tangent = collision.tangent ??= Vector(0, 0);
    tangent.x = -normalY;
    tangent.y = normalX;
    final Vector penetration = collision.penetration ??= Vector(0, 0);
    penetration.x = normalX * depth;
    penetration.y = normalY * depth;

    collision
      ..collided = true
      ..depth = depth
      ..axisBody = null
      ..axisNumber = null
      ..isCircleContact = true
      ..supports = [Vertex(x: closestX, y: closestY, index: circle.id, body: poly)]
      ..parentA = collision.bodyA.parent
      ..parentB = collision.bodyB.parent;

    // On a face of a static body: the solver sees to it that the circle's centre is in front of that face at the
    // end of this step, whatever the bodies around it do (see Resolver.postSolvePosition). A sensor holds nothing.
    if (inStep &&
        collision.faceStart != null &&
        identical(collision.faceStart!.body, poly) &&
        polyParent.isStatic &&
        !poly.isSensor &&
        !circle.isSensor) {
      if (circleParent.heldCollision == null) {
        circleParent.heldCollision = collision;
      } else if (!identical(circleParent.heldCollision, collision)) {
        circleParent.heldCollision2 = collision;
      }
    }

    return collision;
  }
}
