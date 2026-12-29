import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference values computed with Matter.js 0.17.1 (the version this engine
/// matches step for step), rounded to nine decimals. The script that made
/// them mirrors the Dart code of each test line by line, for example for
/// `tee`:
///
/// ```js
/// const tee = Body.create({ parts: [Bodies.rectangle(100, 100, 80, 20), Bodies.rectangle(100, 150, 20, 80)] });
/// ```
///
/// `hull` is `body.vertices`, `parts` are `body.parts.slice(1)` and `scene`
/// holds `[position.x, position.y, angle]` of every body after 1, 10, 20 and
/// 30 calls of `Engine.update(engine, 1000 / 60)`.
final Map<String, dynamic> _matterJs =
    jsonDecode(r'''
{
"tee": {"area":3200,"mass":3.2,"inertia":7253.333333333,"position":[100,125],"bounds":[60,90,140,190],
"hull":[[140,110],[110,190],[90,190],[60,110],[60,90],[140,90]],"parts":[{"position":[100,100],"area":1600,
"mass":1.6,"inertia":3626.666666667,"vertices":[[60,90],[140,90],[140,110],[60,110]]},{"position":[100,150],
"area":1600,"mass":1.6,"inertia":3626.666666667,"vertices":[[90,110],[110,110],[110,190],[90,190]]}]},
"mixed": {"area":3200,"mass":9.6,"inertia":12160,"position":[310,101.666666667],"bounds":[280,80,400,120],
"hull":[[400,120],[280,120],[280,80],[320,80],[400,100]],"parts":[{"position":[300,100],"area":1600,"mass":8,
"inertia":8533.333333333,"vertices":[[280,80],[320,80],[320,120],[280,120]]},{"position":[360,110],"area":1600,
"mass":1.6,"inertia":3626.666666667,"vertices":[[320,100],[400,100],[400,120],[320,120]]}]},
"house": {"area":4080,"mass":4.08,"inertia":6170.422857143,"position":[200,323.529411765],
"bounds":[165.429501193,277.142857143,234.570498807,367.972335982],"hull":[[234.570498807,329.758876417],
[222.749690541,367.972335982],[165.429501193,350.241123583],[170,317.142857143],[188,277.142857143],[212,
277.142857143],[230,317.142857143]],"parts":[{"position":[200,340],"area":2400,"mass":2.4,"inertia":4160,
"vertices":[[177.250309459,312.027664018],[234.570498807,329.758876417],[222.749690541,367.972335982],
[165.429501193,350.241123583]]},{"position":[200,300],"area":1680,"mass":1.68,"inertia":2010.422857143,
"vertices":[[170,317.142857143],[188,277.142857143],[212,277.142857143],[230,317.142857143]]}]},
"setPosition": {"position":[250,-40],"positionPrev":[250,-40],"angle":0,"anglePrev":0,"bounds":[196.363636364,
-92.727272727,317.889649607,28.165887482],"hull":[[317.889649607,9.744667602],[310.101282761,28.165887482],
[226.363636364,7.272727273],[196.363636364,-72.727272727],[196.363636364,-92.727272727],[276.363636364,
-92.727272727]],"parts":[{"position":[236.363636364,-82.727272727],"angle":0,"vertices":[[196.363636364,
-92.727272727],[276.363636364,-92.727272727],[276.363636364,-72.727272727],[196.363636364,-72.727272727]]},
{"position":[236.363636364,-32.727272727],"angle":0,"vertices":[[226.363636364,-72.727272727],[246.363636364,
-72.727272727],[246.363636364,7.272727273],[226.363636364,7.272727273]]},{"position":[286.363636364,
7.272727273],"angle":0.4,"vertices":[[262.625989967,-13.620432937],[317.889649607,9.744667602],[310.101282761,
28.165887482],[254.83762312,4.800786943]]}]},
"setAngle": {"position":[113.636363636,142.727272727],"positionPrev":[113.636363636,142.727272727],"angle":0.7,
"anglePrev":0.7,"bounds":[65.10434854,67.845735991,167.768226628,233.581728587],"hull":[[133.514837021,
224.509806159],[115.690689819,233.581728587],[65.10434854,163.656485337],[93.696497901,83.142579737],
[106.580851645,67.845735991],[167.768226628,119.38315097]],"parts":[{"position":[130.732362264,101.262865354],
"angle":0.7,"vertices":[[106.580851645,67.845735991],[167.768226628,119.38315097],[154.883872883,134.679994716],
[93.696497901,83.142579737]]},{"position":[98.521477903,139.504974718],"angle":0.7,"vertices":[[116.641763519,
102.469110354],[131.938607265,115.353464099],[80.401192286,176.540839082],[65.10434854,163.656485337]]},
{"position":[110.994879777,202.309546571],"angle":1.1,"vertices":[[106.299069735,171.037364555],[133.514837021,
224.509806159],[115.690689819,233.581728587],[88.474922534,180.109286984]]}]},
"translate": {"position":[83.636363636,155.227272727],"positionPrev":[83.636363636,155.227272727],"angle":0,
"anglePrev":0,"bounds":[30,102.5,151.526013243,223.393160209],"hull":[[151.526013243,204.971940329],
[143.737646397,223.393160209],[60,202.5],[30,122.5],[30,102.5],[110,102.5]],"parts":[{"position":[70,112.5],
"angle":0,"vertices":[[30,102.5],[110,102.5],[110,122.5],[30,122.5]]},{"position":[70,162.5],"angle":0,
"vertices":[[60,122.5],[80,122.5],[80,202.5],[60,202.5]]},{"position":[120,202.5],"angle":0.4,
"vertices":[[96.262353603,181.606839791],[151.526013243,204.971940329],[143.737646397,223.393160209],
[88.473986757,200.028059671]]}]},
"rotate": {"position":[113.636363636,142.727272727],"positionPrev":[113.636363636,142.727272727],"angle":-1.1,
"anglePrev":-1.1,"bounds":[42.316183593,95.31491956,201.648013018,185.234899705],"hull":[[188.763659274,
104.787505612],[201.648013018,120.084349357],[145.044803242,185.234899705],[60.140330794,175.683430793],
[42.316183593,166.611508364],[78.603873307,95.31491956]],"parts":[{"position":[69.372102051,135.499175176],
"angle":-1.1,"vertices":[[42.316183593,166.611508364],[78.603873307,95.31491956],[96.428020508,104.386841988],
[60.140330794,175.683430793]]},{"position":[113.932470054,158.178981248],"angle":-1.1,"vertices":[[73.748214437,
148.947209991],[82.820136866,131.12306279],[154.11672567,167.410752504],[145.044803242,185.234899705]]},
{"position":[172.260570527,131.762458102],"angle":-0.7,"vertices":[[142.873128037,143.440566846],[188.763659274,
104.787505612],[201.648013018,120.084349357],[155.757481781,158.737410591]]}]},
"rotateAbout": {"position":[31.298191523,179.735140493],"positionPrev":[31.298191523,179.735140493],"angle":0.5,
"anglePrev":0.5,"bounds":[-12.108421765,107.747962886,79.71326019,268.370424521],"hull":[[67.028100093,
255.938225156],[51.361561901,268.370424521],[-12.108421765,209.888985234],[-0.081855533,125.299614124],
[9.506655239,107.747962886],[79.71326019,146.102005975]],"parts":[{"position":[39.815702329,135.700810049],
"angle":0.5,"vertices":[[9.506655239,107.747962886],[79.71326019,146.102005975],[70.124749418,163.653657213],
[-0.081855533,125.299614124]]},{"position":[15.844425398,179.579938144],"angle":0.5,"vertices":[[26.245621324,
139.682380282],[43.797272561,149.270891054],[5.443229473,219.477496006],[-12.108421765,209.888985234]]},
{"position":[40.546531949,238.65451755],"angle":0.9,"vertices":[[29.731501997,208.938610578],[67.028100093,
255.938225156],[51.361561901,268.370424521],[14.064963804,221.370809944]]}]},
"moving": {"position":[10,20],"positionPrev":[8,21],"angle":1.2,"anglePrev":1.15,"bounds":[-42.62484917,
-50.097323483,70.696947151,101.301173016],"hull":[[-11.76363354,101.301173016],[-31.755105601,100.71718257],
[-42.62484917,15.099624543],[21.067545073,-41.850168394],[39.708326793,-49.097323483],[68.696947151,
25.465803394]],"parts":[{"position":[44.882246112,-8.1921825],"angle":1.2,"vertices":[[39.708326793,
-49.097323483],[68.696947151,25.465803394],[50.056165431,32.712958484],[21.067545073,-41.850168394]]},
{"position":[-1.719708186,9.925705224],"angle":1.2,"vertices":[[31.938277708,-13.888995815],[39.185432797,
4.751785905],[-35.37769408,33.740406263],[-42.62484917,15.099624543]]},{"position":[-20.883383901,71.021969701],
"angle":1.6,"vertices":[[-10.011662202,41.326756833],[-11.76363354,101.301173016],[-31.755105601,100.71718257],
[-30.003134262,40.742766387]]}]},
"update": {"position":[115.616363636,141.737272727],"positionPrev":[113.636363636,142.727272727],"angle":0.0495,
"anglePrev":0,"bounds":[63.665036347,85.430668414,182.941501315,212.793464251],"hull":[[180.961501315,
194.7801748],[172.271196191,212.793464251],[89.669907068,187.782574565],[63.665036347,106.396170917],
[64.654632106,86.420668414],[144.556642116,90.379051447]],"parts":[{"position":[104.110839232,98.387611182],
"angle":0,"vertices":[[64.654632106,86.420668414],[144.556642116,90.379051447],[143.567046358,110.35455395],
[63.665036347,106.396170917]]},{"position":[101.636849836,148.326367439],"angle":0,"vertices":[[93.628290101,
107.880564554],[113.603792604,108.870160312],[109.645409571,188.772170323],[89.669907068,187.782574565]]},
{"position":[149.596414576,190.75136184],"angle":0.4,"vertices":[[126.921632962,168.709259428],[180.961501315,
194.7801748],[172.271196191,212.793464251],[118.231327838,186.722548879]]}]},
"scale": {"position":[113.636363636,142.727272727],"positionPrev":[113.636363636,142.727272727],"angle":0,
"anglePrev":0,"bounds":[33.181818182,63.636363636,215.470838047,244.97610395],"hull":[[215.470838047,
217.34427413],[203.788287777,244.97610395],[78.181818182,213.636363636],[33.181818182,93.636363636],
[33.181818182,63.636363636],[153.181818182,63.636363636]],"parts":[{"position":[93.181818182,78.636363636],
"angle":0,"vertices":[[33.181818182,63.636363636],[153.181818182,63.636363636],[153.181818182,93.636363636],
[33.181818182,93.636363636]]},{"position":[93.181818182,153.636363636],"angle":0,"vertices":[[78.181818182,
93.636363636],[108.181818182,93.636363636],[108.181818182,213.636363636],[78.181818182,213.636363636]]},
{"position":[168.181818182,213.636363636],"angle":0.4,"vertices":[[132.575348586,182.296623322],[215.470838047,
217.34427413],[203.788287777,244.97610395],[120.892798317,209.928453143]]}]},
"static": {"position":[113.636363636,142.727272727],"positionPrev":[113.636363636,142.727272727],"angle":0,
"anglePrev":0,"bounds":[60,90,181.526013243,210.893160209],"hull":[[181.526013243,192.471940329],[173.737646397,
210.893160209],[90,190],[60,110],[60,90],[140,90]],"parts":[{"position":[100,100],"angle":0,"vertices":[[60,90],
[140,90],[140,110],[60,110]]},{"position":[100,150],"angle":0,"vertices":[[90,110],[110,110],[110,190],[90,
190]]},{"position":[150,190],"angle":0.4,"vertices":[[126.262353603,169.106839791],[181.526013243,
192.471940329],[173.737646397,210.893160209],[118.473986757,187.528059671]]}]},
"dynamicAgain": {"position":[113.636363636,142.727272727],"positionPrev":[113.636363636,142.727272727],
"angle":0,"anglePrev":0,"bounds":[60,90,181.526013243,210.893160209],"hull":[[181.526013243,192.471940329],
[173.737646397,210.893160209],[90,190],[60,110],[60,90],[140,90]],"parts":[{"position":[100,100],"angle":0,
"vertices":[[60,90],[140,90],[140,110],[60,110]]},{"position":[100,150],"angle":0,"vertices":[[90,110],[110,
110],[110,190],[90,190]]},{"position":[150,190],"angle":0.4,"vertices":[[126.262353603,169.106839791],
[181.526013243,192.471940329],[173.737646397,210.893160209],[118.473986757,187.528059671]]}],"mass":4.4,
"inertia":8853.333333333},
"scene": {"1":[[194.484901773,493.315723168,0.3198],[420,505.277777778,0],[442.5,397.727777778,0],
[265.535098227,508.42205461,0.2],[599.01,484.237777778,-0.0297],[640,386.217777778,0]],"10":[[196.130775744,
504.297304823,0.42599197],[419.278209997,509.970869651,-0.013192408],[444.50544412,424.657825704,0.161436862],
[264.041460893,541.57744566,0.401064926],[589.74547864,517.823312168,-0.228440014],[640.880764137,435.698447844,
0.052738521]],"20":[[204.352136309,507.814234224,0.578802559],[416.870231154,509.787801276,-0.03126489],
[452.599829636,435.287677394,0.609419094],[259.746727642,546.53675417,0.197831685],[589.660836781,521.685693717,
0.095815737],[647.08580863,451.133427469,0.500017115]],"30":[[208.518601867,509.972252413,0.656713347],
[418.068056611,509.49536482,0.075174267],[463.453301719,444.440056332,0.981822436],[257.996689354,550.153378653,
-0.009574098],[590.518184128,526.236254876,0.351298002],[668.860508501,476.883405612,0.784692897]]}
}
''')
        as Map<String, dynamic>;

Map<String, dynamic> _reference(String name) => _matterJs[name] as Map<String, dynamic>;

List<double> _numbers(dynamic list) => [for (final dynamic value in list as List<dynamic>) (value as num).toDouble()];

/// Parses `x y x y ...` into points.
List<Vector> _points(String path) {
  final List<double> numbers = [for (final String token in path.trim().split(RegExp(r'\s+'))) double.parse(token)];
  return [for (int i = 0; i < numbers.length; i += 2) Vector(numbers[i], numbers[i + 1])];
}

List<double> _ltrb(Bounds bounds) => [bounds.min.x, bounds.min.y, bounds.max.x, bounds.max.y];

/// The pieces of a compound body (or the body itself if it is not compound).
List<Body> _pieces(Body body) => body.parts.length > 1 ? body.parts.sublist(1) : body.parts;

/// The smallest box around the pieces of [body], from their geometry.
List<double> _piecesBox(Body body) {
  double minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final Body piece in _pieces(body)) {
    final double? radius = piece.circleRadius;
    final Iterable<Vector> points =
        radius == null
            ? piece.vertices
            : [
              Vector(piece.position.x - radius, piece.position.y - radius),
              Vector(piece.position.x + radius, piece.position.y + radius),
            ];
    for (final Vector point in points) {
      minX = math.min(minX, point.x);
      minY = math.min(minY, point.y);
      maxX = math.max(maxX, point.x);
      maxY = math.max(maxY, point.y);
    }
  }
  return [minX, minY, maxX, maxY];
}

