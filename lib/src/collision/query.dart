import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/collision/detector.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/factory/bodies.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';
import 'package:matter_dart/src/utils/common.dart';

/// One-off spatial queries against a list of bodies: hit testing, ray casts
/// and region lookups. Mirrors `Matter.Query`.
///
/// ```dart
/// final bodies = engine.world.allBodies();
///
/// // Which bodies are under the pointer?
/// final tapped = Query.point(bodies, Vector(120, 80));
///
/// // Is there a clear line of sight between two points?
/// final blocked = Query.ray(bodies, Vector(0, 0), Vector(400, 300)).isNotEmpty;
///
/// // What does a shot from the player hit first? Leave the player and sensors out.
/// final hit = Query.raycast(bodies, player.position, target, where: (body) => body != player && !body.isSensor);
///
/// // Everything within 120 units of an explosion.
/// final caught = Query.circle(bodies, Vector(200, 300), 120);
/// ```
///
/// [raycast], [raycastAll], [circleCast], [circle] and [ray] take a `where`
/// test that picks the bodies to consider, so the list does not have to be
/// filtered first.
abstract final class Query {
  /// Returns the collisions between [body] and each of [bodies].
  ///
  /// [body] does not need to be in the world, so this also answers "would a
  /// body placed here overlap anything?". Compound bodies are tested part by
  /// part on both sides, so a body sitting in the gap of a U shape does not
  /// count as touching it.
  static List<Collision> collides(Body body, List<Body> bodies) {
    final List<Collision> collisions = [];
    final List<Body> probeParts = body.parts;
    final int firstProbePart = probeParts.length == 1 ? 0 : 1;

    for (int index = 0; index < bodies.length; index++) {
      final Body bodyA = bodies[index];
      if (identical(bodyA, body)) continue;
      if (!bodyA.bounds.overlaps(body.bounds)) continue;

      bool found = false;
      for (int j = bodyA.parts.length == 1 ? 0 : 1; j < bodyA.parts.length && !found; j++) {
        final Body part = bodyA.parts[j];
        if (!part.bounds.overlaps(body.bounds)) continue;

        for (int k = firstProbePart; k < probeParts.length; k++) {
          final Body probe = probeParts[k];
          if (!part.bounds.overlaps(probe.bounds)) continue;
          final collision = Detector.collides(part, probe);
          if (collision.collided) {
            collisions.add(collision);
            found = true;
            break;
          }
        }
      }
    }

    return collisions;
  }

  /// Casts a ray segment from [startPoint] to [endPoint] and returns a
  /// collision for every body it crosses. [rayWidth] makes the ray thicker,
  /// and [where], if given, picks the bodies to test.
  ///
  /// In each result `bodyA` and `bodyB` are both the convex shape that was
  /// hit: the body itself, or for a compound body the first of its parts the
  /// ray crosses, with the body in `parentA` / `parentB`. Results are not
  /// sorted by distance and carry no intersection point; use [raycast] for
  /// the nearest hit and [raycastAll] for every hit in order.
  static List<Collision> ray(
    List<Body> bodies,
    Vector startPoint,
    Vector endPoint, [
    double? rayWidth,
    bool Function(Body body)? where,
  ]) {
    rayWidth = rayWidth ?? 1e-100;

    final double rayAngle = Vector.angle(startPoint, endPoint);
    final double rayLength = Vector.sub(startPoint, endPoint).magnitude();
    final double rayX = (endPoint.x + startPoint.x) * 0.5;
    final double rayY = (endPoint.y + startPoint.y) * 0.5;

    final Body ray = Bodies.rectangle(rayX, rayY, rayLength, rayWidth, BodyOptions(angle: rayAngle));
    // The ray body is thrown away: do not let every cast use up a body id.
    ID.instance.reclaim(ray.id);

    final List<Collision> collisions = [];
    final double halfWidth = rayWidth / 2;

    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      if (!body.bounds.overlaps(ray.bounds)) continue;
      if (where != null && !where(body)) continue;

      for (int j = body.parts.length == 1 ? 0 : 1; j < body.parts.length; j++) {
        final Body part = body.parts[j];
        if (!part.bounds.overlaps(ray.bounds)) continue;

        final double? radius = part.circleRadius;
        Collision? collision;
        if (radius != null) {
          // A circle is hit when its centre is within its radius of the segment. The collision detector is not used
          // here: it reasons about how a moving circle entered a shape, which has no meaning for a ray.
          final double reach = radius + halfWidth;
          if (_distanceToSegmentSquared(part.position, startPoint, endPoint) <= reach * reach) {
            collision = Collision(collided: true, bodyA: part, bodyB: part, isCircleContact: true);
          }
        } else {
          final Collision candidate = Detector.collides(part, ray);
          if (candidate.collided) collision = candidate;
        }
        if (collision == null) continue;

        collision.bodyA = part;
        collision.bodyB = part;
        collision.parentA = part.parent;
        collision.parentB = part.parent;
        collisions.add(collision);
        break;
      }
    }

