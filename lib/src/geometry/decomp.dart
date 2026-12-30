// Convex decomposition ported from poly-decomp.js 0.3.0
// (https://github.com/schteppe/poly-decomp.js), Copyright (c) 2013 Stefan
// Hedman, released under the MIT License. The quick decomposition is Mark
// Bayazit's algorithm (https://mpen.ca/406/bayazit).

import 'dart:math' as math;

import 'vector.dart';

/// Convex decomposition of simple polygons (a port of poly-decomp.js).
///
/// The collision engine only understands convex shapes, so a concave outline
/// (an "L", a star, a cup, ...) has to be cut into convex pieces first.
/// `Bodies.fromVertices` does that for you and returns a ready-made compound
/// body; use this class directly when you need the pieces themselves.
///
/// ```dart
/// // An "L" shape, listed clockwise as seen on screen (y points down).
/// final outline = [
///   Vector(0, 0), Vector(40, 0), Vector(40, 80),
///   Vector(120, 80), Vector(120, 120), Vector(0, 120),
/// ];
///
/// final pieces = Decomp.quickDecomp(outline);
/// print(pieces.length); // 2: the vertical bar and the foot
/// for (final piece in pieces) {
///   print(Vertices.isConvex(piece)); // true
/// }
/// ```
///
/// A polygon is a `List<Vector>` of corner points in order around the
/// outline, without repeating the first point at the end. The polygon must
/// be *simple*: its edges may not cross each other (check with [isSimple])
/// and it may not have holes.
///
/// "Counter-clockwise" in this class means what it does in poly-decomp.js
/// and in maths textbooks, where `y` points up. On screen, where `y` points
/// down, such a polygon runs clockwise, which is also the order the rest of
/// the engine uses for body vertices.
abstract final class Decomp {
  /// The recursion limit of [quickDecomp], as in poly-decomp.js.
  static const int _maxLevel = 100;

  /// Cuts a simple [polygon] into convex pieces and returns them.
  ///
  /// Uses Bayazit's quick decomposition: fast and usually close to the
  /// smallest number of pieces, but not guaranteed to be minimal. New points
  /// may be added on the outline where a cut meets an edge.
  ///
  /// The [polygon] may be listed in either direction and is not modified.
  /// The returned pieces are new lists of new points, each counter-clockwise
  /// (see [Decomp]), and together they cover the same area as the polygon.
  /// A polygon that is already convex comes back as a single piece. Fewer
  /// than three points give an empty list.
  ///
  /// ```dart
  /// // A "U" shaped cup: two walls and a floor.
  /// final cup = [
  ///   Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60),
  ///   Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
  /// ];
  /// final pieces = Decomp.quickDecomp(cup); // 3 convex pieces
  /// ```
  ///
  /// Results are best when the outline has no repeated points: clean it with
  /// [removeDuplicatePoints] first.
  ///
  /// Bayazit's algorithm loses its way on some outlines, typically where a
  /// notch or a bump sits on an otherwise straight edge (a comb, a "T", a
  /// slab with a bump on it), and would then leave part of the polygon out.
  /// The result is therefore checked: if the pieces are not all convex or do
  /// not add up to the polygon's area, the polygon is cut into triangles
  /// instead (ear clipping) and the triangles are joined back together
  /// wherever the result stays convex. That always works for a simple
  /// polygon; it only gives more pieces than the quick way would.
  ///
  /// The result for a polygon whose edges cross is undefined: check with
  /// [isSimple], or compare the area of the pieces with that of the polygon.
  static List<List<Vector>> quickDecomp(List<Vector> polygon) {
    List<List<Vector>> pieces = <List<Vector>>[];
    if (polygon.length < 3) return pieces;

    // The algorithm needs a counter-clockwise polygon. Work on a copy of the
    // list (the points themselves are only read).
    List<Vector> working = List<Vector>.of(polygon);
    final double signedArea = _signedArea(working);
    if (signedArea < 0) working = working.reversed.toList();

    _quickDecomp(working, pieces, 0);

    // Twice the area a triangle may have and still count as flat, for an outline of this size.
    final double flat = _flatness(working);
    if (!_covers(pieces, signedArea.abs(), flat)) {
      final List<List<Vector>> clipped = _clipEars(working, flat);
      if (_covers(clipped, signedArea.abs(), flat)) pieces = clipped;
    }

    // Pieces share point objects with each other and with the input: hand
    // out independent copies.
    for (int i = 0; i < pieces.length; i++) {
      final List<Vector> piece = pieces[i];
      pieces[i] = <Vector>[for (final Vector point in piece) Vector(point.x, point.y)];
    }
    return pieces;
  }

