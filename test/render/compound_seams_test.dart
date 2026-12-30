import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Color _fill = Color(0xFFFFFFFF);
const Color _background = Color(0xFF000000);

/// Paints [body] in a 330 x 330 view of a 220 x 220 world (so every internal edge falls between pixels) and returns
/// the darkest red value found well inside the body, with the pixel it was found at.
Future<({int darkest, int samples, String where})> _darkestInteriorPixel(WidgetTester tester, Body body) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          child: WorldPaint(
            bodies: [body],
            worldWidth: 220,
            worldHeight: 220,
            size: const Size(330, 330),
            background: _background,
            strokeWidth: 0,
          ),
        ),
      ),
    ),
  );

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  final image = await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage();
    final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final int width = image.width, height = image.height;
    image.dispose();
    return (bytes: bytes!, width: width, height: height);
  });

  const double scale = 330 / 220;
  bool inside(double px, double py) => Query.point([body], Vector(px / scale, py / scale)).isNotEmpty;

  int darkest = 255;
  int samples = 0;
  String where = '';
  for (int y = 2; y < image!.height - 2; y++) {
    for (int x = 2; x < image.width - 2; x++) {
      // Only pixels whose whole neighbourhood is inside the outline: the anti-aliased rim does not count.
      final double cx = x + 0.5, cy = y + 0.5;
      if (!inside(cx - 2, cy - 2) || !inside(cx + 2, cy - 2) || !inside(cx - 2, cy + 2) || !inside(cx + 2, cy + 2)) {
        continue;
      }
      samples++;
      final int red = image.bytes.getUint8((y * image.width + x) * 4);
      if (red < darkest) {
        darkest = red;
        where = '($x, $y)';
      }
    }
  }
  return (darkest: darkest, samples: samples, where: where);
}

void main() {
  group('WorldPainter and bodies made of several parts', () {
    testWidgets('a decomposed concave body is filled without hairlines along its internal edges', (tester) async {
      // A C shape, cut into convex pieces by Bodies.fromVertices.
      final body = Bodies.fromVertices(
        110,
        110,
        Vertices.fromPath('0 0 62 0 62 20 22 20 22 52 62 52 62 72 0 72'),
        BodyOptions(render: BodyRenderOptions(fillStyle: _fill, lineWidth: 0)),
        true,
      );
      expect(body.parts.length, greaterThan(2), reason: 'test setup: the shape was decomposed');
      body.setAngle(0.3); // no edge lines up with the pixel grid

      final result = await _darkestInteriorPixel(tester, body);

      expect(result.samples, greaterThan(1000), reason: 'test setup: the body covers a good many pixels');
      expect(result.darkest, 255, reason: 'a pixel inside the body at ${result.where} shows the background');
    });

    testWidgets('the same holds without internal-edge flags', (tester) async {
      final body = Bodies.fromVertices(
        110,
        110,
        Vertices.fromPath('0 0 62 0 62 20 22 20 22 52 62 52 62 72 0 72'),
        BodyOptions(render: BodyRenderOptions(fillStyle: _fill, lineWidth: 0)),
      );
      body.setAngle(0.3);

      final result = await _darkestInteriorPixel(tester, body);

      expect(result.darkest, 255, reason: 'a pixel inside the body at ${result.where} shows the background');
    });

    testWidgets('parts with different colours are still drawn in their own colour, in order', (tester) async {
      const Color red = Color(0xFFFF0000);
      const Color blue = Color(0xFF0000FF);
      final left = Bodies.rectangle(
        80,
        110,
        60,
        60,
        BodyOptions(render: BodyRenderOptions(fillStyle: red, lineWidth: 0)),
      );
      final right = Bodies.rectangle(
        140,
        110,
        60,
        60,
        BodyOptions(render: BodyRenderOptions(fillStyle: blue, lineWidth: 0)),
      );
      final body = Body.create(BodyOptions(parts: [left, right]));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              child: WorldPaint(
                bodies: [body],
                worldWidth: 220,
                worldHeight: 220,
                size: const Size(220, 220),
                background: _background,
                strokeWidth: 0,
              ),
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      final pixels = await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final int width = image.width;
        image.dispose();
        return (bytes: bytes!, width: width);
      });
      List<int> pixel(int x, int y) {
        final int offset = (y * pixels!.width + x) * 4;
        return [for (int i = 0; i < 3; i++) pixels.bytes.getUint8(offset + i)];
      }

      expect(pixel(70, 110), [255, 0, 0]);
      expect(pixel(150, 110), [0, 0, 255]);
      expect(pixel(20, 20), [0, 0, 0]);
    });
  });
}
