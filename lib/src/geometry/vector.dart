import 'dart:math' as math;

/// A mutable 2D vector, the basis of every geometric operation in the engine.
///
/// Positions, velocities, forces and collision normals are all [Vector]s.
/// Mirrors `Matter.Vector`: static helpers ([add], [sub], [mult], [dot], ...)
/// return new vectors, while the `x` / `y` fields can be mutated in place.
///
/// ```dart
/// final a = Vector(3, 4);
/// print(a.magnitude()); // 5.0
/// final b = a + Vector(1, 1); // Vector(4.0, 5.0)
/// ```
class Vector {
  /// Horizontal component.
  double x;

  /// Vertical component. Positive `y` points down, as in Flutter's canvas.
  double y;

  /// Creates a vector with the given components.
  Vector(this.x, this.y);

  /// Creates the zero vector `(0, 0)`.
  Vector.zero() : x = 0, y = 0;

  /// Creates a copy of [other].
  Vector.copy(Vector other) : x = other.x, y = other.y;

  /// Returns a new vector with the same components.
  Vector clone() => Vector(x, y);

  /// Sets both components in place.
  void setValues(double x, double y) {
    this.x = x;
    this.y = y;
  }

  /// Copies the components of [other] into this vector.
  void setFrom(Vector other) {
    x = other.x;
    y = other.y;
  }

  /// The length of the vector.
  double magnitude() {
    return math.sqrt((x * x) + (y * y));
  }

  /// The squared length of the vector (cheaper than [magnitude]).
  double magnitudeSquared() {
    return (x * x) + (y * y);
  }

  /// Returns this vector rotated about the origin by [angle] radians.
  Vector rotate(num angle) {
    final double cos = math.cos(angle);
    final double sin = math.sin(angle);
    return Vector(x * cos - y * sin, x * sin + y * cos);
  }

  /// Misspelt alias of [rotate], kept for source compatibility.
  @Deprecated('Use rotate() instead')
  Vector rotateVactor(num angle) => rotate(angle);

  /// Returns this vector rotated by [angle] radians about [point].
  Vector rotateAbout(num angle, Vector point) {
    final double cos = math.cos(angle);
    final double sin = math.sin(angle);

    return Vector(
      point.x + ((x - point.x) * cos - (y - point.y) * sin),
      point.y + ((x - point.x) * sin + (y - point.y) * cos),
    );
  }

  /// Returns a unit-length copy of this vector, or `(0, 0)` if it has no length.
  Vector normalise() {
    final double mag = magnitude();
    if (mag == 0) return Vector(0, 0);
    return Vector(x / mag, y / mag);
  }

  /// Component-wise sum.
  Vector operator +(Vector other) => Vector(x + other.x, y + other.y);

  /// Component-wise difference.
  Vector operator -(Vector other) => Vector(x - other.x, y - other.y);

  /// Scales both components by [scalar].
  Vector operator *(double scalar) => Vector(x * scalar, y * scalar);

  /// Divides both components by [scalar].
  Vector operator /(double scalar) => Vector(x / scalar, y / scalar);

  /// Negates both components.
  Vector operator -() => Vector(-x, -y);

  /// Dot product of [a] and [b].
  static double dot(Vector a, Vector b) {
    return a.x * b.x + a.y * b.y;
  }

  /// 2D cross product (the z component of the 3D cross product) of [a] and [b].
  static double cross(Vector a, Vector b) {
    return a.x * b.y - a.y * b.x;
  }

  /// Cross product of the vectors `b - a` and `c - a`.
  static double cross3(Vector a, Vector b, Vector c) {
    return ((b.x - a.x) * (c.y - a.y)) - ((b.y - a.y) * (c.x - a.x));
  }

  /// Returns `a + b` as a new vector.
  static Vector add(Vector a, Vector b) {
    return Vector(a.x + b.x, a.y + b.y);
  }

  /// Returns `a - b` as a new vector.
  static Vector sub(Vector a, Vector b) {
    return Vector(a.x - b.x, a.y - b.y);
  }

  /// Returns [a] scaled by [scaler] as a new vector.
  static Vector mult(Vector a, double scaler) {
    return Vector(a.x * scaler, a.y * scaler);
  }

  /// Returns [a] divided by [scaler] as a new vector.
  static Vector div(Vector a, double scaler) {
    return Vector(a.x / scaler, a.y / scaler);
  }

  /// Returns the perpendicular of [a]. Set [negate] for the opposite direction.
  static Vector perp(Vector a, [bool negate = false]) {
    final double neg = negate == true ? -1 : 1;
    return Vector(neg * -a.y, neg * a.x);
  }

  /// Returns [a] with both components negated.
  static Vector neg(Vector a) {
    return Vector(-a.x, -a.y);
  }

  /// The angle in radians of the line from [a] to [b], relative to the x axis.
  static double angle(Vector a, Vector b) {
    return math.atan2(b.y - a.y, b.x - a.x);
  }

  /// The distance between [a] and [b].
  static double distance(Vector a, Vector b) {
    final double dx = b.x - a.x;
    final double dy = b.y - a.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  String toString() => 'Vector($x, $y)';
}
