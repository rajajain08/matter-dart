import 'dart:math' as math;
import 'dart:ui' show Color;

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

List<double> _ltrb(Bounds bounds) => [bounds.min.x, bounds.min.y, bounds.max.x, bounds.max.y];

/// The pieces of a compound body (or the body itself if it is not compound).
List<Body> _pieces(Body body) => body.parts.length > 1 ? body.parts.sublist(1) : body.parts;

Matcher _closeToAll(List<num> expected, [double tolerance = 1e-6]) {
  return pairwiseCompare<num, num>(expected, (num e, num a) => (e - a).abs() <= tolerance, 'within $tolerance of');
}

const String _lShape = '0 0 40 0 40 80 120 80 120 120 0 120';
const String _uCup = '0 0 20 0 20 60 80 60 80 0 100 0 100 80 0 80';
const String _arrow = '40 0 40 20 100 20 100 80 40 80 40 100 0 50';
const String _star = '0 -100 26 -36 95 -31 43 14 59 81 0 45 -59 81 -43 14 -95 -31 -26 -36';
const String _chevron = '100 0 75 50 100 100 25 100 0 50 25 0';
const String _horseshoe =
    '35 7 19 17 14 38 14 58 25 79 45 85 65 84 65 66 46 67 34 59 30 44 33 29 45 23 66 23 66 7 53 7';

/// The L with a point in the middle of two edges and the first point repeated at the end.
const String _lShapeMessy = '0 0 20 0 40 0 40 80 120 80 120 120 60 120 0 120 0 0';

/// A square with a 3 x 3 spur on its bottom edge: decomposes into pieces of area 7000, 9 and 3000.
const String _spur = '0 0 100 0 100 100 60 100 60 103 57 103 57 100 0 100';

/// Reference values computed with Matter.js 0.20.0 and poly-decomp 0.3.0:
/// `Common.setDecomp(require('poly-decomp')); Bodies.fromVertices(300, 200, points)`.
class _Reference {
  const _Reference(this.path, this.parts, this.area, this.mass, this.inertia, this.bounds, this.vertexCounts);

  final String path;

  /// `body.parts.length`: the body itself plus its pieces (1 for a convex body).
  final int parts;
  final double area;
  final double mass;
  final double inertia;

  /// `bounds.min.x, bounds.min.y, bounds.max.x, bounds.max.y`.
  final List<double> bounds;

  /// The number of vertices of each piece.
  final List<int> vertexCounts;
}

const Map<String, _Reference> _references = {
  'L shape': _Reference(_lShape, 3, 8000, 8, 32995.555555555555, [256, 124, 376, 244], [4, 4]),
  'U shaped cup': _Reference(
    _uCup,
    4,
    4400,
    4.4,
    8965.714285714286,
    [250, 151.8181818181818, 350, 231.8181818181818],
    [4, 4, 4],
  ),
  'arrow': _Reference(
    _arrow,
    4,
    5600,
    5.6,
    17168.888888888887,
    [245.47619047619048, 150, 345.4761904761905, 250],
    [3, 3, 5],
  ),
  'five-pointed star': _Reference(
    _star,
    5,
    13189,
    13.189,
    69190.80574124493,
    [205, 99.67306088407005, 395, 280.6730608840701],
    [3, 3, 3, 7],
  ),
  'chevron': _Reference(_chevron, 3, 7500, 7.5, 26736.11111111111, [250, 150, 350, 250], [3, 5]),
  'horseshoe': _Reference(
    _horseshoe,
    7,
    2216,
    2.216,
    634.4194592174847,
    [276.74104993983156, 161.34250902527077, 328.74104993983156, 239.34250902527077],
    [4, 4, 4, 4, 4, 5],
  ),
  'L shape with collinear and repeated points': _Reference(
    _lShapeMessy,
    3,
    8000,
    8,
    32995.555555555555,
    [256, 124, 376, 244],
    [4, 4],
  ),
  'convex pentagon listed anticlockwise': _Reference(
    '0 0 0 50 50 50 80 20 50 0',
    1,
    3250,
    3.25,
    7466.666666666666,
    [266.9230769230769, 175.3846153846154, 346.9230769230769, 225.3846153846154],
    [5],
  ),
  'triangle': _Reference(
    '0 0 60 0 30 -50',
    1,
    1500,
    1.5,
    1733.333333333333,
    [270, 166.66666666666669, 330, 216.66666666666666],
    [3],
  ),
  'square with a spur smaller than the minimum area': _Reference(
    _spur,
    3,
    10000,
    10,
    46476.19047619047,
    [250, 150, 350, 250],
    [4, 4],
  ),
};

