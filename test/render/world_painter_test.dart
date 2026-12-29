import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Color _red = Color(0xFFFF0000);
const Color _green = Color(0xFF00FF00);
const Color _blue = Color(0xFF0000FF);

/// The pixels a painter produced, as straight (not premultiplied) RGBA.
class _Pixels {
  _Pixels(this.bytes, this.width, this.height);

  final ByteData bytes;
  final int width;
  final int height;

  /// `[r, g, b, a]` of the pixel whose centre is nearest to ([x], [y]).
  List<int> at(num x, num y) {
    final int px = x.floor().clamp(0, width - 1), py = y.floor().clamp(0, height - 1);
    final int offset = (py * width + px) * 4;
    return [for (int i = 0; i < 4; i++) bytes.getUint8(offset + i)];
  }

  int alphaAt(num x, num y) => at(x, y)[3];

  bool get isBlank {
    for (int offset = 3; offset < bytes.lengthInBytes; offset += 4) {
      if (bytes.getUint8(offset) != 0) return false;
    }
    return true;
  }

  /// Number of pixels that are not fully transparent.
  int get paintedCount {
    int count = 0;
    for (int offset = 3; offset < bytes.lengthInBytes; offset += 4) {
      if (bytes.getUint8(offset) != 0) count++;
    }
    return count;
  }
}

/// Paints [painter] on a transparent canvas of [size] and reads the pixels back.
Future<_Pixels> _paint(WidgetTester tester, CustomPainter painter, [Size size = const Size(400, 300)]) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final ui.Picture picture = recorder.endRecording();
  final int width = size.width.ceil(), height = size.height.ceil();

  final ByteData? bytes = await tester.runAsync(() async {
    final ui.Image image = await picture.toImage(width, height);
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    return data!;
  });
  picture.dispose();
  return _Pixels(bytes!, width, height);
}

/// Options for a body filled with [fill] and no outline.
BodyOptions _filled(Color fill, {double? angle, double opacity = 1, bool visible = true}) {
  return BodyOptions(
    angle: angle,
    render: BodyRenderOptions(fillStyle: fill, lineWidth: 0, opacity: opacity, visible: visible),
  );
}

WorldPainter _painter(
  List<Body> bodies, {
  List<Constraint> constraints = const [],
  double worldWidth = 400,
  double worldHeight = 300,
  BoxFit fit = BoxFit.fill,
  Color? background,
  bool wireframes = false,
  bool showSleeping = true,
  Body? highlightedBody,
}) {
  return WorldPainter(
    bodies: bodies,
    constraints: constraints,
    worldWidth: worldWidth,
    worldHeight: worldHeight,
    fit: fit,
    background: background,
    wireframes: wireframes,
    showSleeping: showSleeping,
    highlightedBody: highlightedBody,
    highlightColor: _green,
  );
}