/// The largest y (lowest point on screen) of any piece of [body].
double _lowestPoint(Body body) => _piecesBox(body)[3];

/// The deepest overlap between any piece of [a] and any piece of [b].
double _deepestOverlap(Body a, Body b) {
  double deepest = 0;
  for (final Body pieceA in _pieces(a)) {
    for (final Body pieceB in _pieces(b)) {
      final Collision collision = Detector.collides(pieceA, pieceB);
      if (collision.collided) deepest = math.max(deepest, collision.depth ?? 0);
    }
  }
  return deepest;
}

Matcher _closeToAll(List<num> expected, [double tolerance = 1e-6]) {
  return pairwiseCompare<num, num>(expected, (num e, num a) => (e - a).abs() <= tolerance, 'within $tolerance of');
}

void _expectVertices(List<Vertex> actual, dynamic expected, String reason, [double tolerance = 1e-6]) {
  final List<dynamic> points = expected as List<dynamic>;
  expect(actual, hasLength(points.length), reason: reason);
  for (int i = 0; i < points.length; i++) {
    expect([actual[i].x, actual[i].y], _closeToAll(_numbers(points[i]), tolerance), reason: '$reason, vertex $i');
  }
}

/// Checks position, angle, bounds, hull and every part of [body] against the
/// Matter.js reference [name].
///
/// [partsTurnedBy] is added to the reference angle of every part. Matter.js
/// leaves `part.angle` untouched while integrating; this engine keeps it in
/// step with the body.
void _expectTransformed(Body body, String name, {double partsTurnedBy = 0}) {
  final Map<String, dynamic> reference = _reference(name);

  expect([body.position.x, body.position.y], _closeToAll(_numbers(reference['position'])), reason: '$name position');
  expect(
    [body.positionPrev.x, body.positionPrev.y],
    _closeToAll(_numbers(reference['positionPrev'])),
    reason: '$name positionPrev',
  );
  expect(body.angle, closeTo(reference['angle'] as num, 1e-6), reason: '$name angle');
  expect(body.anglePrev, closeTo(reference['anglePrev'] as num, 1e-6), reason: '$name anglePrev');
  expect(_ltrb(body.bounds), _closeToAll(_numbers(reference['bounds'])), reason: '$name bounds');
  _expectVertices(body.vertices, reference['hull'], '$name hull');

  final List<dynamic> parts = reference['parts'] as List<dynamic>;
  expect(body.parts, hasLength(parts.length + 1));
  for (int i = 0; i < parts.length; i++) {
    final Body part = body.parts[i + 1];
    final Map<String, dynamic> expected = parts[i] as Map<String, dynamic>;
    final String reason = '$name part ${i + 1}';
    expect([part.position.x, part.position.y], _closeToAll(_numbers(expected['position'])), reason: reason);
    expect(part.angle, closeTo((expected['angle'] as num) + partsTurnedBy, 1e-6), reason: '$reason angle');
    _expectVertices(part.vertices, expected['vertices'], reason);
    // The collision axes turned with the vertices: they are still the edge normals.
    final List<Vector> axes = Axes.fromVertices(part.vertices);
    expect(part.axes, hasLength(axes.length), reason: reason);
    for (final Vector axis in part.axes) {
      expect(
        axes.any((Vector other) => (Vector.cross(axis, other)).abs() < 1e-9),
        isTrue,
        reason: '$reason axis $axis is not an edge normal',
      );
    }
  }
}