  /// Makes sure the points of [polygon] are in counter-clockwise order (see
  /// [Decomp]), reversing the list in place if they are not.
  ///
  /// Returns true if the list was reversed. The direction is that of the
  /// outline as a whole (the sign of its area), so the outline may be concave
  /// and may repeat its first point at the end. A polygon without an area
  /// (fewer than three points, or all on one line) is left alone.
  ///
  /// ```dart
  /// final square = [Vector(0, 0), Vector(0, 10), Vector(10, 10), Vector(10, 0)];
  /// Decomp.makeCCW(square); // true: now (10,0), (10,10), (0,10), (0,0)
  /// Decomp.makeCCW(square); // false: already counter-clockwise
  /// ```
  static bool makeCCW(List<Vector> polygon) {
    final int length = polygon.length;
    if (length < 3) return false;

    // By the sign of the area, which repeated and collinear points do not upset. (poly-decomp.js looks at the turn
    // at the bottom right corner, and takes an outline whose closing point repeats that corner for clockwise.)
    if (_signedArea(polygon) >= 0) return false;
    for (int i = 0, j = length - 1; i < j; i++, j--) {
      final Vector swap = polygon[i];
      polygon[i] = polygon[j];
      polygon[j] = swap;
    }
    return true;
  }

  /// Removes, in place, the points of [polygon] that lie on a straight line
  /// between their two neighbours. Returns the number of points removed.
  ///
  /// [thresholdAngle] (radians) is how much the outline may turn at a point
  /// for it still to count as straight. With the default of 0 only exactly
  /// collinear points are removed. A negative value removes nothing. The
  /// polygon is never reduced below three points.
  ///
  /// ```dart
  /// final points = [Vector(0, 0), Vector(5, 0), Vector(10, 0), Vector(10, 10), Vector(0, 10)];
  /// Decomp.removeCollinearPoints(points); // 1: (5, 0) is gone
  /// ```
  static int removeCollinearPoints(List<Vector> polygon, [double thresholdAngle = 0]) {
    int removed = 0;
    for (int i = polygon.length - 1; polygon.length > 3 && i >= 0; --i) {
      if (_collinear(_at(polygon, i - 1), _at(polygon, i), _at(polygon, i + 1), thresholdAngle)) {
        // Remove the middle point.
        polygon.removeAt(i % polygon.length);
        removed++;
      }
    }
    return removed;
  }

  /// Removes, in place, every point of [polygon] that repeats an earlier one.
  ///
  /// Two points are the same when both their `x` and their `y` differ by at
  /// most [precision]. A negative [precision] removes nothing. This also
  /// drops the closing point of an outline that ends where it started.
  ///
  /// ```dart
  /// final points = [Vector(0, 0), Vector(10, 0), Vector(10, 10), Vector(0, 10), Vector(0, 0)];
  /// Decomp.removeDuplicatePoints(points); // the last point is removed
  /// ```
  static void removeDuplicatePoints(List<Vector> polygon, [double precision = 0]) {
    for (int i = polygon.length - 1; i >= 1; --i) {
      final Vector point = polygon[i];
      for (int j = i - 1; j >= 0; --j) {
        if (_pointsEqual(point, polygon[j], precision)) {
          polygon.removeAt(i);
          // poly-decomp.js keeps scanning here and, when a point has several
          // duplicates, removes an unrelated neighbour as well. Stop instead.
          break;
        }
      }
    }
  }