void main() {
  group('Bodies.fromVertices matches Matter.js 0.20.0 with poly-decomp', () {
    _references.forEach((String name, _Reference reference) {
      test(name, () {
        final Body body = Bodies.fromVertices(300, 200, _points(reference.path));

        expect(body.parts.length, reference.parts);
        expect(body.area, closeTo(reference.area, 1e-6));
        expect(body.mass, closeTo(reference.mass, 1e-6));
        expect(body.inertia, closeTo(reference.inertia, 1e-6));
        expect(body.inverseMass, closeTo(1 / reference.mass, 1e-9));
        expect(body.inverseInertia, closeTo(1 / reference.inertia, 1e-12));
        expect(body.density, closeTo(0.001, 1e-12));

        // The centre of mass is where it was asked for.
        expect(body.position.x, closeTo(300, 1e-6));
        expect(body.position.y, closeTo(200, 1e-6));
        expect(body.positionPrev.x, closeTo(300, 1e-6));
        expect(body.positionPrev.y, closeTo(200, 1e-6));
        expect(body.angle, 0);
        expect(_ltrb(body.bounds), _closeToAll(reference.bounds));

        // Structure of the body.
        expect(body.parts.first, same(body));
        expect(body.parent, same(body));
        final List<Body> pieces = _pieces(body);
        expect([for (final Body piece in pieces) piece.vertices.length], reference.vertexCounts);
        double areaSum = 0, massSum = 0, inertiaSum = 0, centreX = 0, centreY = 0;
        for (final Body piece in pieces) {
          expect(piece.parent, same(body));
          expect(Vertices.isConvex(piece.vertices), isTrue);
          expect(piece.circleRadius, isNull);
          // Every piece lies inside the bounds of the whole body.
          expect(piece.bounds.min.x, greaterThanOrEqualTo(body.bounds.min.x - 1e-9));
          expect(piece.bounds.min.y, greaterThanOrEqualTo(body.bounds.min.y - 1e-9));
          expect(piece.bounds.max.x, lessThanOrEqualTo(body.bounds.max.x + 1e-9));
          expect(piece.bounds.max.y, lessThanOrEqualTo(body.bounds.max.y + 1e-9));
          areaSum += piece.area;
          massSum += piece.mass;
          inertiaSum += piece.inertia;
          centreX += piece.position.x * piece.mass;
          centreY += piece.position.y * piece.mass;
        }
        expect(areaSum, closeTo(reference.area, 1e-6));
        expect(massSum, closeTo(reference.mass, 1e-9));
        expect(inertiaSum, closeTo(reference.inertia, 1e-6));
        expect(centreX / massSum, closeTo(300, 1e-6));
        expect(centreY / massSum, closeTo(200, 1e-6));
      });
    });

    test('the pieces and the hull of the L are exactly those of Matter.js', () {
      final Body body = Bodies.fromVertices(300, 200, _points(_lShape));

      // Matter.js: body.parts[1].vertices, body.parts[2].vertices and their positions.
      expect(_coords(body.parts[1].vertices), [
        [256, 244],
        [256, 124],
        [296, 124],
        [296, 204],
      ]);
      expect(_coords(body.parts[2].vertices), [
        [296, 204],
        [376, 204],
        [376, 244],
        [256, 244],
      ]);
      expect(body.parts[1].position.x, closeTo(274.6666666666667, 1e-9));
      expect(body.parts[1].position.y, closeTo(174.66666666666666, 1e-9));
      expect(body.parts[2].position.x, closeTo(325.3333333333333, 1e-9));
      expect(body.parts[2].position.y, closeTo(225.33333333333331, 1e-9));
      expect(body.parts[1].inertia, closeTo(16497.77777777778, 1e-6));

      // The body's own vertices are the convex hull of the pieces.
      expect(_coords(body.vertices), [
        [376, 244],
        [256, 244],
        [256, 124],
        [296, 124],
        [376, 204],
      ]);
      expect(Vertices.isConvex(body.vertices), isTrue);
    });

    test('a convex outline is sorted clockwise and becomes one ordinary body', () {
      // Listed anticlockwise (as seen on screen) on purpose.
      final Body body = Bodies.fromVertices(300, 200, _points('0 0 0 50 50 50 80 20 50 0'));

      expect(body.parts, [body]);
      // Matter.js: body.vertices.
      final List<List<double>> expected = [
        [266.9230769230769, 175.3846153846154],
        [316.9230769230769, 175.3846153846154],
        [346.9230769230769, 195.3846153846154],
        [316.9230769230769, 225.3846153846154],
        [266.9230769230769, 225.3846153846154],
      ];
      for (int i = 0; i < expected.length; i++) {
        expect(_coords(body.vertices)[i], _closeToAll(expected[i], 1e-9));
        expect(body.vertices[i].index, i);
        expect(body.vertices[i].body, same(body));
      }
      // Clockwise on screen is a positive signed area.
      expect(Vertices.area(body.vertices, true), closeTo(3250, 1e-6));
    });

    test('listing the outline in the opposite direction gives the same body', () {
      final Body forwards = Bodies.fromVertices(300, 200, _points(_lShape));
      final Body backwards = Bodies.fromVertices(300, 200, _points(_lShape).reversed.toList());

      expect(backwards.parts.length, 3);
      expect(backwards.inertia, closeTo(32995.555555555555, 1e-6));
      expect(_ltrb(backwards.bounds), _closeToAll(_ltrb(forwards.bounds), 1e-9));
      for (int i = 1; i < 3; i++) {
        expect(_coords(backwards.parts[i].vertices), _coords(forwards.parts[i].vertices));
      }
    });

    test('options: density scales mass and inertia, material properties reach the body', () {
      // Matter.js: Bodies.fromVertices(-50.5, 75.25, arrow, { density: 0.004, friction: 0.3 }).
      final Body body = Bodies.fromVertices(-50.5, 75.25, _points(_arrow), BodyOptions(density: 0.004, friction: 0.3));

      expect(body.parts.length, 4);
      expect(body.area, closeTo(5600, 1e-6));
      expect(body.mass, closeTo(22.4, 1e-6));
      expect(body.inertia, closeTo(68675.55555555555, 1e-6));
      expect(body.density, closeTo(0.004, 1e-12));
      expect(body.friction, 0.3);
      expect(body.position.x, closeTo(-50.5, 1e-6));
      expect(body.position.y, closeTo(75.25, 1e-6));
      expect(_ltrb(body.bounds), _closeToAll([-105.02380952380952, 25.25, -5.023809523809518, 125.25]));
      for (final Body piece in _pieces(body)) {
        expect(piece.density, closeTo(0.004, 1e-12));
        expect(piece.friction, 0.3);
      }
    });

    test('minimumArea drops small pieces; 0 keeps them', () {
      final Body withoutSpur = Bodies.fromVertices(300, 200, _points(_spur));
      expect(withoutSpur.parts.length, 3);
      expect([for (final Body piece in _pieces(withoutSpur)) piece.area], _closeToAll([7000, 3000]));
      expect(withoutSpur.area, closeTo(10000, 1e-6));

      // Matter.js: Bodies.fromVertices(300, 200, spur, {}, false, 0.01, 0, 0.01).
      final Body withSpur = Bodies.fromVertices(300, 200, _points(_spur), null, false, 0.01, 0, 0.01);
      expect(withSpur.parts.length, 4);
      expect([for (final Body piece in _pieces(withSpur)) piece.area], _closeToAll([7000, 9, 3000]));
      expect(withSpur.area, closeTo(10009, 1e-6));
      expect(withSpur.mass, closeTo(10.009, 1e-6));
      expect(withSpur.inertia, closeTo(46476.24447619048, 1e-6));
      expect(
        _ltrb(withSpur.bounds),
        _closeToAll([249.99235687880906, 149.95369167749027, 349.99235687880906, 252.95369167749027]),
      );

      // A larger threshold drops more.
      final Body coarse = Bodies.fromVertices(300, 200, _points(_spur), null, false, 0.01, 5000, 0.01);
      expect(coarse.parts, [coarse], reason: 'only the 7000 piece is left, so the body is not compound');
      expect(coarse.area, closeTo(7000, 1e-6));
    });

    test('removeCollinear and removeDuplicatePoints clean the outline; negative values switch them off', () {
      final Body cleaned = Bodies.fromVertices(300, 200, _points(_lShapeMessy));
      expect([for (final Body piece in _pieces(cleaned)) piece.vertices.length], [4, 4]);

      // Matter.js: Bodies.fromVertices(300, 200, messy, {}, false, false, 10, false).
      final Body raw = Bodies.fromVertices(300, 200, _points(_lShapeMessy), null, false, -1, 10, -1);
      expect(raw.parts.length, 3);
      expect([for (final Body piece in _pieces(raw)) piece.vertices.length], [5, 6]);
      expect(_coords(raw.parts[1].vertices), [
        [296, 204],
        [376, 204],
        [376, 244],
        [316, 244],
        [256, 244],
      ]);
      expect(raw.area, closeTo(8000, 1e-6));
      expect(raw.inertia, closeTo(32995.55555555556, 1e-6));
      expect(_ltrb(raw.bounds), _closeToAll([256, 124, 376, 244]));
    });

    test('flagInternal marks the edges shared by two pieces', () {
      // Matter.js: body.parts.slice(1).map(p => p.vertices.map(v => v.isInternal)).
      final Map<String, List<List<bool>>> expected = {
        _lShape: [
          [false, false, false, true],
          [false, false, false, true],
        ],
        _uCup: [
          [false, false, false, true],
          [false, true, false, true],
          [false, false, false, true],
        ],
        _arrow: [
          [false, false, true],
          [false, false, true],
          [true, false, false, false, true],
        ],
        _star: [
          [false, false, true],
          [false, false, true],
          [false, false, true],
          [true, false, false, true, false, false, true],
        ],
      };

      expected.forEach((String path, List<List<bool>> flags) {
        final Body flagged = Bodies.fromVertices(300, 200, _points(path), null, true);
        expect(
          [
            for (final Body piece in _pieces(flagged)) [for (final Vertex vertex in piece.vertices) vertex.isInternal],
          ],
          flags,
          reason: path,
        );

        // Off by default.
        final Body plain = Bodies.fromVertices(300, 200, _points(path));
        for (final Body piece in _pieces(plain)) {
          expect(piece.vertices.any((Vertex vertex) => vertex.isInternal), isFalse);
        }
      });
    });
  });

  group('Bodies.fromVertexSets', () {
    test('two concave outlines become one compound body, as in Matter.js', () {
      // Matter.js: Bodies.fromVertices(400, 300, [lShape, arrowMovedBy(150, 10)]).
      final List<Vector> arrow = [for (final Vector point in _points(_arrow)) Vector(point.x + 150, point.y + 10)];
      final Body body = Bodies.fromVertexSets(400, 300, [_points(_lShape), arrow]);

      expect(body.parts.length, 6);
      expect(body.area, closeTo(13600, 1e-6));
      expect(body.mass, closeTo(13.600000000000001, 1e-6));
      expect(body.inertia, closeTo(50164.44444444444, 1e-6));
      expect(body.position.x, closeTo(400, 1e-6));
      expect(body.position.y, closeTo(300, 1e-6));
      expect(
        _ltrb(body.bounds),
        _closeToAll([289.90196078431376, 230.58823529411765, 539.9019607843138, 350.5882352941177]),
      );
      final List<List<double>> piecePositions = [
        [308.56862745098044, 281.2549019607843],
        [359.2352941176471, 331.921568627451],
        [466.56862745098044, 263.921568627451],
        [466.56862745098044, 317.2549019607843],
        [499.06862745098044, 290.5882352941177],
      ];
      for (int i = 0; i < piecePositions.length; i++) {
        final Body piece = body.parts[i + 1];
        expect([piece.position.x, piece.position.y], _closeToAll(piecePositions[i]));
        expect(piece.parent, same(body));
      }
    });

    test('convex outlines keep their place relative to each other', () {
      // A hammer: handle 20 x 160, head 100 x 40 across its top.
      final Body hammer = Bodies.fromVertexSets(200, 100, [
        [Vector(40, 0), Vector(60, 0), Vector(60, 160), Vector(40, 160)],
        [Vector(0, 0), Vector(100, 0), Vector(100, 40), Vector(0, 40)],
      ], BodyOptions(density: 0.002, label: 'hammer'));

      expect(hammer.parts.length, 3);
      final Body handle = hammer.parts[1], head = hammer.parts[2];
      expect(handle.area, closeTo(3200, 1e-9));
      expect(head.area, closeTo(4000, 1e-9));
      expect(hammer.area, closeTo(7200, 1e-9));
      expect(hammer.mass, closeTo(14.4, 1e-9));
      expect(hammer.label, 'hammer');
      expect(handle.label, 'hammer');

      // In outline coordinates the handle is centred on (50, 80) and the head
      // on (50, 20): the centre of mass is at (50, (80 * 3200 + 20 * 4000) / 7200).
      const double centreY = (80 * 3200 + 20 * 4000) / 7200;
      expect(hammer.position.x, closeTo(200, 1e-9));
      expect(hammer.position.y, closeTo(100, 1e-9));
      expect(handle.position.x, closeTo(200, 1e-9));
      expect(handle.position.y, closeTo(100 + 80 - centreY, 1e-9));
      expect(head.position.x, closeTo(200, 1e-9));
      expect(head.position.y, closeTo(100 + 20 - centreY, 1e-9));
      expect(_ltrb(hammer.bounds), _closeToAll([150, 100 - centreY, 250, 100 + 160 - centreY], 1e-9));
      // The head sits across the top of the handle.
      expect(head.bounds.min.y, closeTo(handle.bounds.min.y, 1e-9));
    });

    test('a single outline gives the same body as fromVertices', () {
      final Body single = Bodies.fromVertices(300, 200, _points(_uCup));
      final Body sets = Bodies.fromVertexSets(300, 200, [_points(_uCup)]);

      expect(sets.parts.length, single.parts.length);
      expect(sets.inertia, single.inertia);
      expect(_ltrb(sets.bounds), _ltrb(single.bounds));
    });
  });

  group('Bodies.fromVertices options and behaviour', () {
    test('a static body is placed exactly like a dynamic one and can be made dynamic again', () {
      final Body dynamicCup = Bodies.fromVertices(300, 200, _points(_uCup));
      final Body staticCup = Bodies.fromVertices(300, 200, _points(_uCup), BodyOptions(isStatic: true));

      expect(staticCup.isStatic, isTrue);
      expect(staticCup.mass, double.infinity);
      expect(staticCup.inertia, double.infinity);
      expect(staticCup.inverseMass, 0);
      expect(staticCup.inverseInertia, 0);
      expect(staticCup.position.x, closeTo(300, 1e-9));
      expect(staticCup.position.y, closeTo(200, 1e-9));
      expect(_ltrb(staticCup.bounds), _closeToAll(_ltrb(dynamicCup.bounds), 1e-9));
      for (int i = 1; i < staticCup.parts.length; i++) {
        expect(staticCup.parts[i].isStatic, isTrue);
        expect(_coords(staticCup.parts[i].vertices), _coords(dynamicCup.parts[i].vertices));
      }

      staticCup.setStatic(false);
      expect(staticCup.isStatic, isFalse);
      expect(staticCup.mass, closeTo(dynamicCup.mass, 1e-9));
      expect(staticCup.inertia, closeTo(dynamicCup.inertia, 1e-6));
      expect(staticCup.parts.every((Body part) => !part.isStatic), isTrue);
    });

    test('options.angle rotates the whole body about the requested position', () {
      const double angle = 0.7;
      final Body upright = Bodies.fromVertices(300, 200, _points(_arrow));
      final Body turned = Bodies.fromVertices(300, 200, _points(_arrow), BodyOptions(angle: angle));

      expect(turned.angle, angle);
      expect(turned.anglePrev, angle, reason: 'the body is not spinning');
      expect(turned.angularVelocity, 0);
      expect(turned.position.x, closeTo(300, 1e-9));
      expect(turned.position.y, closeTo(200, 1e-9));
      expect(turned.area, closeTo(upright.area, 1e-9));
      expect(turned.inertia, closeTo(upright.inertia, 1e-9));

      final Vector centre = Vector(300, 200);
      for (int i = 0; i < upright.parts.length; i++) {
        final Body expected = upright.parts[i], actual = turned.parts[i];
        expect(actual.angle, angle);
        final Vector position = expected.position.rotateAbout(angle, centre);
        expect(actual.position.x, closeTo(position.x, 1e-9));
        expect(actual.position.y, closeTo(position.y, 1e-9));
        for (int v = 0; v < expected.vertices.length; v++) {
          final Vector vertex = expected.vertices[v].rotateAbout(angle, centre);
          expect(actual.vertices[v].x, closeTo(vertex.x, 1e-9));
          expect(actual.vertices[v].y, closeTo(vertex.y, 1e-9));
        }
        expect(_ltrb(actual.bounds), _closeToAll(_ltrb(Bounds.fromVertices(actual.vertices)), 1e-9));
      }

      // The same for a convex outline, which is a single body.
      final Body triangle = Bodies.fromVertices(300, 200, _points('0 0 60 0 30 -50'), BodyOptions(angle: math.pi));
      expect(triangle.angle, math.pi);
      expect(_ltrb(triangle.bounds), _closeToAll([270, 183.33333333333334, 330, 233.33333333333331], 1e-9));
    });

    test('options.velocity and angularVelocity set the body moving', () {
      final Body body = Bodies.fromVertices(
        300,
        200,
        _points(_lShape),
        BodyOptions(velocity: Vector(3, -2), angularVelocity: 0.05, angle: 0.4),
      );

      expect(body.velocity.x, 3);
      expect(body.velocity.y, -2);
      expect(body.angularVelocity, 0.05);
      expect(body.position.x - body.positionPrev.x, closeTo(3, 1e-9));
      expect(body.position.y - body.positionPrev.y, closeTo(-2, 1e-9));
      expect(body.angle - body.anglePrev, closeTo(0.05, 1e-12));

      // With no gravity and no air friction it keeps that velocity.
      final Engine engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final Body free = Bodies.fromVertices(
        300,
        200,
        _points(_lShape),
        BodyOptions(velocity: Vector(3, -2), angularVelocity: 0.05, frictionAir: 0),
      );
      engine.world.add(free);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(free.position.x, closeTo(330, 1e-9));
      expect(free.position.y, closeTo(180, 1e-9));
      expect(free.angle, closeTo(0.5, 1e-9));
      // The pieces travelled along: their combined centre of mass is the body's position.
      double centreX = 0, centreY = 0;
      for (final Body piece in _pieces(free)) {
        expect(piece.angle, closeTo(0.5, 1e-9));
        centreX += piece.position.x * piece.mass;
        centreY += piece.position.y * piece.mass;
      }
      expect(centreX / free.mass, closeTo(330, 1e-6));
      expect(centreY / free.mass, closeTo(180, 1e-6));
    });

    test('options.mass and options.inertia apply to the body as a whole, not to each piece', () {
      final Body plain = Bodies.fromVertices(300, 200, _points(_arrow));
      final Body heavy = Bodies.fromVertices(300, 200, _points(_arrow), BodyOptions(mass: 50));

      expect(heavy.mass, 50);
      expect(heavy.inverseMass, closeTo(0.02, 1e-12));
      expect(heavy.inertia, closeTo(plain.inertia * 50 / plain.mass, 1e-6), reason: 'inertia scales with the mass');
      // The centre of mass is still the centroid of the outline.
      expect(_ltrb(heavy.bounds), _closeToAll(_ltrb(plain.bounds), 1e-9));

      final Body locked = Bodies.fromVertices(300, 200, _points(_arrow), BodyOptions(inertia: double.infinity));
      expect(locked.inertia, double.infinity);
      expect(locked.inverseInertia, 0);
      expect(locked.mass, closeTo(plain.mass, 1e-9));
    });

    test('label, userData, sensor flag, filter and look reach every piece', () {
      final Object data = Object();
      const Color fill = Color(0xFF336699);
      final Body body = Bodies.fromVertices(
        300,
        200,
        _points(_star),
        BodyOptions(
          label: 'star',
          userData: data,
          isSensor: true,
          restitution: 0.6,
          collisionFilter: CollisionFilter(category: 0x0004, mask: 0x0001),
          render: BodyRenderOptions(fillStyle: fill, opacity: 0.5),
        ),
      );

      expect(body.parts.length, 5);
      for (final Body part in body.parts) {
        expect(part.label, 'star');
        expect(part.userData, same(data));
        expect(part.isSensor, isTrue);
        expect(part.restitution, 0.6);
        expect(part.collisionFilter.category, 0x0004);
        expect(part.collisionFilter.mask, 0x0001);
        expect(part.render.fillStyle, fill);
        expect(part.render.opacity, 0.5);
      }
    });

    test('without render options all pieces share the colours of the body', () {
      final Body body = Bodies.fromVertices(300, 200, _points(_horseshoe));
      expect(body.render.fillStyle, isNotNull);
      for (final Body piece in _pieces(body)) {
        expect(piece.render.fillStyle, body.render.fillStyle);
        expect(piece.render.strokeStyle, body.render.strokeStyle);
        expect(piece.render.lineWidth, body.render.lineWidth);
      }

      // A static body and its pieces get the static look.
      final Body wall = Bodies.fromVertices(300, 200, _points(_horseshoe), BodyOptions(isStatic: true));
      final Body reference = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true));
      for (final Body part in wall.parts) {
        expect(part.render.fillStyle, reference.render.fillStyle);
        expect(part.render.strokeStyle, reference.render.strokeStyle);
        expect(part.render.lineWidth, reference.render.lineWidth);
      }
    });

    test('a concave outline that is reduced to one piece is still centred on the position', () {
      // The spur is dropped together with the 3000 piece: one convex piece remains.
      final Body body = Bodies.fromVertices(300, 200, _points(_spur), BodyOptions(angle: 0.3), false, 0.01, 5000);

      expect(body.parts, [body]);
      expect(body.position.x, closeTo(300, 1e-9));
      expect(body.position.y, closeTo(200, 1e-9));
      expect(body.angle, 0.3);
      final Vector centroid = Vertices.centre(body.vertices);
      expect(centroid.x, closeTo(300, 1e-9));
      expect(centroid.y, closeTo(200, 1e-9));
    });

    test('never makes a true circle, whatever the options say', () {
      final Body body = Bodies.fromVertices(300, 200, _points('0 0 60 0 30 -50'), BodyOptions(circleRadius: 30));
      expect(body.circleRadius, isNull);
      expect(body.isCircle, isFalse);
      expect(body.area, closeTo(1500, 1e-9));
    });

    test('a convex outline that repeats its first point at the end still collides', () {
      final Body closed = Bodies.fromVertices(100, 100, _points('0 0 40 0 40 40 0 40 0 0'));

      expect(closed.vertices, hasLength(4));
      for (final Vector axis in closed.axes) {
        expect(axis.magnitude(), closeTo(1, 1e-12), reason: 'a zero-length edge would give an axis without direction');
      }
      final Body other = Bodies.rectangle(130, 100, 40, 40);
      final Collision collision = Detector.collides(closed, other);
      expect(collision.collided, isTrue);
      expect(collision.depth, closeTo(10, 1e-9));
    });
  });

  group('Bodies.fromVertices leaves its arguments alone', () {
    test('the vertex list and its points are not modified (convex outline that needs sorting)', () {
      final List<Vector> points = _points('0 0 0 50 50 50 80 20 50 0');
      final List<Vector> sameObjects = List<Vector>.of(points);
      final List<List<double>> before = _coords(points);

      final Body body = Bodies.fromVertices(300, 200, points);

      expect(_coords(points), before);
      for (int i = 0; i < points.length; i++) {
        expect(points[i], same(sameObjects[i]));
      }
      // The body does not hold on to the caller's points either.
      body.setPosition(Vector(0, 0));
      body.setAngle(1);
      expect(_coords(points), before);
    });

    test('the vertex list and its points are not modified (concave outline that needs cleaning)', () {
      // Clockwise for poly-decomp, with collinear and duplicate points: every clean-up step has work to do.
      final List<Vector> points = _points(_lShapeMessy).reversed.toList();
      final List<Vector> sameObjects = List<Vector>.of(points);
      final List<List<double>> before = _coords(points);

      final Body body = Bodies.fromVertices(300, 200, points, null, true);

      expect(body.parts.length, 3);
      expect(points, hasLength(9));
      expect(_coords(points), before);
      for (int i = 0; i < points.length; i++) {
        expect(points[i], same(sameObjects[i]));
      }
      body.setPosition(Vector(0, 0));
      expect(_coords(points), before);
    });

    test('Vertex lists (for example from Vertices.fromPath) are accepted and left alone', () {
      final List<Vertex> path = Vertices.fromPath(_arrow);
      final List<List<double>> before = _coords(path);

      final Body body = Bodies.fromVertices(100, 100, path);

      expect(body.parts.length, 4);
      expect(_coords(path), before);
      expect(path.every((Vertex vertex) => vertex.body == null && !vertex.isInternal), isTrue);
    });

    test('the options are not modified and can be reused', () {
      final Vector velocity = Vector(1, 2);
      final BodyRenderOptions render = BodyRenderOptions(opacity: 0.8);
      final CollisionFilter filter = CollisionFilter(group: -3);
      final BodyOptions options = BodyOptions(
        angle: 0.25,
        velocity: velocity,
        friction: 0.7,
        isStatic: false,
        render: render,
        collisionFilter: filter,
        circleRadius: 12,
      );

      final Body first = Bodies.fromVertices(100, 100, _points(_lShape), options);
      final Body second = Bodies.fromVertices(500, 300, _points(_star), options);
      final Body third = Bodies.fromVertices(0, 0, _points('0 0 60 0 30 -50'), options);

      expect(options.label, isNull);
      expect(options.parts, isNull);
      expect(options.vertices, isNull);
      expect(options.position, isNull);
      expect(options.positionPrev, isNull);
      expect(options.anglePrev, isNull);
      expect(options.angle, 0.25);
      expect(options.circleRadius, 12);
      expect(options.velocity, same(velocity));
      expect([velocity.x, velocity.y], [1, 2]);
      expect(options.render, same(render));
      expect(render.fillStyle, isNull, reason: 'the default colours are filled in on the body, not on the options');
      expect(options.collisionFilter, same(filter));

      // The bodies do not share state with the options or with each other.
      for (final Body body in [first, second, third]) {
        expect(body.friction, 0.7);
        expect(body.angle, 0.25);
        expect(body.velocity, isNot(same(velocity)));
        expect(body.render, isNot(same(render)));
        expect(body.collisionFilter, isNot(same(filter)));
        expect(body.collisionFilter.group, -3);
        for (final Body part in body.parts) {
          expect(part.render, isNot(same(render)));
          expect(part.collisionFilter, isNot(same(filter)));
        }
      }
      expect(first.position.x, closeTo(100, 1e-9));
      expect(second.position.x, closeTo(500, 1e-9));
      first.render.opacity = 0.1;
      expect(second.render.opacity, 0.8);
      expect(
        first.parts[1].render.opacity,
        0.1,
        reason: 'the pieces of a concave body share the body\'s render options',
      );
    });
  });

  group('Bodies.fromVertices rejects outlines without a usable shape', () {
    test('fewer than three points', () {
      expect(() => Bodies.fromVertices(0, 0, <Vector>[]), throwsArgumentError);
      expect(() => Bodies.fromVertices(0, 0, [Vector(0, 0), Vector(10, 0)]), throwsArgumentError);
      expect(() => Bodies.fromVertexSets(0, 0, <List<Vector>>[]), throwsArgumentError);
    });

    test('points on one line, or all the same', () {
      expect(() => Bodies.fromVertices(0, 0, _points('0 0 10 0 20 0 30 0')), throwsArgumentError);
      expect(() => Bodies.fromVertices(0, 0, _points('5 5 5 5 5 5 5 5')), throwsArgumentError);
      // Also with the minimum area switched off: a shape without area is never a body.
      expect(() => Bodies.fromVertices(0, 0, _points('0 0 10 0 20 0 30 0'), null, false, 0.01, 0), throwsArgumentError);
    });

    test('every piece smaller than minimumArea', () {
      // A concave shape with a total area of 5.
      expect(() => Bodies.fromVertices(0, 0, _points('0 0 3 0 3 1 1 1 1 3 0 3')), throwsArgumentError);
      // The same shape is fine once small pieces are allowed.
      final Body tiny = Bodies.fromVertices(0, 0, _points('0 0 3 0 3 1 1 1 1 3 0 3'), null, false, 0.01, 0);
      expect(tiny.area, closeTo(5, 1e-9));
    });

    test('one usable outline is enough for fromVertexSets', () {
      final Body body = Bodies.fromVertexSets(50, 50, [
        [Vector(0, 0), Vector(1, 0)],
        _points('0 0 40 0 40 40 0 40'),
      ]);
      expect(body.parts, [body]);
      expect(body.area, closeTo(1600, 1e-9));
      expect(body.position.x, 50);
    });
  });

  group('documented examples', () {
    test('the L, the star and the arrow of the fromVertices documentation', () {
      final Engine engine = Engine.create();

      final Body lShape = Bodies.fromVertices(200, 100, [
        Vector(0, 0), Vector(40, 0), Vector(40, 80), //
        Vector(120, 80), Vector(120, 120), Vector(0, 120),
      ]);
      final Body star = Bodies.fromVertices(400, 100, [
        Vector(0, -100), Vector(26, -36), Vector(95, -31), Vector(43, 14), Vector(59, 81), //
        Vector(0, 45), Vector(-59, 81), Vector(-43, 14), Vector(-95, -31), Vector(-26, -36),
      ], BodyOptions(restitution: 0.4, label: 'star'));
      final Body arrow = Bodies.fromVertices(100, 100, Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50'));
      engine.world.add([lShape, star, arrow]);

      expect(lShape.parts.length, 3);
      expect(star.parts.length, 5);
      expect(star.label, 'star');
      expect(star.restitution, 0.4);
      expect(arrow.parts.length, 4);
      expect(engine.world.allBodies(), [lShape, star, arrow]);
      // The arrow points left: its tip is the leftmost point, at mid height.
      final Vertex tip = arrow.parts
          .skip(1)
          .expand((Body piece) => piece.vertices)
          .reduce((Vertex a, Vertex b) => a.x < b.x ? a : b);
      expect(tip.y, closeTo((arrow.bounds.min.y + arrow.bounds.max.y) / 2, 1e-9));
    });

    test('the cup and the ball of the fromVertices documentation: the ball ends up inside', () {
      final Engine engine = Engine.create();

      final Body cup = Bodies.fromVertices(200, 300, [
        Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60), //
        Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
      ], BodyOptions(isStatic: true));
      final Body ball = Bodies.circle(cup.bounds.min.x + 50, cup.bounds.min.y - 60, 15);
      engine.world.add([cup, ball]);

      for (int step = 0; step < 300; step++) {
        engine.update();
      }

      // The cup is 80 high with a floor 20 thick: the ball lies on that floor, 60 below the rim.
      expect(cup.isStatic, isTrue);
      expect(ball.position.x, closeTo(200, 1e-6));
      expect(ball.position.y + 15, closeTo(cup.bounds.min.y + 60, 0.3));
      expect(ball.speed, lessThan(1e-3));
    });

    test('lining up an edge of the body, as the fromVertices documentation suggests', () {
      final Body body = Bodies.fromVertices(200, 100, _points(_lShape));
      const double left = 40;

      body.translate(Vector(left - body.bounds.min.x, 0));

      expect(body.bounds.min.x, closeTo(40, 1e-9));
      expect(body.position.y, closeTo(100, 1e-9));
      expect(body.parts[1].bounds.min.x, closeTo(40, 1e-9), reason: 'the pieces moved along');
    });

    test('the hammer of the fromVertexSets documentation', () {
      final Body hammer = Bodies.fromVertexSets(200, 100, [
        [Vector(40, 0), Vector(60, 0), Vector(60, 160), Vector(40, 160)], // handle
        [Vector(0, 0), Vector(100, 0), Vector(100, 40), Vector(0, 40)], // head
      ], BodyOptions(density: 0.002, label: 'hammer'));

      expect(hammer.parts.length, 3);
      expect(hammer.bounds.width, closeTo(100, 1e-9));
      expect(hammer.bounds.height, closeTo(160, 1e-9));
    });
  });
}
