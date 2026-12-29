import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Parses `x y x y ...` into points.
List<Vector> _points(String path) {
  final List<double> numbers = [for (final String token in path.trim().split(RegExp(r'\s+'))) double.parse(token)];
  return [for (int i = 0; i < numbers.length; i += 2) Vector(numbers[i], numbers[i + 1])];
}

List<List<double>> _coords(List<Vector> polygon) => [
  for (final Vector point in polygon) [point.x, point.y],
];

/// The signed area: positive for the counter-clockwise order of poly-decomp
/// (which is clockwise on a y-down screen).
double _signedArea(List<Vector> polygon) {
  double sum = 0;
  for (int i = 0, j = polygon.length - 1; i < polygon.length; j = i, i++) {
    sum += polygon[j].x * polygon[i].y - polygon[i].x * polygon[j].y;
  }
  return sum / 2;
}

const String _lShape = '0 0 40 0 40 80 120 80 120 120 0 120';
const String _uCup = '0 0 20 0 20 60 80 60 80 0 100 0 100 80 0 80';
const String _arrow = '40 0 40 20 100 20 100 80 40 80 40 100 0 50';
const String _star = '0 -100 26 -36 95 -31 43 14 59 81 0 45 -59 81 -43 14 -95 -31 -26 -36';
const String _chevron = '100 0 75 50 100 100 25 100 0 50 25 0';
const String _horseshoe =
    '35 7 19 17 14 38 14 58 25 79 45 85 65 84 65 66 46 67 34 59 30 44 33 29 45 23 66 23 66 7 53 7';
const String _plus = '20 0 40 0 40 20 60 20 60 40 40 40 40 60 20 60 20 40 0 40 0 20 20 20';
const String _comb = '0 0 10 0 10 30 20 30 20 0 30 0 30 30 40 30 40 0 50 0 50 40 0 40';