  /// Returns true if no two edges of [polygon] cross each other.
  ///
  /// Only simple polygons can be decomposed reliably. Edges that merely
  /// share a corner do not count as crossing.
  ///
  /// ```dart
  /// final bowTie = [Vector(0, 0), Vector(10, 10), Vector(10, 0), Vector(0, 10)];
  /// Decomp.isSimple(bowTie); // false
  /// ```
  static bool isSimple(List<Vector> polygon) {
    final List<Vector> path = polygon;
    final int length = path.length;

    for (int i = 0; i < length - 1; i++) {
      for (int j = 0; j < i - 1; j++) {
        if (_segmentsIntersect(path[i], path[i + 1], path[j], path[j + 1])) {
          return false;
        }
      }
    }

    // Check the segment between the last and the first point against all others.
    for (int i = 1; i < length - 2; i++) {
      if (_segmentsIntersect(path[0], path[length - 1], path[i], path[i + 1])) {
        return false;
      }
    }

    return true;
  }

  // --- the quick decomposition ---------------------------------------------

  /// Bayazit's algorithm: finds the first reflex vertex, cuts the polygon in
  /// two there and recurses. Convex polygons are appended to [result].
  static void _quickDecomp(List<Vector> poly, List<List<Vector>> result, int level) {
    final int length = poly.length;
    if (length < 3) return;

    level++;
    if (level > _maxLevel) return;

    for (int i = 0; i < length; ++i) {
      if (!_isReflex(poly, i)) continue;

      Vector upperInt = Vector(0, 0), lowerInt = Vector(0, 0);
      double upperDist = double.maxFinite, lowerDist = double.maxFinite;
      int upperIndex = 0, lowerIndex = 0, closestIndex = 0;
      final List<Vector> lowerPoly = <Vector>[], upperPoly = <Vector>[];

      final Vector prev = _at(poly, i - 1), current = poly[i], next = _at(poly, i + 1);

      // Extend the two edges meeting at the reflex vertex until they hit the
      // outline again.
      for (int j = 0; j < length; ++j) {
        if (_isLeft(prev, current, _at(poly, j)) && _isRightOn(prev, current, _at(poly, j - 1))) {
          // The line intersects with an edge: find the point of intersection.
          final Vector p = _intersection(prev, current, _at(poly, j), _at(poly, j - 1));
          if (_isRight(next, current, p)) {
            // It is inside the polygon: keep only the closest intersection.
            final double d = _squaredDistance(current, p);
            if (d < lowerDist) {
              lowerDist = d;
              lowerInt = p;
              lowerIndex = j;
            }
          }
        }
        if (_isLeft(next, current, _at(poly, j + 1)) && _isRightOn(next, current, _at(poly, j))) {
          final Vector p = _intersection(next, current, _at(poly, j), _at(poly, j + 1));
          if (_isLeft(prev, current, p)) {
            final double d = _squaredDistance(current, p);
            if (d < upperDist) {
              upperDist = d;
              upperInt = p;
              upperIndex = j;
            }
          }
        }
      }

      if (lowerIndex == (upperIndex + 1) % length) {
        // There are no vertices to connect to: choose a new (Steiner) point
        // in the middle of the edge that is in sight.
        final Vector p = Vector((lowerInt.x + upperInt.x) / 2, (lowerInt.y + upperInt.y) / 2);

        if (i < upperIndex) {
          _append(lowerPoly, poly, i, upperIndex + 1);
          lowerPoly.add(p);
          upperPoly.add(p);
          if (lowerIndex != 0) {
            _append(upperPoly, poly, lowerIndex, length);
          }
          _append(upperPoly, poly, 0, i + 1);
        } else {
          if (i != 0) {
            _append(lowerPoly, poly, i, length);
          }
          _append(lowerPoly, poly, 0, upperIndex + 1);
          lowerPoly.add(p);
          upperPoly.add(p);
          _append(upperPoly, poly, lowerIndex, i + 1);
        }
      } else {
        // Connect to the closest visible vertex within the two extensions.
        if (lowerIndex > upperIndex) {
          upperIndex += length;
        }
        double closestDist = double.maxFinite;

        if (upperIndex < lowerIndex) return;

        for (int j = lowerIndex; j <= upperIndex; ++j) {
          if (_isLeftOn(prev, current, _at(poly, j)) && _isRightOn(next, current, _at(poly, j))) {
            final double d = _squaredDistance(current, _at(poly, j));
            if (d < closestDist && _canSee2(poly, i, j)) {
              closestDist = d;
              closestIndex = j % length;
            }
          }
        }

        if (i < closestIndex) {
          _append(lowerPoly, poly, i, closestIndex + 1);
          if (closestIndex != 0) {
            _append(upperPoly, poly, closestIndex, length);
          }
          _append(upperPoly, poly, 0, i + 1);
        } else {
          if (i != 0) {
            _append(lowerPoly, poly, i, length);
          }
          _append(lowerPoly, poly, 0, closestIndex + 1);
          _append(upperPoly, poly, closestIndex, i + 1);
        }
      }

      // Solve the smallest polygon first.
      if (lowerPoly.length < upperPoly.length) {
        _quickDecomp(lowerPoly, result, level);
        _quickDecomp(upperPoly, result, level);
      } else {
        _quickDecomp(upperPoly, result, level);
        _quickDecomp(lowerPoly, result, level);
      }

      return;
    }

    // No reflex vertex: the polygon is convex.
    result.add(poly);
  }

