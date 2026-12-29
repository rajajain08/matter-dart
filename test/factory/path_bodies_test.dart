import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Area of the union of a body's convex pieces (they do not overlap for a decomposed outline).
double _area(Body body) => body.area;

void main() {
  group('Vertices.outlines', () {
    test('a rectangle path gives exactly its four corners', () {
      final outlines = Vertices.outlines(Path()..addRect(const Rect.fromLTWH(10, 20, 80, 40)));

      expect(outlines, hasLength(1));
      final points = outlines.single;
      expect(points, hasLength(4));
      for (final corner in const [Offset(10, 20), Offset(90, 20), Offset(90, 60), Offset(10, 60)]) {
        expect(
          points.any((p) => (p.x - corner.dx).abs() < 1e-3 && (p.y - corner.dy).abs() < 1e-3),
          isTrue,
          reason: 'corner $corner is missing from $points',
        );
      }
    });

    test('a polygon that does not start at a corner still gets every corner exactly', () {
      // A triangle whose path starts in the middle of an edge.
      final path =
          Path()
            ..moveTo(50, 0)
            ..lineTo(100, 0)
            ..lineTo(0, 80)
            ..lineTo(0, 0)
            ..close();
      final points = Vertices.outlines(path).single;

      expect(points, hasLength(3), reason: 'the starting point lies on an edge and must not become a vertex');
      for (final corner in const [Offset(100, 0), Offset(0, 80), Offset(0, 0)]) {
        expect(points.any((p) => (p.x - corner.dx).abs() < 1e-3 && (p.y - corner.dy).abs() < 1e-3), isTrue);
      }
    });

    test('a circle stays within the tolerance and a smaller tolerance gives more points', () {
      final path = Path()..addOval(Rect.fromCircle(center: const Offset(100, 100), radius: 40));
      final coarse = Vertices.outlines(path, tolerance: 2).single;
      final fine = Vertices.outlines(path, tolerance: 0.25).single;

      expect(fine.length, greaterThan(coarse.length));
      expect(coarse.length, inInclusiveRange(6, 16));
      for (final points in [coarse, fine]) {
        for (final p in points) {
          expect(math.sqrt(math.pow(p.x - 100, 2) + math.pow(p.y - 100, 2)), closeTo(40, 0.05));
        }
      }
      // The polygon is inscribed, so its area is a little less than the disc's, by an amount set by the tolerance.
      const double disc = math.pi * 40 * 40;
      expect(Vertices.area(fine), inInclusiveRange(disc * 0.985, disc));
      expect(Vertices.area(coarse), inInclusiveRange(disc * 0.88, disc));
    });

    test('a rounded rectangle keeps long straight edges as single edges', () {
      final path = Path()..addRRect(RRect.fromLTRBR(0, 0, 200, 60, const Radius.circular(20)));
      final points = Vertices.outlines(path).single;

      // Four arcs of a few points each, nothing along the straight runs.
      expect(points.length, inInclusiveRange(16, 40));
      expect(points.where((p) => p.y.abs() < 1e-6 && p.x > 30 && p.x < 170), isEmpty);
    });

    test('every contour becomes an outline, and holes are left out', () {
      final twoSquares =
          Path()
            ..addRect(const Rect.fromLTWH(0, 0, 40, 40))
            ..addRect(const Rect.fromLTWH(60, 0, 40, 40));
      expect(Vertices.outlines(twoSquares), hasLength(2));

      final ring =
          Path()
            ..addOval(Rect.fromCircle(center: Offset.zero, radius: 50))
            ..addOval(Rect.fromCircle(center: Offset.zero, radius: 30));
      final outlines = Vertices.outlines(ring);
      expect(outlines, hasLength(1));
      expect(Vertices.area(outlines.single), greaterThan(math.pi * 50 * 50 * 0.97));
    });

    test('paths without an area give nothing, and a bad tolerance is rejected', () {
      expect(Vertices.outlines(Path()), isEmpty);
      expect(
        Vertices.outlines(
          Path()
            ..moveTo(0, 0)
            ..lineTo(100, 0),
        ),
        isEmpty,
      );
      expect(() => Vertices.outlines(Path()..addRect(Rect.largest), tolerance: 0), throwsArgumentError);
    });

    test('an open contour is closed with a straight edge', () {
      final open =
          Path()
            ..moveTo(0, 0)
            ..lineTo(100, 0)
            ..lineTo(100, 50);
      final points = Vertices.outlines(open).single;
      expect(points, hasLength(3));
      expect(Vertices.area(points), closeTo(2500, 1e-6));
    });
  });

  group('Vertices.simplify', () {
    test('drops points that lie on straight edges and keeps the corners', () {
      final dense = <Vector>[
        for (int i = 0; i < 10; i++) Vector(i * 10.0, 0),
        for (int i = 0; i < 10; i++) Vector(100, i * 10.0),
        for (int i = 0; i < 10; i++) Vector(100 - i * 10.0, 100),
        for (int i = 0; i < 10; i++) Vector(0, 100 - i * 10.0),
      ];
      final simple = Vertices.simplify(dense, 0.5);

      expect(simple, hasLength(4));
      expect(Vertices.area(simple), closeTo(10000, 1e-9));
      expect(dense, hasLength(40), reason: 'the input list is not modified');
    });

    test('keeps detail larger than the tolerance and removes detail smaller than it', () {
      final withBump = <Vector>[Vector(0, 0), Vector(50, -3), Vector(100, 0), Vector(100, 100), Vector(0, 100)];
      expect(Vertices.simplify(withBump, 1), hasLength(5));
      expect(Vertices.simplify(withBump, 5), hasLength(4));
    });

    test('three points or fewer come back unchanged', () {
      final triangle = <Vector>[Vector(0, 0), Vector(10, 0), Vector(0, 10)];
      expect(Vertices.simplify(triangle, 100), hasLength(3));
    });
  });

  group('Svg.parsePath', () {
    Rect boundsOf(String data) => Svg.parsePath(data).getBounds();

    /// The bounds of the curve itself. (`Path.getBounds` also covers the control points of curves.)
    Rect tightBounds(String data) {
      double left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
      for (final metric in Svg.parsePath(data).computeMetrics()) {
        for (double offset = 0; offset <= metric.length; offset += 0.05) {
          final Offset p = metric.getTangentForOffset(offset)!.position;
          left = math.min(left, p.dx);
          top = math.min(top, p.dy);
          right = math.max(right, p.dx);
          bottom = math.max(bottom, p.dy);
        }
      }
      return Rect.fromLTRB(left, top, right, bottom);
    }

    test('absolute and relative lines, with implicit line commands after a move', () {
      expect(boundsOf('M10 20 L90 20 L90 60 L10 60 Z'), const Rect.fromLTRB(10, 20, 90, 60));
      expect(boundsOf('m10 20 l80 0 l0 40 l-80 0 z'), const Rect.fromLTRB(10, 20, 90, 60));
      expect(boundsOf('M10 20 90 20 90 60 10 60Z'), const Rect.fromLTRB(10, 20, 90, 60));
      expect(boundsOf('m10,20 80,0 0,40 -80,0z'), const Rect.fromLTRB(10, 20, 90, 60));
    });

    test('horizontal and vertical lines', () {
      expect(boundsOf('M0 0 H80 V40 H0 Z'), const Rect.fromLTRB(0, 0, 80, 40));
      expect(boundsOf('M5 5 h80 v40 h-80 z'), const Rect.fromLTRB(5, 5, 85, 45));
    });

    test('numbers glued together: signs, leading dots and exponents', () {
      expect(boundsOf('M0-10L20-10L20 10L0 10Z'), const Rect.fromLTRB(0, -10, 20, 10));
      expect(boundsOf('M.5.5L10.5.5L10.5 9.5L.5 9.5Z'), const Rect.fromLTRB(0.5, 0.5, 10.5, 9.5));
      expect(boundsOf('M0 0L1e2 0L1e2 5E1L0 50Z'), const Rect.fromLTRB(0, 0, 100, 50));
    });

    test('curves: cubic, smooth cubic, quadratic and smooth quadratic', () {
      // y(t) = 150 t (1 - t): the arch is 37.5 deep.
      expect(tightBounds('M0 0 C0 50 100 50 100 0 Z').bottom, closeTo(37.5, 0.01));
      expect(Svg.parsePath('M0 0 C0 50 100 50 100 0 Z').contains(const Offset(50, 20)), isTrue);

      // S mirrors the previous control point: the first arch (down) continues smoothly into a second one (up).
      final Rect smooth = tightBounds('M0 0 C0 50 50 50 50 0 S100 -50 100 0');
      expect(smooth.bottom, closeTo(37.5, 0.01));
      expect(smooth.top, closeTo(-37.5, 0.01));
      // The same written relatively.
      final Rect relative = tightBounds('m0 0 c0 50 50 50 50 0 s50 -50 50 0');
      expect(relative.bottom, closeTo(37.5, 0.01));
      expect(relative.top, closeTo(-37.5, 0.01));
      expect(relative.right, closeTo(100, 0.01));

      expect(tightBounds('M0 0 Q50 100 100 0 Z').bottom, closeTo(50, 0.01));

      // T mirrors the quadratic control point: down 25, then up 25.
      final Rect smoothQuad = tightBounds('M0 0 Q25 50 50 0 T100 0');
      expect(smoothQuad.bottom, closeTo(25, 0.01));
      expect(smoothQuad.top, closeTo(-25, 0.01));
    });

    test('arcs, including flags written without separators', () {
      // Two half circles of radius 50 make a full circle.
      for (final data in ['M0 50 A50 50 0 0 1 100 50 A50 50 0 0 1 0 50 Z', 'M0 50a50 50 0 01100 0a50 50 0 01-100 0z']) {
        final Rect bounds = boundsOf(data);
        expect(bounds.left, closeTo(0, 0.01));
        expect(bounds.top, closeTo(0, 0.01));
        expect(bounds.right, closeTo(100, 0.01));
        expect(bounds.bottom, closeTo(100, 0.01));
      }
      // The sweep flag picks the side: 1 bulges up on screen (clockwise from left to right), 0 bulges down.
      expect(boundsOf('M0 0 A50 50 0 0 1 100 0').top, closeTo(-50, 0.01));
      expect(boundsOf('M0 0 A50 50 0 0 0 100 0').bottom, closeTo(50, 0.01));
      // A zero radius is a straight line.
      expect(boundsOf('M0 0 A0 0 0 0 1 100 0'), const Rect.fromLTRB(0, 0, 100, 0));
    });

    test('a close returns to the start of the sub-path, for the relative command that follows', () {
      expect(boundsOf('M10 10 h20 v20 h-20 z m40 0 h20 v20 h-20 z'), const Rect.fromLTRB(10, 10, 70, 30));
    });

    test('rejects data that is not a path', () {
      expect(() => Svg.parsePath('10 10 L 20 20'), throwsFormatException);
      expect(() => Svg.parsePath('M10 10 L20'), throwsFormatException);
      expect(() => Svg.parsePath('M10 10 X20 20'), throwsFormatException);
      expect(() => Svg.parsePath('M0 0 A10 10 0 2 1 20 20'), throwsFormatException);
      expect(() => Svg.parsePath('M0 0 L10 10 Z 5 5'), throwsFormatException);
      expect(Svg.parsePath('').getBounds(), Rect.zero);
      expect(Svg.parsePath('   ').getBounds(), Rect.zero);
    });

    test('pathToVertices gives the first outline and pathToVertexSets all of them', () {
      const data = 'M0 0 H40 V40 H0 Z M60 0 H100 V40 H60 Z';
      expect(Svg.pathToVertexSets(data), hasLength(2));
      expect(Svg.pathToVertices(data), hasLength(4));
      expect(Svg.pathToVertices('M0 0 L10 0'), isEmpty);
    });
  });

  group('Bodies.fromPath', () {
    test('the body sits exactly where the path is drawn', () {
      final path = Path()..addRRect(RRect.fromLTRBR(40, 300, 240, 330, const Radius.circular(15)));
      final body = Bodies.fromPath(path);

      expect(body.bounds.min.x, closeTo(40, 0.5));
      expect(body.bounds.min.y, closeTo(300, 0.5));
      expect(body.bounds.max.x, closeTo(240, 0.5));
      expect(body.bounds.max.y, closeTo(330, 0.5));
      expect(body.position.x, closeTo(140, 0.5));
      expect(body.position.y, closeTo(315, 0.5));
      // A stadium: rectangle plus two half discs, minus what the straight edges cut off the curves.
      const double exact = 170 * 30 + math.pi * 15 * 15;
      expect(_area(body), inInclusiveRange(exact * 0.97, exact));
    });

    test('a convex path is one ordinary body, a concave one a compound body', () {
      final convex = Bodies.fromPath(Path()..addOval(const Rect.fromLTWH(0, 0, 80, 50)));
      expect(convex.parts, hasLength(1));

      final lShape =
          Path()
            ..moveTo(0, 0)
            ..lineTo(40, 0)
            ..lineTo(40, 80)
            ..lineTo(120, 80)
            ..lineTo(120, 120)
            ..lineTo(0, 120)
            ..close();
      final concave = Bodies.fromPath(lShape);
      expect(concave.parts.length, greaterThan(2));
      expect(_area(concave), closeTo(40 * 80 + 120 * 40, 1));
      expect(concave.bounds.min.x, closeTo(0, 1e-6));
      expect(concave.bounds.max.y, closeTo(120, 1e-6));
    });

    test('position moves the centre of mass, and the angle turns the body about it', () {
      final path = Path()..addRect(const Rect.fromLTWH(500, 500, 100, 20));
      final moved = Bodies.fromPath(path, position: Vector(50, 60));
      expect(moved.position.x, closeTo(50, 1e-9));
      expect(moved.position.y, closeTo(60, 1e-9));
      expect(moved.bounds.max.x - moved.bounds.min.x, closeTo(100, 1e-6));

      final turned = Bodies.fromPath(path, options: BodyOptions(angle: math.pi / 2));
      expect(turned.position.x, closeTo(550, 1e-6));
      expect(turned.position.y, closeTo(510, 1e-6));
      expect(turned.bounds.max.x - turned.bounds.min.x, closeTo(20, 1e-6));
      expect(turned.bounds.max.y - turned.bounds.min.y, closeTo(100, 1e-6));
    });

    test('options apply: label, material, static', () {
      final Path square = Path()..addRect(const Rect.fromLTWH(0, 0, 50, 50));
      final body = Bodies.fromPath(square, options: BodyOptions(label: 'crate', restitution: 0.7, density: 0.004));
      expect(body.label, 'crate');
      expect(body.restitution, 0.7);
      expect(body.mass, closeTo(2500 * 0.004, 1e-9));

      final wall = Bodies.fromPath(square, options: BodyOptions(isStatic: true));
      expect(wall.isStatic, isTrue);
      expect(wall.bounds.min.x, closeTo(0, 1e-9));
      expect(wall.bounds.max.y, closeTo(50, 1e-9));
    });

    test('a path with no area is rejected', () {
      expect(() => Bodies.fromPath(Path()), throwsArgumentError);
      expect(
        () => Bodies.fromPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(100, 0),
        ),
        throwsArgumentError,
      );
    });

    test('a body made from a curved path falls, lands on the floor and comes to rest on it', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 410, 400, 20, BodyOptions(isStatic: true));
      final blob = Bodies.fromPath(
        Path()
          ..moveTo(170, 40)
          ..cubicTo(230, 20, 260, 80, 220, 110)
          ..quadraticBezierTo(160, 130, 150, 80)
          ..close(),
      );
      engine.world.add([floor, blob]);

      for (int i = 0; i < 400; i++) {
        engine.update(1000 / 60);
      }
      expect(blob.bounds.max.y, closeTo(400, 1.5), reason: 'it rests on the floor, whose top is at 400');
      expect(blob.speed, lessThan(0.3));
      expect(blob.position.x, inInclusiveRange(100, 300));
    });
  });

  group('Bodies.fromSvgPath', () {
    const String heart = 'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z';

    test('the centre of mass goes where asked and scale multiplies the size', () {
      final body = Bodies.fromSvgPath(200, 120, heart);
      expect(body.position.x, closeTo(200, 1e-9));
      expect(body.position.y, closeTo(120, 1e-9));
      expect(body.bounds.max.x - body.bounds.min.x, closeTo(100, 1));
      expect(body.bounds.max.y - body.bounds.min.y, closeTo(90, 1));
      // A heart is symmetric: its centre of mass is on its axis.
      expect((body.bounds.min.x + body.bounds.max.x) / 2, closeTo(200, 0.5));

      final big = Bodies.fromSvgPath(200, 120, heart, scale: 2);
      expect(big.bounds.max.x - big.bounds.min.x, closeTo(200, 1));
      expect(big.area, closeTo(body.area * 4, body.area * 0.05));
    });

    test('scale brings a small icon up to world size before the curves are measured', () {
      // A disc of radius 2, as an icon might draw it. Scaled by 20 it must be as round as a disc drawn at 40.
      const String dot = 'M0 2 A2 2 0 0 1 4 2 A2 2 0 0 1 0 2 Z';
      final body = Bodies.fromSvgPath(0, 0, dot, scale: 20);
      expect(body.area, inInclusiveRange(math.pi * 1600 * 0.97, math.pi * 1600));
      expect(body.vertices.length, greaterThan(12));
    });

    test('invalid data throws a FormatException', () {
      expect(() => Bodies.fromSvgPath(0, 0, 'not a path'), throwsFormatException);
    });
  });

  group('Bodies.fromShapeBorder', () {
    test('a stadium border fills its rectangle', () {
      final pill = Bodies.fromShapeBorder(const StadiumBorder(), const Rect.fromLTWH(40, 200, 120, 40));
      expect(pill.bounds.min.x, closeTo(40, 0.5));
      expect(pill.bounds.max.x, closeTo(160, 0.5));
      expect(pill.bounds.min.y, closeTo(200, 0.5));
      expect(pill.bounds.max.y, closeTo(240, 0.5));
      expect(pill.parts, hasLength(1), reason: 'a stadium is convex');
    });

    test('a star border becomes a concave compound body with five points', () {
      final star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(100, 40, 80, 80));
      expect(star.parts.length, greaterThan(2));
      expect(star.bounds.min.x, greaterThanOrEqualTo(100 - 0.5));
      expect(star.bounds.max.x, lessThanOrEqualTo(180 + 0.5));
      expect(star.area, inInclusiveRange(800, 3200));
    });

    test('rounded, beveled and continuous rectangles and circles all work', () {
      const Rect rect = Rect.fromLTWH(0, 0, 100, 60);
      final borders = <ShapeBorder>[
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        BeveledRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ContinuousRectangleBorder(borderRadius: BorderRadius.circular(24)),
        const CircleBorder(),
        const OvalBorder(),
      ];
      for (final border in borders) {
        final body = Bodies.fromShapeBorder(border, rect);
        expect(body.area, inInclusiveRange(2500, 6000), reason: '$border');
        expect(body.bounds.max.y - body.bounds.min.y, closeTo(60, 1), reason: '$border');
      }
      // The bevel has exactly eight corners.
      final beveled = Bodies.fromShapeBorder(BeveledRectangleBorder(borderRadius: BorderRadius.circular(12)), rect);
      expect(beveled.vertices, hasLength(8));
    });
  });
  group('bodies from paths have the area of their path', () {
    /// The area a path encloses, from a much finer outline than the default.
    double pathArea(Path path) {
      return Vertices.outlines(path, tolerance: 0.02).fold<double>(0, (sum, outline) => sum + Vertices.area(outline));
    }

    Path gear({int teeth = 8, double inner = 20, double outer = 29}) {
      final Path path = Path();
      final int corners = teeth * 4;
      for (int i = 0; i < corners; i++) {
        final double radius = i % 4 < 2 ? outer : inner;
        final double angle = (i + 0.5) * 2 * math.pi / corners;
        final double x = radius * math.cos(angle), y = radius * math.sin(angle);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      return path..close();
    }

    Path bowl(double left, double right, double rim, double bottom) {
      return Path()
        ..moveTo(left, rim)
        ..cubicTo(left + 30, bottom + 40, right - 30, bottom + 40, right, rim)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..close();
    }

    // The shapes of the gallery's "Paths" scene (example/lib/demos/paths_demo.dart), and the slab of its "Car"
    // scene, of which Bodies.fromVertices once kept only a thirteenth.
    final Map<String, Path> shapes = <String, Path>{
      'heart': Svg.parsePath('M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z'),
      'moon': Svg.parsePath('M30 0 A30 30 0 1 0 30 60 A40 40 0 0 1 30 0 Z'),
      'cloud': Svg.parsePath('M20 50 A20 20 0 0 1 24 12 A24 24 0 0 1 68 14 A18 18 0 0 1 82 50 Z'),
      'bolt': Svg.parsePath('M30 0 L0 44 L22 44 L10 80 L50 30 L28 30 Z'),
      'gear': gear(),
      'blob':
          Path()
            ..moveTo(20, 0)
            ..cubicTo(60, -18, 86, 28, 58, 52)
            ..quadraticBezierTo(14, 70, 0, 34)
            ..quadraticBezierTo(-4, 8, 20, 0)
            ..close(),
      'star': const StarBorder(points: 5, innerRadiusRatio: 0.5).getOuterPath(const Rect.fromLTWH(0, 0, 62, 62)),
      'stadium': const StadiumBorder().getOuterPath(const Rect.fromLTWH(0, 0, 76, 30)),
      'bowl (wide layout)': bowl(20, 980, 390, 600),
      'bowl (phone layout)': bowl(20, 380, 600, 750),
      'slab with a bump':
          Path()..addPolygon(const [
            Offset(0.0, 176.6), Offset(125.0, 186.6), Offset(139.0, 179.72), Offset(155.0, 181.0), //
            Offset(169.0, 190.12), Offset(210.0, 193.4), Offset(210.0, 207.4), Offset(0.0, 190.6),
          ], true),
    };

    // The scale the gallery gives the shapes it does not use as drawn. (Pieces with an area below 10, the default
    // minimumArea, are left out of a body, which costs a thin shape more the smaller it is made.)
    const Map<String, double> galleryScale = <String, double>{'heart': 0.55, 'cloud': 0.8, 'bolt': 0.9};

    shapes.forEach((String name, Path path) {
      test('$name, at the size it is drawn, the size the gallery uses and twice the size', () {
        for (final double scale in [1.0, galleryScale[name] ?? 1.0, 2.0]) {
          final Path scaled =
              scale == 1
                  ? path
                  : path.transform(Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
          final double expected = pathArea(scaled);
          final Body body = Bodies.fromPath(scaled);

          expect(body.area, closeTo(expected, expected * 0.03), reason: '$name at scale $scale');
          // Measured on a fine outline: Path.getBounds also takes in the control points of curves.
          final Bounds drawn = Bounds.fromVertices([
            for (final List<Vector> outline in Vertices.outlines(scaled, tolerance: 0.02)) ...outline,
          ]);
          expect(body.bounds.width, closeTo(drawn.width, 1), reason: '$name at scale $scale');
          expect(body.bounds.height, closeTo(drawn.height, 1), reason: '$name at scale $scale');
          expect(body.bounds.min.x, closeTo(drawn.min.x, 0.5), reason: '$name at scale $scale');
          expect(body.bounds.min.y, closeTo(drawn.min.y, 0.5), reason: '$name at scale $scale');
        }
      });
    });

    test('the slab as an SVG path', () {
      final Body body = Bodies.fromSvgPath(
        0,
        0,
        'M0 176.6 L125 186.6 L139 179.72 L155 181 L169 190.12 L210 193.4 L210 207.4 L0 190.6 Z',
      );
      expect(body.area, closeTo(3180, 1));
      expect(body.bounds.width, closeTo(210, 0.01));
    });

    test('a path that crosses itself is refused, not turned into part of a shape', () {
      final Path crossed =
          Path()
            ..addPolygon(const [Offset(0, 0), Offset(100, 60), Offset(100, 0), Offset(0, 100), Offset(-40, 50)], true);
      expect(() => Bodies.fromPath(crossed), throwsArgumentError);
    });
  });

  group('Bodies.fromPath puts the body where the path is', () {
    Path ell() =>
        Path()..addPolygon(const [
          Offset(100, 50), Offset(140, 50), Offset(140, 130), Offset(220, 130), Offset(220, 170), Offset(100, 170), //
        ], true);

    // A body's bounds reach ahead by its velocity, so they are not the place to measure the outline.
    test('also when the body is given a velocity', () {
      for (final Vector velocity in [Vector(-5, -3), Vector(5, 3), Vector(0, -20)]) {
        for (final Path path in [ell(), Path()..addRect(const Rect.fromLTWH(100, 50, 80, 40))]) {
          final Body body = Bodies.fromPath(path, options: BodyOptions(velocity: velocity));
          double left = double.infinity, top = double.infinity;
          for (final Body part in body.parts.length > 1 ? body.parts.skip(1) : body.parts) {
            for (final Vertex vertex in part.vertices) {
              left = math.min(left, vertex.x);
              top = math.min(top, vertex.y);
            }
          }
          expect(left, closeTo(100, 1e-9), reason: 'velocity $velocity');
          expect(top, closeTo(50, 1e-9), reason: 'velocity $velocity');
          expect(body.velocity.x, velocity.x);
          expect(body.velocity.y, velocity.y);
        }
      }
    });
  });
}
