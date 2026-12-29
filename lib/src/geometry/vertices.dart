import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/utils/common.dart';

import 'vector.dart';

/// Helpers for creating and manipulating sets of vertices (convex polygons).
///
/// A set of vertices is a `List<Vertex>` in clockwise order. Most methods
/// mutate the list they are given and return it, mirroring `Matter.Vertices`.
abstract final class Vertices {
  /// Creates [Vertex] objects from [points], indexed in order and owned by
  /// [body] (if given).
  static List<Vertex> create(List<Vector> points, [Body? body]) {
    final vertices = <Vertex>[];
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      vertices.add(Vertex(x: point.x, y: point.y, index: i, body: body, isInternal: false));
    }
    return vertices;
  }

  /// Parses a path string of `x y` pairs (optionally prefixed with `L`, as in
  /// an SVG path) into vertices.
  ///
  /// ```dart
  /// final arrow = Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50');
  /// ```
  static List<Vertex> fromPath(String path, [Body? body]) {
    final pattern = RegExp(r'L?\s*([-\d.e]+)[\s,]*([-\d.e]+)*', caseSensitive: false);
    final points = <Vector>[];
    for (final match in pattern.allMatches(path)) {
      final x = double.tryParse(match.group(1) ?? '');
      final y = double.tryParse(match.group(2) ?? '');
      if (x == null || y == null) continue;
      points.add(Vector(x, y));
    }
    return create(points, body);
  }

  /// The centre of mass (centroid) of the polygon.
  static Vector centre(List<Vector> vertices) {
    final double area = Vertices.area(vertices, true);
    double cx = 0;
    double cy = 0;

    for (var i = 0; i < vertices.length; i++) {
      final int j = (i + 1) % vertices.length;
      final Vector a = vertices[i];
      final Vector b = vertices[j];
      final double cross = a.x * b.y - a.y * b.x;
      cx += (a.x + b.x) * cross;
      cy += (a.y + b.y) * cross;
    }

    return Vector(cx / (6 * area), cy / (6 * area));
  }

  /// The average of the vertex positions.
  static Vector mean(List<Vector> vertices) {
    double x = 0;
    double y = 0;

    for (var i = 0; i < vertices.length; i++) {
      x += vertices[i].x;
      y += vertices[i].y;
    }

    return Vector(x / vertices.length, y / vertices.length);
  }

  /// The area of the polygon. Pass [signed] to keep the winding sign.
  static double area(List<Vector> vertices, [bool signed = false]) {
    double area = 0;
    int j = vertices.length - 1;

    for (int i = 0; i < vertices.length; i++) {
      area += (vertices[j].x - vertices[i].x) * (vertices[j].y + vertices[i].y);
      j = i;
    }
    if (signed) return area / 2;

    return (area / 2).abs();
  }

  /// The moment of inertia of the polygon for the given [mass].
  ///
  /// The vertices must be positioned around the origin.
  static double inertia(List<Vector> vertices, double mass) {
    double numerator = 0;
    double denominator = 0;

    for (var n = 0; n < vertices.length; n++) {
      final int j = (n + 1) % vertices.length;
      final Vector vj = vertices[j];
      final Vector vn = vertices[n];
      final double cross = (vj.x * vn.y - vj.y * vn.x).abs();
      numerator += cross * ((vj.x * vj.x + vj.y * vj.y) + (vj.x * vn.x + vj.y * vn.y) + (vn.x * vn.x + vn.y * vn.y));
      denominator += cross;
    }

    return (mass / 6) * (numerator / denominator);
  }

  /// Translates [vertices] in place by [vector] (times [scalar], if given).
  static List<Vertex> translate(List<Vertex> vertices, Vector vector, [double? scalar]) {
    final double tx = scalar != null ? vector.x * scalar : vector.x;
    final double ty = scalar != null ? vector.y * scalar : vector.y;

    for (int i = 0; i < vertices.length; i++) {
      final Vertex vertex = vertices[i];
      vertex.x += tx;
      vertex.y += ty;
    }

    return vertices;
  }

  /// Rotates [vertices] in place by [angle] radians about [point].
  static List<Vertex> rotate(List<Vertex> vertices, double angle, Vector point) {
    if (angle == 0) return vertices;
    final double cos = math.cos(angle), sin = math.sin(angle);
    final double px = point.x, py = point.y;

    for (int i = 0; i < vertices.length; i++) {
      final Vertex vertex = vertices[i];
      final double dx = vertex.x - px, dy = vertex.y - py;

      vertex.x = px + (dx * cos - dy * sin);
      vertex.y = py + (dx * sin + dy * cos);
    }

    return vertices;
  }

  /// Returns true if [point] is inside the convex polygon [vertices].
  static bool contains(List<Vector> vertices, Vector point) {
    final int length = vertices.length;
    if (length == 0) return false;
    final double px = point.x, py = point.y;
    Vector vertex = vertices[length - 1];

    for (var i = 0; i < length; i++) {
      final Vector next = vertices[i];
      if ((px - vertex.x) * (next.y - vertex.y) + (py - vertex.y) * (vertex.x - next.x) > 0) {
        return false;
      }
      vertex = next;
    }

    return true;
  }

  /// Scales [vertices] in place from [point] (defaults to their centre).
  static List<Vertex> scale(List<Vertex> vertices, double scaleX, double scaleY, [Vector? point]) {
    if (scaleX == 1 && scaleY == 1) return vertices;
    point ??= Vertices.centre(vertices);

    for (var i = 0; i < vertices.length; i++) {
      final Vertex vertex = vertices[i];
      final double dx = vertex.x - point.x;
      final double dy = vertex.y - point.y;
      vertex.x = point.x + dx * scaleX;
      vertex.y = point.y + dy * scaleY;
    }

    return vertices;
  }

  /// Returns a new set of vertices with rounded (chamfered) corners.
  ///
  /// [radius] gives the corner radius per vertex; the last value is reused
  /// when there are more vertices than radii. [quality] is the number of
  /// segments per corner (`-1` picks one automatically, clamped between
  /// [qualityMin] and [qualityMax]).
  static List<Vertex> chamfer(
    List<Vertex> vertices, {
    List<double> radius = const [8],
    double quality = -1,
    double qualityMin = 2,
    double qualityMax = 14,
  }) {
    if (radius.isEmpty) radius = const [8];
    final List<Vertex> newVertices = [];

    for (var i = 0; i < vertices.length; i++) {
      final Vertex prevVertex = vertices[i - 1 >= 0 ? i - 1 : vertices.length - 1];
      final Vertex vertex = vertices[i];
      final Vertex nextVertex = vertices[(i + 1) % vertices.length];
      final double currentRadius = radius[i < radius.length ? i : radius.length - 1];

      if (currentRadius == 0) {
        newVertices.add(Vertex(x: vertex.x, y: vertex.y, index: newVertices.length));
        continue;
      }

      final Vector prevNormal = Vector(vertex.y - prevVertex.y, prevVertex.x - vertex.x).normalise();
      final Vector nextNormal = Vector(nextVertex.y - vertex.y, vertex.x - nextVertex.x).normalise();

      final double diagonalRadius = math.sqrt(2 * currentRadius * currentRadius);
      final Vector radiusVector = Vector.mult(prevNormal, currentRadius);
      final Vector midNormal = Vector.mult(Vector.add(prevNormal, nextNormal), 0.5).normalise();
      final Vector scaledVertex = Vector.sub(vertex, Vector.mult(midNormal, diagonalRadius));

      double precision = quality;

      if (quality == -1) {
        // Automatically decide precision.
        precision = math.pow(currentRadius, 0.32) * 1.75;
      }

      precision = Common.clamp(precision, qualityMin, qualityMax);

      // Use an even value for precision, more likely to reduce axes by using symmetry.
      if (precision % 2 == 1) precision += 1;

      final double alpha = math.acos(Common.clamp(Vector.dot(prevNormal, nextNormal), -1, 1));
      final double theta = alpha / precision;

      for (var j = 0; j < precision; j++) {
        final Vector point = Vector.add(radiusVector.rotate(theta * j), scaledVertex);
        newVertices.add(Vertex(x: point.x, y: point.y, index: newVertices.length));
      }
    }

    return newVertices;
  }

  /// Sorts [vertices] in place into clockwise order around their mean.
  static List<Vertex> clockwiseSort(List<Vertex> vertices) {
    final centre = mean(vertices);

    vertices.sort((vertexA, vertexB) {
      final d = Vector.angle(centre, vertexA) - Vector.angle(centre, vertexB);
      return d < 0 ? -1 : (d > 0 ? 1 : 0);
    });

    return vertices;
  }

  /// Returns true if the polygon is convex, false if concave, or null when
  /// that cannot be determined (fewer than 3 vertices, or all collinear).
  static bool? isConvex(List<Vector> vertices) {
    // http://paulbourke.net/geometry/polygonmesh/
    // Copyright (c) Paul Bourke (use permitted)

    int flag = 0;
    final int n = vertices.length;

    if (n < 3) return null;

    for (int i = 0; i < n; i++) {
      final int j = (i + 1) % n;
      final int k = (i + 2) % n;
      double z = (vertices[j].x - vertices[i].x) * (vertices[k].y - vertices[j].y);
      z -= (vertices[j].y - vertices[i].y) * (vertices[k].x - vertices[j].x);

      if (z < 0) {
        flag |= 1;
      } else if (z > 0) {
        flag |= 2;
      }

      if (flag == 3) {
        return false;
      }
    }

    if (flag != 0) {
      return true;
    } else {
      return null;
    }
  }

  /// Returns the convex hull of [vertices] in clockwise order.
  static List<Vertex> hull(List<Vertex> vertices) {
    // http://geomalgorithms.com/a10-_hull-1.html

    if (vertices.isEmpty) return <Vertex>[];
    final upper = <Vertex>[], lower = <Vertex>[];

    // Sort vertices on x-axis (y-axis for ties).
    vertices = vertices.sublist(0);
    vertices.sort((vertexA, vertexB) {
      final dx = vertexA.x - vertexB.x;
      final d = dx != 0 ? dx : vertexA.y - vertexB.y;
      return d < 0 ? -1 : (d > 0 ? 1 : 0);
    });

    // Build lower hull.
    for (var i = 0; i < vertices.length; i += 1) {
      final vertex = vertices[i];

      while (lower.length >= 2 && Vector.cross3(lower[lower.length - 2], lower[lower.length - 1], vertex) <= 0) {
        lower.removeLast();
      }

      lower.add(vertex);
    }

    // Build upper hull.
    for (var i = vertices.length - 1; i >= 0; i -= 1) {
      final vertex = vertices[i];

      while (upper.length >= 2 && Vector.cross3(upper[upper.length - 2], upper[upper.length - 1], vertex) <= 0) {
        upper.removeLast();
      }

      upper.add(vertex);
    }

    // Concatenation of the lower and upper hulls gives the convex hull.
    // Omit last points because they are repeated at the beginning of the other list.
    upper.removeLast();
    lower.removeLast();
    upper.addAll(lower);
    return upper;
  }

  /// The outlines of a Flutter [path] as lists of points, one per contour, ready for `Bodies.fromVertexSets`.
  ///
  /// ```dart
  /// final path = Path()..addRRect(RRect.fromLTRBR(0, 0, 120, 60, const Radius.circular(20)));
  /// final List<List<Vector>> outlines = Vertices.outlines(path);
  /// final body = Bodies.fromVertexSets(200, 100, outlines);
  /// ```
  ///
  /// Curves become short straight edges that stay within [tolerance] (in the path's units) of the true shape:
  /// a smaller tolerance follows curves more closely with more points. Sharp corners are kept exactly, and
  /// straight edges cost no extra points.
  ///
  /// A contour that lies inside another one (a hole, such as the inside of the letter "O") is left out, so the
  /// shape is solid. Open contours are closed with a straight edge; contours shorter than a few units are skipped.
  /// `Bodies.fromPath` wraps this.
  static List<List<Vector>> outlines(ui.Path path, {double tolerance = 0.5}) {
    if (!(tolerance > 0)) throw ArgumentError.value(tolerance, 'tolerance', 'must be greater than 0');

    final List<List<Vector>> contours = <List<Vector>>[];
    for (final ui.PathMetric metric in path.computeMetrics()) {
      final List<Vector> points = _sampleContour(metric, tolerance);
      if (points.length < 3) continue;
      final List<Vector> simple = simplify(points, tolerance);
      if (simple.length >= 3 && area(simple) > 0) contours.add(simple);
    }

    // Leave out holes: contours whose points lie inside a bigger contour.
    final List<double> areas = <double>[for (final List<Vector> contour in contours) area(contour)];
    return <List<Vector>>[
      for (int i = 0; i < contours.length; i++)
        if (!_isHole(i, contours, areas)) contours[i],
    ];
  }

  static bool _isHole(int index, List<List<Vector>> contours, List<double> areas) {
    for (int other = 0; other < contours.length; other++) {
      if (other == index || areas[other] <= areas[index]) continue;
      if (contours[index].every((Vector point) => _insideOutline(contours[other], point))) return true;
    }
    return false;
  }

  /// Whether [point] is inside the polygon [outline], which may be concave (even-odd rule).
  static bool _insideOutline(List<Vector> outline, Vector point) {
    bool inside = false;
    for (int i = 0, j = outline.length - 1; i < outline.length; j = i++) {
      final Vector a = outline[i], b = outline[j];
      if ((a.y > point.y) != (b.y > point.y) && point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Walks along one contour of a path and returns points on it: evenly spaced ones, plus the exact position of
  /// every sharp corner, which even spacing would otherwise cut off.
  static List<Vector> _sampleContour(ui.PathMetric metric, double tolerance) {
    final double length = metric.length;
    if (!(length > tolerance * 4)) return const <Vector>[];

    // Close enough together that the straight line between two samples stays within the tolerance on any curve
    // worth following, but never so many that a huge path takes long.
    final int count = (length / math.max(tolerance, 0.25)).ceil().clamp(16, 4000);
    final List<Vector> points = <Vector>[];

    ui.Tangent? previous;
    double previousOffset = 0;
    // The last sample (the end of the contour) is only a point of its own on an open contour; on a closed one it
    // is the starting point again, and is used only to find a corner just before it.
    for (int i = 0; i <= count; i++) {
      final double offset = length * i / count;
      final ui.Tangent? tangent = metric.getTangentForOffset(offset);
      if (tangent == null) continue;

      if (previous != null && _turn(previous, tangent) > _cornerAngle) {
        final ui.Tangent? corner = _findCorner(metric, previousOffset, previous, offset, tangent);
        if (corner != null) points.add(Vector(corner.position.dx, corner.position.dy));
      }
      if (i < count || !metric.isClosed) points.add(Vector(tangent.position.dx, tangent.position.dy));
      previous = tangent;
      previousOffset = offset;
    }

    // A closed contour ends where it began: drop the repeated point.
    while (points.length > 1 && _distanceSquared(points.first, points.last) < 1e-6) {
      points.removeLast();
    }
    return points;
  }

  /// A change of direction larger than this between two neighbouring samples is treated as a corner.
  static const double _cornerAngle = 0.3;

  /// The angle between the directions of two tangents, in radians (0 to pi).
  static double _turn(ui.Tangent a, ui.Tangent b) {
    final double cross = a.vector.dx * b.vector.dy - a.vector.dy * b.vector.dx;
    final double dot = a.vector.dx * b.vector.dx + a.vector.dy * b.vector.dy;
    return math.atan2(cross, dot).abs();
  }

  /// Narrows down where between two samples the direction of the contour jumps, by bisection.
  static ui.Tangent? _findCorner(
    ui.PathMetric metric,
    double low,
    ui.Tangent lowTangent,
    double high,
    ui.Tangent highTangent,
  ) {
    ui.Tangent? result;
    for (int i = 0; i < 20; i++) {
      final double middle = (low + high) / 2;
      final ui.Tangent? tangent = metric.getTangentForOffset(middle);
      if (tangent == null) break;
      if (_turn(lowTangent, tangent) < _turn(tangent, highTangent)) {
        low = middle;
        lowTangent = tangent;
      } else {
        high = middle;
        highTangent = tangent;
      }
      result = tangent;
    }
    return result;
  }

  static double _distanceSquared(Vector a, Vector b) => (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y);

  /// Reduces the closed outline [points] to the fewest points that stay within [tolerance] of it
  /// (Douglas-Peucker). Returns a new list; [points] is not modified.
  ///
  /// ```dart
  /// // 200 points around a rounded shape become a couple of dozen.
  /// final List<Vector> light = Vertices.simplify(traced, 1.0);
  /// ```
  ///
  /// Use it on outlines traced from images or sampled from curves before `Bodies.fromVertices`: collision
  /// detection gets faster and steadier with fewer, longer edges.
  static List<Vector> simplify(List<Vector> points, double tolerance) {
    if (points.length <= 3) return List<Vector>.of(points);

    // Split the loop at two points that are certain to stay: the first one and the one farthest from it.
    int far = 0;
    double farDistance = -1;
    for (int i = 1; i < points.length; i++) {
      final double distance = _distanceSquared(points[0], points[i]);
      if (distance > farDistance) {
        farDistance = distance;
        far = i;
      }
    }

    final List<bool> keep = List<bool>.filled(points.length + 1, false);
    keep[0] = true;
    keep[far] = true;
    keep[points.length] = true; // the first point again, closing the loop
    Vector at(int index) => points[index % points.length];

    void reduce(int first, int last) {
      if (last - first < 2) return;
      final Vector a = at(first), b = at(last);
      int worst = -1;
      double worstDistance = tolerance * tolerance;
      for (int i = first + 1; i < last; i++) {
        final double distance = _distanceToSegmentSquared(at(i), a, b);
        if (distance > worstDistance) {
          worstDistance = distance;
          worst = i;
        }
      }
      if (worst < 0) return;
      keep[worst] = true;
      reduce(first, worst);
      reduce(worst, last);
    }

    reduce(0, far);
    reduce(far, points.length);

    final List<Vector> result = <Vector>[
      for (int i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];

    // The two split points were kept unconditionally; drop either if it turned out to lie on a straight edge.
    for (final Vector candidate in <Vector>[points[0], points[far]]) {
      if (result.length <= 3) break;
      final int index = result.indexOf(candidate);
      if (index < 0) continue;
      final Vector before = result[(index - 1 + result.length) % result.length];
      final Vector after = result[(index + 1) % result.length];
      if (_distanceToSegmentSquared(candidate, before, after) <= tolerance * tolerance * 0.25) result.removeAt(index);
    }
    return result;
  }

  static double _distanceToSegmentSquared(Vector point, Vector a, Vector b) {
    final double abx = b.x - a.x, aby = b.y - a.y;
    final double lengthSquared = abx * abx + aby * aby;
    double t = lengthSquared == 0 ? 0 : ((point.x - a.x) * abx + (point.y - a.y) * aby) / lengthSquared;
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    final double dx = point.x - a.x - abx * t, dy = point.y - a.y - aby * t;
    return dx * dx + dy * dy;
  }
}

/// A [Vector] that belongs to a body's outline.
///
/// [index] is the vertex's position within its body's vertex list and [body]
/// is the owning body (or part).
class Vertex extends Vector {
  /// Position of this vertex within its body's vertex list.
  final int index;

  /// The body (or compound part) this vertex belongs to.
  final Body? body;

  /// Whether this vertex lies on an edge shared with another part of a
  /// compound body (such edges are hidden when rendering wireframes).
  bool isInternal;

  /// Creates a vertex at ([x], [y]).
  Vertex({required double x, required double y, required this.index, this.body, this.isInternal = false}) : super(x, y);
}
