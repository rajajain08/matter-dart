import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Vertices.*`) and are expected to match to 1e-9.
const double _eps = 1e-9;

/// Converts a flat `[x0, y0, x1, y1, ...]` list into vectors.
List<Vector> _points(List<double> flat) => [for (var i = 0; i < flat.length; i += 2) Vector(flat[i], flat[i + 1])];

/// Flattens vectors into `[x0, y0, x1, y1, ...]`.
List<double> _flat(List<Vector> points) => [
  for (final point in points) ...[point.x, point.y],
];

void _expectPoints(List<Vector> actual, List<double> expectedFlat, {double tolerance = _eps}) {
  expect(actual.length, expectedFlat.length ~/ 2, reason: 'number of vertices');
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i].x, closeTo(expectedFlat[2 * i], tolerance), reason: 'x of vertex $i (${actual[i]})');
    expect(actual[i].y, closeTo(expectedFlat[2 * i + 1], tolerance), reason: 'y of vertex $i (${actual[i]})');
  }
}

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

// The three shapes used throughout, all clockwise on a y-down screen.
const List<double> _rectPoints = [10, 20, 90, 20, 90, 60, 10, 60];
const List<double> _trapPoints = [0, 0, 20, -40, 80, -40, 100, 0];
const List<double> _polyPoints = [0, 0, 50, -10, 90, 30, 70, 80, 10, 60];

List<Vertex> _rect() => Vertices.create(_points(_rectPoints));
List<Vertex> _trap() => Vertices.create(_points(_trapPoints));
List<Vertex> _poly() => Vertices.create(_points(_polyPoints));

/// The 100x60 rectangle every chamfer reference below was generated from:
/// `Vertices.fromPath('L 0 0 L 100 0 L 100 60 L 0 60')`.
List<Vertex> _chamferRect() => Vertices.fromPath('L 0 0 L 100 0 L 100 60 L 0 60');

// Matter.js: Vertices.chamfer(rect, [10])
const List<double> _chamferR10 = [
  // x, y pairs (the comment keeps dart format from splitting one number per line)
  0, 10, 0.9087480802518613, 5.834770290647131,
  3.469827706335157, 2.4265694817307493, 7.217763639534818, 0.39483676169397697,
  90, 0, 94.16522970935287, 0.9087480802518613,
  97.57343051826925, 3.469827706335157, 99.60516323830602, 7.217763639534818,
  100, 50, 99.09125191974815, 54.16522970935287,
  96.53017229366485, 57.57343051826925, 92.78223636046518, 59.60516323830602,
  10, 60, 5.834770290647131, 59.09125191974814,
  2.4265694817307493, 56.53017229366484, 0.39483676169397697, 52.782236360465184,
];

// Matter.js: Vertices.chamfer(rect, [5, 10, 0, 20])
const List<double> _chamferPerVertex = [
  // x, y pairs
  0, 5, 0.7019859062796945, 2.445185946065424,
  2.610829940072649, 0.6077492757417939, 90, 0,
  94.16522970935287, 0.9087480802518613, 97.57343051826925, 3.469827706335157,
  99.60516323830602, 7.217763639534818, 100, 60,
  20, 60, 13.252000700648583, 58.82722776873836,
  7.295388020782401, 55.446450545595276, 2.828736954734257, 50.25415649530916,
  0.3758839362037989, 43.85928344575207,
];

// Matter.js: Vertices.chamfer(rect, [10], 4)  (and identically for quality 3, which is bumped to 4)
const List<double> _chamferQ4 = [
  // x, y pairs
  0, 10, 0.7612046748871322, 6.173165676349102,
  2.9289321881345245, 2.9289321881345254, 6.173165676349102, 0.7612046748871322,
  90, 0, 93.8268343236509, 0.7612046748871322,
  97.07106781186548, 2.9289321881345245, 99.23879532511287, 6.173165676349102,
  100, 50, 99.23879532511287, 53.8268343236509,
  97.07106781186548, 57.071067811865476, 93.8268343236509, 59.23879532511287,
  10, 60, 6.173165676349102, 59.23879532511287,
  2.9289321881345254, 57.071067811865476, 0.7612046748871322, 53.8268343236509,
];

// Matter.js: Vertices.chamfer(rect, [10], 5)  (odd, bumped to 6 segments; same as quality -1 with qualityMin 6)
const List<double> _chamferQ5 = [
  // x, y pairs
  0, 10, 0.3407417371093171, 7.411809548974793,
  1.3397459621556127, 5.000000000000001, 2.9289321881345245, 2.9289321881345254,
  4.999999999999999, 1.3397459621556145, 7.411809548974791, 0.3407417371093189,
  90, 0, 92.58819045102521, 0.3407417371093171,
  95, 1.3397459621556127, 97.07106781186548, 2.9289321881345245,
  98.66025403784438, 4.999999999999999, 99.65925826289069, 7.411809548974791,
  100, 50, 99.65925826289069, 52.588190451025206,
  98.66025403784438, 55, 97.07106781186548, 57.071067811865476,
  95, 58.66025403784438, 92.58819045102521, 59.65925826289068,
  10, 60, 7.411809548974793, 59.65925826289068,
  5.000000000000001, 58.66025403784439, 2.9289321881345254, 57.071067811865476,
  1.3397459621556145, 55, 0.3407417371093189, 52.58819045102521,
];

// Matter.js: Vertices.chamfer(rect, [30])  (automatic quality: 30^0.32 * 1.75 = 5.197 -> 6 points per corner)
const List<double> _chamferR30Auto = [
  // x, y pairs
  0, 30, 1.360153683935014, 21.069199196478575,
  5.317280199478596, 12.948215833850444, 11.512559532769842, 6.3734356079725245,
  19.38422288326324, 1.9410392885308703, 28.21849212396748, 0.052942887695390795,
  70, 0, 78.93080080352142, 1.360153683935014,
  87.05178416614956, 5.317280199478596, 93.62656439202748, 11.512559532769842,
  98.05896071146913, 19.38422288326324, 99.9470571123046, 28.21849212396748,
  100, 30, 98.63984631606499, 38.93080080352142,
  94.6827198005214, 47.05178416614956, 88.48744046723016, 53.626564392027475,
  80.61577711673675, 58.058960711469126, 71.78150787603252, 59.947057112304606,
  30, 60, 21.069199196478575, 58.63984631606499,
  12.948215833850444, 54.682719800521404, 6.3734356079725245, 48.48744046723016,
  1.9410392885308703, 40.61577711673676, 0.052942887695390795, 31.78150787603252,
];

// Matter.js: Vertices.chamfer(rect, [10], 20, 2, 8)  (quality clamped to qualityMax 8)
const List<double> _chamferQ20Max8 = [
  // x, y pairs
  0, 10, 0.1921471959676957, 8.049096779838717,
  0.7612046748871322, 6.173165676349102, 1.6853038769745474, 4.444297669803978,
  2.9289321881345245, 2.9289321881345254, 4.444297669803977, 1.6853038769745474,
  6.173165676349102, 0.7612046748871322, 8.049096779838717, 0.1921471959676957,
  90, 0, 91.95090322016128, 0.1921471959676957,
  93.8268343236509, 0.7612046748871322, 95.55570233019603, 1.6853038769745474,
  97.07106781186548, 2.9289321881345245, 98.31469612302546, 4.444297669803977,
  99.23879532511287, 6.173165676349102, 99.80785280403231, 8.049096779838717,
  100, 50, 99.80785280403231, 51.95090322016128,
  99.23879532511287, 53.8268343236509, 98.31469612302546, 55.55570233019602,
  97.07106781186548, 57.071067811865476, 95.55570233019603, 58.314696123025456,
  93.8268343236509, 59.23879532511287, 91.95090322016128, 59.80785280403231,
  10, 60, 8.049096779838717, 59.80785280403231,
  6.173165676349102, 59.23879532511287, 4.444297669803978, 58.314696123025456,
  2.9289321881345254, 57.071067811865476, 1.6853038769745474, 55.55570233019602,
  0.7612046748871322, 53.8268343236509, 0.1921471959676957, 51.95090322016128,
];

// Matter.js: Vertices.chamfer(rect, [10], 1, 2, 14)  (quality clamped to qualityMin 2)
const List<double> _chamferQ1Min2 = [
  // x, y pairs
  0, 10, 2.9289321881345245, 2.9289321881345254,
  90, 0, 97.07106781186548, 2.9289321881345245,
  100, 50, 97.07106781186548, 57.071067811865476,
  10, 60, 2.9289321881345254, 57.071067811865476,
];

// Matter.js: Vertices.chamfer(rect)  (default radius [8])
const List<double> _chamferDefaults = [
  // x, y pairs
  0, 8, 0.8366176963389194, 4.438265314261145,
  3.171488492898817, 1.6214831954606046, 6.516263832912953, 0.13879608542827349,
  92, 0, 95.56173468573886, 0.8366176963389194,
  98.3785168045394, 3.171488492898817, 99.86120391457173, 6.516263832912953,
  100, 52, 99.16338230366108, 55.561734685738855,
  96.82851150710118, 58.378516804539395, 93.48373616708705, 59.861203914571725,
  8, 60, 4.438265314261145, 59.16338230366108,
  1.6214831954606046, 56.82851150710118, 0.13879608542827349, 53.483736167087045,
];

// Matter.js: Vertices.chamfer(rect, [4, 12])  (last radius reused for the remaining vertices)
const List<double> _chamferShortRadii = [
  // x, y pairs
  0, 4, 0.6454082342805565, 1.8213044991630185,
  2.373357042683653, 0.34568300644113137, 88, -1.7763568394002505e-15,
  92.73119639354496, 0.9720454894977362, 96.6959031013777, 3.7307032190488023,
  99.2518075780765, 7.829049721473497, 100, 48,
  99.02795451050227, 52.73119639354496, 96.2692967809512, 56.695903101377695,
  92.1709502785265, 59.251807578076495, 11.999999999999998, 60,
  7.268803606455039, 59.02795451050226, 3.304096898622303, 56.269296780951194,
  0.7481924219235001, 52.170950278526504,
];

// Matter.js: Vertices.chamfer(Vertices.fromPath('L 0 0 L 60 -80 L 120 0'), [6])
const List<double> _chamferTriangle6 = [
  // x, y pairs
  7.589466384404109, 2.2052668077979454, 3.6640859007393134, 0.7430402770737676,
  1.6519705792083732, -2.9309371727142106, 2.5338432218176736, -7.025936441445211,
  55.2, -75.11471862576143, 58.05583964325895, -77.19100618959014,
  61.58494148426213, -77.30159692856554, 64.5651785244322, -75.4081933001446,
  117.21053361559589, -7.394733192202054, 118.39598068121543, -3.3770928868357104,
  116.66406791430362, 0.43698584026182763, 112.85894491375323, 2.1884872874129875,
];

void main() {
  group('Vertices.create', () {
    test('copies the coordinates and numbers the vertices in order', () {
      final source = _points(_polyPoints);
      final vertices = Vertices.create(source);

      _expectPoints(vertices, _polyPoints, tolerance: 0);
      expect([for (final vertex in vertices) vertex.index], [0, 1, 2, 3, 4]);
    });

    test('creates vertices that are independent of the source points', () {
      final source = [Vector(1, 2), Vector(3, 4), Vector(5, 0)];
      final vertices = Vertices.create(source);

      source[0].x = 100;
      vertices[1].y = -100;

      _expectVector(vertices[0], 1, 2);
      _expectVector(source[1], 3, 4);
      expect(identical(vertices[0], source[0]), isFalse);
    });

    test('assigns the owning body to every vertex when one is given', () {
      final body = Body.create();
      final vertices = Vertices.create(_points(_rectPoints), body);

      expect(vertices, hasLength(4));
      for (final vertex in vertices) {
        expect(identical(vertex.body, body), isTrue);
      }
    });

    test('leaves body null and isInternal false by default', () {
      for (final vertex in _rect()) {
        expect(vertex.body, isNull);
        expect(vertex.isInternal, isFalse);
      }
    });

    test('returns an empty list for no points', () {
      expect(Vertices.create(<Vector>[]), isEmpty);
    });

    test('accepts existing vertices as points and re-indexes them', () {
      final reversed = _rect().reversed.toList();
      final vertices = Vertices.create(reversed);

      expect([for (final vertex in vertices) vertex.index], [0, 1, 2, 3]);
      _expectPoints(vertices, [10, 60, 90, 60, 90, 20, 10, 20], tolerance: 0);
    });
  });

  group('Vertex', () {
    test('is a Vector with an index, an optional body and a mutable isInternal flag', () {
      final vertex = Vertex(x: 3, y: 4, index: 7);

      expect(vertex, isA<Vector>());
      expect(vertex.magnitude(), 5);
      expect(vertex.index, 7);
      expect(vertex.body, isNull);
      expect(vertex.isInternal, isFalse);

      vertex.isInternal = true;
      expect(vertex.isInternal, isTrue);
    });
  });

  group('Vertices.fromPath', () {
    test("parses an SVG-like path with 'L' commands", () {
      // Matter.js: Vertices.fromPath('L 0 0 L 40 0 L 40 40 L 0 40')
      final vertices = Vertices.fromPath('L 0 0 L 40 0 L 40 40 L 0 40');

      _expectPoints(vertices, [0, 0, 40, 0, 40, 40, 0, 40], tolerance: 0);
      expect([for (final vertex in vertices) vertex.index], [0, 1, 2, 3]);
    });

    test("parses a bare list of numbers without 'L'", () {
      // Matter.js: Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50')
      final vertices = Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50');

      _expectPoints(vertices, [40, 0, 40, 20, 100, 20, 100, 80, 40, 80, 40, 100, 0, 50], tolerance: 0);
    });

    test('accepts commas between x and y', () {
      // Matter.js: Vertices.fromPath('0,0 40,0 40,40 0,40')
      _expectPoints(Vertices.fromPath('0,0 40,0 40,40 0,40'), [0, 0, 40, 0, 40, 40, 0, 40], tolerance: 0);
    });

    test('parses negative and fractional numbers', () {
      // Matter.js: Vertices.fromPath('-10 -20 30.5 -4 -0.25 7')
      _expectPoints(Vertices.fromPath('-10 -20 30.5 -4 -0.25 7'), [-10, -20, 30.5, -4, -0.25, 7], tolerance: 0);
    });

    test('parses exponent notation in either case', () {
      // Matter.js: Vertices.fromPath('1e2 2.5e1 L -1.5e-3 4E1')
      _expectPoints(Vertices.fromPath('1e2 2.5e1 L -1.5e-3 4E1'), [100, 25, -0.0015, 40], tolerance: 0);
    });

    test("accepts a lowercase 'l'", () {
      // Matter.js: Vertices.fromPath('l 1 2 l 3 4')
      _expectPoints(Vertices.fromPath('l 1 2 l 3 4'), [1, 2, 3, 4], tolerance: 0);
    });

    test('returns an empty list for an empty path', () {
      expect(Vertices.fromPath(''), isEmpty);
    });

    test('never produces a NaN vertex from a trailing unpaired number', () {
      final vertices = Vertices.fromPath('0 0 10 0 10');

      for (final vertex in vertices) {
        expect(vertex.x.isNaN || vertex.y.isNaN, isFalse, reason: '$vertex');
      }
      _expectPoints(vertices.sublist(0, 2), [0, 0, 10, 0], tolerance: 0);
    });

    test('assigns the given body to every vertex', () {
      final body = Body.create();
      final vertices = Vertices.fromPath('L 0 0 L 40 0 L 40 40', body);

      expect(vertices, hasLength(3));
      for (final vertex in vertices) {
        expect(identical(vertex.body, body), isTrue);
      }
    });
  });

  group('Vertices.centre / mean / area / inertia', () {
    test('rectangle matches Matter.js', () {
      final vertices = _rect();

      // Matter.js: Vertices.centre / mean / area on [(10,20),(90,20),(90,60),(10,60)]
      _expectVector(Vertices.centre(vertices), 50, 40);
      _expectVector(Vertices.mean(vertices), 50, 40);
      expect(Vertices.area(vertices), closeTo(3200, _eps));
      expect(Vertices.area(vertices, true), closeTo(3200, _eps));
      // Matter.js: Vertices.inertia(vertices, 2.5), vertices left where they are (not centred).
      expect(Vertices.inertia(vertices, 2.5), closeTo(8830.128205128205, _eps));
    });

    test('rectangle inertia about its centre is m(w² + h²)/12', () {
      final vertices = _rect();
      Vertices.translate(vertices, Vertices.centre(vertices), -1);

      // Matter.js: Vertices.inertia(centred, 2.5) -> 1666.6666666666667
      expect(Vertices.inertia(vertices, 2.5), closeTo(1666.6666666666667, _eps));
      expect(Vertices.inertia(vertices, 2.5), closeTo(2.5 * (80 * 80 + 40 * 40) / 12, _eps));
    });

    test('trapezoid matches Matter.js', () {
      final vertices = _trap();

      // Matter.js: Vertices.* on [(0,0),(20,-40),(80,-40),(100,0)]
      _expectVector(Vertices.centre(vertices), 50, -18.333333333333332);
      _expectVector(Vertices.mean(vertices), 50, -20);
      expect(Vertices.area(vertices), closeTo(3200, _eps));
      expect(Vertices.area(vertices, true), closeTo(3200, _eps));
      expect(Vertices.inertia(vertices, 2.5), closeTo(8833.333333333334, _eps));

      Vertices.translate(vertices, Vertices.centre(vertices), -1);
      expect(Vertices.inertia(vertices, 2.5), closeTo(1743.0555555555559, _eps));
    });

    test('irregular convex pentagon matches Matter.js', () {
      final vertices = _poly();

      // Matter.js: Vertices.* on [(0,0),(50,-10),(90,30),(70,80),(10,60)]
      _expectVector(Vertices.centre(vertices), 43.547400611620795, 33.18042813455658);
      _expectVector(Vertices.mean(vertices), 44, 32);
      expect(Vertices.area(vertices), closeTo(5450, _eps));
      expect(Vertices.area(vertices, true), closeTo(5450, _eps));
      expect(Vertices.inertia(vertices, 2.5), closeTo(9767.584097859328, _eps));

      Vertices.translate(vertices, Vertices.centre(vertices), -1);
      expect(Vertices.inertia(vertices, 2.5), closeTo(2274.291819805666, _eps));
    });

    test('signed area is positive for clockwise and negative for anti-clockwise winding', () {
      for (final shape in [_rect(), _trap(), _poly()]) {
        final reversed = Vertices.create(shape.reversed.toList());
        final area = Vertices.area(shape);

        // Matter.js: Vertices.area(reversed, true) is -3200, -3200 and -5450.
        expect(Vertices.area(shape, true), closeTo(area, _eps));
        expect(Vertices.area(reversed, true), closeTo(-area, _eps));
        expect(Vertices.area(reversed), closeTo(area, _eps), reason: 'unsigned area ignores winding');
      }
    });

    test('centre does not depend on the winding direction', () {
      final reversed = Vertices.create(_poly().reversed.toList());
      _expectVector(Vertices.centre(reversed), 43.547400611620795, 33.18042813455658);
    });

    test('inertia is proportional to mass', () {
      final vertices = _poly();
      expect(Vertices.inertia(vertices, 10), closeTo(4 * Vertices.inertia(vertices, 2.5), 1e-8));
    });

    test('the area of fewer than three points is zero', () {
      expect(Vertices.area(<Vector>[]), 0);
      expect(Vertices.area([Vector(1, 2)]), 0);
      expect(Vertices.area([Vector(1, 2), Vector(5, 9)]), 0);
    });

    test('none of them mutate the vertices', () {
      final vertices = _poly();
      Vertices.centre(vertices);
      Vertices.mean(vertices);
      Vertices.area(vertices);
      Vertices.area(vertices, true);
      Vertices.inertia(vertices, 1);

      _expectPoints(vertices, _polyPoints, tolerance: 0);
    });
  });

  group('Vertices.translate', () {
    test('moves the vertices in place and returns the same list', () {
      final vertices = _rect();
      final first = vertices[0];
      final result = Vertices.translate(vertices, Vector(5, -7));

      expect(identical(result, vertices), isTrue);
      expect(identical(result[0], first), isTrue);
      _expectPoints(vertices, [15, 13, 95, 13, 95, 53, 15, 53]);
    });

    test('applies the optional scalar to the translation', () {
      // Matter.js: Vertices.translate(vertices, {x: 3, y: -4}, 2.5)
      _expectPoints(Vertices.translate(_rect(), Vector(3, -4), 2.5), [17.5, 10, 97.5, 10, 97.5, 50, 17.5, 50]);
      _expectPoints(Vertices.translate(_trap(), Vector(3, -4), 2.5), [7.5, -10, 27.5, -50, 87.5, -50, 107.5, -10]);
      _expectPoints(Vertices.translate(_poly(), Vector(3, -4), 2.5), [
        7.5,
        -10,
        57.5,
        -20,
        97.5,
        20,
        77.5,
        70,
        17.5,
        50,
      ]);
    });

    test('a scalar of -1 undoes a translation', () {
      final vertices = _poly();
      Vertices.translate(vertices, Vector(12.5, -3));
      Vertices.translate(vertices, Vector(12.5, -3), -1);
      _expectPoints(vertices, _polyPoints);
    });

    test('does not mutate the translation vector', () {
      final delta = Vector(5, -7);
      Vertices.translate(_rect(), delta, 3);
      _expectVector(delta, 5, -7);
    });
  });

  group('Vertices.rotate', () {
    test('rotates in place about a point and returns the same list (Matter.js values)', () {
      final vertices = _rect();
      final result = Vertices.rotate(vertices, 0.6, Vector(5, -3));

      expect(identical(result, vertices), isTrue);
      // Matter.js: Vertices.rotate(rect, 0.6, {x: 5, y: -3})
      _expectPoints(vertices, [
        // x, y pairs
        -3.860098813537423, 18.80593150989778, 62.166750379236845, 63.97732938150061,
        39.58105144343543, 96.99075397788775, -26.44579774933884, 51.819356106284914,
      ]);
    });

    test('matches Matter.js for the trapezoid and the pentagon', () {
      // Matter.js: Vertices.rotate(trap, 0.6, {x: 5, y: -3})
      _expectPoints(Vertices.rotate(_trap(), 0.6, Vector(5, -3)), [
        // x, y pairs
        -0.8206054947334973, -3.3472055222461417, 38.27180573926148, -25.067780650732566,
        87.79194263384218, 8.810767752969554, 81.71295599623434, 53.117041817257395,
      ]);
      // Matter.js: Vertices.rotate(poly, 0.6, {x: 5, y: -3})
      _expectPoints(Vertices.rotate(_poly(), 0.6, Vector(5, -3)), [
        // x, y pairs
        -0.8206054947334973, -3.3472055222461417, 46.092599984700776, 16.63156199840884,
        56.52032564528649, 72.23068553059738, 11.781489677341156, 102.2046168081806,
        -26.44579774933884, 51.819356106284914,
      ]);
    });

    test('by zero leaves the vertices untouched', () {
      final vertices = _poly();
      final result = Vertices.rotate(vertices, 0, Vector(123, 456));

      expect(identical(result, vertices), isTrue);
      _expectPoints(vertices, _polyPoints, tolerance: 0);
    });

    test('preserves area and the distance of every vertex to the pivot', () {
      final pivot = Vector(5, -3);
      final before = _poly();
      final after = Vertices.rotate(_poly(), 2.1, pivot);

      expect(Vertices.area(after, true), closeTo(5450, 1e-8));
      for (var i = 0; i < before.length; i++) {
        expect(Vector.distance(after[i], pivot), closeTo(Vector.distance(before[i], pivot), _eps));
      }
    });

    test('a full turn returns every vertex to where it started', () {
      _expectPoints(Vertices.rotate(_poly(), 2 * math.pi, Vector(5, -3)), _polyPoints, tolerance: 1e-9);
    });
  });

  group('Vertices.scale', () {
    test('scales in place about a point and returns the same list (Matter.js values)', () {
      final vertices = _rect();
      final result = Vertices.scale(vertices, 1.5, 0.5, Vector(5, -3));

      expect(identical(result, vertices), isTrue);
      // Matter.js: Vertices.scale(rect, 1.5, 0.5, {x: 5, y: -3})
      _expectPoints(vertices, [12.5, 8.5, 132.5, 8.5, 132.5, 28.5, 12.5, 28.5]);
    });

    test('matches Matter.js for the trapezoid and the pentagon about a point', () {
      // Matter.js: Vertices.scale(trap, 1.5, 0.5, {x: 5, y: -3})
      _expectPoints(Vertices.scale(_trap(), 1.5, 0.5, Vector(5, -3)), [
        -2.5,
        -1.5,
        27.5,
        -21.5,
        117.5,
        -21.5,
        147.5,
        -1.5,
      ]);
      // Matter.js: Vertices.scale(poly, 1.5, 0.5, {x: 5, y: -3})
      _expectPoints(Vertices.scale(_poly(), 1.5, 0.5, Vector(5, -3)), [
        -2.5,
        -1.5,
        72.5,
        -6.5,
        132.5,
        13.5,
        102.5,
        38.5,
        12.5,
        28.5,
      ]);
    });

    test('scales about the centroid when no point is given (Matter.js values)', () {
      // Matter.js: Vertices.scale(rect, 2, 3)
      _expectPoints(Vertices.scale(_rect(), 2, 3), [-30, -20, 130, -20, 130, 100, -30, 100]);
      // Matter.js: Vertices.scale(trap, 2, 3)
      _expectPoints(Vertices.scale(_trap(), 2, 3), [
        // x, y pairs
        -50, 36.66666666666667, -10, -83.33333333333333,
        110, -83.33333333333333, 150, 36.66666666666667,
      ]);
      // Matter.js: Vertices.scale(poly, 2, 3)
      _expectPoints(Vertices.scale(_poly(), 2, 3), [
        // x, y pairs
        -43.547400611620795, -66.36085626911316, 56.452599388379205, -96.36085626911317,
        136.4525993883792, 23.639143730886843, 96.45259938837921, 173.63914373088681,
        -23.547400611620795, 113.63914373088684,
      ]);
    });

    test('scaling about the centroid keeps the centroid and multiplies the area', () {
      final vertices = Vertices.scale(_poly(), 2, 3);

      _expectVector(Vertices.centre(vertices), 43.547400611620795, 33.18042813455658, tolerance: 1e-8);
      expect(Vertices.area(vertices), closeTo(5450 * 6, 1e-7));
    });

    test('by (1, 1) leaves the vertices untouched', () {
      final vertices = _poly();
      final result = Vertices.scale(vertices, 1, 1, Vector(5, -3));

      expect(identical(result, vertices), isTrue);
      _expectPoints(vertices, _polyPoints, tolerance: 0);
    });

    test('does not mutate the scaling origin', () {
      final point = Vector(5, -3);
      Vertices.scale(_poly(), 3, 2, point);
      _expectVector(point, 5, -3);
    });
  });

  group('Vertices.contains', () {
    test('is true for points inside (Matter.js agrees)', () {
      // Matter.js: Vertices.contains(poly, {x: 40, y: 30}) and Vertices.contains(rect, {x: 50, y: 40})
      expect(Vertices.contains(_poly(), Vector(40, 30)), isTrue);
      expect(Vertices.contains(_rect(), Vector(50, 40)), isTrue);
      expect(Vertices.contains(_poly(), Vertices.centre(_poly())), isTrue);
    });

    test('is false for points outside (Matter.js agrees)', () {
      // Matter.js: Vertices.contains(poly, {x: 100, y: 100}), (80, 10); Vertices.contains(rect, {x: 50, y: 19.999})
      expect(Vertices.contains(_poly(), Vector(100, 100)), isFalse);
      expect(Vertices.contains(_poly(), Vector(80, 10)), isFalse, reason: 'inside the bounds but outside the polygon');
      expect(Vertices.contains(_rect(), Vector(50, 19.999)), isFalse);
      expect(Vertices.contains(_rect(), Vector(9.999, 40)), isFalse);
      expect(Vertices.contains(_rect(), Vector(90.001, 40)), isFalse);
      expect(Vertices.contains(_rect(), Vector(50, 60.001)), isFalse);
    });

    test('counts points exactly on an edge or a vertex as inside (Matter.js agrees)', () {
      // Matter.js: Vertices.contains(rect, {x: 50, y: 20}) and Vertices.contains(poly, {x: 0, y: 0}) are true.
      expect(Vertices.contains(_rect(), Vector(50, 20)), isTrue);
      expect(Vertices.contains(_poly(), Vector(0, 0)), isTrue);

      final poly = _poly();
      for (var i = 0; i < poly.length; i++) {
        final a = poly[i];
        final b = poly[(i + 1) % poly.length];
        expect(Vertices.contains(poly, a), isTrue, reason: 'vertex $i');
        expect(
          Vertices.contains(poly, Vector((a.x + b.x) / 2, (a.y + b.y) / 2)),
          isTrue,
          reason: 'midpoint of edge $i',
        );
      }
    });

    test('does not mutate the vertices or the point', () {
      final vertices = _poly();
      final point = Vector(40, 30);
      Vertices.contains(vertices, point);

      _expectPoints(vertices, _polyPoints, tolerance: 0);
      _expectVector(point, 40, 30);
    });
  });

  group('Vertices.chamfer', () {
    test('radius [10] gives 4 points per corner at the Matter.js coordinates', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10]);

      expect(chamfered, hasLength(16));
      _expectPoints(chamfered, _chamferR10);
    });

    test('per-vertex radii [5, 10, 0, 20] match Matter.js, keeping the zero-radius corner sharp', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [5, 10, 0, 20]);

      // 3 points for r = 5, 4 for r = 10, the untouched corner, 5 for r = 20.
      expect(chamfered, hasLength(13));
      _expectPoints(chamfered, _chamferPerVertex);
      _expectVector(chamfered[7], 100, 60);
    });

    test('an explicit even quality gives exactly that many points per corner', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10], quality: 4);

      expect(chamfered, hasLength(16));
      _expectPoints(chamfered, _chamferQ4);
    });

    test('an odd quality is bumped to the next even value', () {
      // Matter.js: Vertices.chamfer(rect, [10], 3) is identical to quality 4.
      final three = Vertices.chamfer(_chamferRect(), radius: [10], quality: 3);
      expect(three, hasLength(16));
      _expectPoints(three, _chamferQ4);

      // Matter.js: Vertices.chamfer(rect, [10], 5) has 6 points per corner.
      final five = Vertices.chamfer(_chamferRect(), radius: [10], quality: 5);
      expect(five, hasLength(24));
      _expectPoints(five, _chamferQ5);
    });

    test('automatic quality grows with the radius', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [30]);

      expect(chamfered, hasLength(24));
      _expectPoints(chamfered, _chamferR30Auto);
    });

    test('quality is clamped to qualityMax', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10], quality: 20, qualityMin: 2, qualityMax: 8);

      expect(chamfered, hasLength(32));
      _expectPoints(chamfered, _chamferQ20Max8);
    });

    test('quality is clamped to qualityMin', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10], quality: 1, qualityMin: 2, qualityMax: 14);

      expect(chamfered, hasLength(8));
      _expectPoints(chamfered, _chamferQ1Min2);
    });

    test('automatic quality is raised to qualityMin', () {
      // Matter.js: Vertices.chamfer(rect, [10], -1, 6, 14) is identical to quality 5 (bumped to 6).
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10], quality: -1, qualityMin: 6, qualityMax: 14);

      expect(chamfered, hasLength(24));
      _expectPoints(chamfered, _chamferQ5);
    });

    test('uses a radius of 8 by default', () {
      final chamfered = Vertices.chamfer(_chamferRect());

      expect(chamfered, hasLength(16));
      _expectPoints(chamfered, _chamferDefaults);
      _expectPoints(Vertices.chamfer(_chamferRect(), radius: [8]), _chamferDefaults);
    });

    test('an empty radius list falls back to the default radius', () {
      _expectPoints(Vertices.chamfer(_chamferRect(), radius: []), _chamferDefaults);
    });

    test('reuses the last radius when there are more vertices than radii', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [4, 12]);

      expect(chamfered, hasLength(15));
      _expectPoints(chamfered, _chamferShortRadii);
    });

    test('handles non-right-angled corners (triangle) like Matter.js', () {
      final chamfered = Vertices.chamfer(Vertices.fromPath('L 0 0 L 60 -80 L 120 0'), radius: [6]);

      expect(chamfered, hasLength(12));
      _expectPoints(chamfered, _chamferTriangle6);
    });

    test('a radius of zero everywhere returns the same outline', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [0]);
      _expectPoints(chamfered, [0, 0, 100, 0, 100, 60, 0, 60], tolerance: 0);
    });

    test('returns a new, sequentially indexed list and leaves the input alone', () {
      final input = _chamferRect();
      final chamfered = Vertices.chamfer(input, radius: [5, 10, 0, 20]);

      expect(identical(chamfered, input), isFalse);
      expect([for (final vertex in chamfered) vertex.index], List<int>.generate(13, (i) => i));
      _expectPoints(input, [0, 0, 100, 0, 100, 60, 0, 60], tolerance: 0);

      // Not even the sharp corner is shared with the input.
      chamfered[7].x = -1;
      _expectVector(input[2], 100, 60);
    });

    test('the chamfered outline stays convex, clockwise and smaller than the original', () {
      final chamfered = Vertices.chamfer(_chamferRect(), radius: [10]);

      expect(Vertices.isConvex(chamfered), isTrue);
      expect(Vertices.area(chamfered, true), greaterThan(0));
      expect(Vertices.area(chamfered), lessThan(6000));
      // A quarter circle of radius 10 removes 100 - 25π from each corner; the polyline cuts a little more.
      expect(Vertices.area(chamfered), lessThan(6000 - 4 * (100 - 25 * math.pi)));
      expect(Vertices.area(chamfered), greaterThan(6000 - 4 * 50));
    });
  });

  group('Vertices.clockwiseSort', () {
    test('sorts in place into clockwise order and returns the same list (Matter.js order)', () {
      final vertices = Vertices.create(_points([40, 40, 0, 0, 40, 0, 0, 40, 20, -10, 50, 20]));
      final result = Vertices.clockwiseSort(vertices);

      expect(identical(result, vertices), isTrue);
      // Matter.js: Vertices.clockwiseSort on the same six points.
      _expectPoints(vertices, [0, 0, 20, -10, 40, 0, 50, 20, 40, 40, 0, 40], tolerance: 0);
      expect(Vertices.area(vertices, true), greaterThan(0), reason: 'clockwise winding has a positive signed area');
    });

    test('turns an anti-clockwise polygon into a clockwise one', () {
      final vertices = Vertices.create(_poly().reversed.toList());
      expect(Vertices.area(vertices, true), lessThan(0));

      Vertices.clockwiseSort(vertices);

      expect(Vertices.area(vertices, true), closeTo(5450, _eps));
    });

    test('keeps the same vertex objects', () {
      final vertices = Vertices.create(_points([40, 40, 0, 0, 40, 0, 0, 40]));
      final originals = Set<Vertex>.identity()..addAll(vertices);

      Vertices.clockwiseSort(vertices);

      expect(vertices, hasLength(4));
      expect(vertices.every(originals.contains), isTrue);
    });
  });

  group('Vertices.isConvex', () {
    test('is true for convex polygons of either winding', () {
      // Matter.js: Vertices.isConvex -> true for all of these.
      expect(Vertices.isConvex(_rect()), isTrue);
      expect(Vertices.isConvex(_trap()), isTrue);
      expect(Vertices.isConvex(_poly()), isTrue);
      expect(Vertices.isConvex(_rect().reversed.toList()), isTrue);
    });

    test('is false for concave polygons', () {
      // Matter.js: Vertices.isConvex -> false for both.
      expect(Vertices.isConvex(_points([0, 0, 40, 0, 20, 10, 40, 40, 0, 40])), isFalse);
      expect(Vertices.isConvex(Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50')), isFalse);
    });

    test('is null when it cannot be determined', () {
      // Matter.js: Vertices.isConvex -> null for collinear points and for fewer than 3 points.
      expect(Vertices.isConvex(_points([0, 0, 10, 0, 20, 0])), isNull);
      expect(Vertices.isConvex(_points([0, 0, 10, 0])), isNull);
      expect(Vertices.isConvex(_points([5, 5])), isNull);
      expect(Vertices.isConvex(<Vector>[]), isNull);
    });
  });

  group('Vertices.hull', () {
    const cloud = <double>[
      // x, y pairs: five hull points mixed with nine interior points
      12, 7, -5, 30, 40, 40, 0, 0, 25, -12, 18, 18, 55, 10,
      30, 5, -20, 8, 10, 52, 27.5, 26, 47.5, 25, 55, 40, -12.5, 19,
    ];

    test('returns the convex hull of a point cloud in the Matter.js order', () {
      final hull = Vertices.hull(Vertices.create(_points(cloud)));

      // Matter.js: Vertices.hull(cloud)
      _expectPoints(hull, [55, 40, 10, 52, -20, 8, 25, -12, 55, 10], tolerance: 0);
    });

    test('the hull is convex, clockwise and contains every input point', () {
      final input = Vertices.create(_points(cloud));
      final hull = Vertices.hull(input);

      expect(Vertices.isConvex(hull), isTrue);
      expect(Vertices.area(hull, true), greaterThan(0));
      for (final point in input) {
        expect(Vertices.contains(hull, point), isTrue, reason: '$point');
      }
    });

    test('does not reorder or modify the input and reuses its vertex objects', () {
      final input = Vertices.create(_points(cloud));
      final hull = Vertices.hull(input);

      expect(identical(hull, input), isFalse);
      expect(_flat(input), cloud);
      for (final vertex in hull) {
        expect(input.any((candidate) => identical(candidate, vertex)), isTrue);
      }
    });

    test('drops points that lie on a hull edge', () {
      // Matter.js: Vertices.hull of a 3x3 grid of points returns only the corners.
      final grid = _points([0, 0, 10, 0, 20, 0, 20, 10, 20, 20, 10, 20, 0, 20, 0, 10, 10, 10]);
      final hull = Vertices.hull(Vertices.create(grid));

      _expectPoints(hull, [20, 20, 0, 20, 0, 0, 20, 0], tolerance: 0);
    });

    test('of a convex polygon is that polygon', () {
      final hull = Vertices.hull(_poly());

      expect(hull, hasLength(5));
      expect(Vertices.area(hull, true), closeTo(5450, _eps));
    });

    test('of two points returns both, of one point returns none (as Matter.js does)', () {
      // Matter.js: Vertices.hull([(3,4),(1,1)]) -> [(3,4),(1,1)];  Vertices.hull([(3,4)]) -> []
      _expectPoints(Vertices.hull(Vertices.create(_points([3, 4, 1, 1]))), [3, 4, 1, 1], tolerance: 0);
      expect(Vertices.hull(Vertices.create(_points([3, 4]))), isEmpty);
    });

    test('of an empty list is an empty list', () {
      // Matter.js: Vertices.hull([]) -> []
      expect(Vertices.hull(<Vertex>[]), isEmpty);
    });
  });
}
