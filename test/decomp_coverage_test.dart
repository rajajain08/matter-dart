import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A bar with rectangular teeth on it: full of corners that lie on one straight line.
List<Vector> _comb(math.Random random) {
  final int teeth = 1 + random.nextInt(6);
  final double toothWidth = 6 + random.nextDouble() * 20, gap = 4 + random.nextDouble() * 20;
  final double height = 6 + random.nextDouble() * 30, bar = 6 + random.nextDouble() * 20;
  final bool uneven = random.nextBool();
  final List<Vector> points = <Vector>[Vector(0, 0)];
  double x = 0;
  for (int i = 0; i < teeth; i++) {
    final double toothHeight = uneven ? height * (0.5 + random.nextDouble()) : height;
    x += gap;
    points
      ..add(Vector(x, 0))
      ..add(Vector(x, -toothHeight));
    x += toothWidth;
    points
      ..add(Vector(x, -toothHeight))
      ..add(Vector(x, 0));
  }
  x += gap;
  return points
    ..add(Vector(x, 0))
    ..add(Vector(x, bar))
    ..add(Vector(0, bar));
}

/// A star-shaped outline: corners at growing angles and random distances from the middle.
List<Vector> _star(math.Random random) {
  final int count = 5 + random.nextInt(20);
  return <Vector>[
    for (int i = 0; i < count; i++)
      () {
        final double angle = (i + 0.1 + 0.8 * random.nextDouble()) / count * 2 * math.pi;
        final double radius = 20 + 80 * random.nextDouble();
        return Vector(radius * math.cos(angle), radius * math.sin(angle));
      }(),
  ];
}

/// A sloping slab with bumps and dents on its straight top edge.
List<Vector> _bumpySlab(math.Random random) {
  final double slope = (random.nextDouble() - 0.5) * 0.4, length = 150 + random.nextDouble() * 150;
  final double thickness = 10 + random.nextDouble() * 20;
  final int count = 1 + random.nextInt(3);
  final List<Vector> points = <Vector>[Vector(0, 0)];
  double x = 0;
  for (int i = 0; i < count; i++) {
    final double section = length / (count + 1);
    final double from = x + section * (0.3 + 0.2 * random.nextDouble()),
        width = section * (0.2 + 0.3 * random.nextDouble());
    final double height = (random.nextBool() ? -1 : 1) * (3 + random.nextDouble() * 6);
    points
      ..add(Vector(from, from * slope))
      ..add(Vector(from + width * 0.3, (from + width * 0.3) * slope + height))
      ..add(Vector(from + width * 0.7, (from + width * 0.7) * slope + height))
      ..add(Vector(from + width, (from + width) * slope));
    x += section;
  }
  return points
    ..add(Vector(length, length * slope))
    ..add(Vector(length, length * slope + thickness))
    ..add(Vector(0, thickness));
}

/// Whether [piece] turns the same way at every corner, give or take rounding on corners that are straight.
bool _isConvex(List<Vector> piece) {
  double size = 0;
  for (final Vector a in piece) {
    for (final Vector b in piece) {
      size = math.max(size, math.max((a.x - b.x).abs(), (a.y - b.y).abs()));
    }
  }
  bool left = false, right = false;
  for (int i = 0; i < piece.length; i++) {
    final Vector a = piece[i], b = piece[(i + 1) % piece.length], c = piece[(i + 2) % piece.length];
    final double turn = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
    if (turn > size * size * 1e-9) left = true;
    if (turn < -size * size * 1e-9) right = true;
  }
  return !(left && right);
}

