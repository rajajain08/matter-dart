import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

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

void main() {
  const Color blue = Color(0xFF0000FF), red = Color(0xFFFF0000);
  List<Vector> ell() => [
    Vector(0, 0), Vector(40, 0), Vector(40, 80), Vector(120, 80), Vector(120, 120), Vector(0, 120), //
  ];

  // A concave body is drawn as its convex pieces. They share the body's render options, so that the look of the
  // body can be changed after it was made, like that of any other body. (Matter.js gives each piece a copy.)
  group('the look of a body made from a concave outline', () {
    testWidgets('changing render.fillStyle later recolours the whole body', (tester) async {
      final Body body = Bodies.fromVertices(200, 150, ell(), BodyOptions(render: BodyRenderOptions(fillStyle: blue)));
      body.render.fillStyle = red;

      final pixel = await _paint(tester, WorldPainter(bodies: [body], worldWidth: 400, worldHeight: 300));

      // A point in the upright of the L and one in its foot.
      expect(pixel((body.bounds.min.x + 20).round(), (body.bounds.min.y + 30).round()), [255, 0, 0, 255]);
      expect(pixel((body.bounds.min.x + 90).round(), (body.bounds.max.y - 20).round()), [255, 0, 0, 255]);
    });

    testWidgets('render.opacity and render.lineWidth set later apply too', (tester) async {
      final Body body = Bodies.fromVertices(200, 150, ell(), BodyOptions(render: BodyRenderOptions(fillStyle: blue)));
      body.render.opacity = 0;
      final int x = (body.bounds.min.x + 90).round(), y = (body.bounds.max.y - 20).round();
      expect((await _paint(tester, WorldPainter(bodies: [body], worldWidth: 400, worldHeight: 300)))(x, y)[3], 0);

      body.render
        ..opacity = 1
        ..strokeStyle = red
        ..lineWidth = 8;
      final pixel = await _paint(tester, WorldPainter(bodies: [body], worldWidth: 400, worldHeight: 300));
      expect(pixel(x, y), [0, 0, 255, 255]);
      expect(pixel((body.bounds.min.x + 1).round(), (body.bounds.min.y + 60).round()), [255, 0, 0, 255]);
    });

    test('the pieces share the render options of the body; bodies do not share them with each other', () {
      final Body one = Bodies.fromVertices(0, 0, ell());
      final Body two = Bodies.fromVertices(0, 0, ell());
      for (final Body piece in one.parts) {
        expect(piece.render, same(one.render));
      }
      expect(two.render, isNot(same(one.render)));
    });

    test('bodies made from paths behave the same', () {
      final Body star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(0, 0, 80, 80));
      expect(star.parts.length, greaterThan(1));
      star.render.fillStyle = red;
      for (final Body piece in star.parts) {
        expect(piece.render.fillStyle, red);
      }
    });
  });
}
