import 'vector.dart';

/// An axis-aligned bounding box (AABB).
///
/// Every `Body` keeps its `bounds` up to date as it moves; the broadphase and
/// the `Query` helpers use them for cheap overlap tests. Mirrors
/// `Matter.Bounds`.
///
/// ```dart
/// final area = Bounds.fromLTRB(0, 0, 200, 100);
/// final inside = Query.region(engine.world.allBodies(), area);
/// ```
class Bounds {
  /// Creates bounds from optional [min] (top-left) and [max] (bottom-right)
  /// corners. Both default to the origin.
  Bounds({Vector? min, Vector? max}) : min = min ?? Vector(0, 0), max = max ?? Vector(0, 0);

  /// Creates bounds from its left, top, right and bottom edges.
  factory Bounds.fromLTRB(double left, double top, double right, double bottom) {
    return Bounds(min: Vector(left, top), max: Vector(right, bottom));
  }

  /// Creates the smallest bounds that enclose [vertices].
  factory Bounds.fromVertices(List<Vector> vertices) {
    final bounds = Bounds();
    bounds.update(vertices);
    return bounds;
  }

  /// The top-left corner (smallest x and y).
  Vector min;

  /// The bottom-right corner (largest x and y).
  Vector max;

  /// Horizontal extent.
  double get width => max.x - min.x;

  /// Vertical extent.
  double get height => max.y - min.y;

  /// The centre point of the bounds.
  Vector get centre => Vector((min.x + max.x) / 2, (min.y + max.y) / 2);

  /// Whether all four edges are finite numbers.
  bool get isFinite => min.x.isFinite && min.y.isFinite && max.x.isFinite && max.y.isFinite;

  /// Recomputes the bounds to enclose [vertices], then extends them along
  /// [velocity] (if given) so fast-moving bodies are caught by the broadphase.
  void update(List<Vector> vertices, [Vector? velocity]) {
    if (vertices.isEmpty) return;
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (int i = 0; i < vertices.length; i++) {
      final Vector vertex = vertices[i];
      final double vx = vertex.x;
      final double vy = vertex.y;
      if (!vx.isFinite || !vy.isFinite) continue;
      if (vx > maxX) maxX = vx;
      if (vx < minX) minX = vx;
      if (vy > maxY) maxY = vy;
      if (vy < minY) minY = vy;
    }

    min.x = minX;
    min.y = minY;
    max.x = maxX;
    max.y = maxY;

    if (!isFinite) return;
    if (velocity != null) _extend(velocity);
  }

  /// Recomputes the bounds from a circle's [center] and [radius].
  ///
  /// This gives the exact AABB of a true circle instead of the slightly
  /// smaller box around its polygon approximation.
  void updateCircle(Vector center, double radius, [Vector? velocity]) {
    min.x = center.x - radius;
    min.y = center.y - radius;
    max.x = center.x + radius;
    max.y = center.y + radius;

    if (velocity != null) _extend(velocity);
  }

  void _extend(Vector velocity) {
    if (velocity.x > 0) {
      max.x += velocity.x;
    } else {
      min.x += velocity.x;
    }

    if (velocity.y > 0) {
      max.y += velocity.y;
    } else {
      min.y += velocity.y;
    }
  }

  /// Returns true if [point] lies inside the bounds (edges included).
  bool contains(Vector point) {
    return point.x >= min.x && point.x <= max.x && point.y >= min.y && point.y <= max.y;
  }

  /// Returns true if these bounds intersect [other] (touching counts).
  bool overlaps(Bounds other) {
    return min.x <= other.max.x && max.x >= other.min.x && min.y <= other.max.y && max.y >= other.min.y;
  }

  /// Moves the bounds by [vector].
  void translate(Vector vector) {
    min.x += vector.x;
    min.y += vector.y;
    max.x += vector.x;
    max.y += vector.y;
  }

  /// Moves the bounds so their top-left corner is at [position], keeping size.
  void shift(Vector position) {
    final double deltaX = max.x - min.x;
    final double deltaY = max.y - min.y;

    min.x = position.x;
    min.y = position.y;
    max.x = position.x + deltaX;
    max.y = position.y + deltaY;
  }

  /// Returns an independent copy of these bounds.
  Bounds clone() => Bounds(min: min.clone(), max: max.clone());

  @override
  String toString() => 'Bounds(min: $min, max: $max)';
}

/// Source-compatibility shim for code written against matter_dart 1.x, where
/// [Bounds.min] and [Bounds.max] were `Offset`s.
extension VectorOffsetCompat on Vector {
  /// Same as `x`.
  @Deprecated('Bounds.min / Bounds.max are Vectors now: use .x')
  double get dx => x;

  /// Same as `y`.
  @Deprecated('Bounds.min / Bounds.max are Vectors now: use .y')
  double get dy => y;
}