/// A "T" lying on its side: a bar, a stem below it and a slanted foot.
Body _makeCompound() {
  return Body.create(
    BodyOptions(
      parts: [
        Bodies.rectangle(100, 100, 80, 20),
        Bodies.rectangle(100, 150, 20, 80),
        Bodies.rectangle(150, 190, 60, 20, BodyOptions(angle: 0.4)),
      ],
    ),
  );
}

void main() {
  group('a compound body built by hand (Body.create with parts)', () {
    void expectStatic(Body body, String name) {
      final Map<String, dynamic> reference = _reference(name);
      final List<dynamic> parts = reference['parts'] as List<dynamic>;

      expect(body.area, closeTo(reference['area'] as num, 1e-6));
      expect(body.mass, closeTo(reference['mass'] as num, 1e-6));
      expect(body.inertia, closeTo(reference['inertia'] as num, 1e-6));
      expect(body.inverseMass, closeTo(1 / (reference['mass'] as num), 1e-9));
      expect(body.inverseInertia, closeTo(1 / (reference['inertia'] as num), 1e-12));
      expect(body.density, closeTo((reference['mass'] as num) / (reference['area'] as num), 1e-12));
      expect([body.position.x, body.position.y], _closeToAll(_numbers(reference['position'])));
      expect([body.positionPrev.x, body.positionPrev.y], _closeToAll(_numbers(reference['position'])));
      expect(_ltrb(body.bounds), _closeToAll(_numbers(reference['bounds'])));
      _expectVertices(body.vertices, reference['hull'], '$name hull');
      expect(Vertices.isConvex(body.vertices), isTrue);

      expect(body.parts, hasLength(parts.length + 1));
      double mass = 0, area = 0, inertia = 0, centreX = 0, centreY = 0;
      for (int i = 0; i < parts.length; i++) {
        final Body part = body.parts[i + 1];
        final Map<String, dynamic> expected = parts[i] as Map<String, dynamic>;
        expect([part.position.x, part.position.y], _closeToAll(_numbers(expected['position'])));
        expect(part.area, closeTo(expected['area'] as num, 1e-6));
        expect(part.mass, closeTo(expected['mass'] as num, 1e-6));
        expect(part.inertia, closeTo(expected['inertia'] as num, 1e-6));
        _expectVertices(part.vertices, expected['vertices'], '$name part ${i + 1}');
        mass += part.mass;
        area += part.area;
        inertia += part.inertia;
        centreX += part.position.x * part.mass;
        centreY += part.position.y * part.mass;
      }
      // Mass, area and inertia are sums; the centre is the mass-weighted mean.
      expect(body.mass, closeTo(mass, 1e-9));
      expect(body.area, closeTo(area, 1e-9));
      expect(body.inertia, closeTo(inertia, 1e-6));
      expect(body.position.x, closeTo(centreX / mass, 1e-9));
      expect(body.position.y, closeTo(centreY / mass, 1e-9));
    }

    test('two rectangles: mass and area add up, the centre is between them', () {
      final Body rectA = Bodies.rectangle(100, 100, 80, 20), rectB = Bodies.rectangle(100, 150, 20, 80);

      final Body tee = Body.create(BodyOptions(parts: [rectA, rectB]));

      expect(tee.parts, [tee, rectA, rectB]);
      expect(tee.parts.first, same(tee));
      expect(tee.parent, same(tee));
      expect(rectA.parent, same(tee));
      expect(rectB.parent, same(tee));
      expect(tee.mass, closeTo(3.2, 1e-9));
      expect(tee.area, closeTo(3200, 1e-9));
      expect([tee.position.x, tee.position.y], [100, 125]);
      expectStatic(tee, 'tee');
      // The parts did not move.
      expect([rectA.position.x, rectA.position.y], [100, 100]);
      expect([rectB.position.x, rectB.position.y], [100, 150]);
    });

    test('parts of different density: the centre of mass is pulled towards the heavy part', () {
      final Body heavy = Bodies.rectangle(300, 100, 40, 40, BodyOptions(density: 0.005));
      final Body light = Bodies.rectangle(360, 110, 80, 20);

      final Body body = Body.create(BodyOptions(parts: [heavy, light], friction: 0.4));

      expect(body.friction, 0.4);
      expect(body.mass, closeTo(9.6, 1e-9));
      // (300 * 8 + 360 * 1.6) / 9.6 = 310, (100 * 8 + 110 * 1.6) / 9.6 = 101.666...
      expect(body.position.x, closeTo(310, 1e-9));
      expect(body.position.y, closeTo(101.66666666666667, 1e-9));
      expectStatic(body, 'mixed');
    });

    test('a rotated part and a trapezoid', () {
      final Body roof = Bodies.trapezoid(200, 300, 60, 40, 0.6);
      final Body walls = Bodies.rectangle(200, 340, 60, 40, BodyOptions(angle: 0.3));

      final Body house = Body.create(BodyOptions(parts: [walls, roof]));

      expectStatic(house, 'house');
      expect(walls.angle, 0.3, reason: 'a part keeps its own angle');
      expect(house.angle, 0);
    });

    test('setParts gives the same result as creating the body with parts', () {
      final Body created = _makeCompound();
      final Body host = Body.create();
      final List<Body> parts = [
        Bodies.rectangle(100, 100, 80, 20),
        Bodies.rectangle(100, 150, 20, 80),
        Bodies.rectangle(150, 190, 60, 20, BodyOptions(angle: 0.4)),
      ];

      host.setParts(parts);

      expect(host.parts, [host, ...parts]);
      expect(parts, hasLength(3), reason: 'the list passed in is not modified');
      expect(host.mass, closeTo(created.mass, 1e-12));
      expect(host.inertia, closeTo(created.inertia, 1e-9));
      expect([host.position.x, host.position.y], _closeToAll([created.position.x, created.position.y], 1e-12));
      expect(_ltrb(host.bounds), _closeToAll(_ltrb(created.bounds), 1e-9));
    });
  });

  group('moving a compound body moves every part (against Matter.js 0.17.1)', () {
    test('setPosition', () {
      final Body body = _makeCompound();
      body.setPosition(Vector(250, -40));
      expect([body.position.x, body.position.y], [250, -40]);
      _expectTransformed(body, 'setPosition');
    });

    test('setAngle', () {
      final Body body = _makeCompound();
      final Vector centre = body.position.clone();
      body.setAngle(0.7);
      expect(body.angle, 0.7);
      expect([body.position.x, body.position.y], [centre.x, centre.y], reason: 'the body turns about its centre');
      _expectTransformed(body, 'setAngle');
    });

    test('translate', () {
      final Body body = _makeCompound();
      body.translate(Vector(-30, 12.5));
      _expectTransformed(body, 'translate');
    });

    test('rotate about the centre', () {
      final Body body = _makeCompound();
      body.rotate(-1.1);
      expect(body.angle, -1.1);
      _expectTransformed(body, 'rotate');
    });

    test('rotate about another point', () {
      final Body body = _makeCompound();
      body.rotate(0.5, Vector(0, 0));
      expect(body.angle, 0.5);
      _expectTransformed(body, 'rotateAbout');
    });

    test('setPosition and setAngle keep the velocity of a moving body', () {
      final Body body = _makeCompound();
      body.setVelocity(Vector(2, -1));
      body.setAngularVelocity(0.05);

      body.setPosition(Vector(10, 20));
      body.setAngle(1.2);

      expect(body.position.x - body.positionPrev.x, closeTo(2, 1e-9));
      expect(body.position.y - body.positionPrev.y, closeTo(-1, 1e-9));
      expect(body.angle - body.anglePrev, closeTo(0.05, 1e-12));
      _expectTransformed(body, 'moving');
    });

    test('one integration step (Body.update) carries the parts along', () {
      final Body body = _makeCompound();
      body.setVelocity(Vector(2, -1));
      body.setAngularVelocity(0.05);

      body.update(1000 / 60);

      // Air friction takes 1 % off: the body moved by (1.98, -0.99) and turned by 0.0495.
      expect(body.angle, closeTo(0.0495, 1e-12));
      _expectTransformed(body, 'update', partsTurnedBy: 0.0495);
    });

    test('every transform keeps the parts rigidly attached', () {
      final Body body = _makeCompound();
      final Body reference = _makeCompound();
      body.setVelocity(Vector(3, 1));
      body.setAngularVelocity(-0.08);

      body
        ..translate(Vector(40, -15))
        ..rotate(0.9)
        ..setPosition(Vector(-200, 75))
        ..rotate(-2.2, Vector(10, 10))
        ..update(1000 / 60)
        ..setAngle(body.angle + 0.3);

      // Whatever happened, each part is where the body's position and angle say it is.
      for (int i = 1; i < body.parts.length; i++) {
        final Body part = body.parts[i], original = reference.parts[i];
        final Vector offset = Vector.sub(original.position, reference.position).rotate(body.angle);
        expect(part.position.x, closeTo(body.position.x + offset.x, 1e-9));
        expect(part.position.y, closeTo(body.position.y + offset.y, 1e-9));
        expect(part.angle, closeTo(original.angle + body.angle, 1e-9));
        for (int v = 0; v < part.vertices.length; v++) {
          final Vector local = Vector.sub(original.vertices[v], reference.position).rotate(body.angle);
          expect(part.vertices[v].x, closeTo(body.position.x + local.x, 1e-9));
          expect(part.vertices[v].y, closeTo(body.position.y + local.y, 1e-9));
        }
      }
      // Mass properties are untouched by moving.
      expect(body.mass, reference.mass);
      expect(body.inertia, reference.inertia);
    });

    test('setStatic makes every part static, and dynamic again', () {
      final Body body = _makeCompound();
      final double mass = body.mass, inertia = body.inertia;

      body.setStatic(true);

      expect(body.parts.every((Body part) => part.isStatic), isTrue);
      expect(body.parts.every((Body part) => part.mass == double.infinity && part.inverseMass == 0), isTrue);
      expect(body.inverseInertia, 0);
      _expectTransformed(body, 'static');

      body.setStatic(false);

      expect(body.parts.every((Body part) => !part.isStatic), isTrue);
      expect(body.mass, mass);
      expect(body.inertia, inertia);
      expect(body.mass, closeTo(_reference('dynamicAgain')['mass'] as num, 1e-6));
      expect(body.inertia, closeTo(_reference('dynamicAgain')['inertia'] as num, 1e-6));
      _expectTransformed(body, 'dynamicAgain');
    });

    test('scale resizes every part about the centre of mass', () {
      final Body body = _makeCompound();
      final Body original = _makeCompound();

      body.scale(1.5, 1.5);

      // The geometry matches Matter.js.
      _expectTransformed(body, 'scale');
      expect(body.area, closeTo(original.area * 2.25, 1e-6));
      expect(body.mass, closeTo(original.mass * 2.25, 1e-9));
      // Inertia grows with the fourth power of the size. (Matter.js reports a
      // larger value here, because it measures each part about the place its
      // centre had before scaling.)
      expect(body.inertia, closeTo(original.inertia * math.pow(1.5, 4), 1e-6));
      for (int i = 1; i < body.parts.length; i++) {
        expect(body.parts[i].area, closeTo(original.parts[i].area * 2.25, 1e-6));
        expect(body.parts[i].inertia, closeTo(original.parts[i].inertia * math.pow(1.5, 4), 1e-6));
      }
    });
  });

  group('compound bodies in the engine', () {
    test('a "T" dropped at a tilt topples over and comes to rest on the floor', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(400, 500, 800, 40, BodyOptions(isStatic: true)); // top at y = 480
      final Body bar = Bodies.rectangle(400, 300, 120, 20), stem = Bodies.rectangle(400, 350, 20, 80);
      final Body tee = Body.create(BodyOptions(parts: [bar, stem]));
      tee.setAngle(0.2);
      engine.world.add([floor, tee]);
      final Set<Body> touching = Set<Body>.identity();
      engine.onCollisionStart((List<Pair> pairs) {
        for (final Pair pair in pairs) {
          expect(pair.involves(tee), isTrue);
          expect({pair.parentA, pair.parentB}, {floor, tee});
          touching.add(identical(pair.bodyA, floor) ? pair.bodyB : pair.bodyA);
        }
      });

      double deepest = 0;
      for (int step = 0; step < 400; step++) {
        engine.update();
        deepest = math.max(deepest, _lowestPoint(tee) - 480);
        expect(tee.position.y, lessThan(480), reason: 'step $step: the body must never be below the floor surface');
      }

      // It is lying on the floor, on the end of its bar and the end of its stem.
      expect(touching, {bar, stem}, reason: 'the floor collides with the parts, not with the hull');
      expect(_lowestPoint(tee) - 480, inInclusiveRange(-0.05, 1.0), reason: 'resting on the surface');
      expect(deepest, lessThan(1.5), reason: 'never sank deep into the floor on the way');
      expect(tee.speed, lessThan(1e-3));
      expect(tee.angularSpeed, lessThan(1e-4));
      expect(tee.angle.abs(), greaterThan(0.8), reason: 'it fell over');
      expect(_deepestOverlap(tee, floor), lessThan(1.0));
      // The hull is still wrapped around the parts.
      expect(_ltrb(Bounds.fromVertices(tee.vertices)), _closeToAll(_piecesBox(tee), 1e-6));
    });

    test('an "L" made with fromVertices lands on the floor and stays there', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(400, 500, 800, 40, BodyOptions(isStatic: true)); // top at y = 480
      final Body ell = Bodies.fromVertices(
        400,
        300,
        _points('0 0 40 0 40 80 120 80 120 120 0 120'),
        BodyOptions(angle: 2.5),
      );
      engine.world.add([floor, ell]);

      for (int step = 0; step < 400; step++) {
        engine.update();
        expect(ell.position.y, lessThan(480), reason: 'step $step');
      }

      expect(_lowestPoint(ell) - 480, inInclusiveRange(-0.05, 1.0));
      expect(ell.speed, lessThan(1e-3));
      expect(ell.angularSpeed, lessThan(1e-4));
      expect(_deepestOverlap(ell, floor), lessThan(1.0));
      expect(_ltrb(Bounds.fromVertices(ell.vertices)), _closeToAll(_piecesBox(ell), 1e-6));
    });

    test('a ball dropped into a concave "U" cup stays inside the cup', () {
      final Engine engine = Engine.create();
      // Outer size 100 x 80, walls and floor 20 thick: the hollow is 60 wide and 60 deep.
      final Body cup = Bodies.fromVertices(200, 300, [
        Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60), //
        Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
      ], BodyOptions(isStatic: true));
      expect(cup.parts.length, 4);
      final double rim = cup.bounds.min.y, innerFloor = cup.bounds.max.y - 20;
      final double innerLeft = cup.bounds.min.x + 20, innerRight = cup.bounds.max.x - 20;
      expect([cup.bounds.min.x, cup.bounds.max.x], [150, 250]);

      // Dropped over the edge of the left wall, so it has to find its way in.
      final Body ball = Bodies.circle(innerLeft + 6, rim - 100, 15);
      engine.world.add([cup, ball]);
      final Set<Body> touched = Set<Body>.identity();
      engine.onCollisionStart((List<Pair> pairs) {
        for (final Pair pair in pairs) {
          expect(pair.other(ball), same(cup));
          touched.add(identical(pair.bodyA, ball) ? pair.bodyB : pair.bodyA);
        }
      });

      for (int step = 0; step < 600; step++) {
        engine.update();
        expect(ball.position.y, lessThan(cup.bounds.max.y), reason: 'step $step: the ball fell through the cup');
      }

      // It rests on the inner floor, between the walls.
      expect(ball.position.y + 15, closeTo(innerFloor, 0.3));
      expect(ball.position.y, greaterThan(rim + 30), reason: 'well below the rim: inside, not on top');
      expect(ball.position.x - 15, greaterThanOrEqualTo(innerLeft - 0.3));
      expect(ball.position.x + 15, lessThanOrEqualTo(innerRight + 0.3));
      expect(ball.speed, lessThan(1e-3));
      // On its way it touched the left wall, the floor and the right wall: three different pieces.
      expect(touched, cup.parts.sublist(1).toSet());
      expect(touched.contains(cup), isFalse, reason: 'collisions are with the pieces, never with the hull');

      // For contrast, a solid block of the same outer size keeps the ball on top.
      final Engine solidEngine = Engine.create();
      final Body block = Bodies.rectangle(200, (rim + cup.bounds.max.y) / 2, 100, 80, BodyOptions(isStatic: true));
      final Body other = Bodies.circle(innerLeft + 6, rim - 100, 15);
      solidEngine.world.add([block, other]);
      for (int step = 0; step < 600; step++) {
        solidEngine.update();
      }
      expect(other.position.y + 15, closeTo(rim, 0.3));
    });

    test('a free cup standing on the floor catches a ball', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(400, 500, 800, 40, BodyOptions(isStatic: true)); // top at y = 480
      final Body cup = Bodies.fromVertices(400, 400, _points('0 0 20 0 20 60 80 60 80 0 100 0 100 80 0 80'));
      final Body ball = Bodies.circle(390, 200, 15);
      engine.world.add([floor, cup, ball]);

      for (int step = 0; step < 600; step++) {
        engine.update();
      }

      // The cup stands on the floor, upright.
      final List<double> box = _piecesBox(cup);
      expect(box[3], closeTo(480, 0.3));
      expect(box[2] - box[0], closeTo(100, 0.01));
      expect(cup.angle.abs(), lessThan(0.01));
      expect(cup.speed, lessThan(1e-3));
      // The ball lies on the cup's inner floor, 20 above the ground, between its walls.
      expect(ball.position.y + 15, closeTo(box[3] - 20, 0.3));
      expect(ball.position.x - 15, greaterThanOrEqualTo(box[0] + 20 - 0.3));
      expect(ball.position.x + 15, lessThanOrEqualTo(box[2] - 20 + 0.3));
      expect(ball.speed, lessThan(1e-2));
      expect(_deepestOverlap(cup, ball), lessThan(0.5));
      expect(_deepestOverlap(cup, floor), lessThan(0.5));
    });

    test('a circle hitting a floating compound pushes it away and momentum is conserved', () {
      final Engine engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final Body cross = Body.create(
        BodyOptions(parts: [Bodies.rectangle(300, 200, 120, 20), Bodies.rectangle(300, 200, 20, 120)], frictionAir: 0),
      );
      // Aimed below the centre of the cross, so the hit also spins it.
      final Body ball = Bodies.circle(150, 230, 20, BodyOptions(frictionAir: 0, velocity: Vector(6, 0)));
      engine.world.add([cross, ball]);
      final double momentum = ball.mass * 6;
      int hits = 0;
      engine.onCollisionStart((List<Pair> pairs) => hits += pairs.length);

      double deepest = 0;
      for (int step = 0; step < 120; step++) {
        engine.update();
        deepest = math.max(deepest, _deepestOverlap(cross, ball));
      }

      expect(hits, greaterThan(0));
      expect(deepest, inExclusiveRange(0, 6), reason: 'they touched, and never overlapped by more than one step');
      expect(_deepestOverlap(cross, ball), 0, reason: 'they have separated');
      expect(cross.velocity.x, greaterThan(0.5), reason: 'the cross was pushed along');
      expect(ball.velocity.x, lessThan(6), reason: 'the ball lost speed');
      expect(cross.angularVelocity.abs(), greaterThan(1e-3), reason: 'an off-centre hit spins the cross');
      expect(
        ball.mass * ball.velocity.x + cross.mass * cross.velocity.x,
        closeTo(momentum, 1e-9),
        reason: 'horizontal momentum',
      );
      expect(
        ball.mass * ball.velocity.y + cross.mass * cross.velocity.y,
        closeTo(0, 1e-9),
        reason: 'vertical momentum',
      );
    });

    test('two concave compounds colliding head-on separate again and conserve momentum', () {
      final Engine engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final Body ell = Bodies.fromVertices(
        200,
        200,
        _points('0 0 40 0 40 80 120 80 120 120 0 120'),
        BodyOptions(frictionAir: 0, velocity: Vector(4, 0)),
      );
      final Body arrow = Bodies.fromVertices(
        420,
        210,
        _points('40 0 40 20 100 20 100 80 40 80 40 100 0 50'),
        BodyOptions(frictionAir: 0, velocity: Vector(-3, 0)),
      );
      engine.world.add([ell, arrow]);
      final double momentum = ell.mass * 4 + arrow.mass * -3;
      final List<Pair> started = [];
      engine.onCollisionStart(started.addAll);

      double deepest = 0;
      for (int step = 0; step < 150; step++) {
        engine.update();
        deepest = math.max(deepest, _deepestOverlap(ell, arrow));
      }

      expect(started, isNotEmpty);
      for (final Pair pair in started) {
        expect({pair.parentA, pair.parentB}, {ell, arrow});
        expect(pair.bodyA.parent, same(pair.parentA));
        expect(identical(pair.bodyA, pair.parentA), isFalse, reason: 'pairs are made of parts');
        expect(identical(pair.bodyB, pair.parentB), isFalse);
      }
      expect(deepest, inExclusiveRange(0, 2), reason: 'the overlap stayed shallow');
      expect(_deepestOverlap(ell, arrow), 0, reason: 'they have separated');
      expect(
        ell.mass * ell.velocity.x + arrow.mass * arrow.velocity.x,
        closeTo(momentum, 1e-9),
        reason: 'horizontal momentum',
      );
      expect(ell.mass * ell.velocity.y + arrow.mass * arrow.velocity.y, closeTo(0, 1e-9), reason: 'vertical momentum');
      // The slower, lighter arrow was turned back.
      expect(arrow.velocity.x, greaterThan(0));
    });

    test('a compound resting on another compound: a "T" standing on a table', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(400, 500, 800, 40, BodyOptions(isStatic: true)); // top at y = 480
      final Body table = Body.create(
        BodyOptions(
          parts: [
            Bodies.rectangle(400, 420, 200, 20), // top, its surface at y = 410
            Bodies.rectangle(320, 455, 20, 50),
            Bodies.rectangle(480, 455, 20, 50),
          ],
        ),
      );
      final Body tee = Body.create(
        BodyOptions(parts: [Bodies.rectangle(400, 330, 120, 20), Bodies.rectangle(400, 360, 20, 40)]),
      );
      engine.world.add([floor, table, tee]);

      for (int step = 0; step < 400; step++) {
        engine.update();
      }

      // The table stands on its legs, the T stands on the table top.
      expect(_lowestPoint(table), closeTo(480, 0.5));
      expect(_lowestPoint(tee), closeTo(table.parts[1].bounds.min.y, 0.5));
      expect(table.angle.abs(), lessThan(0.01));
      expect(tee.angle.abs(), lessThan(0.01));
      expect(table.speed, lessThan(1e-3));
      expect(tee.speed, lessThan(1e-3));
      expect(_deepestOverlap(table, floor), inExclusiveRange(0, 0.5));
      expect(_deepestOverlap(tee, table), inExclusiveRange(0, 0.5));
    });

    test('step-for-step parity with Matter.js 0.17.1 for a scene of compound bodies', () {
      final Engine engine = Engine.create();
      final Body ground = Bodies.rectangle(400, 600, 800, 60, BodyOptions(isStatic: true));
      final Body tee = Body.create(
        BodyOptions(parts: [Bodies.rectangle(200, 520, 20, 80), Bodies.rectangle(200, 470, 100, 20)]),
      );
      tee
        ..setAngle(0.3)
        ..setVelocity(Vector(1, 3))
        ..setAngularVelocity(0.02);
      final Body cross = Body.create(
        BodyOptions(
          parts: [Bodies.rectangle(420, 505, 120, 20), Bodies.rectangle(420, 505, 20, 120)],
          friction: 0.3,
          restitution: 0.2,
        ),
      );
      final Body ell = Body.create(
        BodyOptions(parts: [Bodies.rectangle(430, 380, 30, 80), Bodies.rectangle(455, 405, 80, 30)]),
      );
      ell.setVelocity(Vector(0, 5));
      final Body box = Bodies.rectangle(262, 505, 40, 40, BodyOptions(angle: 0.2));
      box.setVelocity(Vector(-3, 1));
      final Body arrow = Bodies.fromVertices(
        600,
        480,
        _points('40 0 40 20 100 20 100 80 40 80 40 100 0 50'),
        BodyOptions(friction: 0.2),
      );
      arrow
        ..setVelocity(Vector(-1, 4))
        ..setAngularVelocity(-0.03);
      final Body lShape = Bodies.fromVertices(640, 380, _points('0 0 40 0 40 80 120 80 120 120 0 120'));
      lShape.setVelocity(Vector(0, 6));
      final List<Body> bodies = [tee, cross, ell, box, arrow, lShape];
      engine.world.add([ground, ...bodies]);

      final Map<String, dynamic> scene = _reference('scene');
      int activePairs = 0;
      for (int step = 1; step <= 30; step++) {
        engine.update(1000 / 60);
        activePairs += engine.pairs.list.where((Pair pair) => pair.isActive).length;

        final List<dynamic>? expected = scene['$step'] as List<dynamic>?;
        if (expected == null) continue;
        for (int i = 0; i < bodies.length; i++) {
          expect(
            [bodies[i].position.x, bodies[i].position.y, bodies[i].angle],
            _closeToAll(_numbers(expected[i])),
            reason: 'step $step, body $i',
          );
        }
      }

      // The scene is not a free fall: Matter.js counts 164 active pair-steps in these 30 steps.
      expect(activePairs, 164);
      for (final Body body in bodies) {
        expect(_ltrb(Bounds.fromVertices(body.vertices)), _closeToAll(_piecesBox(body), 1e-6));
      }
    });
  });

  group('compound body fixes', () {
    test('setParts on a body that is not at the origin puts the hull where the parts are', () {
      final Body host = Bodies.rectangle(300, 200, 40, 40);

      host.setParts([Bodies.rectangle(100, 100, 80, 20), Bodies.rectangle(100, 150, 20, 80)]);

      expect([host.position.x, host.position.y], _closeToAll([100, 125], 1e-9));
      expect(_ltrb(host.bounds), _closeToAll([60, 90, 140, 190], 1e-9));
      expect(_ltrb(Bounds.fromVertices(host.vertices)), _closeToAll([60, 90, 140, 190], 1e-9));

      // The same when a position is passed along with the parts: the parts decide where the body is.
      final Body created = Body.create(
        BodyOptions(
          parts: [Bodies.rectangle(100, 100, 80, 20), Bodies.rectangle(100, 150, 20, 80)],
          position: Vector(500, 500),
        ),
      );
      expect([created.position.x, created.position.y], _closeToAll([100, 125], 1e-9));
      expect(_ltrb(created.bounds), _closeToAll([60, 90, 140, 190], 1e-9));
    });

    test('the hull never shares vertex objects with a part, even when setParts lists the body itself', () {
      for (final bool barIsHost in [true, false]) {
        final Body bar = Bodies.rectangle(100, 100, 80, 20), stem = Bodies.rectangle(100, 150, 20, 80);
        final Body host = barIsHost ? bar : stem, other = barIsHost ? stem : bar;
        final List<List<double>> before = [
          for (final Vertex vertex in other.vertices) [vertex.x, vertex.y],
        ];

        host.setParts([host, other]);

        expect(host.parts, [host, other]);
        for (final Vertex vertex in host.vertices) {
          expect(vertex.body, same(host));
          expect(other.vertices.any((Vertex shared) => identical(shared, vertex)), isFalse);
        }
        // A shared vertex would be moved twice: once with the hull and once with its part.
        host.translate(Vector(10, 0));
        expect(
          [
            for (final Vertex vertex in other.vertices) [vertex.x, vertex.y],
          ],
          [
            for (final List<double> point in before) [point[0] + 10, point[1]],
          ],
          reason: 'bar is host: $barIsHost',
        );
      }
    });

    test('a compound whose hull was misplaced would miss collisions: it does not', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(100, 300, 400, 40, BodyOptions(isStatic: true)); // top at y = 280
      final Body host = Bodies.rectangle(300, 200, 40, 40);
      host.setParts([Bodies.rectangle(100, 200, 80, 20), Bodies.rectangle(100, 230, 20, 40)]);
      engine.world.add([floor, host]);

      for (int step = 0; step < 200; step++) {
        engine.update();
      }

      expect(_lowestPoint(host), closeTo(280, 0.5), reason: 'it landed on the floor instead of falling through');
    });

    test('Body.create with parts and an angle turns the whole body, not just its hull', () {
      Body make([double? angle]) => Body.create(
        BodyOptions(
          parts: [Bodies.rectangle(100, 100, 80, 20), Bodies.rectangle(100, 150, 20, 80)],
          angle: angle,
          angularVelocity: 0.01,
        ),
      );

      final Body created = make(math.pi / 2);
      final Body turned = make()..setAngle(math.pi / 2);

      expect(created.angle, math.pi / 2);
      expect(created.angularVelocity, 0.01);
      expect(created.angle - created.anglePrev, closeTo(0.01, 1e-12), reason: 'the initial spin is kept');
      for (int i = 0; i < 3; i++) {
        expect(created.parts[i].angle, math.pi / 2);
        expect([
          created.parts[i].position.x,
          created.parts[i].position.y,
        ], _closeToAll([turned.parts[i].position.x, turned.parts[i].position.y], 1e-12));
        for (int v = 0; v < created.parts[i].vertices.length; v++) {
          expect(created.parts[i].vertices[v].x, closeTo(turned.parts[i].vertices[v].x, 1e-12));
          expect(created.parts[i].vertices[v].y, closeTo(turned.parts[i].vertices[v].y, 1e-12));
        }
      }
      // The bar (80 x 20 at y = 100) is upright now, right of the stem, and the bounds agree.
      expect(_ltrb(created.bounds), _closeToAll([35, 85, 135, 165], 1e-9));
      expect(_ltrb(created.bounds), _closeToAll(_piecesBox(created), 1e-9));
    });

    test('the bounds of a circle part follow it when the body is turned', () {
      final Body circle = Bodies.circle(160, 100, 20);
      final Body body = Body.create(BodyOptions(parts: [Bodies.rectangle(100, 100, 80, 20), circle]));
      final Vector centre = body.position.clone();

      body.setAngle(math.pi / 2);

      final Vector expected = Vector(160, 100).rotateAbout(math.pi / 2, centre);
      expect([circle.position.x, circle.position.y], _closeToAll([expected.x, expected.y], 1e-9));
      expect(
        _ltrb(circle.bounds),
        _closeToAll([expected.x - 20, expected.y - 20, expected.x + 20, expected.y + 20], 1e-9),
      );

      body.rotate(-0.3, Vector(0, 0));
      expect(
        _ltrb(circle.bounds),
        _closeToAll([
          circle.position.x - 20,
          circle.position.y - 20,
          circle.position.x + 20,
          circle.position.y + 20,
        ], 1e-9),
      );
    });

    test('the bounds of a compound enclose its circle parts completely', () {
      // A snowman: the polygon outline of a circle is slightly smaller than the circle itself.
      final Body snowman = Body.create(BodyOptions(parts: [Bodies.circle(200, 340, 30), Bodies.circle(200, 290, 22)]));

      expect(_ltrb(snowman.bounds), _closeToAll([170, 268, 230, 370], 1e-9));

      for (final double angle in [0.1, 0.7, 1.3, 2.9]) {
        snowman.setAngle(angle);
        final List<double> box = _piecesBox(snowman);
        expect(snowman.bounds.min.x, lessThanOrEqualTo(box[0] + 1e-9), reason: 'angle $angle');
        expect(snowman.bounds.min.y, lessThanOrEqualTo(box[1] + 1e-9), reason: 'angle $angle');
        expect(snowman.bounds.max.x, greaterThanOrEqualTo(box[2] - 1e-9), reason: 'angle $angle');
        expect(snowman.bounds.max.y, greaterThanOrEqualTo(box[3] - 1e-9), reason: 'angle $angle');
        // ...without being much larger than needed (at most 2 % of the radius on each side).
        expect(snowman.bounds.max.x - box[2], lessThan(0.6), reason: 'angle $angle');
        expect(box[1] - snowman.bounds.min.y, lessThan(0.6), reason: 'angle $angle');
      }
    });

    test('a compound of circles rests on the floor as steadily as a single circle', () {
      final Engine engine = Engine.create();
      final Body floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true)); // top at y = 380
      final Body lower = Bodies.circle(200, 340, 30);
      final Body snowman = Body.create(BodyOptions(parts: [lower, Bodies.circle(200, 290, 22)]));
      final Body single = Bodies.circle(320, 340, 30);
      engine.world.add([floor, snowman, single]);

      final List<double> sinking = [];
      for (int step = 0; step < 300; step++) {
        engine.update();
        if (step >= 240) sinking.add(lower.position.y + 30 - 380);
      }

      // No jitter: the lower ball sits at the same depth step after step.
      expect(sinking.reduce(math.max) - sinking.reduce(math.min), lessThan(1e-6));
      expect(sinking.last, closeTo(single.position.y + 30 - 380, 0.05), reason: 'as deep as a lone circle');
      expect(sinking.last, inExclusiveRange(0, 0.3));
      expect(snowman.speed, lessThan(1e-6));
      expect(snowman.angle.abs(), lessThan(1e-6), reason: 'it stays upright');
    });

    test('a compound of static parts has its centre at the true centroid', () {
      Body make(bool isStatic) => Body.create(
        BodyOptions(
          parts: [
            Bodies.rectangle(100, 100, 200, 20, BodyOptions(isStatic: isStatic)),
            Bodies.rectangle(100, 150, 20, 80, BodyOptions(isStatic: isStatic)),
          ],
          isStatic: isStatic,
        ),
      );
      final Body dynamicBody = make(false);
      final Body staticBody = make(true);

      // (100 * 4000 + 150 * 1600) / 5600 = 114.28...
      expect(dynamicBody.position.y, closeTo(114.28571428571429, 1e-9));
      expect(staticBody.isStatic, isTrue);
      expect(staticBody.mass, double.infinity);
      expect(staticBody.inverseMass, 0);
      expect(staticBody.inverseInertia, 0);
      expect(staticBody.area, closeTo(5600, 1e-9));
      expect([
        staticBody.position.x,
        staticBody.position.y,
      ], _closeToAll([dynamicBody.position.x, dynamicBody.position.y], 1e-9));

      // Made dynamic, it weighs what its parts weigh.
      staticBody.setStatic(false);
      expect(staticBody.mass, closeTo(dynamicBody.mass, 1e-9));
      expect(staticBody.mass, closeTo(5.6, 1e-9));
      expect(staticBody.inertia, closeTo(dynamicBody.inertia, 1e-6));
      expect(staticBody.inverseInertia, closeTo(1 / dynamicBody.inertia, 1e-12));
    });

    test('the angle of every part follows the body while it spins in the simulation', () {
      final Engine engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final Body tilted = Bodies.rectangle(150, 190, 60, 20, BodyOptions(angle: 0.4));
      final Body body = Body.create(
        BodyOptions(parts: [Bodies.rectangle(100, 100, 80, 20), tilted], frictionAir: 0, angularVelocity: 0.05),
      );
      engine.world.add(body);

      for (int step = 0; step < 20; step++) {
        engine.update();
      }

      expect(body.angle, closeTo(1.0, 1e-9));
      expect(body.parts[1].angle, closeTo(1.0, 1e-9));
      expect(tilted.angle, closeTo(1.4, 1e-9), reason: 'its own 0.4 plus the turn of the body');
    });
  });
}
