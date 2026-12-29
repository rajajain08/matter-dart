import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Vector.*`) and are expected to match to 1e-9.
const double _eps = 1e-9;

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

void main() {
  group('Vector construction', () {
    test('Vector(x, y) stores both components', () {
      final v = Vector(3, -4.5);
      expect(v.x, 3);
      expect(v.y, -4.5);
    });

    test('Vector.zero() is (0, 0)', () {
      final v = Vector.zero();
      expect(v.x, 0);
      expect(v.y, 0);
    });

    test('Vector.copy() copies the components into an independent vector', () {
      final source = Vector(1.5, 2.5);
      final copy = Vector.copy(source);
      expect(identical(copy, source), isFalse);
      _expectVector(copy, 1.5, 2.5);

      copy.x = 99;
      source.y = -99;
      _expectVector(source, 1.5, -99);
      _expectVector(copy, 99, 2.5);
    });

    test('clone() returns an independent vector with the same components', () {
      final source = Vector(7, -8);
      final clone = source.clone();
      expect(identical(clone, source), isFalse);
      _expectVector(clone, 7, -8);

      clone.x = 1;
      clone.y = 2;
      _expectVector(source, 7, -8);

      source.x = 100;
      _expectVector(clone, 1, 2);
    });

    test('setValues() overwrites both components in place', () {
      final v = Vector(1, 2);
      v.setValues(-3, 4);
      _expectVector(v, -3, 4);
    });

    test('setFrom() copies another vector without aliasing it', () {
      final v = Vector(1, 2);
      final other = Vector(5, 6);
      v.setFrom(other);
      _expectVector(v, 5, 6);

      other.x = 50;
      _expectVector(v, 5, 6);
    });

    test('toString() shows both components', () {
      // Written with interpolation because a whole double prints as "-2.0" natively and as "-2" on the web.
      expect(Vector(1.5, -2).toString(), 'Vector(${1.5}, ${-2.0})');
    });
  });

  group('Vector magnitude', () {
    test('magnitude() of a 3-4-5 triangle is 5', () {
      expect(Vector(3, 4).magnitude(), 5);
      expect(Vector(-3, -4).magnitude(), 5);
    });

    test('magnitude() matches Matter.js for (3, -7)', () {
      // Matter.js: Vector.magnitude({x: 3, y: -7})
      expect(Vector(3, -7).magnitude(), closeTo(7.615773105863909, _eps));
    });

    test('magnitudeSquared() is x² + y²', () {
      // Matter.js: Vector.magnitudeSquared({x: 3, y: -7})
      expect(Vector(3, -7).magnitudeSquared(), 58);
    });

    test('the zero vector has zero magnitude', () {
      expect(Vector.zero().magnitude(), 0);
      expect(Vector.zero().magnitudeSquared(), 0);
    });
  });

  group('Vector.rotate', () {
    test('matches Matter.js Vector.rotate', () {
      // Matter.js: Vector.rotate({x: 3, y: 4}, 0.7)
      _expectVector(Vector(3, 4).rotate(0.7), -0.2823441870972987, 4.992021810851027);
      // Matter.js: Vector.rotate({x: -2.5, y: 1.25}, -2.1)
      _expectVector(Vector(-2.5, 1.25).rotate(-2.1), 2.3411269698107358, 1.5269657858723624);
    });

    test('a positive quarter turn takes +x to +y (clockwise on a y-down screen)', () {
      _expectVector(Vector(1, 0).rotate(math.pi / 2), 0, 1);
      _expectVector(Vector(0, 1).rotate(math.pi / 2), -1, 0);
    });

    test('preserves length', () {
      final v = Vector(3, -7);
      expect(v.rotate(1.234).magnitude(), closeTo(v.magnitude(), _eps));
    });

    test('rotating by 0 returns an equal but distinct vector', () {
      final v = Vector(3, 4);
      final rotated = v.rotate(0);
      expect(identical(rotated, v), isFalse);
      _expectVector(rotated, 3, 4);
    });

    test('does not mutate the receiver', () {
      final v = Vector(3, 4);
      v.rotate(1.1);
      _expectVector(v, 3, 4);
    });

    test('accepts an int angle', () {
      _expectVector(Vector(3, 4).rotate(0), 3, 4);
      _expectVector(Vector(1, 0).rotate(1), math.cos(1), math.sin(1));
    });

    test('the deprecated rotateVactor() alias gives the same result as rotate()', () {
      final v = Vector(3, 4);
      // ignore: deprecated_member_use
      final viaAlias = v.rotateVactor(0.7);
      final viaRotate = v.rotate(0.7);
      expect(viaAlias.x, viaRotate.x);
      expect(viaAlias.y, viaRotate.y);
      _expectVector(v, 3, 4);
    });
  });

  group('Vector.rotateAbout', () {
    test('matches Matter.js Vector.rotateAbout', () {
      // Matter.js: Vector.rotateAbout({x: 3, y: 4}, 0.7, {x: 1, y: -2})
      _expectVector(Vector(3, 4).rotateAbout(0.7, Vector(1, -2)), -1.3356217488571689, 3.877488498182313);
    });

    test('about the origin is the same as rotate()', () {
      final v = Vector(3, 4);
      final a = v.rotateAbout(0.7, Vector(0, 0));
      final b = v.rotate(0.7);
      _expectVector(a, b.x, b.y);
    });

    test('keeps the distance to the pivot', () {
      final v = Vector(3, 4);
      final pivot = Vector(1, -2);
      final rotated = v.rotateAbout(2.2, pivot);
      expect(Vector.distance(rotated, pivot), closeTo(Vector.distance(v, pivot), _eps));
    });

    test('a point rotated about itself does not move', () {
      final v = Vector(3, 4);
      _expectVector(v.rotateAbout(1.3, Vector(3, 4)), 3, 4);
    });

    test('a half turn about a pivot mirrors the point through it', () {
      _expectVector(Vector(3, 4).rotateAbout(math.pi, Vector(1, 1)), -1, -2);
    });

    test('mutates neither the receiver nor the pivot', () {
      final v = Vector(3, 4);
      final pivot = Vector(1, -2);
      v.rotateAbout(0.7, pivot);
      _expectVector(v, 3, 4);
      _expectVector(pivot, 1, -2);
    });
  });

  group('Vector.normalise', () {
    test('matches Matter.js Vector.normalise', () {
      // Matter.js: Vector.normalise({x: 3, y: -7})
      _expectVector(Vector(3, -7).normalise(), 0.39391929857916763, -0.9191450300180578);
    });

    test('returns a unit vector pointing the same way', () {
      final n = Vector(-30, 40).normalise();
      _expectVector(n, -0.6, 0.8);
      expect(n.magnitude(), closeTo(1, _eps));
    });

    test('of the zero vector is (0, 0), not NaN', () {
      // Matter.js: Vector.normalise({x: 0, y: 0}) -> {x: 0, y: 0}
      final n = Vector(0, 0).normalise();
      expect(n.x, 0);
      expect(n.y, 0);
    });

    test('does not mutate the receiver', () {
      final v = Vector(3, 4);
      final n = v.normalise();
      expect(identical(n, v), isFalse);
      _expectVector(v, 3, 4);
    });
  });

  group('Vector operators', () {
    test('+ adds component-wise and leaves the operands alone', () {
      final a = Vector(1, 2);
      final b = Vector(10, -20);
      final sum = a + b;
      _expectVector(sum, 11, -18);
      _expectVector(a, 1, 2);
      _expectVector(b, 10, -20);
    });

    test('- subtracts component-wise and leaves the operands alone', () {
      final a = Vector(1, 2);
      final b = Vector(10, -20);
      final diff = a - b;
      _expectVector(diff, -9, 22);
      _expectVector(a, 1, 2);
      _expectVector(b, 10, -20);
    });

    test('* scales both components', () {
      final a = Vector(1.5, -2);
      _expectVector(a * 4, 6, -8);
      _expectVector(a * 0, 0, 0);
      _expectVector(a, 1.5, -2);
    });

    test('/ divides both components', () {
      final a = Vector(6, -8);
      _expectVector(a / 4, 1.5, -2);
      _expectVector(a, 6, -8);
    });

    test('unary - negates both components', () {
      final a = Vector(6, -8);
      _expectVector(-a, -6, 8);
      _expectVector(a, 6, -8);
    });

    test('operators return new vectors, never an operand', () {
      final a = Vector(1, 2);
      final b = Vector(0, 0);
      expect(identical(a + b, a), isFalse);
      expect(identical(a - b, a), isFalse);
      expect(identical(a * 1, a), isFalse);
      expect(identical(a / 1, a), isFalse);
    });
  });

  group('Vector statics', () {
    test('add / sub return new vectors', () {
      final a = Vector(1, 2);
      final b = Vector(10, -20);
      _expectVector(Vector.add(a, b), 11, -18);
      _expectVector(Vector.sub(a, b), -9, 22);
      expect(identical(Vector.add(a, b), a), isFalse);
      _expectVector(a, 1, 2);
      _expectVector(b, 10, -20);
    });

    test('mult / div scale by a scalar', () {
      final a = Vector(6, -8);
      _expectVector(Vector.mult(a, 0.5), 3, -4);
      _expectVector(Vector.div(a, 0.5), 12, -16);
      _expectVector(a, 6, -8);
    });

    test('dot matches Matter.js', () {
      // Matter.js: Vector.dot({x: 3, y: 4}, {x: -2, y: 5})
      expect(Vector.dot(Vector(3, 4), Vector(-2, 5)), 14);
      expect(Vector.dot(Vector(1, 0), Vector(0, 1)), 0);
    });

    test('cross matches Matter.js and is anti-symmetric', () {
      // Matter.js: Vector.cross({x: 3, y: 4}, {x: -2, y: 5})
      expect(Vector.cross(Vector(3, 4), Vector(-2, 5)), 23);
      expect(Vector.cross(Vector(-2, 5), Vector(3, 4)), -23);
      expect(Vector.cross(Vector(3, 4), Vector(6, 8)), 0);
    });

    test('cross3 is the cross product of (b - a) and (c - a)', () {
      // Matter.js: Vector.cross3({x: 1, y: 2}, {x: 4, y: -3}, {x: -2, y: 5})
      expect(Vector.cross3(Vector(1, 2), Vector(4, -3), Vector(-2, 5)), -6);
      // Collinear points give zero.
      expect(Vector.cross3(Vector(0, 0), Vector(1, 1), Vector(5, 5)), 0);
      // A clockwise (on a y-down screen) turn is positive.
      expect(Vector.cross3(Vector(0, 0), Vector(1, 0), Vector(1, 1)), 1);
    });

    test('perp rotates a quarter turn; negate gives the opposite one', () {
      // Matter.js: Vector.perp({x: 3, y: 4}) and Vector.perp({x: 3, y: 4}, true)
      _expectVector(Vector.perp(Vector(3, 4)), -4, 3);
      _expectVector(Vector.perp(Vector(3, 4), true), 4, -3);
      expect(Vector.dot(Vector(3, 4), Vector.perp(Vector(3, 4))), 0);
    });

    test('neg negates both components', () {
      _expectVector(Vector.neg(Vector(3, -4)), -3, 4);
    });

    test('angle is the direction from a to b', () {
      // Matter.js: Vector.angle({x: 1, y: 2}, {x: 4, y: -3})
      expect(Vector.angle(Vector(1, 2), Vector(4, -3)), closeTo(-1.0303768265243125, _eps));
      expect(Vector.angle(Vector(0, 0), Vector(1, 0)), 0);
      expect(Vector.angle(Vector(0, 0), Vector(0, 1)), closeTo(math.pi / 2, _eps));
      expect(Vector.angle(Vector(0, 0), Vector(-1, 0)), closeTo(math.pi, _eps));
      expect(Vector.angle(Vector(5, 5), Vector(5, 4)), closeTo(-math.pi / 2, _eps));
    });

    test('distance is symmetric and zero for the same point', () {
      expect(Vector.distance(Vector(1, 2), Vector(4, 6)), 5);
      expect(Vector.distance(Vector(4, 6), Vector(1, 2)), 5);
      expect(Vector.distance(Vector(4, 6), Vector(4, 6)), 0);
    });
  });
}