  // --- the check, and the slower way that always works -------------------------

  /// Twice the area below which a triangle of an outline the size of [polygon] counts as flat.
  static double _flatness(List<Vector> polygon) {
    double minX = double.infinity,
        minY = double.infinity,
        maxX = double.negativeInfinity,
        maxY = double.negativeInfinity;
    for (final Vector point in polygon) {
      if (point.x < minX) minX = point.x;
      if (point.x > maxX) maxX = point.x;
      if (point.y < minY) minY = point.y;
      if (point.y > maxY) maxY = point.y;
    }
    final double size = math.max(maxX - minX, maxY - minY);
    return size.isFinite ? size * size * 1e-11 : 0;
  }

  /// Whether [pieces] are all convex and together have the area [twiceArea] / 2.
  static bool _covers(List<List<Vector>> pieces, double twiceArea, double flat) {
    double sum = 0;
    for (final List<Vector> piece in pieces) {
      for (int i = 0; i < piece.length; i++) {
        if (_triangleArea(_at(piece, i - 1), piece[i], _at(piece, i + 1)) < -flat) return false;
      }
      sum += _signedArea(piece);
    }
    return (sum - twiceArea).abs() <= twiceArea * 1e-6 + flat;
  }

  /// Cuts the simple counter-clockwise [polygon] into triangles by clipping ears, then joins the triangles back
  /// together wherever the result stays convex (Hertel and Mehlhorn). Gives what it has if the polygon turns out
  /// not to be simple.
  static List<List<Vector>> _clipEars(List<Vector> polygon, double flat) {
    final List<Vector> ring = List<Vector>.of(polygon);
    final List<List<Vector>> pieces = <List<Vector>>[];

    // An ear is a corner that turns left with no other point of the outline in its triangle. Points on the edge
    // of the triangle count as in it at first: cutting along a line through another corner would leave two parts
    // of the outline touching. If that leaves no ear at all, they are let pass.
    bool strict = true;
    while (ring.length > 3) {
      bool clipped = false;
      for (int i = 0; i < ring.length; i++) {
        final Vector a = _at(ring, i - 1 + ring.length), b = ring[i], c = _at(ring, i + 1);
        final double area = _triangleArea(a, b, c);
        if (area.abs() <= flat) {
          // Straight on, or there and back again: nothing to cut off.
          ring.removeAt(i);
          clipped = true;
          break;
        }
        if (area < 0 || _holdsPoint(ring, a, b, c, strict ? -flat : flat)) continue;
        pieces.add(<Vector>[a, b, c]);
        ring.removeAt(i);
        clipped = true;
        break;
      }
      if (clipped) {
        strict = true;
      } else if (strict) {
        strict = false;
      } else {
        break;
      }
    }
    if (ring.length == 3 && _triangleArea(ring[0], ring[1], ring[2]) > flat) pieces.add(ring);

    // Join neighbours across the cut they share while that leaves a convex piece.
    for (int i = 0; i < pieces.length; i++) {
      for (int j = i + 1; j < pieces.length; j++) {
        final List<Vector>? joined = _join(pieces[i], pieces[j], flat);
        if (joined == null) continue;
        pieces[i] = joined;
        pieces.removeAt(j);
        j = i; // the larger piece may now join ones it could not before
      }
    }
    return pieces;
  }