void main() {
  group('WorldPainter bodies', () {
    testWidgets('an empty world paints nothing', (tester) async {
      final pixels = await _paint(tester, _painter([]));
      expect(pixels.isBlank, isTrue);
    });

    testWidgets('the background fills exactly the world rectangle', (tester) async {
      final painter = _painter([], worldWidth: 200, worldHeight: 100, fit: BoxFit.none, background: _blue);

      // BoxFit.none centres the unscaled 200 x 100 world in the 400 x 300 canvas: x 100..300, y 100..200.
      final pixels = await _paint(tester, painter);

      expect(pixels.at(200, 150), [0, 0, 255, 255]);
      expect(pixels.at(102, 102), [0, 0, 255, 255]);
      expect(pixels.at(298, 198), [0, 0, 255, 255]);
      expect(pixels.alphaAt(97, 150), 0);
      expect(pixels.alphaAt(303, 150), 0);
      expect(pixels.alphaAt(200, 97), 0);
      expect(pixels.alphaAt(200, 203), 0);
    });

    testWidgets('a red circle: red at its centre, transparent well outside', (tester) async {
      final circle = Bodies.circle(200, 150, 40, _filled(_red));

      final pixels = await _paint(tester, _painter([circle]));

      expect(pixels.at(200, 150), [255, 0, 0, 255]);
      expect(pixels.at(200 + 37, 150), [255, 0, 0, 255]);
      expect(pixels.at(200, 150 - 37), [255, 0, 0, 255]);
      expect(pixels.alphaAt(200 + 43, 150), 0);
      expect(pixels.alphaAt(200 + 31, 150 + 31), 0, reason: 'corner of the bounding box (44 from the centre)');
      expect(pixels.alphaAt(20, 20), 0);
    });

    testWidgets('a circle is drawn as a true circle, not as its coarse polygon outline', (tester) async {
      // Drawn at 4x: radius 40 becomes 160 px. The 16-sided outline has flat sides 156.9 px from the centre.
      final circle = Bodies.circle(50, 50, 40, _filled(_red));
      expect(circle.vertices, hasLength(16));
      expect(Vertices.contains(circle.vertices, Vector(50 + 39.6, 50)), isFalse, reason: 'test setup');

      final pixels = await _paint(tester, _painter([circle], worldWidth: 100, worldHeight: 100), const Size(400, 400));

      expect(pixels.at(200 + 158, 200), [255, 0, 0, 255], reason: 'between the polygon side and the true edge');
      expect(pixels.alphaAt(200 + 162, 200), 0);
      // Round all the way: the painted area is pi r^2 (plus a fringe of anti-aliased edge pixels),
      // not the polygon's 97.4% of it.
      expect(pixels.paintedCount / (math.pi * 160 * 160), inInclusiveRange(0.995, 1.015));
    });

    testWidgets('a rectangle is filled edge to edge and no further', (tester) async {
      final box = Bodies.rectangle(200, 150, 100, 60, _filled(_red)); // x 150..250, y 120..180

      final pixels = await _paint(tester, _painter([box]));

      expect(pixels.at(200, 150), [255, 0, 0, 255]);
      expect(pixels.at(152, 122), [255, 0, 0, 255]);
      expect(pixels.at(248, 178), [255, 0, 0, 255]);
      expect(pixels.alphaAt(147, 150), 0);
      expect(pixels.alphaAt(253, 150), 0);
      expect(pixels.alphaAt(200, 117), 0);
      expect(pixels.alphaAt(200, 183), 0);
      expect(pixels.paintedCount, closeTo(100 * 60, 100 * 60 * 0.02));
    });

    testWidgets('a rotated rectangle is drawn rotated', (tester) async {
      final diamond = Bodies.rectangle(200, 150, 80, 80, _filled(_red, angle: math.pi / 4)); // reaches 56.6 each way

      final pixels = await _paint(tester, _painter([diamond]));

      expect(pixels.at(200, 150), [255, 0, 0, 255]);
      expect(pixels.at(200 + 52, 150), [255, 0, 0, 255], reason: 'the tip of the diamond');
      expect(pixels.at(200, 150 - 52), [255, 0, 0, 255]);
      expect(pixels.alphaAt(200 + 35, 150 + 35), 0, reason: 'inside the unrotated square, outside the diamond');
    });

    testWidgets('a polygon follows its vertices (triangle)', (tester) async {
      // Trapezoid with slope 1 is a triangle: base 120 wide at the bottom, apex on top.
      final triangle = Bodies.trapezoid(200, 150, 120, 90, 1, _filled(_red));
      final double top = triangle.bounds.min.y, bottom = triangle.bounds.max.y;

      final pixels = await _paint(tester, _painter([triangle]));

      expect(pixels.at(200, bottom - 5), [255, 0, 0, 255]);
      expect(pixels.at(200 - 50, bottom - 3), [255, 0, 0, 255], reason: 'near the bottom-left corner');
      expect(pixels.at(200, top + 8), [255, 0, 0, 255], reason: 'just under the apex');
      expect(pixels.alphaAt(200 - 50, top + 8), 0, reason: 'beside the apex');
      expect(pixels.alphaAt(200 + 50, top + 8), 0);
    });

    testWidgets('a compound body is drawn as its parts, each in its own colour, not as its hull', (tester) async {
      final horizontal = Bodies.rectangle(200, 150, 120, 20, _filled(_red));
      final vertical = Bodies.rectangle(200, 150, 20, 120, _filled(_blue));
      final cross = Body.create(BodyOptions(parts: [horizontal, vertical]));
      expect(Vertices.contains(cross.vertices, Vector(235, 180)), isTrue, reason: 'test setup: inside the hull');

      final pixels = await _paint(tester, _painter([cross]));

      expect(pixels.at(250, 150), [255, 0, 0, 255], reason: 'horizontal bar');
      expect(pixels.at(200, 100), [0, 0, 255, 255], reason: 'vertical bar');
      expect(pixels.at(200, 150), [0, 0, 255, 255], reason: 'the later part is drawn on top where they overlap');
      expect(pixels.alphaAt(235, 180), 0, reason: 'the notch between the bars is not filled');
    });

    testWidgets('a body with render.visible = false is not drawn at all', (tester) async {
      final hidden = Bodies.circle(200, 150, 40, _filled(_red, visible: false));
      final hiddenLater = Bodies.rectangle(100, 100, 50, 50, _filled(_red));
      hiddenLater.render.visible = false;

      final pixels = await _paint(tester, _painter([hidden, hiddenLater]));

      expect(pixels.isBlank, isTrue);
    });

    testWidgets('an invisible body does not hide the visible ones', (tester) async {
      final hidden = Bodies.rectangle(200, 150, 100, 100, _filled(_blue, visible: false));
      final shown = Bodies.circle(200, 150, 20, _filled(_red));

      final pixels = await _paint(tester, _painter([shown, hidden]));

      expect(pixels.at(200, 150), [255, 0, 0, 255]);
      expect(pixels.alphaAt(240, 150), 0);
    });

    testWidgets('an invisible part of a compound body is skipped while the other parts are drawn', (tester) async {
      final horizontal = Bodies.rectangle(200, 150, 120, 20, _filled(_red));
      final vertical = Bodies.rectangle(200, 150, 20, 120, _filled(_blue, visible: false));
      final cross = Body.create(BodyOptions(parts: [horizontal, vertical]));

      final pixels = await _paint(tester, _painter([cross]));

      expect(pixels.at(250, 150), [255, 0, 0, 255]);
      expect(pixels.at(200, 150), [255, 0, 0, 255]);
      expect(pixels.alphaAt(200, 100), 0);
    });

    testWidgets('render.opacity makes the body translucent', (tester) async {
      final ghost = Bodies.rectangle(200, 150, 100, 60, _filled(_red, opacity: 0.5));

      final pixels = await _paint(tester, _painter([ghost]));

      final List<int> pixel = pixels.at(200, 150);
      expect(pixel[0], 255);
      expect(pixel[1], 0);
      expect(pixel[3], closeTo(128, 2));
    });

    testWidgets('opacity 0 draws nothing and values above 1 are treated as fully opaque', (tester) async {
      final none = Bodies.rectangle(100, 150, 60, 60, _filled(_red, opacity: 0));
      final tooMuch = Bodies.rectangle(300, 150, 60, 60, _filled(_red, opacity: 3));

      final pixels = await _paint(tester, _painter([none, tooMuch]));

      expect(pixels.alphaAt(100, 150), 0);
      expect(pixels.at(300, 150), [255, 0, 0, 255]);
    });

    testWidgets('a sleeping body is drawn at half opacity when showSleeping is on, and normally when it is off', (
      tester,
    ) async {
      final sleeper = Bodies.rectangle(100, 150, 60, 60, _filled(_red));
      final awake = Bodies.rectangle(300, 150, 60, 60, _filled(_red));
      Sleeping.set(sleeper, true);

      final dimmed = await _paint(tester, _painter([sleeper, awake]));
      expect(dimmed.alphaAt(100, 150), closeTo(128, 2));
      expect(dimmed.at(300, 150), [255, 0, 0, 255]);

      final plain = await _paint(tester, _painter([sleeper, awake], showSleeping: false));
      expect(plain.at(100, 150), [255, 0, 0, 255]);
    });

    testWidgets('sleeping and render.opacity multiply', (tester) async {
      final body = Bodies.rectangle(200, 150, 60, 60, _filled(_red, opacity: 0.5));
      Sleeping.set(body, true);

      final pixels = await _paint(tester, _painter([body]));

      expect(pixels.alphaAt(200, 150), closeTo(64, 2));
    });

    testWidgets('lineWidth draws an outline in strokeStyle; 0 draws none', (tester) async {
      final outlined = Bodies.rectangle(
        100,
        150,
        60,
        60,
        BodyOptions(render: BodyRenderOptions(fillStyle: _red, strokeStyle: _blue, lineWidth: 6)),
      );
      final plain = Bodies.rectangle(300, 150, 60, 60, _filled(_red));

      final pixels = await _paint(tester, _painter([outlined, plain]));

      // The outline straddles the edge at x = 70: 3 px inside and 3 px outside.
      expect(pixels.at(71, 150), [0, 0, 255, 255]);
      expect(pixels.at(68, 150), [0, 0, 255, 255]);
      expect(pixels.at(100, 150), [255, 0, 0, 255]);
      expect(pixels.at(271, 150), [255, 0, 0, 255], reason: 'no outline on the plain body');
      expect(pixels.alphaAt(268, 150), 0);
    });

    testWidgets('wireframes draws outlines only, even for bodies whose lineWidth is 0', (tester) async {
      final box = Bodies.rectangle(
        200,
        150,
        100,
        60,
        BodyOptions(render: BodyRenderOptions(fillStyle: _red, strokeStyle: _blue, lineWidth: 0)),
      );
      final ball = Bodies.circle(
        60,
        60,
        30,
        BodyOptions(render: BodyRenderOptions(fillStyle: _red, strokeStyle: _blue, lineWidth: 0)),
      );

      final pixels = await _paint(tester, _painter([box, ball], wireframes: true));

      expect(pixels.alphaAt(200, 165), 0, reason: 'no fill');
      expect(pixels.alphaAt(150, 150), greaterThan(100), reason: 'left edge of the box is stroked');
      expect(pixels.at(150, 150)[2], 255);
      expect(pixels.alphaAt(60, 75), 0, reason: 'no fill inside the circle (away from its orientation tick)');
      expect(pixels.alphaAt(60, 30), greaterThan(100), reason: 'top of the circle is stroked');
    });

    testWidgets('the highlighted body is filled with highlightColor, the others keep their own', (tester) async {
      final chosen = Bodies.rectangle(100, 150, 60, 60, _filled(_red));
      final other = Bodies.rectangle(300, 150, 60, 60, _filled(_red));

      final pixels = await _paint(tester, _painter([chosen, other], highlightedBody: chosen));

      expect(pixels.at(100, 150), [0, 255, 0, 255]);
      expect(pixels.at(300, 150), [255, 0, 0, 255]);
    });

    testWidgets('a body without a fill colour uses defaultFillStyle', (tester) async {
      final box = Bodies.rectangle(200, 150, 60, 60, _filled(_red));
      box.render.fillStyle = null;
      final painter = WorldPainter(
        bodies: [box],
        worldWidth: 400,
        worldHeight: 300,
        defaultFillStyle: const Color(0xFF102030),
      );

      final pixels = await _paint(tester, painter);

      expect(pixels.at(200, 150), [0x10, 0x20, 0x30, 255]);
    });

    testWidgets('bodies get a visible default colour when no render options are given', (tester) async {
      final dynamicBody = Bodies.rectangle(100, 150, 60, 60);
      final staticBody = Bodies.rectangle(300, 150, 60, 60, BodyOptions(isStatic: true));

      final pixels = await _paint(tester, _painter([dynamicBody, staticBody]));

      expect(pixels.alphaAt(100, 150), 255);
      expect(pixels.alphaAt(300, 150), 255);
      expect(pixels.at(100, 150), isNot(pixels.at(300, 150)), reason: 'static bodies have their own default colour');
    });

    testWidgets('later bodies are painted over earlier ones', (tester) async {
      final below = Bodies.rectangle(200, 150, 100, 100, _filled(_red));
      final above = Bodies.circle(200, 150, 20, _filled(_blue));

      final pixels = await _paint(tester, _painter([below, above]));

      expect(pixels.at(200, 150), [0, 0, 255, 255]);
      expect(pixels.at(240, 150), [255, 0, 0, 255]);
    });

    testWidgets('worldLeft / worldTop scroll the view', (tester) async {
      final box = Bodies.rectangle(1050, 2080, 40, 40, _filled(_red));
      final painter = WorldPainter(bodies: [box], worldWidth: 400, worldHeight: 300, worldLeft: 1000, worldTop: 2000);

      final pixels = await _paint(tester, painter);

      expect(pixels.at(50, 80), [255, 0, 0, 255]);
      expect(pixels.alphaAt(100, 80), 0);
    });

    testWidgets('a body reflects its simulated position and angle after the engine has run', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final bar = Bodies.rectangle(
        200,
        150,
        120,
        10,
        BodyOptions(
          frictionAir: 0,
          velocity: Vector(1, 0),
          angularVelocity: math.pi / 2 / 50,
          render: BodyRenderOptions(fillStyle: _red, lineWidth: 0),
        ),
      );
      engine.world.add(bar);
      for (int i = 0; i < 50; i++) {
        engine.update();
      }

      // Now at (250, 150) and turned a quarter: a vertical bar.
      final pixels = await _paint(tester, _painter(engine.world.allBodies()));

      expect(pixels.at(250, 150 - 50), [255, 0, 0, 255]);
      expect(pixels.at(250, 150 + 50), [255, 0, 0, 255]);
      expect(pixels.alphaAt(250 + 30, 150), 0);
      expect(pixels.alphaAt(200 - 50, 150), 0, reason: 'nothing left at the starting pose');
    });
  });

  group('WorldPainter constraints', () {
    // The painter's default constraintColor is 0xFFFF5A3C.

    Constraint between(Vector a, Vector b, {ConstraintRenderOptions? render, double? stiffness}) {
      return Constraint(pointA: a, pointB: b, render: render, stiffness: stiffness);
    }

    testWidgets('a line constraint is a straight line between its anchors, in constraintColor', (tester) async {
      final rope = between(Vector(50, 100), Vector(250, 100));
      expect(rope.render.type, ConstraintRenderType.line);

      final pixels = await _paint(tester, _painter([], constraints: [rope]));

      expect(pixels.at(150, 100), [0xFF, 0x5A, 0x3C, 255], reason: 'midpoint');
      expect(pixels.at(100, 100), [0xFF, 0x5A, 0x3C, 255]);
      expect(pixels.alphaAt(150, 104), 0, reason: 'a 2 px line does not reach 4 px to the side');
      expect(pixels.alphaAt(300, 100), 0, reason: 'nothing beyond the end');
    });

    testWidgets('a taut rope is a straight line and a slack one hangs between its anchors', (tester) async {
      final taut = Constraint.rope(pointA: Vector(50, 40), pointB: Vector(250, 40));
      final slack = Constraint.rope(pointA: Vector(50, 150), pointB: Vector(250, 150), maxLength: 260);
      expect(taut.isSlack, isFalse);
      expect(slack.isSlack, isTrue);

      final pixels = await _paint(tester, _painter([], constraints: [taut, slack]));

      expect(pixels.alphaAt(150, 40), 255, reason: 'the taut rope passes through the middle of its chord');
      expect(pixels.alphaAt(150, 150), 0, reason: 'the slack rope does not');
      // 260 units of rope over a 200 unit gap hang about 70 units below it in the middle.
      int lowest = 0;
      for (int y = 150; y < 300; y++) {
        if (pixels.alphaAt(150, y) > 0) lowest = y;
      }
      expect(lowest, inInclusiveRange(205, 235));
      expect(pixels.alphaAt(51, 151), greaterThan(0), reason: 'it starts at one anchor');
      expect(pixels.alphaAt(249, 151), greaterThan(0), reason: 'and ends at the other');
      for (int y = 0; y < 150; y++) {
        expect(pixels.alphaAt(150, y) == 0 || (y - 40).abs() <= 2, isTrue, reason: 'nothing hangs upwards (y $y)');
      }
    });

    testWidgets('a slack rope is drawn as long as it is', (tester) async {
      // Hung from two points 120 apart, 200 units of rope reach the same depth as two straight halves would,
      // less what a curve saves by cutting the corner: between half and all of the depth of that V.
      final rope = Constraint.rope(pointA: Vector(140, 20), pointB: Vector(260, 20), maxLength: 200);
      final pixels = await _paint(tester, _painter([], constraints: [rope]));

      int lowest = 0;
      for (int y = 20; y < 300; y++) {
        if (pixels.alphaAt(200, y) > 0) lowest = y;
      }
      final double v = math.sqrt(100 * 100 - 60 * 60); // 80
      expect(lowest - 20, inInclusiveRange(v * 0.75, v + 2));
    });

    testWidgets('a diagonal line constraint passes through the points on its diagonal', (tester) async {
      final rope = between(Vector(50, 50), Vector(250, 250));

      final pixels = await _paint(tester, _painter([], constraints: [rope]));

      expect(pixels.alphaAt(150, 150), 255);
      expect(pixels.alphaAt(100, 100), 255);
      expect(pixels.alphaAt(150, 160), 0);
    });

    testWidgets('render.strokeStyle and lineWidth override the defaults', (tester) async {
      final thick = between(
        Vector(50, 100),
        Vector(250, 100),
        render: ConstraintRenderOptions(strokeStyle: _blue, lineWidth: 12, anchors: false),
      );

      final pixels = await _paint(tester, _painter([], constraints: [thick]));

      expect(pixels.at(150, 100), [0, 0, 255, 255]);
      expect(pixels.at(150, 104), [0, 0, 255, 255], reason: 'a 12 px line covers 6 px each side');
      expect(pixels.alphaAt(150, 108), 0);
    });

    testWidgets('anchors: true adds a dot at each end; anchors: false does not', (tester) async {
      final withDots = between(
        Vector(50, 100),
        Vector(250, 100),
        render: ConstraintRenderOptions(lineWidth: 1, anchors: true),
      );
      final without = between(
        Vector(50, 200),
        Vector(250, 200),
        render: ConstraintRenderOptions(lineWidth: 1, anchors: false),
      );

      final pixels = await _paint(tester, _painter([], constraints: [withDots, without]));

      // The dots have a radius of 3: 2 px above the line end is inside the dot only.
      expect(pixels.alphaAt(50, 98), greaterThan(200));
      expect(pixels.alphaAt(250, 98), greaterThan(200));
      expect(pixels.alphaAt(150, 98), 0);
      expect(pixels.alphaAt(50, 198), 0);
      expect(pixels.alphaAt(250, 198), 0);
    });

    testWidgets('a pin constraint is a dot at the anchor and nothing else', (tester) async {
      final body = Bodies.rectangle(200, 150, 40, 40, _filled(_red, visible: false));
      final pin = Constraint(pointA: Vector(200, 150), bodyB: body);
      expect(pin.render.type, ConstraintRenderType.pin);

      final pixels = await _paint(tester, _painter([body], constraints: [pin]));

      expect(pixels.at(200, 150), [0xFF, 0x5A, 0x3C, 255]);
      expect(pixels.alphaAt(200 + 2, 150), greaterThan(200), reason: 'the dot has a radius of 3');
      expect(pixels.alphaAt(200 + 6, 150), 0);
      expect(pixels.paintedCount, lessThan(60), reason: 'just one small dot');
    });

    testWidgets('a spring constraint is a zig-zag between its anchors', (tester) async {
      final spring = between(
        Vector(50, 100),
        Vector(250, 100),
        stiffness: 0.05,
        render: ConstraintRenderOptions(anchors: false),
      );
      expect(spring.render.type, ConstraintRenderType.spring);

      final pixels = await _paint(tester, _painter([], constraints: [spring]));

      // 200 px long: 20 segments, alternating 4 px to either side. The first two turning points:
      expect(pixels.alphaAt(60, 96), greaterThan(150), reason: 'first peak, above the axis');
      expect(pixels.alphaAt(70, 104), greaterThan(150), reason: 'second peak, below the axis');
      expect(pixels.alphaAt(60, 104), 0, reason: 'the opposite side of the first peak is empty');
      expect(pixels.alphaAt(70, 96), 0, reason: 'the opposite side of the second peak is empty');
      // It starts and ends on the anchors.
      expect(pixels.alphaAt(50.5, 100), greaterThan(100));
      expect(pixels.alphaAt(249.5, 100), greaterThan(100));
      expect(pixels.alphaAt(300, 100), 0);
    });

    testWidgets('type none and visible: false constraints are not drawn', (tester) async {
      final none = between(
        Vector(50, 100),
        Vector(250, 100),
        render: ConstraintRenderOptions(type: ConstraintRenderType.none),
      );
      final hidden = between(Vector(50, 200), Vector(250, 200), render: ConstraintRenderOptions(visible: false));

      final pixels = await _paint(tester, _painter([], constraints: [none, hidden]));

      expect(pixels.isBlank, isTrue);
    });

    testWidgets('constraints are drawn on top of bodies', (tester) async {
      final box = Bodies.rectangle(150, 100, 60, 60, _filled(_blue));
      final rope = between(Vector(50, 100), Vector(250, 100));

      final pixels = await _paint(tester, _painter([box], constraints: [rope]));

      expect(pixels.at(150, 100), [0xFF, 0x5A, 0x3C, 255]);
      expect(pixels.at(150, 120), [0, 0, 255, 255]);
    });

    testWidgets('a zero-length spring or line (both anchors on one point) paints without throwing', (tester) async {
      // As in Matter.js, a zero-length constraint has no anchor dots unless they are asked for.
      final spring = between(
        Vector(100, 100),
        Vector(100, 100),
        render: ConstraintRenderOptions(type: ConstraintRenderType.spring),
      );
      final line = between(
        Vector(200, 100),
        Vector(200, 100),
        render: ConstraintRenderOptions(type: ConstraintRenderType.line, anchors: true),
      );
      expect(spring.render.anchors, isFalse);
      expect(line.render.anchors, isTrue);

      final pixels = await _paint(tester, _painter([], constraints: [spring, line]));

      expect(pixels.alphaAt(100, 100), 0, reason: 'a spring with no length and no anchors draws nothing');
      expect(pixels.alphaAt(200, 100), greaterThan(0), reason: 'the requested anchor dots are drawn');
    });

    testWidgets('an anchor that is off-centre on a ROTATED body is drawn at constraint.worldPointA', (tester) async {
      // A bar spinning freely; a very weak line constraint runs from its right end to a fixed point.
      final engine = Engine.create();
      engine.gravity.y = 0;
      final bar = Bodies.rectangle(
        200,
        150,
        160,
        10,
        BodyOptions(frictionAir: 0, angularVelocity: 0.05, render: BodyRenderOptions(visible: false)),
      );
      final tether = Constraint(
        bodyA: bar,
        pointA: Vector(80, 0),
        pointB: Vector(200, 290),
        stiffness: 1e-9,
        render: ConstraintRenderOptions(type: ConstraintRenderType.line, strokeStyle: _red, lineWidth: 2),
      );
      engine.world.add([bar, tether]);
      for (int i = 0; i < 20; i++) {
        engine.update();
      }
      expect(bar.angle, closeTo(1.0, 1e-3), reason: 'test setup: the bar has turned one radian');

      // The anchor has turned with the bar: it is still the middle of the bar's right end...
      final Vector anchor = tether.worldPointA;
      final Vector rightEnd = Vector(
        (bar.vertices[1].x + bar.vertices[2].x) / 2,
        (bar.vertices[1].y + bar.vertices[2].y) / 2,
      );
      expect(Vector.distance(anchor, rightEnd), lessThan(0.05));
      // ...and applying the rotation a second time would put it somewhere else entirely.
      final Vector doubleRotated = Vector(
        bar.position.x + 80 * math.cos(2 * bar.angle),
        bar.position.y + 80 * math.sin(2 * bar.angle),
      );
      expect(Vector.distance(anchor, doubleRotated), greaterThan(60), reason: 'test setup');

      final pixels = await _paint(tester, _painter([bar], constraints: [tether]));

      expect(pixels.at(anchor.x, anchor.y), [255, 0, 0, 255], reason: 'anchor dot at worldPointA');
      expect(pixels.alphaAt(doubleRotated.x, doubleRotated.y), 0, reason: 'nothing at the double-rotated position');
      // The line leaves the anchor towards the fixed point (200, 290).
      final Vector towards = Vector(200 - anchor.x, 290 - anchor.y).normalise();
      expect(pixels.alphaAt(anchor.x + towards.x * 30, anchor.y + towards.y * 30), 255);
      expect(pixels.at(200, 290), [255, 0, 0, 255], reason: 'the far end is the fixed world point');
    });

    testWidgets('a constraint between two rotated bodies joins the spots it is attached to', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final left = Bodies.rectangle(
        100,
        150,
        80,
        10,
        BodyOptions(frictionAir: 0, angularVelocity: 0.04, render: BodyRenderOptions(visible: false)),
      );
      final right = Bodies.rectangle(
        300,
        150,
        80,
        10,
        BodyOptions(frictionAir: 0, angularVelocity: -0.03, render: BodyRenderOptions(visible: false)),
      );
      final link = Constraint(
        bodyA: left,
        pointA: Vector(40, 0),
        bodyB: right,
        pointB: Vector(-40, 0),
        stiffness: 1e-9,
        render: ConstraintRenderOptions(type: ConstraintRenderType.line, strokeStyle: _red, anchors: false),
      );
      engine.world.add([left, right, link]);
      for (int i = 0; i < 25; i++) {
        engine.update();
      }

      final Vector a = Vector(
        (left.vertices[1].x + left.vertices[2].x) / 2,
        (left.vertices[1].y + left.vertices[2].y) / 2,
      );
      final Vector b = Vector(
        (right.vertices[0].x + right.vertices[3].x) / 2,
        (right.vertices[0].y + right.vertices[3].y) / 2,
      );
      final pixels = await _paint(tester, _painter([left, right], constraints: [link]));

      // Sample along the segment between the two attachment spots.
      for (final double t in [0.02, 0.25, 0.5, 0.75, 0.98]) {
        expect(pixels.alphaAt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t), greaterThan(150), reason: 't = $t');
      }
      expect(pixels.alphaAt(140, 150), 0, reason: 'the unrotated attachment point of the left bar');
    });
  });

  group('WorldPainter fit', () {
    testWidgets('BoxFit.contain letterboxes and keeps circles round; BoxFit.fill stretches', (tester) async {
      // A 200 x 100 world on a 200 x 200 canvas.
      final ball = Bodies.circle(100, 50, 30, _filled(_red));

      final contained = await _paint(
        tester,
        _painter([ball], worldWidth: 200, worldHeight: 100, fit: BoxFit.contain, background: _blue),
        const Size(200, 200),
      );
      // The world occupies y = 50..150; above and below is untouched.
      expect(contained.alphaAt(100, 25), 0);
      expect(contained.alphaAt(100, 175), 0);
      expect(contained.at(10, 100), [0, 0, 255, 255]);
      // The ball is centred at (100, 100) with radius 30 in both directions.
      expect(contained.at(100 + 27, 100), [255, 0, 0, 255]);
      expect(contained.at(100, 100 + 27), [255, 0, 0, 255]);
      expect(contained.at(100 + 33, 100), [0, 0, 255, 255]);
      expect(contained.at(100, 100 + 33), [0, 0, 255, 255]);

      final filled = await _paint(
        tester,
        _painter([ball], worldWidth: 200, worldHeight: 100, fit: BoxFit.fill, background: _blue),
        const Size(200, 200),
      );
      // Stretched 2x vertically: the background reaches the top and the ball is 60 px tall each way.
      expect(filled.at(100, 5), [0, 0, 255, 255]);
      expect(filled.at(100, 100 + 55), [255, 0, 0, 255]);
      expect(filled.at(100 + 33, 100), [0, 0, 255, 255]);
    });

    testWidgets('every BoxFit draws a body at transformFor(size).toLocal(position)', (tester) async {
      const size = Size(300, 200);
      for (final fit in BoxFit.values) {
        final ball = Bodies.circle(260, 140, 40, _filled(_red));
        final painter = _painter([ball], worldWidth: 500, worldHeight: 250, fit: fit);
        final WorldTransform transform = painter.transformFor(size);
        final Offset centre = transform.toLocal(ball.position);
        expect(size.contains(centre), isTrue, reason: 'test setup for $fit');

        final pixels = await _paint(tester, painter, size);

        expect(pixels.at(centre.dx, centre.dy), [255, 0, 0, 255], reason: '$fit: ball centre');
        // Just inside and just outside the right-hand edge of the ball, if that is on the canvas.
        final double inside = centre.dx + 40 * transform.scaleX - 2, outside = centre.dx + 40 * transform.scaleX + 2;
        if (outside < size.width - 1) {
          expect(pixels.alphaAt(inside, centre.dy), 255, reason: '$fit: inside the edge');
          expect(pixels.alphaAt(outside, centre.dy), 0, reason: '$fit: outside the edge');
        }
      }
    });

    test('transformFor is WorldTransform.fit with the painter\'s own settings', () {
      final painter = WorldPainter(
        bodies: const [],
        worldWidth: 800,
        worldHeight: 600,
        worldLeft: 40,
        worldTop: -20,
        fit: BoxFit.cover,
      );
      const size = Size(400, 400);

      final WorldTransform actual = painter.transformFor(size);
      final WorldTransform expected = WorldTransform.fit(
        size: size,
        worldWidth: 800,
        worldHeight: 600,
        worldLeft: 40,
        worldTop: -20,
        fit: BoxFit.cover,
      );

      expect(actual.scaleX, expected.scaleX);
      expect(actual.scaleY, expected.scaleY);
      expect(actual.offsetX, expected.offsetX);
      expect(actual.offsetY, expected.offsetY);
    });

    testWidgets('painting on an empty canvas size does not throw', (tester) async {
      final painter = _painter([Bodies.circle(10, 10, 5)], fit: BoxFit.contain);
      final recorder = ui.PictureRecorder();

      expect(() => painter.paint(Canvas(recorder), Size.zero), returnsNormally);
      recorder.endRecording().dispose();
    });

    testWidgets('the canvas state is restored after painting', (tester) async {
      final painter = _painter([Bodies.circle(200, 150, 40, _filled(_red))], fit: BoxFit.contain);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final int before = canvas.getSaveCount();

      painter.paint(canvas, const Size(400, 300));

      expect(canvas.getSaveCount(), before);
      recorder.endRecording().dispose();
    });
  });

  group('WorldPainter debug drawing', () {
    /// A settled scene with every kind of thing the painter knows about.
    ({Engine engine, List<Body> bodies, List<Constraint> constraints}) busyScene() {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 290, 400, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(100, 250, 40, 40);
      final ball = Bodies.circle(200, 250, 20);
      final triangle = Bodies.polygon(300, 240, 3, 25);
      final cross = Body.create(
        BodyOptions(parts: [Bodies.rectangle(340, 100, 60, 10), Bodies.rectangle(340, 100, 10, 60)]),
      );
      final hidden = Bodies.rectangle(50, 50, 20, 20, BodyOptions(render: BodyRenderOptions(visible: false)));
      final bob = Bodies.circle(120, 120, 12);
      final constraints = [
        Constraint(pointA: Vector(120, 40), bodyB: bob), // line
        Constraint(pointA: Vector(60, 250), bodyB: box, pointB: Vector(-20, 0), stiffness: 0.05), // spring
        Constraint(pointA: Vector(340, 100), bodyB: cross), // pin
        Constraint(bodyA: box, bodyB: ball, render: ConstraintRenderOptions(type: ConstraintRenderType.none)),
        Constraint(bodyA: ball, bodyB: triangle, render: ConstraintRenderOptions(visible: false)),
      ];
      engine.world.add([floor, box, ball, triangle, cross, hidden, bob, ...constraints]);
      for (int i = 0; i < 150; i++) {
        engine.update();
      }
      return (engine: engine, bodies: engine.world.allBodies(), constraints: engine.world.allConstraints());
    }

    testWidgets('paints a busy world with every debug flag on, for every BoxFit, without throwing', (tester) async {
      final scene = busyScene();
      expect(scene.bodies.any((body) => body.isSleeping), isTrue, reason: 'test setup: something is asleep');
      expect(scene.engine.pairs.list, isNotEmpty);

      for (final fit in BoxFit.values) {
        for (final bool wireframes in [false, true]) {
          final painter = WorldPainter(
            bodies: scene.bodies,
            constraints: scene.constraints,
            worldWidth: 400,
            worldHeight: 300,
            fit: fit,
            background: const Color(0xFF14151F),
            wireframes: wireframes,
            showAngleIndicator: true,
            showVelocity: true,
            showBounds: true,
            showSleeping: true,
            showCollisions: true,
            pairs: scene.engine.pairs.list,
            highlightedBody: scene.bodies[1],
          );

          final pixels = await _paint(tester, painter, const Size(350, 420));

          expect(pixels.paintedCount, greaterThan(1000), reason: '$fit, wireframes $wireframes');
        }
      }
    });

    testWidgets('showBounds outlines each body\'s bounding box', (tester) async {
      final ball = Bodies.circle(200, 150, 40, _filled(_red));
      final plain = await _paint(tester, _painter([ball]));
      final withBounds = await _paint(
        tester,
        WorldPainter(bodies: [ball], worldWidth: 400, worldHeight: 300, showBounds: true),
      );

      // The corner of the AABB is outside the circle: only the bounds outline can put paint there.
      expect(plain.alphaAt(160, 110), 0);
      expect(withBounds.alphaAt(160, 110), greaterThan(0));
      expect(withBounds.alphaAt(240, 190), greaterThan(0));
      expect(withBounds.alphaAt(200, 110), greaterThan(0), reason: 'top edge');
      expect(withBounds.alphaAt(150, 150), 0, reason: 'outside the box');
    });

    testWidgets('showAngleIndicator draws a line from the centre along the body\'s angle', (tester) async {
      final box = Bodies.rectangle(
        200,
        150,
        100,
        100,
        BodyOptions(
          angle: math.pi / 2,
          render: BodyRenderOptions(visible: true, fillStyle: const Color(0x00000000), lineWidth: 0),
        ),
      );

      final pixels = await _paint(
        tester,
        WorldPainter(bodies: [box], worldWidth: 400, worldHeight: 300, showAngleIndicator: true),
      );

      // Angle pi/2 points straight down (+y), reaching half the box's size.
      expect(pixels.alphaAt(200, 150 + 30), greaterThan(0));
      expect(pixels.alphaAt(200, 150 - 30), 0);
      expect(pixels.alphaAt(200 + 30, 150), 0);
    });

    testWidgets('showVelocity draws a line from the centre in the direction of travel', (tester) async {
      final box = Bodies.rectangle(
        200,
        150,
        20,
        20,
        BodyOptions(
          velocity: Vector(-20, 0),
          render: BodyRenderOptions(fillStyle: const Color(0x00000000), lineWidth: 0),
        ),
      );

      final pixels = await _paint(
        tester,
        WorldPainter(bodies: [box], worldWidth: 400, worldHeight: 300, showVelocity: true),
      );

      // Twice the velocity: 40 px to the left.
      expect(pixels.alphaAt(200 - 30, 150), 255);
      expect(pixels.alphaAt(200 + 30, 150), 0);
      expect(pixels.alphaAt(200 - 50, 150), 0);
    });

    testWidgets('showCollisions marks the active contact points', (tester) async {
      final engine = Engine.create();
      final floor = Bodies.rectangle(
        200,
        290,
        400,
        20,
        BodyOptions(isStatic: true, render: BodyRenderOptions(visible: false)),
      );
      final box = Bodies.rectangle(200, 259, 40, 40, BodyOptions(render: BodyRenderOptions(visible: false)));
      engine.world.add([floor, box]);
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      final contacts = engine.pairs.list.single.activeContacts;
      expect(contacts, hasLength(2));

      final hiddenPairs = await _paint(
        tester,
        WorldPainter(bodies: engine.world.allBodies(), worldWidth: 400, worldHeight: 300, pairs: engine.pairs.list),
      );
      expect(hiddenPairs.isBlank, isTrue, reason: 'pairs are only drawn with showCollisions');

      final pixels = await _paint(
        tester,
        WorldPainter(
          bodies: engine.world.allBodies(),
          worldWidth: 400,
          worldHeight: 300,
          showCollisions: true,
          pairs: engine.pairs.list,
        ),
      );
      for (final contact in contacts) {
        expect(
          pixels.alphaAt(contact.vertex.x, contact.vertex.y),
          greaterThan(0),
          reason: 'contact at ${contact.vertex}',
        );
      }
      expect(pixels.alphaAt(200, 200), 0);
    });

    testWidgets('debug flags skip invisible bodies and cope with a body whose bounds are not finite', (tester) async {
      final hidden = Bodies.circle(100, 100, 30, BodyOptions(render: BodyRenderOptions(visible: false)));
      final broken = Bodies.rectangle(300, 100, 30, 30);
      broken.bounds.max.x = double.infinity;

      final pixels = await _paint(
        tester,
        WorldPainter(
          bodies: [hidden, broken],
          worldWidth: 400,
          worldHeight: 300,
          showBounds: true,
          showAngleIndicator: true,
          showVelocity: true,
        ),
      );

      expect(pixels.alphaAt(100, 100), 0);
      expect(pixels.alphaAt(70, 70), 0, reason: 'no bounds box for the invisible body');
      expect(pixels.alphaAt(300, 100), greaterThan(0), reason: 'the other body is still drawn');
    });
  });

  group('WorldPainter.shouldRepaint', () {
    final bodies = <Body>[Bodies.circle(0, 0, 10)];
    final constraints = <Constraint>[];

    WorldPainter painter({
      List<Body>? withBodies,
      List<Constraint>? withConstraints,
      Body? highlighted,
      bool always = false,
      BoxFit fit = BoxFit.fill,
      double worldWidth = 400,
      bool wireframes = false,
      Color? background,
    }) {
      return WorldPainter(
        bodies: withBodies ?? bodies,
        constraints: withConstraints ?? constraints,
        worldWidth: worldWidth,
        worldHeight: 300,
        highlightedBody: highlighted,
        shouldAlwaysRepaint: always,
        fit: fit,
        wireframes: wireframes,
        background: background,
      );
    }

    test('by default always repaints, because the same body list is mutated in place', () {
      final first = WorldPainter(bodies: bodies, worldWidth: 400, worldHeight: 300);
      final second = WorldPainter(bodies: bodies, worldWidth: 400, worldHeight: 300);

      expect(second.shouldAlwaysRepaint, isTrue);
      expect(second.shouldRepaint(first), isTrue);
    });

    test('with shouldAlwaysRepaint off, identical inputs do not repaint', () {
      expect(painter().shouldRepaint(painter()), isFalse);
    });

    test('with shouldAlwaysRepaint off, a different body list, constraint list or highlighted body repaints', () {
      expect(painter(withBodies: [Bodies.circle(0, 0, 10)]).shouldRepaint(painter()), isTrue);
      expect(
        painter(withConstraints: [Constraint(pointA: Vector(0, 0), pointB: Vector(1, 1))]).shouldRepaint(painter()),
        isTrue,
      );
      expect(painter(highlighted: bodies.first).shouldRepaint(painter()), isTrue);
      expect(painter(highlighted: bodies.first).shouldRepaint(painter(highlighted: bodies.first)), isFalse);
    });

    test('shouldAlwaysRepaint on the new painter is what counts', () {
      expect(painter(always: true).shouldRepaint(painter()), isTrue);
      expect(painter().shouldRepaint(painter(always: true)), isFalse);
    });

    test(
      'with shouldAlwaysRepaint off, changing how the world is drawn (fit, size, colours, flags) still repaints',
      () {
        expect(painter(fit: BoxFit.contain).shouldRepaint(painter()), isTrue, reason: 'fit');
        expect(painter(worldWidth: 800).shouldRepaint(painter()), isTrue, reason: 'world size');
        expect(painter(wireframes: true).shouldRepaint(painter()), isTrue, reason: 'wireframes');
        expect(painter(background: _blue).shouldRepaint(painter()), isTrue, reason: 'background');
      },
    );
  });

  group('WorldPaint widget', () {
    Widget host(Widget child) =>
        Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.topLeft, child: child));

    testWidgets('builds a CustomPaint whose WorldPainter carries its settings', (tester) async {
      final bodies = [Bodies.circle(100, 100, 20)];
      final constraints = [Constraint(pointA: Vector(0, 0), bodyB: bodies.first)];

      await tester.pumpWidget(
        host(
          WorldPaint(
            bodies: bodies,
            constraints: constraints,
            worldWidth: 800,
            worldHeight: 600,
            fit: BoxFit.contain,
            wireframes: true,
            showBounds: true,
            background: _blue,
            highlightedBody: bodies.first,
            size: const Size(400, 300),
          ),
        ),
      );

      final CustomPaint paint = tester.widget(
        find.descendant(of: find.byType(WorldPaint), matching: find.byType(CustomPaint)),
      );
      final painter = paint.painter! as WorldPainter;
      expect(painter.bodies, same(bodies));
      expect(painter.constraints, same(constraints));
      expect(painter.worldWidth, 800);
      expect(painter.worldHeight, 600);
      expect(painter.fit, BoxFit.contain);
      expect(painter.wireframes, isTrue);
      expect(painter.showBounds, isTrue);
      expect(painter.showVelocity, isFalse);
      expect(painter.background, _blue);
      expect(painter.highlightedBody, same(bodies.first));
      expect(tester.getSize(find.byType(WorldPaint)), const Size(400, 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a size it fills its parent, and shows its child', (tester) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 320,
            height: 240,
            child: WorldPaint(
              bodies: const [],
              worldWidth: 800,
              worldHeight: 600,
              child: const SizedBox.expand(child: Text('paused')),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(CustomPaint).first), const Size(320, 240));
      expect(find.text('paused'), findsOneWidget);
    });

    testWidgets('really paints the bodies on screen', (tester) async {
      final ball = Bodies.circle(400, 300, 100, _filled(_red));

      await tester.pumpWidget(
        host(
          RepaintBoundary(
            child: WorldPaint(
              bodies: [ball],
              worldWidth: 800,
              worldHeight: 600,
              fit: BoxFit.contain,
              size: const Size(400, 400),
            ),
          ),
        ),
      );

      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      final pixels = await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        final result = _Pixels(data!, image.width, image.height);
        image.dispose();
        return result;
      });

      // contain: scale 0.5, so the ball is at (200, 200) with a radius of 50 px.
      expect(pixels!.at(200, 200), [255, 0, 0, 255]);
      expect(pixels.at(200 + 46, 200), [255, 0, 0, 255]);
      expect(pixels.alphaAt(200 + 54, 200), 0);
      expect(pixels.alphaAt(200, 20), 0);
    });
  });
}
