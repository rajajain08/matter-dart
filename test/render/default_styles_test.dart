import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Color _red = Color(0xFFFF0000), _green = Color(0xFF00FF00), _blue = Color(0xFF0000FF);

/// Paints [painter] on a transparent 400 x 300 canvas and returns a function that reads a pixel as `[r, g, b, a]`.
Future<List<int> Function(int x, int y)> _paint(WidgetTester tester, CustomPainter painter) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), const Size(400, 300));
  final ui.Picture picture = recorder.endRecording();
  final ByteData? bytes = await tester.runAsync(() async {
    final ui.Image image = await picture.toImage(400, 300);
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    return data!;
  });
  picture.dispose();
  return (int x, int y) => [for (int i = 0; i < 4; i++) bytes!.getUint8((y * 400 + x) * 4 + i)];
}

List<int> _rgba(Color color) => [
  (color.r * 255).round(),
  (color.g * 255).round(),
  (color.b * 255).round(),
  (color.a * 255).round(),
];

WorldPainter _painter(List<Body> bodies, {Color? fill, Color? stroke, double? width}) {
  return WorldPainter(
    bodies: bodies,
    worldWidth: 400,
    worldHeight: 300,
    defaultFillStyle: fill,
    defaultStrokeStyle: stroke,
    strokeWidth: width,
  );
}

void main() {
  // Body.create gives every body that was made without colours a fill from a palette, a stroke colour and a line
  // width, so that `body.render` is always complete. The painter's defaultFillStyle, defaultStrokeStyle and
  // strokeWidth are for exactly those bodies: `Body.defaultRender` tells it which values were filled in.
  group('the default look of bodies', () {
    testWidgets('without painter defaults a body is drawn in the palette colour it was given', (tester) async {
      final Body box = Bodies.rectangle(200, 150, 100, 100);
      final Body wall = Bodies.rectangle(50, 150, 40, 100, BodyOptions(isStatic: true));

      final pixel = await _paint(tester, _painter([box, wall]));

      expect(pixel(200, 150), _rgba(box.render.fillStyle!));
      expect(pixel(50, 150), _rgba(wall.render.fillStyle!));
      expect(pixel(147, 150)[3], 0, reason: 'a dynamic body has no outline by default');
    });

    testWidgets('defaultFillStyle colours the bodies that were made without a fill colour', (tester) async {
      final Body plain = Bodies.rectangle(100, 150, 80, 80);
      final Body own = Bodies.rectangle(300, 150, 80, 80, BodyOptions(render: BodyRenderOptions(fillStyle: _blue)));

      final pixel = await _paint(tester, _painter([plain, own], fill: _red));

      expect(pixel(100, 150), [255, 0, 0, 255]);
      expect(pixel(300, 150), [0, 0, 255, 255], reason: 'a body with a colour of its own keeps it');
    });

    testWidgets('a colour set on body.render later counts as the body\'s own', (tester) async {
      final Body box = Bodies.rectangle(200, 150, 100, 100);
      box.render.fillStyle = _green;

      final pixel = await _paint(tester, _painter([box], fill: _red));

      expect(pixel(200, 150), [0, 255, 0, 255]);
    });

    testWidgets('strokeWidth and defaultStrokeStyle outline the bodies that were made without an outline', (
      tester,
    ) async {
      final Body plain = Bodies.rectangle(100, 150, 80, 80);
      final Body none = Bodies.rectangle(300, 150, 80, 80, BodyOptions(render: BodyRenderOptions(lineWidth: 0)));

      final pixel = await _paint(tester, _painter([plain, none], stroke: _green, width: 10));

      // The left edge of the first box is at x = 60: a 10 wide stroke covers x = 55..65.
      expect(pixel(57, 150), [0, 255, 0, 255]);
      // The second box asked for no outline (its left edge is at x = 260).
      expect(pixel(257, 150)[3], 0, reason: 'a line width of 0 given to the body is the body\'s own');
    });

    testWidgets('the pieces of a concave body follow the defaults as one', (tester) async {
      final Body ell = Bodies.fromVertices(200, 150, [
        Vector(0, 0), Vector(40, 0), Vector(40, 80), Vector(120, 80), Vector(120, 120), Vector(0, 120), //
      ]);

      final pixel = await _paint(tester, _painter([ell], fill: _red));

      expect(pixel((ell.bounds.min.x + 20).round(), (ell.bounds.min.y + 30).round()), [255, 0, 0, 255]);
      expect(pixel((ell.bounds.min.x + 90).round(), (ell.bounds.max.y - 20).round()), [255, 0, 0, 255]);
    });

    testWidgets('a body whose colour was removed by hand falls back on the painter\'s, or on grey', (tester) async {
      final Body box = Bodies.rectangle(200, 150, 100, 100);
      box.render.fillStyle = null;

      expect((await _paint(tester, _painter([box], fill: _red)))(200, 150), [255, 0, 0, 255]);
      expect((await _paint(tester, _painter([box])))(200, 150), [0x88, 0x88, 0x88, 255]);
    });

    test('Body.defaultRender lists what was filled in, and nothing that was given', () {
      final Body plain = Bodies.circle(0, 0, 10);
      expect(plain.defaultRender!.fillStyle, plain.render.fillStyle);
      expect(plain.defaultRender!.strokeStyle, plain.render.strokeStyle);
      expect(plain.defaultRender!.lineWidth, 0);

      final Body own = Bodies.circle(0, 0, 10, BodyOptions(render: BodyRenderOptions(fillStyle: _blue, lineWidth: 2)));
      expect(own.defaultRender!.fillStyle, isNull);
      expect(own.defaultRender!.lineWidth, isNull);
      expect(own.defaultRender!.strokeStyle, own.render.strokeStyle);
    });

    testWidgets('PhysicsView passes its defaultFillStyle on', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      engine.world.add(Bodies.rectangle(200, 150, 200, 200));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, defaultFillStyle: _red),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(PhysicsView), matching: find.byType(RepaintBoundary)).first,
      );
      final ByteData? bytes = await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        image.dispose();
        return data!;
      });
      final int offset = (150 * 400 + 200) * 4;
      expect([for (int i = 0; i < 4; i++) bytes!.getUint8(offset + i)], [255, 0, 0, 255]);
    });
  });
}