  /// Whether a point of [ring] other than the corners lies in the counter-clockwise triangle [a] [b] [c]: more
  /// than [slack] inside each of its edges (so a negative slack takes in the edges themselves).
  static bool _holdsPoint(List<Vector> ring, Vector a, Vector b, Vector c, double slack) {
    for (final Vector point in ring) {
      if (identical(point, a) || identical(point, b) || identical(point, c)) continue;
      // A point that repeats a corner is that corner.
      if ((point.x == a.x && point.y == a.y) ||
          (point.x == b.x && point.y == b.y) ||
          (point.x == c.x && point.y == c.y)) {
        continue;
      }
      if (_triangleArea(a, b, point) > slack &&
          _triangleArea(b, c, point) > slack &&
          _triangleArea(c, a, point) > slack) {
        return true;
      }
    }
    return false;
  }

  /// Joins two counter-clockwise pieces that share an edge into one, or returns null if they share none or the
  /// result would not be convex.
  static List<Vector>? _join(List<Vector> first, List<Vector> second, double flat) {
    for (int i = 0; i < first.length; i++) {
      final Vector from = first[i], to = _at(first, i + 1);
      for (int j = 0; j < second.length; j++) {
        // The shared edge runs the other way in the other piece.
        if (!identical(second[j], to) || !identical(_at(second, j + 1), from)) continue;

        final List<Vector> joined = <Vector>[
          for (int k = 1; k <= first.length; k++) _at(first, i + k),
          for (int k = 2; k < second.length; k++) _at(second, j + k),
        ];
        for (int k = 0; k < joined.length; k++) {
          if (_triangleArea(_at(joined, k - 1 + joined.length), joined[k], _at(joined, k + 1)) < -flat) return null;
        }
        // Corners that have become straight are no longer corners.
        for (int k = joined.length - 1; k >= 0 && joined.length > 3; k--) {
          if (_triangleArea(_at(joined, k - 1 + joined.length), joined[k], _at(joined, k + 1)).abs() <= flat) {
            joined.removeAt(k);
          }
        }
        return joined;
      }
    }
    return null;
  }

  // --- helpers ---------------------------------------------------------------

  /// The point at index [i], wrapping around both ends of the polygon.
  static Vector _at(List<Vector> polygon, int i) => polygon[i % polygon.length];

  /// Appends the points `from..to - 1` of [source] to [target].
  static void _append(List<Vector> target, List<Vector> source, int from, int to) {
    for (int i = from; i < to; i++) {
      target.add(source[i]);
    }
  }

  /// Twice the area of the triangle `a b c`; positive when the points are
  /// counter-clockwise.
  static double _triangleArea(Vector a, Vector b, Vector c) {
    return ((b.x - a.x) * (c.y - a.y)) - ((c.x - a.x) * (b.y - a.y));
  }

  static bool _isLeft(Vector a, Vector b, Vector c) => _triangleArea(a, b, c) > 0;

  static bool _isLeftOn(Vector a, Vector b, Vector c) => _triangleArea(a, b, c) >= 0;

  static bool _isRight(Vector a, Vector b, Vector c) => _triangleArea(a, b, c) < 0;

