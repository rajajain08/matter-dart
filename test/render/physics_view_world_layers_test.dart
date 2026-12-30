import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Color _red = Color(0xFFFF0000), _green = Color(0xFF00FF00), _blue = Color(0xFF0000FF);
const Color _yellow = Color(0xFFFFFF00), _grey = Color(0xFF202020);

/// The pixels of the view's painted layer, as a function from a position in the view to `[r, g, b, a]`.
Future<List<int> Function(double x, double y)> _pixels(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.descendant(of: find.byType(PhysicsView), matching: find.byType(RepaintBoundary)).first,
  );
  int width = 0;
  final ByteData bytes =
      (await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        width = image.width;
        final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        image.dispose();
        return data!;
      }))!;
  return (double x, double y) {
    final int offset = (y.floor() * width + x.floor()) * 4;
    return [for (int i = 0; i < 4; i++) bytes.getUint8(offset + i)];
  };
}

Widget _host(Widget view) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(alignment: Alignment.topLeft, child: SizedBox(width: 400, height: 300, child: view)),
  );
}

void main() {
  group('PhysicsView.paintBackground and paintForeground', () {
    late Engine engine;
    late Body box;

    setUp(() {
      engine = Engine.create()..gravity.y = 0;
      // A red 80 x 80 box far from the origin.
      box = Bodies.rectangle(1000, 500, 80, 80, BodyOptions(render: BodyRenderOptions(fillStyle: _red, lineWidth: 0)));
      engine.world.add(box);
    });

    testWidgets('draw in world units, under and over the bodies, wherever the camera is', (tester) async {
      final camera = PhysicsCamera(position: Vector(1040, 520), zoom: 2);
      addTearDown(camera.dispose);
      final List<Rect> seen = <Rect>[];

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            camera: camera,
            background: _grey,
            paintBackground: (canvas, visibleWorld) {
              seen.add(visibleWorld);
              // A green slab that the box half covers, and a yellow square clear of it.
              canvas.drawRect(const Rect.fromLTWH(940, 480, 100, 40), Paint()..color = _green);
              canvas.drawRect(const Rect.fromLTWH(1080, 560, 20, 20), Paint()..color = _yellow);
            },
            paintForeground: (canvas, visibleWorld) {
              // A blue square on the middle of the box.
              canvas.drawRect(
                Rect.fromCenter(center: const Offset(1000, 500), width: 20, height: 20),
                Paint()..color = _blue,
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final pixel = await _pixels(tester);
      List<int> at(double worldX, double worldY) {
        final Offset local = camera.worldToScreen(Vector(worldX, worldY));
        return pixel(local.dx, local.dy);
      }

      expect(seen.last, const Rect.fromLTWH(940, 445, 200, 150), reason: 'the part of the world on show');
      expect(at(1000, 500), [0, 0, 255, 255], reason: 'the foreground is over the box');
      expect(at(1025, 500), [255, 0, 0, 255], reason: 'the box is over the background');
      expect(at(950, 500), [0, 255, 0, 255], reason: 'the background shows where no body is');
      expect(at(1090, 570), [255, 255, 0, 255]);
      expect(at(1100, 460), [0x20, 0x20, 0x20, 255], reason: 'and the background colour lies beneath it all');

      // The camera moves: everything moves with it, without the view being rebuilt.
      final int calls = seen.length;
      camera.lookAt(Vector(1000, 500));
      camera.zoom = 1;
      await tester.pump(const Duration(milliseconds: 16));
      final moved = await _pixels(tester);
      expect(seen.length, greaterThan(calls));
      expect(seen.last, const Rect.fromLTWH(800, 350, 400, 300));
      expect(moved(200, 150), [0, 0, 255, 255], reason: 'the box, with the foreground on it, is in the middle now');
      expect(moved(225, 150), [255, 0, 0, 255]);
      expect(moved(150, 150), [0, 255, 0, 255]);
      expect(moved(290, 220), [255, 255, 0, 255]);
    });

    testWidgets('without a camera they follow worldLeft / worldTop, the fit and the letterbox', (tester) async {
      Rect? visible;
      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 200, // a 200 x 100 window on the world, shown at twice the size with bars above and below
            worldHeight: 100,
            worldLeft: 900,
            worldTop: 450,
            paintBackground: (canvas, visibleWorld) {
              visible = visibleWorld;
              canvas.drawRect(visibleWorld, Paint()..color = _green);
            },
            paintForeground: (canvas, visibleWorld) {
              canvas.drawCircle(const Offset(1000, 500), 10, Paint()..color = _blue);
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final pixel = await _pixels(tester);

      expect(visible, const Rect.fromLTWH(900, 425, 200, 150), reason: 'the letterbox above and below is included');
      expect(pixel(200, 150), [0, 0, 255, 255]);
      expect(pixel(250, 150), [255, 0, 0, 255]);
      expect(pixel(20, 20), [0, 255, 0, 255], reason: 'a background over visibleWorld fills the whole widget');
      expect(pixel(380, 290), [0, 255, 0, 255]);
    });

    testWidgets('they repaint with the simulation', (tester) async {
      box.setVelocity(Vector(2, 0));
      final List<double> drawnAt = <double>[];
      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            worldLeft: 800,
            worldTop: 350,
            paintForeground: (canvas, visibleWorld) => drawnAt.add(box.position.x),
          ),
        ),
      );
      for (int i = 0; i < 11; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(
        drawnAt.toSet().length,
        greaterThanOrEqualTo(10),
        reason: 'called on every frame, with the body further on',
      );
    });

    testWidgets('with a painterBuilder they are drawn around the custom painter', (tester) async {
      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            worldLeft: 800,
            worldTop: 350,
            painterBuilder: (engine, repaint) => _Band(repaint),
            paintBackground: (canvas, visibleWorld) => canvas.drawRect(visibleWorld, Paint()..color = _green),
            paintForeground: (canvas, visibleWorld) {
              canvas.drawRect(const Rect.fromLTWH(990, 350, 20, 300), Paint()..color = _blue);
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final pixel = await _pixels(tester);

      expect(pixel(50, 50), [0, 255, 0, 255], reason: 'background');
      expect(pixel(50, 150), [255, 255, 0, 255], reason: 'the custom painter\'s band is over the background');
      expect(pixel(200, 150), [0, 0, 255, 255], reason: 'and the foreground is over the band');
    });

    testWidgets('alone, without bodies drawn, they still paint', (tester) async {
      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            renderBodies: false,
            paintForeground:
                (canvas, visibleWorld) => canvas.drawRect(const Rect.fromLTWH(0, 0, 50, 50), Paint()..color = _blue),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final pixel = await _pixels(tester);

      expect(pixel(25, 25), [0, 0, 255, 255]);
      expect(pixel(100, 100)[3], 0);
    });
  });
}

/// Paints a yellow band across the middle of the view, in the view's own pixels.
class _Band extends CustomPainter {
  _Band(Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, size.height / 2 - 20, size.width, 40), Paint()..color = _yellow);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
