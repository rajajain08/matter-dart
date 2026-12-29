import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Axes.*`) and are expected to match to 1e-9, in the same order.
const double _eps = 1e-9;

/// Converts a flat `[x0, y0, x1, y1, ...]` list into vectors.
List<Vector> _points(List<double> flat) => [for (var i = 0; i < flat.length; i += 2) Vector(flat[i], flat[i + 1])];

void _expectAxes(List<Vector> actual, List<double> expectedFlat, {double tolerance = _eps}) {
  expect(actual.length, expectedFlat.length ~/ 2, reason: 'number of axes in $actual');
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i].x, closeTo(expectedFlat[2 * i], tolerance), reason: 'x of axis $i (${actual[i]})');
    expect(actual[i].y, closeTo(expectedFlat[2 * i + 1], tolerance), reason: 'y of axis $i (${actual[i]})');
  }
}

/// The unit outward normal of the edge from [a] to [b] of a clockwise polygon.
Vector _edgeNormal(Vector a, Vector b) => Vector(b.y - a.y, a.x - b.x).normalise();

// All shapes are clockwise on a y-down screen.
const List<double> _rect = [10, 20, 90, 20, 90, 60, 10, 60];
const List<double> _triangle = [0, 0, 60, -80, 120, 0];
const List<double> _hexagon = [26, 15, 0, 30, -26, 15, -26, -15, 0, -30, 26, -15];
const List<double> _trapezoid = [0, 0, 20, -40, 80, -40, 100, 0];
const List<double> _pentagon = [0, 0, 50, -10, 90, 30, 70, 80, 10, 60];

void main() {
  group('Axes.fromVertices', () {
    test('a rectangle has two axes, the same ones in the same order as Matter.js', () {
      // Matter.js: Axes.fromVertices([(10,20),(90,20),(90,60),(10,60)]) -> [(0, 1), (-1, 0)]
      _expectAxes(Axes.fromVertices(_points(_rect)), [0, 1, -1, 0]);
    });

    test('a triangle has three axes matching Matter.js', () {
      // Matter.js: Axes.fromVertices([(0,0),(60,-80),(120,0)])
      _expectAxes(Axes.fromVertices(_points(_triangle)), [-0.8, -0.6, 0.8, -0.6, 0, 1]);
    });

    test('a hexagon has three axes matching Matter.js (opposite edges share one)', () {
      // Matter.js: Axes.fromVertices([(26,15),(0,30),(-26,15),(-26,-15),(0,-30),(26,-15)])
      _expectAxes(Axes.fromVertices(_points(_hexagon)), [
        // x, y pairs
        -0.49972245348957717, -0.8661855860486004,
        0.49972245348957717, -0.8661855860486004,
        1, 0,
      ]);
    });

    test('a trapezoid has three axes matching Matter.js (its parallel sides share one)', () {
      // Matter.js: Axes.fromVertices([(0,0),(20,-40),(80,-40),(100,0)])
      _expectAxes(Axes.fromVertices(_points(_trapezoid)), [
        // x, y pairs
        -0.8944271909999159, -0.4472135954999579,
        0, 1,
        0.8944271909999159, -0.4472135954999579,
      ]);
    });

    test('an irregular pentagon with no parallel edges has five axes matching Matter.js', () {
      // Matter.js: Axes.fromVertices([(0,0),(50,-10),(90,30),(70,80),(10,60)])
      _expectAxes(Axes.fromVertices(_points(_pentagon)), [
        // x, y pairs
        -0.19611613513818404, -0.9805806756909201,
        0.7071067811865475, -0.7071067811865475,
        0.9284766908852593, 0.3713906763541037,
        -0.31622776601683794, 0.9486832980505138,
        -0.9863939238321437, 0.1643989873053573,
      ]);
    });

    test('never returns two parallel axes', () {
      for (final shape in [_rect, _triangle, _hexagon, _trapezoid, _pentagon]) {
        final axes = Axes.fromVertices(_points(shape));
        for (var i = 0; i < axes.length; i++) {
          for (var j = i + 1; j < axes.length; j++) {
            expect(
              Vector.cross(axes[i], axes[j]).abs(),
              greaterThan(1e-6),
              reason: 'axes $i (${axes[i]}) and $j (${axes[j]}) of $shape are parallel',
            );
          }
        }
      }
    });

    test('every axis is a unit vector normal to one of the edges', () {
      for (final shape in [_rect, _triangle, _hexagon, _trapezoid, _pentagon]) {
        final vertices = _points(shape);
        final normals = [
          for (var i = 0; i < vertices.length; i++) _edgeNormal(vertices[i], vertices[(i + 1) % vertices.length]),
        ];

        for (final axis in Axes.fromVertices(vertices)) {
          expect(axis.magnitude(), closeTo(1, _eps), reason: '$axis is not unit length');
          expect(
            normals.any((normal) => (normal.x - axis.x).abs() < _eps && (normal.y - axis.y).abs() < _eps),
            isTrue,
            reason: '$axis is not the normal of any edge of $shape',
          );
        }
      }
    });

    test('every edge normal is parallel to one of the axes', () {
      for (final shape in [_rect, _triangle, _hexagon, _trapezoid, _pentagon]) {
        final vertices = _points(shape);
        final axes = Axes.fromVertices(vertices);

        for (var i = 0; i < vertices.length; i++) {
          final normal = _edgeNormal(vertices[i], vertices[(i + 1) % vertices.length]);
          expect(
            axes.any((axis) => Vector.cross(axis, normal).abs() < 1e-3),
            isTrue,
            reason: 'edge $i of $shape has no axis',
          );
        }
      }
    });

    test('does not modify the vertices', () {
      final vertices = _points(_pentagon);
      Axes.fromVertices(vertices);

      for (var i = 0; i < vertices.length; i++) {
        expect(vertices[i].x, _pentagon[2 * i]);
        expect(vertices[i].y, _pentagon[2 * i + 1]);
      }
    });

    test('is independent of where the polygon is', () {
      final here = Axes.fromVertices(_points(_pentagon));
      final there = Axes.fromVertices([for (final p in _points(_pentagon)) Vector(p.x + 1000, p.y - 2000)]);

      _expectAxes(there, [
        for (final axis in here) ...[axis.x, axis.y],
      ]);
    });
  });

  group('Axes.rotate', () {
    test('rotates the axes in place (Matter.js values for a rectangle)', () {
      final axes = [Vector(0, 1), Vector(-1, 0)];
      final first = axes[0];

      Axes.rotate(axes, 0.5);

      expect(identical(axes[0], first), isTrue);
      // Matter.js: Axes.rotate(Axes.fromVertices(rect), 0.5)
      _expectAxes(axes, [-0.479425538604203, 0.8775825618903728, -0.8775825618903728, -0.479425538604203]);
    });

    test('matches Matter.js for a triangle rotated by a negative angle', () {
      final axes = Axes.fromVertices(_points(_triangle));

      Axes.rotate(axes, -1.2);

      // Matter.js: Axes.rotate(Axes.fromVertices(triangle), -1.2)
      _expectAxes(axes, [
        // x, y pairs
        -0.8491096551616746, 0.5282166160877769,
        -0.2693372479989968, -0.9630459214597852,
        0.9320390859672263, 0.3623577544766736,
      ]);
    });

    test('by zero leaves the axes exactly as they were', () {
      final axes = Axes.fromVertices(_points(_pentagon));
      final before = [for (final axis in axes) axis.clone()];

      Axes.rotate(axes, 0);

      for (var i = 0; i < axes.length; i++) {
        expect(axes[i].x, before[i].x);
        expect(axes[i].y, before[i].y);
      }
    });

    test('keeps every axis unit length', () {
      final axes = Axes.fromVertices(_points(_pentagon));

      Axes.rotate(axes, 2.345);

      for (final axis in axes) {
        expect(axis.magnitude(), closeTo(1, _eps));
      }
    });

    test('gives the axes of the rotated polygon', () {
      const angle = 0.9;
      final rotatedAxes = Axes.fromVertices(_points(_pentagon));
      Axes.rotate(rotatedAxes, angle);

      final rotatedVertices = [for (final p in _points(_pentagon)) p.rotateAbout(angle, Vector(40, 30))];
      final axesOfRotated = Axes.fromVertices(rotatedVertices);

      _expectAxes(rotatedAxes, [
        for (final axis in axesOfRotated) ...[axis.x, axis.y],
      ]);
    });

    test('a rotation followed by its inverse restores the axes', () {
      final axes = Axes.fromVertices(_points(_triangle));

      Axes.rotate(axes, 1.1);
      Axes.rotate(axes, -1.1);

      _expectAxes(axes, [-0.8, -0.6, 0.8, -0.6, 0, 1]);
    });

    test('a quarter turn maps (1, 0) to (0, 1)', () {
      final axes = [Vector(1, 0)];

      Axes.rotate(axes, math.pi / 2);

      _expectAxes(axes, [0, 1]);
    });

    test('accepts an empty list', () {
      final axes = <Vector>[];
      Axes.rotate(axes, 1);
      expect(axes, isEmpty);
    });
  });
}