    return collisions;
  }

  /// Squared distance from [point] to the segment from [a] to [b].
  static double _distanceToSegmentSquared(Vector point, Vector a, Vector b) {
    final double abx = b.x - a.x, aby = b.y - a.y;
    final double apx = point.x - a.x, apy = point.y - a.y;
    final double lengthSquared = abx * abx + aby * aby;
    double t = lengthSquared == 0 ? 0 : (apx * abx + apy * aby) / lengthSquared;
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    final double dx = apx - abx * t, dy = apy - aby * t;
    return dx * dx + dy * dy;
  }

  /// Casts a ray from [startPoint] to [endPoint] and returns the nearest
  /// hit, or null if nothing is in the way.
  ///
  /// A body that contains [startPoint] is hit where the ray leaves it, so
  /// leave the body you are casting from out with [where] (which also serves
  /// to ignore sensors, or to look at one kind of body only):
  ///
  /// ```dart
  /// final hit = Query.raycast(engine.world.allBodies(), gun.position, target, where: (body) => body != gun);
  /// if (hit != null) print('hit ${hit.body.label} at ${hit.point}');
  /// ```
  static RaycastHit? raycast(List<Body> bodies, Vector startPoint, Vector endPoint, {bool Function(Body body)? where}) {
    final Bounds rayBounds = _segmentBounds(startPoint, endPoint);
    RaycastHit? best;
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      if (!body.bounds.overlaps(rayBounds)) continue;
      if (where != null && !where(body)) continue;
      final RaycastHit? hit = _raycastBody(body, startPoint, endPoint, rayBounds, best?.fraction ?? double.infinity);
      if (hit != null) best = hit;
    }
    return best;
  }

  /// Casts a ray from [startPoint] to [endPoint] and returns one hit for
  /// every body it meets, nearest first: where it enters each (or leaves it,
  /// for a body that contains [startPoint]). [where], if given, picks the
  /// bodies to test.
  ///
  /// ```dart
  /// // A laser that goes through glass: everything up to the first body that is not glass.
  /// for (final hit in Query.raycastAll(bodies, from, to)) {
  ///   print('${hit.body.label} at ${hit.point}');
  ///   if (hit.body.label != 'glass') break;
  /// }
  /// ```
  static List<RaycastHit> raycastAll(
    List<Body> bodies,
    Vector startPoint,
    Vector endPoint, {
    bool Function(Body body)? where,
  }) {
    final Bounds rayBounds = _segmentBounds(startPoint, endPoint);
    final List<RaycastHit> hits = <RaycastHit>[];
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      if (!body.bounds.overlaps(rayBounds)) continue;
      if (where != null && !where(body)) continue;
      final RaycastHit? hit = _raycastBody(body, startPoint, endPoint, rayBounds, double.infinity);
      if (hit != null) hits.add(hit);
    }
    hits.sort((RaycastHit a, RaycastHit b) => a.fraction.compareTo(b.fraction));
    return hits;
  }

  /// Moves a circle of [radius] from [startPoint] to [endPoint] and returns
  /// the first body it would touch, or null if the way is clear: a ray cast
  /// for something that has a size, such as a ball.
  ///
  /// In the result, `fraction` is how far along the way the circle's
  /// **centre** is when it touches, so `start + (end - start) * fraction` is
  /// where to draw the ball at the bounce; `point` is where the two touch,
  /// on the surface of the body; and `normal` points from there to the
  /// circle's centre. The result is exact for circles and for the edges and
  /// corners of polygons. No probe body is made.
  ///
  /// ```dart
  /// // The aim line of a ball of radius 10, with one bounce.
  /// final hit = Query.circleCast(bodies, ball.position, target, 10, where: (body) => body != ball);
  /// if (hit != null) {
  ///   final Vector at = ball.position + (target - ball.position) * hit.fraction;
  ///   final Vector d = (target - ball.position).normalise();
  ///   final double dot = d.x * hit.normal.x + d.y * hit.normal.y;
  ///   final Vector bounce = Vector(d.x - 2 * dot * hit.normal.x, d.y - 2 * dot * hit.normal.y);
  /// }
  /// ```
  ///
  /// A body the circle already overlaps at [startPoint] is reported at
  /// fraction 0, at the point of the body nearest to the circle's centre:
  /// leave the body you are casting from out with [where]. With a [radius]
  /// of 0 this is [raycast].
  static RaycastHit? circleCast(
    List<Body> bodies,
    Vector startPoint,
    Vector endPoint,
    double radius, {
    bool Function(Body body)? where,
  }) {
    if (!(radius > 0)) return raycast(bodies, startPoint, endPoint, where: where);

    final Bounds swept = Bounds.fromLTRB(
      math.min(startPoint.x, endPoint.x) - radius,
      math.min(startPoint.y, endPoint.y) - radius,
      math.max(startPoint.x, endPoint.x) + radius,
      math.max(startPoint.y, endPoint.y) + radius,
    );
    final double dx = endPoint.x - startPoint.x, dy = endPoint.y - startPoint.y;

    RaycastHit? best;
    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      if (!body.bounds.overlaps(swept)) continue;
      if (where != null && !where(body)) continue;

      for (int j = body.parts.length == 1 ? 0 : 1; j < body.parts.length; j++) {
        final Body part = body.parts[j];
        if (!part.bounds.overlaps(swept)) continue;
        final RaycastHit? hit =
            part.circleRadius != null
                ? _castAtCircle(body, part, startPoint, dx, dy, radius, best?.fraction ?? double.infinity)
                : _castAtPolygon(body, part, startPoint, dx, dy, radius, best?.fraction ?? double.infinity);
        if (hit != null) best = hit;
      }
    }
    return best;
  }

  /// A circle of [radius] moving by ([dx], [dy]) from [start] against the circle [part].
  static RaycastHit? _castAtCircle(
    Body body,
    Body part,
    Vector start,
    double dx,
    double dy,
    double radius,
    double nearerThan,
  ) {
    final double partRadius = part.circleRadius!;
    final double reach = partRadius + radius;
    final double fx = start.x - part.position.x, fy = start.y - part.position.y;
    final double apart = fx * fx + fy * fy - reach * reach;

    double t = 0, centreX = start.x, centreY = start.y;
    if (apart > 0) {
      // Solve |start + t * d - centre|^2 = (R + r)^2 for the smaller t: where the two first touch.
      final double a = dx * dx + dy * dy, b = 2 * (fx * dx + fy * dy);
      if (a == 0 || b >= 0) return null;
      final double discriminant = b * b - 4 * a * apart;
      if (discriminant <= 0) return null;
      t = (-b - math.sqrt(discriminant)) / (2 * a);
      if (t > 1) return null;
      centreX = start.x + dx * t;
      centreY = start.y + dy * t;
    }
    if (!(t < nearerThan)) return null;

    Vector normal = Vector(centreX - part.position.x, centreY - part.position.y).normalise();
    // Centre on centre: any way out is as good as another; back the way it came, or up.
    if (normal.x == 0 && normal.y == 0) normal = dx == 0 && dy == 0 ? Vector(0, -1) : Vector(-dx, -dy).normalise();
    return RaycastHit(
      body: body,
      part: part,
      point: Vector(part.position.x + normal.x * partRadius, part.position.y + normal.y * partRadius),
      normal: normal,
      fraction: t,
    );
  }

  /// A circle of [radius] moving by ([dx], [dy]) from [start] against the convex polygon [part]: against each of
  /// its edges moved outwards by the radius, and each of its corners grown into a circle of the radius.
  static RaycastHit? _castAtPolygon(
    Body body,
    Body part,
    Vector start,
    double dx,
    double dy,
    double radius,
    double nearerThan,
  ) {
    final List<Vertex> vertices = part.vertices;
    final int count = vertices.length;
    if (count == 0) return null;

    // Already touching at the start?
    double nearest = double.infinity, nearestX = 0, nearestY = 0;
    for (int i = 0; i < count; i++) {
      final Vertex a = vertices[i], b = vertices[(i + 1) % count];
      final double abx = b.x - a.x, aby = b.y - a.y;
      final double lengthSquared = abx * abx + aby * aby;
      double along = lengthSquared == 0 ? 0 : ((start.x - a.x) * abx + (start.y - a.y) * aby) / lengthSquared;
      if (along < 0) along = 0;
      if (along > 1) along = 1;
      final double px = a.x + abx * along, py = a.y + aby * along;
      final double squared = (start.x - px) * (start.x - px) + (start.y - py) * (start.y - py);
      if (squared < nearest) {
        nearest = squared;
        nearestX = px;
        nearestY = py;
      }
    }
    final bool inside = Vertices.contains(vertices, start);
    if (inside || nearest <= radius * radius) {
      if (!(0 < nearerThan)) return null;
      Vector normal = Vector(start.x - nearestX, start.y - nearestY).normalise();
      // From inside, the way out is towards the nearest edge, not away from it.
      if (inside) normal = Vector(-normal.x, -normal.y);
      if (normal.x == 0 && normal.y == 0) normal = dx == 0 && dy == 0 ? Vector(0, -1) : Vector(-dx, -dy).normalise();
      return RaycastHit(body: body, part: part, point: Vector(nearestX, nearestY), normal: normal, fraction: 0);
    }

    final double travelSquared = dx * dx + dy * dy;
    if (travelSquared == 0) return null;

    double bestT = nearerThan < 1 ? nearerThan : 1.0000000001;
    double pointX = 0, pointY = 0, normalX = 0, normalY = 0;
    bool found = false;
    for (int i = 0; i < count; i++) {
      final Vertex a = vertices[i], b = vertices[(i + 1) % count];

      // The edge, moved outwards by the radius. Vertices are clockwise (y down): outwards is (ey, -ex).
      final double ex = b.x - a.x, ey = b.y - a.y;
      final double length = math.sqrt(ex * ex + ey * ey);
      if (length > 0) {
        final double nx = ey / length, ny = -ex / length;
        final double approach = dx * nx + dy * ny;
        final double height = (start.x - a.x) * nx + (start.y - a.y) * ny - radius;
        if (approach < 0 && height >= 0) {
          final double t = height / -approach;
          if (t < bestT) {
            final double cx = start.x + dx * t, cy = start.y + dy * t;
            final double along = ((cx - a.x) * ex + (cy - a.y) * ey) / (length * length);
            if (along >= 0 && along <= 1) {
              bestT = t;
              found = true;
              pointX = cx - nx * radius;
              pointY = cy - ny * radius;
              normalX = nx;
              normalY = ny;
            }
          }
        }
      }

      // The corner, grown into a circle of the radius.
      final double fx = start.x - a.x, fy = start.y - a.y;
      final double c = 2 * (fx * dx + fy * dy);
      if (c < 0) {
        final double discriminant = c * c - 4 * travelSquared * (fx * fx + fy * fy - radius * radius);
        if (discriminant > 0) {
          final double t = (-c - math.sqrt(discriminant)) / (2 * travelSquared);
          if (t >= 0 && t < bestT) {
            bestT = t;
            found = true;
            pointX = a.x;
            pointY = a.y;
            normalX = (start.x + dx * t - a.x) / radius;
            normalY = (start.y + dy * t - a.y) / radius;
          }
        }
      }
    }
    if (!found || bestT > 1) return null;
    return RaycastHit(
      body: body,
      part: part,
      point: Vector(pointX, pointY),
      normal: Vector(normalX, normalY),
      fraction: bestT,
    );
  }

  static Bounds _segmentBounds(Vector a, Vector b) {
    return Bounds.fromLTRB(math.min(a.x, b.x), math.min(a.y, b.y), math.max(a.x, b.x), math.max(a.y, b.y));
  }

  /// The nearest point at which the segment from [startPoint] to [endPoint] meets [body], if that is nearer than
  /// [nearerThan] (a fraction of the segment), or null.
  static RaycastHit? _raycastBody(Body body, Vector startPoint, Vector endPoint, Bounds rayBounds, double nearerThan) {
    final double dx = endPoint.x - startPoint.x;
    final double dy = endPoint.y - startPoint.y;
    RaycastHit? best;
    double bestFraction = nearerThan;

    for (int j = body.parts.length == 1 ? 0 : 1; j < body.parts.length; j++) {
      final Body part = body.parts[j];
      if (!part.bounds.overlaps(rayBounds)) continue;

      final double? radius = part.circleRadius;
      if (radius != null) {
        // Solve |start + t * d - centre|^2 = r^2 for the smallest t in [0, 1].
        final double fx = startPoint.x - part.position.x;
        final double fy = startPoint.y - part.position.y;
        final double a = dx * dx + dy * dy;
        if (a == 0) continue;
        final double b = 2 * (fx * dx + fy * dy);
        final double c = fx * fx + fy * fy - radius * radius;
        final double discriminant = b * b - 4 * a * c;
        if (discriminant < 0) continue;
        final double root = math.sqrt(discriminant);
        double t = (-b - root) / (2 * a);
        if (t < 0) t = (-b + root) / (2 * a);
        if (t < 0 || t > 1) continue;
        if (t < bestFraction) {
          final Vector point = Vector(startPoint.x + dx * t, startPoint.y + dy * t);
          Vector normal = Vector(point.x - part.position.x, point.y - part.position.y).normalise();
          // Cast from inside the circle: face the ray origin, as polygon edges do.
          if (normal.x * dx + normal.y * dy > 0) normal = Vector(-normal.x, -normal.y);
          bestFraction = t;
          best = RaycastHit(body: body, part: part, point: point, normal: normal, fraction: t);
        }
        continue;
      }

      final List<Vertex> vertices = part.vertices;
      for (int i = 0; i < vertices.length; i++) {
        final Vertex v1 = vertices[i];
        final Vertex v2 = vertices[(i + 1) % vertices.length];
        final double ex = v2.x - v1.x;
        final double ey = v2.y - v1.y;
        final double denominator = dx * ey - dy * ex;
        if (denominator == 0) continue;
        final double t = ((v1.x - startPoint.x) * ey - (v1.y - startPoint.y) * ex) / denominator;
        final double u = ((v1.x - startPoint.x) * dy - (v1.y - startPoint.y) * dx) / denominator;
        if (t < 0 || t > 1 || u < 0 || u > 1) continue;
        if (t < bestFraction) {
          // Edge normal, flipped to face the ray origin.
          Vector normal = Vector(ey, -ex).normalise();
          if (normal.x * dx + normal.y * dy > 0) normal = Vector(-normal.x, -normal.y);
          bestFraction = t;
          best = RaycastHit(
            body: body,
            part: part,
            point: Vector(startPoint.x + dx * t, startPoint.y + dy * t),
            normal: normal,
            fraction: t,
          );
        }
      }
    }

    return best;
  }

  /// Returns the bodies that overlap the disc of [radius] around [centre]:
  /// the bodies within reach of an explosion, a magnet, a pick-up or a brush.
  ///
  /// The test is exact (circles by their radius, polygons by their outline,
  /// compound bodies part by part) and needs no probe body. [where], if
  /// given, picks the bodies to test.
  ///
  /// ```dart
  /// // Push everything within 150 units away from the blast.
  /// for (final body in Query.circle(bodies, blast, 150, where: (body) => !body.isStatic)) {
  ///   final away = (body.position - blast).normalise();
  ///   body.applyForce(body.position, away * (0.05 * body.mass));
  /// }
  /// ```
  static List<Body> circle(List<Body> bodies, Vector centre, double radius, {bool Function(Body body)? where}) {
    final List<Body> result = <Body>[];
    if (!(radius >= 0)) return result;
    final Bounds reach = Bounds.fromLTRB(centre.x - radius, centre.y - radius, centre.x + radius, centre.y + radius);

    for (int i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      if (!body.bounds.overlaps(reach)) continue;
      if (where != null && !where(body)) continue;

      for (int j = body.parts.length == 1 ? 0 : 1; j < body.parts.length; j++) {
        final Body part = body.parts[j];
        if (!part.bounds.overlaps(reach)) continue;
        if (_partTouchesDisc(part, centre, radius)) {
          result.add(body);
          break;
        }
      }
    }
    return result;
  }

  static bool _partTouchesDisc(Body part, Vector centre, double radius) {
    final double? partRadius = part.circleRadius;
    if (partRadius != null) {
      final double dx = part.position.x - centre.x, dy = part.position.y - centre.y;
      final double reach = partRadius + radius;
      return dx * dx + dy * dy <= reach * reach;
    }
    final List<Vertex> vertices = part.vertices;
    if (vertices.isEmpty) return false;
    if (Vertices.contains(vertices, centre)) return true;
    for (int i = 0; i < vertices.length; i++) {
      if (_distanceToSegmentSquared(centre, vertices[i], vertices[(i + 1) % vertices.length]) <= radius * radius) {
        return true;
      }
    }
    return false;
  }

  /// Returns the bodies whose bounds overlap [bounds], or with [outside] the
  /// bodies whose bounds do not.
  static List<Body> region(List<Body> bodies, Bounds bounds, [bool outside = false]) {
    final List<Body> result = [];

    for (int i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      final bool overlaps = body.bounds.overlaps(bounds);
      if ((overlaps && !outside) || (!overlaps && outside)) {
        result.add(body);
      }
    }

    return result;
  }

  /// Returns the bodies that contain the world-space [point].
  ///
  /// This is the hit test to use for taps and drags.
  static List<Body> point(List<Body> bodies, Vector point) {
    final List<Body> result = [];

    for (int i = 0; i < bodies.length; i++) {
      final Body body = bodies[i];
      if (body.bounds.contains(point)) {
        for (int j = body.parts.length == 1 ? 0 : 1; j < body.parts.length; j++) {
          final Body part = body.parts[j];
          if (part.bounds.contains(point) && containsPoint(part, point)) {
            result.add(body);
            break;
          }
        }
      }
    }

    return result;
  }

  /// Returns true if the single convex [part] contains [point], using exact
  /// circle maths for circles.
  static bool containsPoint(Body part, Vector point) {
    final double? radius = part.circleRadius;
    if (radius != null) {
      final double dx = point.x - part.position.x;
      final double dy = point.y - part.position.y;
      return dx * dx + dy * dy <= radius * radius;
    }
    return Vertices.contains(part.vertices, point);
  }
}

/// A hit found by [Query.raycast], [Query.raycastAll] or [Query.circleCast].
class RaycastHit {
  /// The body that was hit (the parent, for compound bodies).
  final Body body;

  /// The convex part that was hit; the same as [body] for simple bodies.
  final Body part;

  /// The world-space point where the ray enters the body (or leaves it, if
  /// the ray starts inside). For a circle cast, the point on the body's
  /// surface that the circle touches.
  final Vector point;

  /// The surface normal at [point], facing back towards the ray origin. For
  /// a circle cast it points from [point] to the centre of the circle.
  final Vector normal;

  /// How far along the ray the hit is, from 0 (start) to 1 (end). For a
  /// circle cast, how far along its way the centre of the circle is when it
  /// touches the body.
  final double fraction;

  /// Creates a ray cast result.
  const RaycastHit({
    required this.body,
    required this.part,
    required this.point,
    required this.normal,
    required this.fraction,
  });
}
