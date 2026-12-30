import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Bounds.*`).
const double _eps = 1e-9;

void _expectBounds(Bounds bounds, double left, double top, double right, double bottom, {double tolerance = _eps}) {
  expect(bounds.min.x, closeTo(left, tolerance), reason: 'min.x of $bounds');
  expect(bounds.min.y, closeTo(top, tolerance), reason: 'min.y of $bounds');
  expect(bounds.max.x, closeTo(right, tolerance), reason: 'max.x of $bounds');
  expect(bounds.max.y, closeTo(bottom, tolerance), reason: 'max.y of $bounds');
}

/// The irregular pentagon [(0,0),(50,-10),(90,30),(70,80),(10,60)].
List<Vector> _poly() => [Vector(0, 0), Vector(50, -10), Vector(90, 30), Vector(70, 80), Vector(10, 60)];

void main() {
  group('Bounds construction', () {
    test('the default constructor is a zero-size box at the origin', () {
      final bounds = Bounds();
      _expectBounds(bounds, 0, 0, 0, 0, tolerance: 0);
      expect(bounds.width, 0);
      expect(bounds.height, 0);
    });

    test('the default constructor gives every instance its own corners', () {
      final a = Bounds();
      final b = Bounds();
      a.min.x = -5;
      a.max.y = 5;
      _expectBounds(b, 0, 0, 0, 0, tolerance: 0);
    });

    test('min and max are used as given', () {
      final min = Vector(1, 2);
      final max = Vector(3, 4);
      final bounds = Bounds(min: min, max: max);
      expect(identical(bounds.min, min), isTrue);
      expect(identical(bounds.max, max), isTrue);
    });

    test('fromLTRB maps left/top to min and right/bottom to max', () {
      final bounds = Bounds.fromLTRB(-10, 20, 30, 45);
      _expectBounds(bounds, -10, 20, 30, 45, tolerance: 0);
    });

    test('fromVertices encloses the vertices exactly (Matter.js values)', () {
      // Matter.js: Bounds.create(poly) -> min (0, -10), max (90, 80)
      _expectBounds(Bounds.fromVertices(_poly()), 0, -10, 90, 80, tolerance: 0);
    });

    test('fromVertices of a single point is that point', () {
      _expectBounds(Bounds.fromVertices([Vector(7, -3)]), 7, -3, 7, -3, tolerance: 0);
    });

    test('fromVertices does not alias or modify the vertices', () {
      final vertices = _poly();
      final bounds = Bounds.fromVertices(vertices);
      bounds.min.x = -1000;
      bounds.max.y = 1000;

      expect(vertices[0].x, 0);
      expect(vertices[3].y, 80);
    });
  });

  group('Bounds size and centre', () {
    test('width and height are the extents along each axis', () {
      final bounds = Bounds.fromLTRB(-10, 20, 30, 45);
      expect(bounds.width, 40);
      expect(bounds.height, 25);
    });

    test('centre is the midpoint and is a fresh vector', () {
      final bounds = Bounds.fromLTRB(-10, 20, 30, 45);
      final centre = bounds.centre;
      expect(centre.x, 10);
      expect(centre.y, 32.5);

      centre.x = 999;
      expect(bounds.centre.x, 10);
      _expectBounds(bounds, -10, 20, 30, 45, tolerance: 0);
    });

    test('toString() shows both corners', () {
      // Interpolated: a whole double prints as "1.0" natively and as "1" on the web.
      expect(
        Bounds.fromLTRB(1, 2, 3, 4).toString(),
        'Bounds(min: Vector(${1.0}, ${2.0}), max: Vector(${3.0}, ${4.0}))',
      );
    });
  });

  group('Bounds.update', () {
    test('without velocity recomputes a tight box, discarding the previous one', () {
      final bounds = Bounds.fromLTRB(-500, -500, 500, 500);
      bounds.update(_poly());
      _expectBounds(bounds, 0, -10, 90, 80, tolerance: 0);
    });

    test('keeps the same min / max vector objects', () {
      final bounds = Bounds();
      final min = bounds.min;
      final max = bounds.max;
      bounds.update(_poly(), Vector(1, 1));
      expect(identical(bounds.min, min), isTrue);
      expect(identical(bounds.max, max), isTrue);
    });

    test('velocity (+, +) extends the right and bottom edges', () {
      // Matter.js: Bounds.update(bounds, poly, {x: 3, y: 4})
      final bounds = Bounds()..update(_poly(), Vector(3, 4));
      _expectBounds(bounds, 0, -10, 93, 84, tolerance: 0);
    });

    test('velocity (+, -) extends the right and top edges', () {
      // Matter.js: Bounds.update(bounds, poly, {x: 3, y: -4})
      final bounds = Bounds()..update(_poly(), Vector(3, -4));
      _expectBounds(bounds, 0, -14, 93, 80, tolerance: 0);
    });

    test('velocity (-, +) extends the left and bottom edges', () {
      // Matter.js: Bounds.update(bounds, poly, {x: -3, y: 4})
      final bounds = Bounds()..update(_poly(), Vector(-3, 4));
      _expectBounds(bounds, -3, -10, 90, 84, tolerance: 0);
    });

    test('velocity (-, -) extends the left and top edges', () {
      // Matter.js: Bounds.update(bounds, poly, {x: -3, y: -4})
      final bounds = Bounds()..update(_poly(), Vector(-3, -4));
      _expectBounds(bounds, -3, -14, 90, 80, tolerance: 0);
    });

    test('a zero velocity changes nothing', () {
      // Matter.js: Bounds.update(bounds, poly, {x: 0, y: 0})
      final bounds = Bounds()..update(_poly(), Vector(0, 0));
      _expectBounds(bounds, 0, -10, 90, 80, tolerance: 0);
    });

    test('does not accumulate the velocity extension across calls', () {
      final bounds = Bounds();
      for (var i = 0; i < 3; i++) {
        bounds.update(_poly(), Vector(3, -4));
      }
      _expectBounds(bounds, 0, -14, 93, 80, tolerance: 0);
    });

    test('does not mutate the vertices or the velocity', () {
      final vertices = _poly();
      final velocity = Vector(3, -4);
      Bounds().update(vertices, velocity);

      expect(velocity.x, 3);
      expect(velocity.y, -4);
      expect(vertices[1].x, 50);
      expect(vertices[1].y, -10);
    });

    test('with an empty vertex list leaves the bounds unchanged', () {
      final bounds = Bounds.fromLTRB(1, 2, 3, 4);
      bounds.update(<Vector>[], Vector(10, 10));
      _expectBounds(bounds, 1, 2, 3, 4, tolerance: 0);
    });
  });

  group('Bounds with non-finite vertices', () {
    test('a NaN vertex is ignored and the rest still bound the shape', () {
      final bounds = Bounds.fromVertices([Vector(0, 0), Vector(double.nan, 5), Vector(10, 20)]);
      _expectBounds(bounds, 0, 0, 10, 20, tolerance: 0);
      expect(bounds.isFinite, isTrue);
    });

    test('a vertex with only one NaN component is ignored entirely', () {
      final bounds = Bounds.fromVertices([Vector(0, 0), Vector(500, double.nan), Vector(10, 20)]);
      _expectBounds(bounds, 0, 0, 10, 20, tolerance: 0);
    });

    test('an infinite vertex is ignored and the rest still bound the shape', () {
      final bounds = Bounds.fromVertices([
        Vector(0, 0),
        Vector(double.infinity, 5),
        Vector(3, double.negativeInfinity),
        Vector(10, 20),
      ]);
      _expectBounds(bounds, 0, 0, 10, 20, tolerance: 0);
      expect(bounds.isFinite, isTrue);
    });

    test('never contains NaN, even when every vertex is non-finite', () {
      final bounds = Bounds.fromLTRB(1, 2, 3, 4);
      bounds.update([Vector(double.nan, double.nan), Vector(double.infinity, 0)], Vector(5, 5));

      expect(bounds.min.x.isNaN || bounds.min.y.isNaN || bounds.max.x.isNaN || bounds.max.y.isNaN, isFalse);
    });

    test('with only non-finite vertices is not finite and overlaps or contains nothing', () {
      final bounds = Bounds.fromVertices([Vector(double.nan, double.nan), Vector(double.infinity, 0)]);

      expect(bounds.isFinite, isFalse);
      expect(bounds.contains(Vector(0, 0)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(-1e9, -1e9, 1e9, 1e9)), isFalse);
      expect(Bounds.fromLTRB(-1e9, -1e9, 1e9, 1e9).overlaps(bounds), isFalse);
    });

    test('isFinite is true for ordinary bounds', () {
      expect(Bounds.fromLTRB(-1, -2, 3, 4).isFinite, isTrue);
      expect(Bounds.fromLTRB(-1, -2, double.infinity, 4).isFinite, isFalse);
      expect(Bounds.fromLTRB(double.nan, -2, 3, 4).isFinite, isFalse);
    });
  });

  group('Bounds.updateCircle', () {
    test('is exactly centre ± radius', () {
      final bounds = Bounds.fromLTRB(-99, -99, 99, 99);
      bounds.updateCircle(Vector(100, 50), 20);
      _expectBounds(bounds, 80, 30, 120, 70, tolerance: 0);
    });

    test('extends along the velocity with the same rules as update()', () {
      final centre = Vector(100, 50);

      _expectBounds(Bounds()..updateCircle(centre, 20, Vector(3, 4)), 80, 30, 123, 74, tolerance: 0);
      _expectBounds(Bounds()..updateCircle(centre, 20, Vector(3, -4)), 80, 26, 123, 70, tolerance: 0);
      _expectBounds(Bounds()..updateCircle(centre, 20, Vector(-3, 4)), 77, 30, 120, 74, tolerance: 0);
      _expectBounds(Bounds()..updateCircle(centre, 20, Vector(-3, -4)), 77, 26, 120, 70, tolerance: 0);
      _expectBounds(Bounds()..updateCircle(centre, 20, Vector(0, 0)), 80, 30, 120, 70, tolerance: 0);
    });

    test('does not mutate the centre or the velocity', () {
      final centre = Vector(100, 50);
      final velocity = Vector(3, -4);
      Bounds().updateCircle(centre, 20, velocity);

      expect(centre.x, 100);
      expect(centre.y, 50);
      expect(velocity.x, 3);
      expect(velocity.y, -4);
    });
  });

  group('Bounds.contains', () {
    final bounds = Bounds.fromLTRB(0, 0, 10, 20);

    test('is true for interior points', () {
      expect(bounds.contains(Vector(5, 5)), isTrue);
      expect(bounds.contains(Vector(0.001, 19.999)), isTrue);
    });

    test('is true on every edge and corner', () {
      // Matter.js: Bounds.contains({min: (0,0), max: (10,10)}, {x: 10, y: 0}) -> true
      expect(bounds.contains(Vector(0, 0)), isTrue);
      expect(bounds.contains(Vector(10, 0)), isTrue);
      expect(bounds.contains(Vector(10, 20)), isTrue);
      expect(bounds.contains(Vector(0, 20)), isTrue);
      expect(bounds.contains(Vector(5, 0)), isTrue);
      expect(bounds.contains(Vector(10, 7)), isTrue);
    });

    test('is false just outside each edge', () {
      expect(bounds.contains(Vector(-0.001, 5)), isFalse);
      expect(bounds.contains(Vector(10.001, 5)), isFalse);
      expect(bounds.contains(Vector(5, -0.001)), isFalse);
      expect(bounds.contains(Vector(5, 20.001)), isFalse);
    });

    test('is false for a NaN point', () {
      expect(bounds.contains(Vector(double.nan, 5)), isFalse);
    });
  });

  group('Bounds.overlaps', () {
    final bounds = Bounds.fromLTRB(0, 0, 10, 10);

    test('is true for intersecting boxes, in both directions', () {
      final other = Bounds.fromLTRB(5, 5, 15, 15);
      expect(bounds.overlaps(other), isTrue);
      expect(other.overlaps(bounds), isTrue);
    });

    test('is true when one box contains the other', () {
      final inner = Bounds.fromLTRB(2, 2, 3, 3);
      expect(bounds.overlaps(inner), isTrue);
      expect(inner.overlaps(bounds), isTrue);
    });

    test('is true for a box and itself', () {
      expect(bounds.overlaps(bounds), isTrue);
    });

    test('counts touching edges as overlapping', () {
      expect(bounds.overlaps(Bounds.fromLTRB(10, 0, 20, 10)), isTrue, reason: 'shared vertical edge');
      expect(bounds.overlaps(Bounds.fromLTRB(0, 10, 10, 20)), isTrue, reason: 'shared horizontal edge');
      expect(bounds.overlaps(Bounds.fromLTRB(-10, 0, 0, 10)), isTrue, reason: 'shared left edge');
      expect(bounds.overlaps(Bounds.fromLTRB(0, -10, 10, 0)), isTrue, reason: 'shared top edge');
    });

    test('counts touching corners as overlapping', () {
      // Matter.js: Bounds.overlaps({min: (0,0), max: (10,10)}, {min: (10,10), max: (20,20)}) -> true
      expect(bounds.overlaps(Bounds.fromLTRB(10, 10, 20, 20)), isTrue);
      expect(bounds.overlaps(Bounds.fromLTRB(-5, -5, 0, 0)), isTrue);
    });

    test('is false for separated boxes on either axis', () {
      expect(bounds.overlaps(Bounds.fromLTRB(10.001, 0, 20, 10)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(-20, 0, -0.001, 10)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(0, 10.001, 10, 20)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(0, -20, 10, -0.001)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(11, 11, 20, 20)), isFalse);
    });

    test('is false when the boxes overlap on one axis only', () {
      expect(bounds.overlaps(Bounds.fromLTRB(2, 50, 8, 60)), isFalse, reason: 'x ranges overlap, y ranges do not');
      expect(bounds.overlaps(Bounds.fromLTRB(50, 2, 60, 8)), isFalse, reason: 'y ranges overlap, x ranges do not');
    });
  });

  group('Bounds.translate', () {
    test('moves both corners by the vector, keeping the size', () {
      final bounds = Bounds.fromLTRB(0, -10, 90, 80);
      bounds.translate(Vector(5, -7));
      _expectBounds(bounds, 5, -17, 95, 73, tolerance: 0);
      expect(bounds.width, 90);
      expect(bounds.height, 90);
    });

    test('does not mutate the vector', () {
      final delta = Vector(5, -7);
      Bounds.fromLTRB(0, 0, 1, 1).translate(delta);
      expect(delta.x, 5);
      expect(delta.y, -7);
    });
  });

  group('Bounds.shift', () {
    test('moves the top-left corner to the position, keeping the size', () {
      final bounds = Bounds.fromLTRB(0, -10, 90, 80);
      bounds.shift(Vector(100, 200));
      _expectBounds(bounds, 100, 200, 190, 290, tolerance: 0);
    });

    test('does not alias the position', () {
      final position = Vector(100, 200);
      final bounds = Bounds.fromLTRB(0, 0, 10, 10)..shift(position);
      position.x = -1;
      _expectBounds(bounds, 100, 200, 110, 210, tolerance: 0);
    });
  });

  group('Bounds.clone', () {
    test('copies the corners into an independent object', () {
      final original = Bounds.fromLTRB(1, 2, 3, 4);
      final clone = original.clone();

      expect(identical(clone, original), isFalse);
      expect(identical(clone.min, original.min), isFalse);
      expect(identical(clone.max, original.max), isFalse);
      _expectBounds(clone, 1, 2, 3, 4, tolerance: 0);
    });

    test('changes to the clone do not reach the original, and vice versa', () {
      final original = Bounds.fromLTRB(1, 2, 3, 4);
      final clone = original.clone();

      clone.translate(Vector(10, 10));
      clone.min.x = -50;
      _expectBounds(original, 1, 2, 3, 4, tolerance: 0);

      original.max.y = 99;
      _expectBounds(clone, -50, 12, 13, 14, tolerance: 0);
    });
  });

  group('deprecated Offset-style accessors on Vector', () {
    test('dx / dy read the same values as x / y', () {
      final bounds = Bounds.fromLTRB(1.5, -2.5, 30, 40);

      // ignore: deprecated_member_use
      expect(bounds.min.dx, 1.5);
      // ignore: deprecated_member_use
      expect(bounds.min.dy, -2.5);
      // ignore: deprecated_member_use
      expect(bounds.max.dx, 30);
      // ignore: deprecated_member_use
      expect(bounds.max.dy, 40);
    });

    test('dx / dy follow later changes to the vector', () {
      final v = Vector(1, 2);
      v.x = 7;
      v.y = 9;

      // ignore: deprecated_member_use
      expect(v.dx, 7);
      // ignore: deprecated_member_use
      expect(v.dy, 9);
    });
  });
}
