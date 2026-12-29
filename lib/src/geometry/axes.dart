import 'dart:math' as math;

import 'vector.dart';

/// Helpers for the sets of axes (unique edge normals) that the SAT collision
/// test projects bodies onto. Mirrors `Matter.Axes`.
abstract final class Axes {
  /// Returns the unique edge normals of the polygon [vertices].
  static List<Vector> fromVertices(List<Vector> vertices) {
    final Map<String, Vector> gradientMap = {};

    // Find the unique axes, using edge normal gradients.
    for (var i = 0; i < vertices.length; i++) {
      final j = (i + 1) % vertices.length;

      // Normalise the vector created from the two vertices.
      final normalised = Vector(vertices[j].y - vertices[i].y, vertices[i].x - vertices[j].x).normalise();
      // A normal that is horizontal up to rounding (as on a regular polygon
      // built with sin/cos) counts as exactly horizontal.
      final gradient = (normalised.y.abs() < 1e-9) ? double.infinity : (normalised.x / normalised.y);

      // Limit precision so parallel edges share one axis. A gradient of -0.0
      // must share the key of 0.0 (as it does in JavaScript's toFixed), or
      // every rectangle would get a redundant third axis.
      gradientMap[gradient == 0 ? '0.000' : gradient.toStringAsFixed(3)] = normalised;
    }

    return gradientMap.values.toList();
  }

  /// Rotates [axes] in place by [angle] radians.
  static void rotate(List<Vector> axes, double angle) {
    if (angle == 0) return;

    final cos = math.cos(angle);
    final sin = math.sin(angle);

    for (var i = 0; i < axes.length; i++) {
      final x = axes[i].x;
      final y = axes[i].y;
      axes[i].x = cos * x - sin * y;
      axes[i].y = sin * x + cos * y;
    }
  }
}