  static bool _isRightOn(Vector a, Vector b, Vector c) => _triangleArea(a, b, c) <= 0;

  static bool _isReflex(List<Vector> polygon, int i) {
    return _isRight(_at(polygon, i - 1), _at(polygon, i), _at(polygon, i + 1));
  }

  static double _squaredDistance(Vector a, Vector b) {
    final double dx = b.x - a.x;
    final double dy = b.y - a.y;
    return dx * dx + dy * dy;
  }

  /// Twice the signed area of [polygon]; positive when counter-clockwise.
  static double _signedArea(List<Vector> polygon) {
    double sum = 0;
    for (int i = 0, j = polygon.length - 1; i < polygon.length; j = i, i++) {
      sum += polygon[j].x * polygon[i].y - polygon[i].x * polygon[j].y;
    }
    return sum;
  }

  static bool _collinear(Vector a, Vector b, Vector c, double thresholdAngle) {
    if (thresholdAngle == 0 || thresholdAngle.isNaN) {
      return _triangleArea(a, b, c) == 0;
    }

    final double abX = b.x - a.x, abY = b.y - a.y;
    final double bcX = c.x - b.x, bcY = c.y - b.y;
    final double dot = abX * bcX + abY * bcY;
    final double magA = math.sqrt(abX * abX + abY * abY);
    final double magB = math.sqrt(bcX * bcX + bcY * bcY);
    final double angle = math.acos(dot / (magA * magB));
    return angle < thresholdAngle;
  }

  static bool _pointsEqual(Vector a, Vector b, double precision) {
    return (a.x - b.x).abs() <= precision && (a.y - b.y).abs() <= precision;
  }

  /// Whether the segments `p1 p2` and `q1 q2` intersect (touching counts,
  /// parallel segments never do).
  static bool _segmentsIntersect(Vector p1, Vector p2, Vector q1, Vector q2) {
    final double dx = p2.x - p1.x;
    final double dy = p2.y - p1.y;
    final double da = q2.x - q1.x;
    final double db = q2.y - q1.y;

    // Segments are parallel.
    if ((da * dy - db * dx) == 0) return false;

    final double s = (dx * (q1.y - p1.y) + dy * (p1.x - q1.x)) / (da * dy - db * dx);
    final double t = (da * (p1.y - q1.y) + db * (q1.x - p1.x)) / (db * dx - da * dy);

    return s >= 0 && s <= 1 && t >= 0 && t <= 1;
  }

  /// The intersection of the infinite lines `p1 p2` and `q1 q2`, or the
  /// origin if they are parallel.
  static Vector _intersection(Vector p1, Vector p2, Vector q1, Vector q2) {
    final double a1 = p2.y - p1.y;
    final double b1 = p1.x - p2.x;
    final double c1 = (a1 * p1.x) + (b1 * p1.y);
    final double a2 = q2.y - q1.y;
    final double b2 = q1.x - q2.x;
    final double c2 = (a2 * q1.x) + (b2 * q1.y);
    final double det = (a1 * b2) - (a2 * b1);

    if (!(det.abs() <= 0)) {
      return Vector(((b2 * c1) - (b1 * c2)) / det, ((a1 * c2) - (a2 * c1)) / det);
    }
    return Vector(0, 0);
  }

  /// Whether vertex [a] can see vertex [b], that is, whether the diagonal
  /// between them crosses no edge of [polygon].
  ///
  /// [b] may be an index past the end of the polygon that wraps around. As in
  /// poly-decomp.js its incident edges are then not skipped, so such a vertex
  /// is normally reported as hidden.
  static bool _canSee2(List<Vector> polygon, int a, int b) {
    final int length = polygon.length;
    for (int i = 0; i != length; ++i) {
      // Ignore incident edges.
      if (i == a || i == b || (i + 1) % length == a || (i + 1) % length == b) {
        continue;
      }
      if (_segmentsIntersect(_at(polygon, a), _at(polygon, b), _at(polygon, i), _at(polygon, i + 1))) {
        return false;
      }
    }
    return true;
  }
}