void main() {
  group('Decomp.quickDecomp', () {
    test('a convex polygon comes back as itself, in one piece', () {
      final List<Vector> square = _points('0 0 10 0 10 10 0 10');

      final List<List<Vector>> pieces = Decomp.quickDecomp(square);

      expect(pieces, hasLength(1));
      expect(_coords(pieces.single), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);
    });

    test('a convex polygon listed the other way round comes back counter-clockwise', () {
      final List<Vector> square = _points('0 0 0 10 10 10 10 0');
      expect(_signedArea(square), -100);

      final List<List<Vector>> pieces = Decomp.quickDecomp(square);

      expect(pieces, hasLength(1));
      expect(_signedArea(pieces.single), 100);
      expect(_coords(pieces.single), [
        [10, 0],
        [10, 10],
        [0, 10],
        [0, 0],
      ]);
    });

    // Piece counts and areas computed with poly-decomp.js 0.3.0 in node
    // (makeCCW followed by quickDecomp).
    final Map<String, (String, int, double)> outlines = {
      'L shape': (_lShape, 2, 8000),
      'U shaped cup': (_uCup, 3, 4400),
      'concave arrow': (_arrow, 3, 5600),
      'five-pointed star': (_star, 4, 13189),
      'chevron': (_chevron, 2, 7500),
      'horseshoe (clockwise input)': (_horseshoe, 6, 2216),
      'plus sign': (_plus, 4, 2000),
      'comb': (_comb, 5, 1400),
    };

    outlines.forEach((String name, (String, int, double) expected) {
      final (String path, int pieceCount, double area) = expected;

      test('$name: $pieceCount convex pieces that add up to the outline', () {
        final List<Vector> polygon = _points(path);
        expect(Vertices.isConvex(polygon), isFalse, reason: 'the outline itself must be concave');
        expect(Vertices.area(polygon), area);

        final List<List<Vector>> pieces = Decomp.quickDecomp(polygon);

        expect(pieces, hasLength(pieceCount));
        double total = 0;
        for (final List<Vector> piece in pieces) {
          expect(piece.length, greaterThanOrEqualTo(3));
          expect(Vertices.isConvex(piece), isTrue, reason: 'piece ${_coords(piece)} must be convex');
          expect(_signedArea(piece), greaterThan(0), reason: 'pieces are counter-clockwise');
          total += _signedArea(piece);
        }
        expect(total, closeTo(area, 1e-6));
      });
    });

    test('the pieces of the L, the cup and the arrow are exactly those of poly-decomp.js', () {
      expect(Decomp.quickDecomp(_points(_lShape)).map(_coords), [
        [
          [0, 120],
          [0, 0],
          [40, 0],
          [40, 80],
        ],
        [
          [40, 80],
          [120, 80],
          [120, 120],
          [0, 120],
        ],
      ]);

      expect(Decomp.quickDecomp(_points(_uCup)).map(_coords), [
        [
          [0, 80],
          [0, 0],
          [20, 0],
          [20, 60],
        ],
        [
          [100, 80],
          [0, 80],
          [20, 60],
          [80, 60],
        ],
        [
          [80, 60],
          [80, 0],
          [100, 0],
          [100, 80],
        ],
      ]);

      expect(Decomp.quickDecomp(_points(_arrow)).map(_coords), [
        [
          [0, 50],
          [40, 0],
          [40, 20],
        ],
        [
          [40, 80],
          [40, 100],
          [0, 50],
        ],
        [
          [0, 50],
          [40, 20],
          [100, 20],
          [100, 80],
          [40, 80],
        ],
      ]);
    });

    test('the direction the outline is listed in does not change the pieces', () {
      for (final String path in [_lShape, _uCup, _arrow, _star, _horseshoe, _comb]) {
        final List<Vector> forwards = _points(path);
        final List<Vector> backwards = forwards.reversed.toList();
        // Bring both to the same counter-clockwise list before comparing.
        final List<Vector> reference = _signedArea(forwards) > 0 ? forwards : backwards;

        final expected = Decomp.quickDecomp(reference).map(_coords).toList();
        expect(Decomp.quickDecomp(forwards).map(_coords).toList(), expected);
        expect(Decomp.quickDecomp(backwards).map(_coords).toList(), expected);
      }
    });

    test('adds a new point on the outline when a notch faces a bare edge', () {
      // A square with a V cut into its top edge. Nothing but the bottom edge
      // is in sight of the tip of the V, so the cut ends on a new point there.
      final List<Vector> polygon = _points('0 0 40 0 50 30 60 0 100 0 100 100 0 100');

      final List<List<Vector>> pieces = Decomp.quickDecomp(polygon);

      expect(pieces, hasLength(2));
      final Iterable<List<double>> all = pieces.expand(_coords);
      expect(all, anyElement(equals([50, 100])), reason: 'the new point is in the middle of the bottom edge');
      expect(_coords(polygon), isNot(anyElement(equals([50, 100]))));
      for (final List<Vector> piece in pieces) {
        expect(Vertices.isConvex(piece), isTrue);
      }
      expect(pieces.map(_signedArea).reduce((a, b) => a + b), closeTo(Vertices.area(polygon), 1e-6));
    });

    test('does not modify the input and returns independent points', () {
      // Clockwise, so the algorithm has to reverse its working copy.
      final List<Vector> polygon = _points(_horseshoe);
      final List<Vector> sameObjects = List<Vector>.of(polygon);
      final List<List<double>> before = _coords(polygon);

      final List<List<Vector>> pieces = Decomp.quickDecomp(polygon);

      expect(_coords(polygon), before);
      for (int i = 0; i < polygon.length; i++) {
        expect(polygon[i], same(sameObjects[i]), reason: 'the list still holds the same objects in the same order');
      }

      // Moving a returned point moves neither the input nor another piece.
      final Set<Vector> seen = Set<Vector>.identity();
      for (final List<Vector> piece in pieces) {
        for (final Vector point in piece) {
          expect(seen.add(point), isTrue, reason: 'pieces do not share point objects');
          expect(polygon.any((Vector input) => identical(input, point)), isFalse);
        }
      }
      pieces.first.first.x += 1000;
      expect(_coords(polygon), before);
    });

    test('degenerate input: fewer than three points give no pieces', () {
      expect(Decomp.quickDecomp(<Vector>[]), isEmpty);
      expect(Decomp.quickDecomp([Vector(0, 0)]), isEmpty);
      expect(Decomp.quickDecomp([Vector(0, 0), Vector(10, 0)]), isEmpty);
    });

    test('random star-shaped polygons always split into convex pieces of the same total area', () {
      final math.Random random = math.Random(20261229);
      int concave = 0;

      for (int round = 0; round < 150; round++) {
        final int count = 5 + random.nextInt(16);
        final bool clockwise = random.nextBool();
        final List<Vector> polygon = [
          for (int i = 0; i < count; i++)
            () {
              final double angle = (i + random.nextDouble() * 0.8) / count * 2 * math.pi * (clockwise ? 1 : -1);
              final double radius = 20 + random.nextDouble() * 80;
              return Vector(100 + math.cos(angle) * radius, 100 + math.sin(angle) * radius);
            }(),
        ];
        expect(Decomp.isSimple(polygon), isTrue);

        final List<List<Vector>> pieces = Decomp.quickDecomp(polygon);

        if (pieces.length > 1) concave++;
        double total = 0;
        for (final List<Vector> piece in pieces) {
          expect(Vertices.isConvex(piece), isTrue, reason: 'round $round: ${_coords(polygon)}');
          total += _signedArea(piece);
        }
        expect(total, closeTo(Vertices.area(polygon), 1e-6), reason: 'round $round: ${_coords(polygon)}');
      }

      expect(concave, greaterThan(100), reason: 'most of the generated polygons must actually be concave');
    });
  });

  group('Decomp.makeCCW', () {
    test('reverses a clockwise polygon in place and says so', () {
      final List<Vector> square = _points('0 0 0 10 10 10 10 0');
      final Vector first = square.first;

      expect(Decomp.makeCCW(square), isTrue);

      expect(_coords(square), [
        [10, 0],
        [10, 10],
        [0, 10],
        [0, 0],
      ]);
      expect(square.last, same(first), reason: 'the points are reordered, not copied');
      expect(_signedArea(square), 100);
    });

    test('leaves a counter-clockwise polygon alone', () {
      final List<Vector> square = _points('0 0 10 0 10 10 0 10');

      expect(Decomp.makeCCW(square), isFalse);

      expect(_coords(square), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);
      // Calling it again on an already reversed polygon is a no-op too.
      final List<Vector> other = _points('0 0 0 10 10 10 10 0');
      Decomp.makeCCW(other);
      expect(Decomp.makeCCW(other), isFalse);
    });

    test('decides by the bottom-right corner, so concave outlines are handled', () {
      // Matches poly-decomp.js: false for the first seven outlines, true for the horseshoe.
      expect(Decomp.makeCCW(_points(_lShape)), isFalse);
      expect(Decomp.makeCCW(_points(_star)), isFalse);
      expect(Decomp.makeCCW(_points(_horseshoe)), isTrue);
      expect(Decomp.makeCCW(_points(_lShape).reversed.toList()), isTrue);
    });

    test('ignores fewer than three points', () {
      final List<Vector> two = [Vector(5, 5), Vector(1, 1)];
      expect(Decomp.makeCCW(two), isFalse);
      expect(_coords(two), [
        [5, 5],
        [1, 1],
      ]);
      expect(Decomp.makeCCW(<Vector>[]), isFalse);
    });
  });

  group('Decomp.removeCollinearPoints', () {
    test('removes points that lie exactly on a straight edge and returns how many', () {
      final List<Vector> polygon = _points('0 0 5 0 10 0 10 10 5 10 0 10');

      expect(Decomp.removeCollinearPoints(polygon), 2);

      expect(_coords(polygon), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);
    });

    test('with zero threshold an almost straight corner is kept; a threshold angle removes it', () {
      // The point (5, 0.01) bends the bottom edge by about 0.004 radians.
      final List<Vector> exact = _points('0 0 5 0.01 10 0 10 10 0 10');
      expect(Decomp.removeCollinearPoints(exact), 0);
      expect(exact, hasLength(5));

      final List<Vector> tolerant = _points('0 0 5 0.01 10 0 10 10 0 10');
      expect(Decomp.removeCollinearPoints(tolerant, 0.01), 1);
      expect(_coords(tolerant), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);

      // A real corner (90 degrees) is far above any sensible threshold.
      final List<Vector> square = _points('0 0 10 0 10 10 0 10');
      expect(Decomp.removeCollinearPoints(square, 0.5), 0);
    });

    test('a negative threshold removes nothing', () {
      final List<Vector> polygon = _points('0 0 5 0 10 0 10 10 0 10');
      expect(Decomp.removeCollinearPoints(polygon, -1), 0);
      expect(polygon, hasLength(5));
    });

    test('never reduces a polygon below three points', () {
      final List<Vector> line = _points('0 0 1 0 2 0 3 0 4 0');
      expect(Decomp.removeCollinearPoints(line), 2);
      expect(line, hasLength(3));
    });
  });

  group('Decomp.removeDuplicatePoints', () {
    test('drops the repeated closing point of an outline', () {
      final List<Vector> polygon = _points('0 0 10 0 10 10 0 10 0 0');

      Decomp.removeDuplicatePoints(polygon);

      expect(_coords(polygon), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);
    });

    test('keeps the first of several nearby points, within the given precision', () {
      final List<Vector> strict = _points('0 0 10 0 10.004 0.004 10 10 0 10');
      Decomp.removeDuplicatePoints(strict);
      expect(strict, hasLength(5), reason: 'not exactly equal');

      final List<Vector> tolerant = _points('0 0 10 0 10.004 0.004 10 10 0 10');
      Decomp.removeDuplicatePoints(tolerant, 0.01);
      expect(_coords(tolerant), [
        [0, 0],
        [10, 0],
        [10, 10],
        [0, 10],
      ]);

      // Both coordinates must be within the precision.
      final List<Vector> apart = _points('0 0 10 0 10.004 0.5 10 10 0 10');
      Decomp.removeDuplicatePoints(apart, 0.01);
      expect(apart, hasLength(5));
    });

    test('a point repeated three times does not take an innocent neighbour with it', () {
      // poly-decomp.js removes (20, 0) here as well; this port does not.
      final List<Vector> polygon = _points('0 0 0 0 0 0 20 0 20 20 0 20');

      Decomp.removeDuplicatePoints(polygon);

      expect(_coords(polygon), [
        [0, 0],
        [20, 0],
        [20, 20],
        [0, 20],
      ]);
    });

    test('a negative precision removes nothing', () {
      final List<Vector> polygon = _points('0 0 10 0 10 10 0 10 0 0');
      Decomp.removeDuplicatePoints(polygon, -1);
      expect(polygon, hasLength(5));
    });
  });

  group('Decomp.isSimple', () {
    test('is true for outlines whose edges do not cross', () {
      for (final String path in [_lShape, _uCup, _arrow, _star, _chevron, _horseshoe, _plus, _comb]) {
        expect(Decomp.isSimple(_points(path)), isTrue, reason: path);
      }
      expect(Decomp.isSimple(_points('0 0 10 0 10 10 0 10')), isTrue);
    });

    test('is false when two edges cross', () {
      // A bow tie: the first and the third edge cross in the middle.
      expect(Decomp.isSimple(_points('0 0 10 10 10 0 0 10')), isFalse);
      expect(Decomp.isSimple(_points('0 0 10 0 10 10 5 -5')), isFalse);
      // Only the closing edge, from the last point back to the first, crosses another.
      expect(Decomp.isSimple(_points('0 0 10 -5 10 5 20 0')), isFalse);
    });

    test('does not modify the polygon', () {
      final List<Vector> polygon = _points('0 0 10 10 10 0 0 10');
      Decomp.isSimple(polygon);
      expect(_coords(polygon), [
        [0, 0],
        [10, 10],
        [10, 0],
        [0, 10],
      ]);
    });
  });
}