void main() {
  group('Decomp.quickDecomp covers the whole outline', () {
    // The slab of the Car scene: a 210 x 14 slab sloping at 0.08 with a trapezoid bump (44 wide at its foot, 16 at
    // its top, 8 high) on its top edge. Area 210 * 14 + (44 + 16) / 2 * 8 = 3180. The corners either side of the
    // bump lie on one line, on which Bayazit's algorithm loses its way: it returned the bump alone, area 240.
    // (poly-decomp.js 0.3.0, which Matter.js 0.17.1 uses, does the same.)
    List<Vector> slab() => [
      Vector(0.0, 176.6), Vector(125.0, 186.6), Vector(139.0, 179.72), Vector(155.0, 181.0), //
      Vector(169.0, 190.12), Vector(210.0, 193.4), Vector(210.0, 207.4), Vector(0.0, 190.6),
    ];

    test('a sloping slab with a bump on it', () {
      final List<List<Vector>> pieces = Decomp.quickDecomp(slab());

      expect(pieces.fold<double>(0, (sum, piece) => sum + Vertices.area(piece)), closeTo(3180, 1e-6));
      expect(pieces.every(_isConvex), isTrue);
      expect(pieces.length, lessThanOrEqualTo(4));

      final Body body = Bodies.fromVertices(0, 0, slab());
      expect(body.area, closeTo(3180, 1e-6));
      expect(body.bounds.width, closeTo(210, 1e-9));
      expect(body.bounds.height, closeTo(207.4 - 176.6, 1e-9));
    });

    test('the same slab wherever it is, whichever way round, from whichever corner', () {
      for (final double dy in [0.0, -176.6, 1000.0, 0.3]) {
        for (final bool reversed in [false, true]) {
          for (int start = 0; start < 8; start++) {
            List<Vector> outline = [for (final Vector point in slab()) Vector(point.x, point.y + dy)];
            if (reversed) outline = outline.reversed.toList();
            outline = [...outline.sublist(start), ...outline.sublist(0, start)];

            final Body body = Bodies.fromVertices(0, 0, outline);
            expect(body.area, closeTo(3180, 1e-6), reason: 'moved by $dy, reversed $reversed, from corner $start');
          }
        }
      }
    });

    test('a "T", a "+" and a castle wall: shapes whose notches sit on straight edges', () {
      final Map<String, (List<List<double>>, double)> shapes = {
        'T': (
          [
            [0, 0],
            [90, 0],
            [90, 20],
            [55, 20],
            [55, 100],
            [35, 100],
            [35, 20],
            [0, 20],
          ],
          90 * 20 + 20 * 80,
        ),
        '+': (
          [
            [30, 0],
            [60, 0],
            [60, 30],
            [90, 30],
            [90, 60],
            [60, 60],
            [60, 90],
            [30, 90],
            [30, 60],
            [0, 60],
            [0, 30],
            [30, 30],
          ],
          5 * 900,
        ),
        'castle': (
          [
            [0, 0],
            [20, 0],
            [20, 15],
            [40, 15],
            [40, 0],
            [60, 0],
            [60, 15],
            [80, 15],
            [80, 0],
            [100, 0],
            [100, 50],
            [0, 50],
          ],
          100 * 50 - 2 * 20 * 15,
        ),
      };
      shapes.forEach((String name, (List<List<double>>, double) shape) {
        for (final double angle in [0.0, 0.3, 1.1, 2.9]) {
          final List<Vector> outline = [
            for (final List<double> p in shape.$1)
              Vector(
                300 + p[0] * math.cos(angle) - p[1] * math.sin(angle),
                200 + p[0] * math.sin(angle) + p[1] * math.cos(angle),
              ),
          ];
          final List<List<Vector>> pieces = Decomp.quickDecomp(outline);
          expect(
            pieces.fold<double>(0, (sum, piece) => sum + Vertices.area(piece)),
            closeTo(shape.$2, 1e-6),
            reason: '$name turned by $angle',
          );
          expect(pieces.every(_isConvex), isTrue, reason: '$name turned by $angle');
          expect(Bodies.fromVertices(0, 0, outline).area, closeTo(shape.$2, 1e-6), reason: '$name turned by $angle');
        }
      });
    });

    test('random combs, stars and bumpy slabs: the pieces are convex and add up to the outline', () {
      final math.Random random = math.Random(42);
      for (int n = 0; n < 600; n++) {
        final String kind = ['comb', 'star', 'bumpy slab'][n % 3];
        List<Vector> outline = switch (kind) {
          'comb' => _comb(random),
          'star' => _star(random),
          _ => _bumpySlab(random),
        };
        // Anywhere, at any angle, in either direction, starting at any corner, closed or not.
        final double angle = random.nextBool() ? 0 : random.nextDouble() * 2 * math.pi;
        final double dx = random.nextDouble() * 500, dy = random.nextDouble() * 500;
        outline = [
          for (final Vector p in outline)
            Vector(
              dx + p.x * math.cos(angle) - p.y * math.sin(angle),
              dy + p.x * math.sin(angle) + p.y * math.cos(angle),
            ),
        ];
        if (random.nextBool()) outline = outline.reversed.toList();
        final int start = random.nextInt(outline.length);
        outline = [...outline.sublist(start), ...outline.sublist(0, start)];
        final bool closed = random.nextBool();
        if (closed) outline.add(Vector(outline.first.x, outline.first.y));
        final double area = Vertices.area(outline);
        final String where = '$kind $n (${outline.length} points${closed ? ', closed' : ''})';

        final List<Vector> clean = [for (final Vector p in outline) Vector(p.x, p.y)];
        Decomp.removeDuplicatePoints(clean, 0.01);
        final List<List<Vector>> pieces = Decomp.quickDecomp(clean);
        final double covered = pieces.fold<double>(0, (sum, piece) => sum + Vertices.area(piece));
        expect(covered, closeTo(area, area * 0.01), reason: where);
        expect(pieces.every(_isConvex), isTrue, reason: where);

        // And as a body: nothing is left out but pieces below minimumArea, of which there are none here.
        final Body body = Bodies.fromVertices(0, 0, outline, null, false, 0.01, 0);
        expect(body.area, closeTo(area, area * 0.01), reason: where);
        for (final Body part in body.parts.length > 1 ? body.parts.skip(1) : body.parts) {
          expect(_isConvex(part.vertices), isTrue, reason: where);
        }
      }
    });
  });

  group('Bodies.fromVertices never hands back part of an outline', () {
    test('an outline whose edges cross is refused with an explanation', () {
      // A figure of eight with unequal halves: the area between its edges cannot be cut into convex pieces.
      final List<Vector> crossed = [Vector(0, 0), Vector(100, 60), Vector(100, 0), Vector(0, 100), Vector(-40, 50)];
      expect(Decomp.isSimple(crossed), isFalse);

      expect(
        () => Bodies.fromVertices(0, 0, crossed),
        throwsA(
          isA<ArgumentError>().having(
            (error) => '${error.message}',
            'message',
            contains('could not be cut into convex pieces'),
          ),
        ),
      );
    });

    test('pieces left out for being smaller than minimumArea are not held against the outline', () {
      // A 40 x 40 square with a 2 x 2 nub on its right side (area 4, below the default minimumArea of 10).
      final List<Vector> outline = [
        Vector(0, 0), Vector(40, 0), Vector(40, 19), Vector(42, 19), //
        Vector(42, 21), Vector(40, 21), Vector(40, 40), Vector(0, 40),
      ];
      expect(Bodies.fromVertices(0, 0, outline).area, closeTo(1600, 1e-6));
      expect(Bodies.fromVertices(0, 0, outline, null, false, 0.01, 0).area, closeTo(1604, 1e-6));
    });

    // A turn is judged by three points in a row; where two of them are the same point there is no turn to see.
    test('a closed "L" that starts and ends at its inner corner is not taken for convex', () {
      final List<Vector> ell = [
        Vector(40, 80),
        Vector(120, 80),
        Vector(120, 120),
        Vector(0, 120),
        Vector(0, 0),
        Vector(40, 0),
        Vector(40, 80), //
      ];
      final Body body = Bodies.fromVertices(0, 0, ell);

      expect(body.parts.length, 3, reason: 'two convex pieces, not one body the shape of its hull');
      expect(body.area, closeTo(8000, 1e-9));
    });
  });

  group('Decomp.makeCCW', () {
    double signedArea(List<Vector> polygon) {
      double sum = 0;
      for (int i = 0; i < polygon.length; i++) {
        final Vector a = polygon[i], b = polygon[(i + 1) % polygon.length];
        sum += a.x * b.y - b.x * a.y;
      }
      return sum / 2;
    }

    // poly-decomp.js decides by the turn at the bottom right corner. If the outline is closed with a repeat of
    // that corner, one of its neighbours is the corner itself, the turn has no direction, and the outline was
    // taken for clockwise and reversed.
    test('leaves a counter-clockwise outline alone when its closing point repeats the first', () {
      final List<Vector> open = [Vector(10, 0), Vector(10, 10), Vector(0, 10), Vector(0, 0)];
      expect(Decomp.makeCCW(open), isFalse);

      final List<Vector> closed = [Vector(10, 0), Vector(10, 10), Vector(0, 10), Vector(0, 0), Vector(10, 0)];
      expect(signedArea(closed), greaterThan(0));
      expect(Decomp.makeCCW(closed), isFalse);
      expect(signedArea(closed), greaterThan(0));
    });

    test('reverses a clockwise outline, closed or not, from whichever corner it starts', () {
      for (int start = 0; start < 4; start++) {
        for (final bool closed in [false, true]) {
          final List<Vector> square = [Vector(0, 0), Vector(0, 10), Vector(10, 10), Vector(10, 0)];
          final List<Vector> outline = [...square.sublist(start), ...square.sublist(0, start)];
          if (closed) outline.add(Vector(outline.first.x, outline.first.y));
          expect(signedArea(outline), lessThan(0));

          expect(Decomp.makeCCW(outline), isTrue, reason: 'from corner $start, closed $closed');
          expect(signedArea(outline), greaterThan(0));
          expect(Decomp.makeCCW(outline), isFalse);
        }
      }
    });

    test('a closed outline still makes the body it always made', () {
      final List<Vector> ell = [
        Vector(0, 0), Vector(40, 0), Vector(40, 80), Vector(120, 80), Vector(120, 120), Vector(0, 120), //
      ];
      final Body open = Bodies.fromVertices(200, 100, ell);
      for (int start = 0; start < ell.length; start++) {
        final List<Vector> outline = [...ell.sublist(start), ...ell.sublist(0, start)];
        outline.add(Vector(outline.first.x, outline.first.y));
        for (final List<Vector> way in [outline, outline.reversed.toList()]) {
          final Body closed = Bodies.fromVertices(200, 100, way);
          expect(closed.parts.length, open.parts.length);
          expect(closed.area, closeTo(open.area, 1e-9));
          expect(closed.inertia, closeTo(open.inertia, 1e-6));
          expect(closed.bounds.min.x, closeTo(open.bounds.min.x, 1e-9));
          expect(closed.bounds.max.y, closeTo(open.bounds.max.y, 1e-9));
        }
      }
    });
  });
}
