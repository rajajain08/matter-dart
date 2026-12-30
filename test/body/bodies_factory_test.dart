import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Bodies.*` / `Matter.Body.create`) and are expected to match to
/// 1e-9. Circles are true circles in matter_dart, so they are checked against
/// the analytic formulas instead.
const double _eps = 1e-9;

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

void _expectPoints(List<Vector> actual, List<double> expectedFlat, {double tolerance = _eps}) {
  expect(actual.length, expectedFlat.length ~/ 2, reason: 'number of points in $actual');
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i].x, closeTo(expectedFlat[2 * i], tolerance), reason: 'x of point $i (${actual[i]})');
    expect(actual[i].y, closeTo(expectedFlat[2 * i + 1], tolerance), reason: 'y of point $i (${actual[i]})');
  }
}

void _expectBounds(Bounds bounds, double left, double top, double right, double bottom, {double tolerance = _eps}) {
  expect(bounds.min.x, closeTo(left, tolerance), reason: 'min.x of $bounds');
  expect(bounds.min.y, closeTo(top, tolerance), reason: 'min.y of $bounds');
  expect(bounds.max.x, closeTo(right, tolerance), reason: 'max.x of $bounds');
  expect(bounds.max.y, closeTo(bottom, tolerance), reason: 'max.y of $bounds');
}

/// Checks the invariants every factory body must satisfy: [Body.position] is
/// the centroid of the outline, the outline is clockwise (on a y-down screen)
/// and owned by the body, and mass and inverse values agree with each other.
void _expectWellFormed(Body body) {
  final centroid = Vertices.centre(body.vertices);
  _expectVector(centroid, body.position.x, body.position.y, tolerance: 1e-9);
  expect(Vertices.area(body.vertices, true), greaterThan(0), reason: 'vertices must be clockwise');
  expect(Vertices.isConvex(body.vertices), isTrue);

  for (var i = 0; i < body.vertices.length; i++) {
    expect(body.vertices[i].index, i);
    expect(identical(body.vertices[i].body, body), isTrue, reason: 'vertex $i is not owned by the body');
  }

  expect(body.parts, hasLength(1));
  expect(identical(body.parts[0], body), isTrue);
  expect(identical(body.parent, body), isTrue);
  expect(body.type, 'body');

  if (!body.isStatic) {
    expect(body.mass, closeTo(body.density * body.area, 1e-9));
    expect(body.inverseMass, closeTo(1 / body.mass, 1e-12));
    expect(body.inverseInertia, closeTo(1 / body.inertia, 1e-12));
  }
}

/// Matter.js 0.17.1 `Bodies.trapezoid(300, 150, 120, 60, slope)`.
class _Trapezoid {
  const _Trapezoid(this.slope, this.vertices, this.area, this.inertia, this.bounds, this.axes);

  final double slope;
  final List<double> vertices;
  final double area;
  final double inertia;
  final List<double> bounds;
  final List<double> axes;
}

const List<_Trapezoid> _trapezoids = [
  _Trapezoid(
    0,
    [
      // x, y pairs
      240, 180, 240, 120,
      360, 120, 360, 180,
    ],
    7200,
    43200,
    [240, 120, 360, 180],
    [
      // x, y pairs
      1, 0, 0, 1,
    ],
  ),
  _Trapezoid(
    0.25,
    [
      // x, y pairs
      240, 178.57142857142858, 255, 118.57142857142857,
      345, 118.57142857142857, 360, 178.57142857142858,
    ],
    6300,
    31133.571428571428,
    [240, 118.57142857142857, 360, 178.57142857142858],
    [
      // x, y pairs
      -0.9701425001453319, -0.24253562503633297, 0, 1,
      0.9701425001453319, -0.24253562503633297,
    ],
  ),
  _Trapezoid(
    0.5,
    [
      // x, y pairs
      240, 176.66666666666666, 270, 116.66666666666667,
      330, 116.66666666666667, 360, 176.66666666666666,
    ],
    5400,
    22440,
    [240, 116.66666666666667, 360, 176.66666666666666],
    [
      // x, y pairs
      -0.894427190999916, -0.447213595499958, 0, 1,
      0.894427190999916, -0.447213595499958,
    ],
  ),
  _Trapezoid(
    0.9,
    [
      // x, y pairs
      240, 171.8181818181818, 294, 111.81818181818181,
      306, 111.81818181818181, 360, 171.8181818181818,
    ],
    3960,
    13290.676363636365,
    [240, 111.81818181818181, 360, 171.8181818181818],
    [
      // x, y pairs
      -0.7432941462471664, -0.6689647316224497, 0, 1,
      0.7432941462471664, -0.6689647316224497,
    ],
  ),
  _Trapezoid(
    1,
    [
      // x, y pairs
      240, 170, 300, 110,
      360, 170,
    ],
    3600,
    11520,
    [240, 110, 360, 170],
    [
      // x, y pairs
      -0.7071067811865475, -0.7071067811865475, 0.7071067811865475, -0.7071067811865475,
      0, 1,
    ],
  ),
  _Trapezoid(
    1.5,
    [
      // x, y pairs
      250, 170, 280, 110,
      370, 170,
    ],
    3600,
    12240,
    [250, 110, 370, 170],
    [
      // x, y pairs
      -0.894427190999916, -0.447213595499958, 0.5547001962252291, -0.8320502943378437,
      0, 1,
    ],
  ),
  _Trapezoid(
    -0.5,
    [
      // x, y pairs
      240, 182, 210, 122,
      390, 122, 360, 182,
    ],
    9000,
    80856,
    [210, 122, 390, 182],
    [
      // x, y pairs
      -0.894427190999916, 0.447213595499958, 0, 1,
      0.894427190999916, 0.447213595499958,
    ],
  ),
];

void main() {
  group('Bodies.rectangle', () {
    test('is centred on (x, y) with clockwise world-space vertices (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40);

      // Matter.js: Bodies.rectangle(100, 200, 80, 40)
      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectPoints(body.vertices, [60, 180, 140, 180, 140, 220, 60, 220]);
      expect(body.angle, 0);
      _expectWellFormed(body);
    });

    test('matches Matter.js area, mass, inertia and their inverses', () {
      final body = Bodies.rectangle(100, 200, 80, 40);

      // Matter.js: Bodies.rectangle(100, 200, 80, 40)
      expect(body.area, closeTo(3200, _eps));
      expect(body.density, closeTo(0.001, 1e-15));
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      expect(body.inverseInertia, closeTo(0.0001171875, 1e-15));
    });

    test('inertia is 4 x m(w² + h²)/12, the Matter.js inertia scale', () {
      final body = Bodies.rectangle(0, 0, 30, 70);
      final mass = 0.001 * 30 * 70;

      expect(body.mass, closeTo(mass, _eps));
      expect(body.inertia, closeTo(4 * mass * (30 * 30 + 70 * 70) / 12, _eps));
    });

    test('bounds are the exact bounding box', () {
      // Matter.js: Bodies.rectangle(100, 200, 80, 40).bounds
      _expectBounds(Bodies.rectangle(100, 200, 80, 40).bounds, 60, 180, 140, 220);
    });

    test('has the two axes Matter.js derives, in the same order', () {
      // Matter.js: Bodies.rectangle(100, 200, 80, 40).axes -> [(0, 1), (-1, 0)]
      _expectPoints(Bodies.rectangle(100, 200, 80, 40).axes, [0, 1, -1, 0]);
    });

    test('starts at rest with the documented default material properties', () {
      final body = Bodies.rectangle(100, 200, 80, 40);

      _expectVector(body.velocity, 0, 0, tolerance: 0);
      _expectVector(body.positionPrev, 100, 200, tolerance: 0);
      _expectVector(body.force, 0, 0, tolerance: 0);
      expect(body.angularVelocity, 0);
      expect(body.anglePrev, 0);
      expect(body.speed, 0);
      expect(body.angularSpeed, 0);
      expect(body.torque, 0);
      expect(body.isStatic, isFalse);
      expect(body.isSensor, isFalse);
      expect(body.isSleeping, isFalse);
      expect(body.restitution, 0);
      expect(body.friction, 0.1);
      expect(body.frictionStatic, 0.5);
      expect(body.frictionAir, 0.01);
      expect(body.slop, 0.05);
      expect(body.timeScale, 1);
      expect(body.sleepThreshold, 60);
      expect(body.circleRadius, isNull);
      expect(body.isCircle, isFalse);
      expect(body.collisionFilter.group, 0);
      expect(body.collisionFilter.category, 0x0001);
      expect(body.collisionFilter.mask, 0xFFFFFFFF);
      expect(body.render.visible, isTrue);
      expect(body.render.opacity, 1);
    });

    test("is labelled 'Rectangle Body' unless a label is supplied", () {
      expect(Bodies.rectangle(0, 0, 10, 10).label, 'Rectangle Body');
      expect(Bodies.rectangle(0, 0, 10, 10, BodyOptions()).label, 'Rectangle Body');
      expect(Bodies.rectangle(0, 0, 10, 10, BodyOptions(label: 'crate')).label, 'crate');
    });

    test('every body gets its own, increasing id', () {
      final a = Bodies.rectangle(0, 0, 10, 10);
      final b = Bodies.rectangle(0, 0, 10, 10);
      final c = Bodies.circle(0, 0, 10);

      expect(b.id, greaterThan(a.id));
      expect(c.id, greaterThan(b.id));
    });

    test('the angle option rotates the vertices about the centre (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angle: 0.5));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {angle: 0.5})
      expect(body.angle, 0.5);
      expect(body.anglePrev, 0.5, reason: 'a body created at an angle must not start spinning');
      _expectVector(body.position, 100, 200);
      _expectPoints(body.vertices, [
        // x, y pairs
        74.48520829646915, 163.27132721802442, 144.69181324769897, 201.62537030636065,
        125.51479170353085, 236.72867278197558, 55.308186752301026, 198.37462969363935,
      ]);
      _expectBounds(body.bounds, 55.308186752301026, 163.27132721802442, 144.69181324769897, 236.72867278197558);
      expect(body.area, closeTo(3200, _eps));
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inertia, closeTo(8533.333333333334, _eps));
      _expectWellFormed(body);
    });

    test('the angle option rotates the axes by the same angle', () {
      final upright = Bodies.rectangle(100, 200, 80, 40);
      final rotated = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angle: 0.5));

      expect(rotated.axes, hasLength(upright.axes.length));
      for (var i = 0; i < upright.axes.length; i++) {
        final expected = upright.axes[i].rotate(0.5);
        _expectVector(rotated.axes[i], expected.x, expected.y);
      }
    });

    test('the rotated axes match Matter.js', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angle: 0.5));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {angle: 0.5}).axes
      _expectPoints(body.axes, [
        // x, y pairs
        -0.479425538604203, 0.8775825618903728, -0.8775825618903728, -0.479425538604203,
      ]);
    });

    test('a body created at an angle does not rotate on its first update', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angle: 0.5));
      engine.world.add(body);

      engine.update();

      expect(body.angle, 0.5);
      expect(body.angularVelocity, 0);
    });
  });

  group('Bodies.rectangle with chamfer', () {
    test('radius [10] rounds every corner exactly like Matter.js', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10])));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {chamfer: {radius: [10]}})
      expect(body.vertices, hasLength(16));
      _expectPoints(body.vertices, [
        // x, y pairs
        59.99999999999999, 190, 60.908748080251854, 185.83477029064713,
        63.46982770633515, 182.42656948173075, 67.21776363953481, 180.39483676169397,
        130, 180, 134.16522970935287, 180.90874808025185,
        137.57343051826925, 183.46982770633517, 139.605163238306, 187.2177636395348,
        140, 210, 139.09125191974815, 214.16522970935287,
        136.53017229366483, 217.57343051826925, 132.78223636046516, 219.60516323830603,
        70, 220, 65.83477029064713, 219.09125191974815,
        62.426569481730745, 216.53017229366483, 60.394836761693966, 212.7822363604652,
      ]);
      _expectVector(body.position, 100, 200);
      expect(body.area, closeTo(3073.9715688349575, _eps));
      expect(body.mass, closeTo(3.0739715688349576, _eps));
      expect(body.inverseMass, closeTo(0.3253120523749679, _eps));
      expect(body.inertia, closeTo(7757.184668936579, 1e-8));
      expect(body.inverseInertia, closeTo(0.00012891274897766338, 1e-15));
      _expectBounds(body.bounds, 60, 180, 140, 220);
      _expectWellFormed(body);
    });

    test('radius [10] gives the same eight axes as Matter.js', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10])));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {chamfer: {radius: [10]}}).axes
      _expectPoints(body.axes, [
        // x, y pairs
        0.9770171932916061, 0.2131605123201582, 0.7994446935362434, 0.6007396956891912,
        0.4765734276771611, 0.8791346700204934, 0.006288864122170246, 0.9999802248984991,
        -0.21316051232015995, 0.9770171932916059, -0.6007396956891905, 0.7994446935362437,
        -0.8791346700204924, 0.4765734276771626, -0.9998498536979795, 0.01732830228639793,
      ]);
    });

    test('an empty ChamferOptions uses the default radius of 8 (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions()));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {chamfer: {}})
      _expectPoints(body.vertices, [
        // x, y pairs
        59.999999999999986, 188, 60.836617696338905, 184.43826531426114,
        63.1714884928988, 181.6214831954606, 66.51626383291294, 180.13879608542828,
        132, 180, 135.56173468573883, 180.83661769633892,
        138.3785168045394, 183.17148849289882, 139.86120391457172, 186.51626383291295,
        140, 212, 139.16338230366108, 215.56173468573886,
        136.82851150710115, 218.3785168045394, 133.48373616708705, 219.86120391457172,
        67.99999999999999, 220, 64.43826531426113, 219.16338230366108,
        61.62148319546059, 216.82851150710118, 60.13879608542826, 213.48373616708705,
      ]);
      expect(body.area, closeTo(3126.488988071169, _eps));
      expect(body.inertia, closeTo(8046.909457648134, 1e-8));
    });

    test('per-vertex radii [5, 10, 0, 15] match Matter.js, including the shifted centroid', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [5, 10, 0, 15])));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {chamfer: {radius: [5, 10, 0, 15]}})
      expect(body.vertices, hasLength(13));
      _expectPoints(body.vertices, [
        // x, y pairs
        59.57434265507176, 184.9778766996034, 60.276328561351455, 182.42306264566884,
        62.18517259514441, 180.5856259753452, 129.57434265507175, 179.9778766996034,
        133.73957236442465, 180.88662477985528, 137.14777317334102, 183.44770440593857,
        139.17950589337778, 187.19564033913824, 139.57434265507175, 219.9778766996034,
        74.57434265507176, 219.9778766996034, 69.04761163423406, 218.92259771593464,
        64.29851302602039, 215.9052425960448, 60.995263357446525, 211.35036486583846,
        59.60264262225339, 205.8988534242314,
      ]);
      _expectVector(body.position, 100, 200);
      expect(body.area, closeTo(3091.8884763631168, _eps));
      expect(body.mass, closeTo(3.091888476363117, _eps));
      expect(body.inertia, closeTo(7874.931759812285, 1e-8));
      _expectBounds(body.bounds, 59.57434265507176, 179.9778766996034, 139.57434265507175, 219.9778766996034);
      _expectWellFormed(body);
    });

    test('explicit quality controls the number of points per corner', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10], quality: 6)));

      expect(body.vertices, hasLength(24));
      _expectWellFormed(body);
    });

    test('a chamfered rectangle is lighter than a sharp one but keeps its bounding box', () {
      final sharp = Bodies.rectangle(100, 200, 80, 40);
      final round = Bodies.rectangle(100, 200, 80, 40, BodyOptions(chamfer: ChamferOptions(radius: [10])));

      expect(round.mass, lessThan(sharp.mass));
      expect(round.inertia, lessThan(sharp.inertia));
      _expectBounds(round.bounds, sharp.bounds.min.x, sharp.bounds.min.y, sharp.bounds.max.x, sharp.bounds.max.y);
    });
  });

  group('Bodies.trapezoid', () {
    for (final ref in _trapezoids) {
      final sides = ref.vertices.length ~/ 2;
      final shape = sides == 3 ? 'a triangle' : 'a quadrilateral';

      test('slope ${ref.slope} gives $shape with the Matter.js vertices, mass and inertia', () {
        final body = Bodies.trapezoid(300, 150, 120, 60, ref.slope);

        // Matter.js: Bodies.trapezoid(300, 150, 120, 60, slope)
        expect(body.vertices, hasLength(sides));
        _expectVector(body.position, 300, 150);
        _expectPoints(body.vertices, ref.vertices);
        expect(body.area, closeTo(ref.area, _eps));
        expect(body.mass, closeTo(ref.area * 0.001, _eps));
        expect(body.inverseMass, closeTo(1 / (ref.area * 0.001), _eps));
        expect(body.inertia, closeTo(ref.inertia, 1e-8));
        expect(body.inverseInertia, closeTo(1 / ref.inertia, 1e-15));
        _expectBounds(body.bounds, ref.bounds[0], ref.bounds[1], ref.bounds[2], ref.bounds[3]);
        _expectWellFormed(body);
      });

      test('slope ${ref.slope} has the ${ref.axes.length ~/ 2} axes Matter.js derives, in the same order', () {
        final body = Bodies.trapezoid(300, 150, 120, 60, ref.slope);
        _expectPoints(body.axes, ref.axes);
      });
    }

    test('the area is width x height x (1 - slope / 2) for slopes up to 1', () {
      for (final slope in [0.0, 0.1, 0.25, 0.5, 0.75, 1.0]) {
        final body = Bodies.trapezoid(0, 0, 120, 60, slope);
        expect(body.area, closeTo(120 * 60 * (1 - slope / 2), 1e-8), reason: 'slope $slope');
      }
    });

    test('position is the centroid, not the centre of the bounding box', () {
      final body = Bodies.trapezoid(300, 150, 120, 60, 0.5);

      _expectVector(body.position, 300, 150);
      // The wide base is at the bottom (larger y), so the centroid sits below the middle of the box.
      expect(body.bounds.centre.y, closeTo(146.66666666666666, _eps));
      expect(body.bounds.max.y - body.position.y, lessThan(body.position.y - body.bounds.min.y));
    });

    test('a negative slope makes the top wider than the base', () {
      final body = Bodies.trapezoid(300, 150, 120, 60, -0.5);
      final top = body.vertices.where((v) => (v.y - body.bounds.min.y).abs() < _eps).toList();
      final base = body.vertices.where((v) => (v.y - body.bounds.max.y).abs() < _eps).toList();

      expect(top, hasLength(2));
      expect(base, hasLength(2));
      expect((top[0].x - top[1].x).abs(), closeTo(180, _eps));
      expect((base[0].x - base[1].x).abs(), closeTo(120, _eps));
    });

    test('the angle option rotates the trapezoid about its centroid (Matter.js values)', () {
      final body = Bodies.trapezoid(300, 150, 120, 60, 0.4, BodyOptions(angle: -0.8));

      // Matter.js: Bodies.trapezoid(300, 150, 120, 60, 0.4, {angle: -0.8})
      expect(body.angle, -0.8);
      _expectVector(body.position, 300, 150);
      _expectPoints(body.vertices, [
        // x, y pairs
        277.924889938907, 212.20079996101842, 251.60448550926756, 153.18185121859995,
        301.7673685822635, 101.5322126738343, 361.5296950605668, 126.11806905307569,
      ]);
      expect(body.area, closeTo(5760, _eps));
      expect(body.inertia, closeTo(25568.64, 1e-8));
      _expectBounds(body.bounds, 251.60448550926756, 101.5322126738343, 361.5296950605668, 212.20079996101842);
      _expectWellFormed(body);
    });

    test("is labelled 'Trapezoid Body' unless a label is supplied", () {
      expect(Bodies.trapezoid(0, 0, 100, 50, 0.5).label, 'Trapezoid Body');
      expect(Bodies.trapezoid(0, 0, 100, 50, 0.5, BodyOptions(label: 'ramp')).label, 'ramp');
    });
  });

  group('Bodies.polygon', () {
    for (final sides in [3, 4, 5, 6, 8, 12]) {
      test('$sides sides: a regular polygon inscribed in the radius, with analytic area and inertia', () {
        const radius = 30.0;
        final body = Bodies.polygon(10, 20, sides, radius);
        final theta = 2 * math.pi / sides;

        expect(body.vertices, hasLength(sides));
        _expectVector(body.position, 10, 20);
        for (var i = 0; i < sides; i++) {
          // Matter.js starts half a segment round from the +x axis.
          final angle = theta / 2 + i * theta;
          _expectVector(
            body.vertices[i],
            10 + radius * math.cos(angle),
            20 + radius * math.sin(angle),
            tolerance: 1e-9,
          );
        }

        final area = sides / 2 * radius * radius * math.sin(theta);
        final mass = 0.001 * area;
        final cosHalf = math.cos(math.pi / sides);
        expect(body.area, closeTo(area, 1e-8));
        expect(body.mass, closeTo(mass, 1e-10));
        // Regular n-gon about its centre: m r² (1 + 2 cos²(π/n)) / 6, times the Matter.js inertia scale of 4.
        expect(body.inertia, closeTo(4 * mass * radius * radius * (1 + 2 * cosHalf * cosHalf) / 6, 1e-7));
        _expectWellFormed(body);
      });
    }

    test('stays within rounding distance of Matter.js, which rounds vertices to 3 decimals', () {
      final body = Bodies.polygon(10, 20, 5, 30);

      // Matter.js: Bodies.polygon(10, 20, 5, 30)
      _expectPoints(body.vertices, [
        // x, y pairs
        34.270829607171194, 37.634, 0.7288296071711908, 48.532,
        -20.000170392828807, 20, 0.7288296071711908, -8.532,
        34.270829607171194, 2.3659999999999997,
      ], tolerance: 2e-3);
      expect(body.area, closeTo(2139.9398, 0.1));
      expect(body.inertia, closeTo(2964.7812015549375, 0.5));
    });

    test('bounds enclose exactly the vertices', () {
      final body = Bodies.polygon(10, 20, 5, 30);
      final xs = [for (final v in body.vertices) v.x];
      final ys = [for (final v in body.vertices) v.y];

      _expectBounds(body.bounds, xs.reduce(math.min), ys.reduce(math.min), xs.reduce(math.max), ys.reduce(math.max));
    });

    test('odd-sided polygons have one axis per edge, as in Matter.js', () {
      // Matter.js: Bodies.polygon(10, 20, 3, 30).axes.length == 3, and 5 for a pentagon.
      expect(Bodies.polygon(10, 20, 3, 30).axes, hasLength(3));
      expect(Bodies.polygon(10, 20, 5, 30).axes, hasLength(5));
      expect(Bodies.polygon(10, 20, 7, 30).axes, hasLength(7));
    });

    test('even-sided polygons share one axis between opposite edges, as in Matter.js', () {
      // Matter.js: Bodies.polygon(10, 20, n, 30).axes.length is 2, 3, 4 for n = 4, 6, 8.
      expect(Bodies.polygon(10, 20, 4, 30).axes, hasLength(2));
      expect(Bodies.polygon(10, 20, 6, 30).axes, hasLength(3));
      expect(Bodies.polygon(10, 20, 8, 30).axes, hasLength(4));
    });

    test("is labelled 'Polygon Body' unless a label is supplied", () {
      expect(Bodies.polygon(0, 0, 5, 20).label, 'Polygon Body');
      expect(Bodies.polygon(0, 0, 5, 20, BodyOptions(label: 'gem')).label, 'gem');
    });

    test('fewer than 3 sides returns a true circle', () {
      for (final sides in [0, 1, 2]) {
        final body = Bodies.polygon(10, 20, sides, 30);

        expect(body.isCircle, isTrue, reason: '$sides sides');
        expect(body.circleRadius, 30);
        expect(body.label, 'Circle Body');
        _expectVector(body.position, 10, 20);
        expect(body.area, closeTo(math.pi * 900, 1e-9));
      }
    });

    test('fewer than 3 sides still honours the options', () {
      final body = Bodies.polygon(10, 20, 2, 30, BodyOptions(label: 'dot', restitution: 0.7));

      expect(body.isCircle, isTrue);
      expect(body.label, 'dot');
      expect(body.restitution, 0.7);
    });

    test('3 or more sides is never a circle', () {
      expect(Bodies.polygon(0, 0, 3, 30).isCircle, isFalse);
      expect(Bodies.polygon(0, 0, 40, 30).circleRadius, isNull);
    });
  });

  group('Bodies.circle', () {
    test('is a true circle centred on (x, y)', () {
      final body = Bodies.circle(100, 50, 30);

      _expectVector(body.position, 100, 50, tolerance: 0);
      expect(body.circleRadius, 30);
      expect(body.isCircle, isTrue);
      expect(body.angle, 0);
    });

    test('area is πr², mass is density x area and inertia is ½mr²', () {
      final body = Bodies.circle(100, 50, 30);
      final area = math.pi * 30 * 30;
      final mass = 0.001 * area;

      expect(body.area, closeTo(area, 1e-10));
      expect(body.density, closeTo(0.001, 1e-15));
      expect(body.mass, closeTo(mass, 1e-12));
      expect(body.inverseMass, closeTo(1 / mass, 1e-12));
      expect(body.inertia, closeTo(0.5 * mass * 30 * 30, 1e-9));
      expect(body.inverseInertia, closeTo(1 / (0.5 * mass * 30 * 30), 1e-15));
    });

    test('bounds are exactly centre ± radius', () {
      final body = Bodies.circle(100, 50, 30);

      expect(body.bounds.min.x, 70);
      expect(body.bounds.min.y, 20);
      expect(body.bounds.max.x, 130);
      expect(body.bounds.max.y, 80);
    });

    test('bounds stay exact for radii whose polygon outline is smaller than the circle', () {
      for (final radius in [1.0, 7.5, 12.0, 33.3, 250.0]) {
        final body = Bodies.circle(-40, 60, radius);

        expect(body.bounds.min.x, -40 - radius, reason: 'radius $radius');
        expect(body.bounds.min.y, 60 - radius, reason: 'radius $radius');
        expect(body.bounds.max.x, -40 + radius, reason: 'radius $radius');
        expect(body.bounds.max.y, 60 + radius, reason: 'radius $radius');
      }
    });

    test('carries a clockwise polygon outline whose vertices all lie on the circle', () {
      final body = Bodies.circle(100, 50, 30);

      expect(body.vertices.length, greaterThanOrEqualTo(4));
      expect(body.vertices.length.isEven, isTrue);
      for (var i = 0; i < body.vertices.length; i++) {
        expect(Vector.distance(body.vertices[i], body.position), closeTo(30, 1e-9), reason: 'vertex $i');
        expect(identical(body.vertices[i].body, body), isTrue);
        expect(body.vertices[i].index, i);
      }
      expect(Vertices.area(body.vertices, true), greaterThan(0));
      _expectVector(Vertices.centre(body.vertices), 100, 50);
    });

    test('the outline has more sides for larger radii, capped by maxSides', () {
      expect(Bodies.circle(0, 0, 5).vertices, hasLength(4));
      expect(Bodies.circle(0, 0, 30).vertices, hasLength(12));
      expect(Bodies.circle(0, 0, 100, null, 8).vertices, hasLength(8));
      expect(Bodies.circle(0, 0, 1000, null, 16).vertices, hasLength(16));
      expect(Bodies.circle(0, 0, 1000).vertices.length, lessThanOrEqualTo(26));
    });

    test('maxSides changes the outline only: area, mass, inertia and bounds stay those of the circle', () {
      final coarse = Bodies.circle(100, 50, 30, null, 4);
      final fine = Bodies.circle(100, 50, 30, null, 24);

      expect(coarse.vertices.length, lessThan(fine.vertices.length));
      expect(coarse.area, fine.area);
      expect(coarse.mass, fine.mass);
      expect(coarse.inertia, fine.inertia);
      expect(coarse.bounds.min.x, fine.bounds.min.x);
      expect(coarse.bounds.max.y, fine.bounds.max.y);
    });

    test("is labelled 'Circle Body' unless a label is supplied", () {
      expect(Bodies.circle(0, 0, 10).label, 'Circle Body');
      expect(Bodies.circle(0, 0, 10, BodyOptions(label: 'ball')).label, 'ball');
    });

    test('the density option scales mass and inertia', () {
      final body = Bodies.circle(0, 0, 20, BodyOptions(density: 0.005));
      final mass = 0.005 * math.pi * 400;

      expect(body.density, 0.005);
      expect(body.mass, closeTo(mass, 1e-12));
      expect(body.inertia, closeTo(0.5 * mass * 400, 1e-9));
    });

    test('the mass option overrides the mass and keeps inertia at ½mr²', () {
      final body = Bodies.circle(0, 0, 20, BodyOptions(mass: 7));

      expect(body.mass, 7);
      expect(body.inverseMass, closeTo(1 / 7, 1e-15));
      expect(body.density, closeTo(7 / (math.pi * 400), 1e-15));
      expect(body.inertia, closeTo(0.5 * 7 * 400, 1e-9));
      expect(body.inverseInertia, closeTo(1 / (0.5 * 7 * 400), 1e-15));
    });

    test('the angle option keeps it a circle with the same bounds', () {
      final body = Bodies.circle(100, 50, 30, BodyOptions(angle: 1.2));

      expect(body.angle, 1.2);
      expect(body.anglePrev, 1.2);
      expect(body.isCircle, isTrue);
      _expectBounds(body.bounds, 70, 20, 130, 80, tolerance: 0);
      for (final vertex in body.vertices) {
        expect(Vector.distance(vertex, body.position), closeTo(30, 1e-9));
      }
    });

    test('a static circle has infinite mass but keeps its radius, area and bounds', () {
      final body = Bodies.circle(100, 50, 30, BodyOptions(isStatic: true));

      expect(body.isStatic, isTrue);
      expect(body.isCircle, isTrue);
      expect(body.mass, double.infinity);
      expect(body.inertia, double.infinity);
      expect(body.inverseMass, 0);
      expect(body.inverseInertia, 0);
      expect(body.area, closeTo(math.pi * 900, 1e-10));
      _expectBounds(body.bounds, 70, 20, 130, 80, tolerance: 0);
    });

    test('circles of different radii do not share state', () {
      final small = Bodies.circle(0, 0, 10);
      final big = Bodies.circle(0, 0, 20);

      expect(small.circleRadius, 10);
      expect(big.circleRadius, 20);
      expect(big.area, closeTo(4 * small.area, 1e-9));
      expect(big.inertia, closeTo(16 * small.inertia, 1e-7));
    });
  });

  group('Body.create', () {
    test('without options is a 40x40 square centred on the origin (Matter.js values)', () {
      final body = Body.create();

      // Matter.js: Body.create()
      _expectVector(body.position, 0, 0);
      _expectPoints(body.vertices, [-20, -20, 20, -20, 20, 20, -20, 20]);
      expect(body.area, closeTo(1600, _eps));
      expect(body.mass, closeTo(1.6, _eps));
      expect(body.inverseMass, closeTo(0.625, _eps));
      expect(body.inertia, closeTo(1706.6666666666667, _eps));
      expect(body.inverseInertia, closeTo(0.0005859375, 1e-15));
      _expectBounds(body.bounds, -20, -20, 20, 20);
      expect(body.label, 'Body');
      expect(body.isCircle, isFalse);
      _expectWellFormed(body);
    });

    test('the position option places the default square (Matter.js values)', () {
      final body = Body.create(BodyOptions(position: Vector(50, 60)));

      // Matter.js: Body.create({position: {x: 50, y: 60}})
      _expectVector(body.position, 50, 60);
      _expectVector(body.positionPrev, 50, 60);
      _expectPoints(body.vertices, [30, 40, 70, 40, 70, 80, 30, 80]);
      _expectBounds(body.bounds, 30, 40, 70, 80);
    });

    test('custom vertices are re-centred so their centroid sits on the position (Matter.js values)', () {
      final body = Body.create(
        BodyOptions(position: Vector(100, 50), vertices: Vertices.fromPath('L 0 0 L 30 0 L 0 30')),
      );

      // Matter.js: Body.create({position: {x: 100, y: 50}, vertices: Vertices.fromPath('L 0 0 L 30 0 L 0 30')})
      _expectVector(body.position, 100, 50);
      _expectPoints(body.vertices, [90, 40, 120, 40, 90, 70]);
      expect(body.area, closeTo(450, _eps));
      expect(body.mass, closeTo(0.45, _eps));
      expect(body.inertia, closeTo(180, _eps));
      _expectBounds(body.bounds, 90, 40, 120, 70);
      _expectPoints(body.axes, [0, -1, 0.7071067811865475, 0.7071067811865475, -1, 0]);
      _expectWellFormed(body);
    });

    test('does not modify the vertices passed in the options', () {
      final vertices = Vertices.fromPath('L 0 0 L 30 0 L 0 30');
      final body = Body.create(BodyOptions(position: Vector(100, 50), vertices: vertices));

      _expectPoints(vertices, [0, 0, 30, 0, 0, 30], tolerance: 0);
      expect(identical(body.vertices, vertices), isFalse);
      expect(vertices.every((vertex) => vertex.body == null), isTrue);
    });

    test('toString() identifies the body', () {
      final body = Bodies.rectangle(1, 2, 10, 10, BodyOptions(label: 'crate'));
      // Interpolated: a whole double prints as "1.0" natively and as "1" on the web.
      expect(body.toString(), 'Body(id: ${body.id}, label: crate, position: Vector(${1.0}, ${2.0}))');
    });
  });

  group('isStatic option', () {
    test('gives infinite mass and inertia with zero inverses (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(isStatic: true));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {isStatic: true})
      expect(body.isStatic, isTrue);
      expect(body.mass, double.infinity);
      expect(body.inertia, double.infinity);
      expect(body.density, double.infinity);
      expect(body.inverseMass, 0);
      expect(body.inverseInertia, 0);
      expect(body.restitution, 0);
      expect(body.friction, 1);
    });

    test('keeps the geometry of a dynamic body', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(isStatic: true));

      expect(body.area, closeTo(3200, _eps));
      _expectVector(body.position, 100, 200);
      _expectPoints(body.vertices, [60, 180, 140, 180, 140, 220, 60, 220]);
      _expectBounds(body.bounds, 60, 180, 140, 220);
    });

    test('a static body is not moved by gravity or by forces', () {
      final engine = Engine();
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(isStatic: true));
      engine.world.add(body);

      body.applyForce(Vector(140, 200), Vector(0.5, 0.5));
      for (var i = 0; i < 5; i++) {
        engine.update();
      }

      _expectVector(body.position, 100, 200, tolerance: 0);
      expect(body.angle, 0);
      _expectPoints(body.vertices, [60, 180, 140, 180, 140, 220, 60, 220], tolerance: 0);
    });

    test('a mass option does not make a static body movable', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(isStatic: true, mass: 5, inertia: 100));

      expect(body.mass, double.infinity);
      expect(body.inertia, double.infinity);
      expect(body.inverseMass, 0);
      expect(body.inverseInertia, 0);
    });
  });

  group('mass, density and inertia options', () {
    test('density scales mass and inertia (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(density: 0.004));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {density: 0.004})
      expect(body.density, 0.004);
      expect(body.mass, closeTo(12.8, _eps));
      expect(body.inverseMass, closeTo(0.078125, _eps));
      expect(body.inertia, closeTo(34133.333333333336, 1e-8));
      expect(body.inverseInertia, closeTo(2.9296875e-05, 1e-15));
    });

    test('mass overrides the mass and derives density from it (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(mass: 5));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {mass: 5})
      expect(body.mass, 5);
      expect(body.inverseMass, closeTo(0.2, _eps));
      expect(body.density, closeTo(0.0015625, 1e-15));
      expect(body.area, closeTo(3200, _eps));
    });

    test('mass also scales the inertia, so the body stays a uniform rectangle', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(mass: 5));

      // 4 x m(w² + h²)/12. (Matter.js 0.17.1 leaves the inertia at the value for density 0.001, 8533.33,
      // because it reads `body.inertia` before applying the mass; Body.setMass scales it in both libraries.)
      expect(body.inertia, closeTo(4 * 5 * (80 * 80 + 40 * 40) / 12, 1e-8));
      expect(body.inverseInertia, closeTo(1 / (4 * 5 * (80 * 80 + 40 * 40) / 12), 1e-15));
    });

    test('mass wins over density when both are given', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(mass: 5, density: 0.004));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {mass: 5, density: 0.004}) -> mass 5, density 0.0015625
      expect(body.mass, 5);
      expect(body.inverseMass, closeTo(0.2, _eps));
      expect(body.density, closeTo(0.0015625, 1e-15));
      expect(body.inertia, closeTo(4 * 5 * (80 * 80 + 40 * 40) / 12, 1e-8));
    });

    test('inertia overrides the computed inertia without touching the mass (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(inertia: 1234));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {inertia: 1234})
      expect(body.inertia, 1234);
      expect(body.inverseInertia, closeTo(0.0008103727714748784, 1e-15));
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
    });

    test('inertia: double.infinity locks rotation (inverseInertia 0)', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(inertia: double.infinity));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {inertia: Infinity})
      expect(body.inertia, double.infinity);
      expect(body.inverseInertia, 0);
      expect(body.mass, closeTo(3.2, _eps));
      expect(body.inverseMass, closeTo(0.3125, _eps));
    });

    test('a body with infinite inertia translates but never rotates under an off-centre force', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(inertia: double.infinity, frictionAir: 0));
      engine.world.add(body);

      body.applyForce(Vector(140, 200), Vector(0, 0.01));
      engine.update();
      engine.update();

      expect(body.angle, 0);
      expect(body.angularVelocity, 0);
      // 0.01 / 3.2 x (1000/60)² = 0.868055..., kept for the second update.
      expect(body.position.y, closeTo(200 + 2 * 0.01 / 3.2 * (1000 / 60) * (1000 / 60), 1e-9));
      expect(body.position.x, 100);
    });
  });
}
