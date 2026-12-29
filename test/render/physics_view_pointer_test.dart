import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

Widget _host(Widget child, {double width = 400, double height = 300}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(alignment: Alignment.topLeft, child: SizedBox(width: width, height: height, child: child)),
  );
}

String _kind(PointerEvent event) => switch (event) {
  PointerDownEvent() => 'down',
  PointerMoveEvent() => 'move',
  PointerHoverEvent() => 'hover',
  PointerUpEvent() => 'up',
  PointerCancelEvent() => 'cancel',
  _ => 'other',
};

void main() {
  group('PhysicsView.onPointerEvent', () {
    testWidgets('reports down, move, up and hover with the pointer position in world units', (tester) async {
      final engine = Engine.create();
      final log = <String>[];

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 800, // shown at half size
            worldHeight: 600,
            // Fixed to one decimal: a whole double prints as "200.0" natively and as "200" in a browser.
            onPointerEvent:
                (event, position) =>
                    log.add('${_kind(event)} ${position.x.toStringAsFixed(1)} ${position.y.toStringAsFixed(1)}'),
          ),
        ),
      );

      final gesture = await tester.startGesture(const Offset(100, 50));
      await gesture.moveTo(const Offset(200, 150));
      await gesture.up();
      expect(log, ['down 200.0 100.0', 'move 400.0 300.0', 'up 400.0 300.0']);

      log.clear();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(const Offset(50, 100));
      expect(log.last, 'hover 100.0 200.0');
      await mouse.removePointer();
    });

    testWidgets('the position follows the fit, the scrolled world and the size of the widget', (tester) async {
      final engine = Engine.create();
      Vector? at;
      Widget view({required BoxFit fit, double left = 0, double top = 0, double width = 400, double height = 400}) {
        return _host(
          PhysicsView(
            engine: engine,
            worldWidth: 800,
            worldHeight: 600,
            worldLeft: left,
            worldTop: top,
            fit: fit,
            onPointerEvent: (event, position) => at = position,
          ),
          width: width,
          height: height,
        );
      }

      Future<void> expectAt(Widget widget, Offset local, double x, double y) async {
        await tester.pumpWidget(widget);
        final gesture = await tester.startGesture(local);
        await gesture.up();
        expect(at!.x, closeTo(x, 1e-9), reason: '$local');
        expect(at!.y, closeTo(y, 1e-9), reason: '$local');
      }

      // contain: scale 0.5, letterboxed 50 px at the top.
      await expectAt(view(fit: BoxFit.contain), const Offset(100, 150), 200, 200);
      // fill: 0.5 across, 2/3 down.
      await expectAt(view(fit: BoxFit.fill), const Offset(100, 200), 200, 300);
      // cover: scale 2/3, cropped 66.67 px left and right.
      await expectAt(view(fit: BoxFit.cover), const Offset(200, 200), 400, 300);
      // A scrolled world.
      await expectAt(view(fit: BoxFit.contain, left: 1000, top: -200), const Offset(100, 150), 1200, 0);
      // Another widget size: 200 x 150 is a quarter scale.
      await expectAt(view(fit: BoxFit.contain, width: 200, height: 150), const Offset(100, 75), 400, 300);
    });

    testWidgets('it only listens: dragging and taps go on as before', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body box = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(box);
      int events = 0, taps = 0;

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            onPointerEvent: (event, position) => events++,
            onTapWorld: (position) => taps++,
          ),
        ),
      );
      await tester.pump(_frame);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      await gesture.moveTo(const Offset(250, 100));
      await _frames(tester, 90);
      await gesture.up();
      await tester.pump(_frame);
      expect(box.position.x, closeTo(250, 1), reason: 'the built-in drag still works');

      await tester.tapAt(const Offset(350, 250));
      await tester.pump(_frame);
      expect(taps, 1);
      expect(events, greaterThanOrEqualTo(5));
    });

    testWidgets('it does not keep a scroll view around the view from scrolling', (tester) async {
      final engine = Engine.create();
      final controller = ScrollController();
      int events = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: controller,
            children: [
              SizedBox(
                height: 300,
                child: PhysicsView(
                  engine: engine,
                  worldWidth: 800,
                  worldHeight: 300,
                  onPointerEvent: (event, position) => events++,
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      );
      await tester.drag(find.byType(PhysicsView), const Offset(0, -120));
      await _frames(tester, 5);

      expect(controller.offset, greaterThan(50));
      expect(events, greaterThan(0));
    });

    testWidgets('a paddle that follows the pointer (the documented use)', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body paddle = Bodies.rectangle(200, 280, 80, 16, BodyOptions(isStatic: true));
      engine.world.add(paddle);
      double pointerX = 200;

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            enableDrag: false,
            onPointerEvent: (event, position) => pointerX = position.x,
            onBeforeUpdate: (delta) => paddle.setPosition(Vector(pointerX, paddle.position.y), true),
          ),
        ),
      );
      await tester.pump(_frame);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(200, 100));
      await mouse.moveTo(const Offset(320, 40));
      await _frames(tester, 3);

      expect(paddle.position.x, closeTo(320, 1e-9));
      await mouse.removePointer();
    });
  });

  group('PhysicsView.canDrag', () {
    testWidgets('only the bodies it allows can be grabbed; a body underneath one it refuses can', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body piece = Bodies.rectangle(100, 100, 60, 60, BodyOptions(label: 'piece'));
      final Body cover = Bodies.rectangle(100, 100, 40, 40, BodyOptions(label: 'cover', isSensor: true));
      final Body fixed = Bodies.rectangle(300, 100, 60, 60, BodyOptions(label: 'fixed'));
      engine.world.add([piece, cover, fixed]);
      final started = <Body>[];

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            canDrag: (body) => body.label == 'piece',
            onDragStart: started.add,
          ),
        ),
      );
      await tester.pump(_frame);

      // The fixed body is left alone.
      final first = await tester.startGesture(const Offset(300, 100));
      await tester.pump(_frame);
      expect(engine.world.allConstraints(), isEmpty);
      await first.moveTo(const Offset(300, 200));
      await _frames(tester, 30);
      await first.up();
      expect(fixed.position.y, 100);

      // The piece is grabbed through the cover that lies on top of it.
      final second = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      await second.moveTo(const Offset(100, 220));
      await _frames(tester, 90);
      await second.up();
      await tester.pump(_frame);

      expect(started, [piece]);
      expect(piece.position.y, closeTo(220, 1));
      expect(cover.position.y, 100);
    });

    test('MouseConstraint.canDrag does the same without a view', () {
      final engine = Engine.create();
      final Body a = Bodies.rectangle(100, 100, 40, 40, BodyOptions(label: 'a'));
      final Body b = Bodies.rectangle(100, 100, 40, 40, BodyOptions(label: 'b'));
      engine.world.add([a, b]);

      final mouse = MouseConstraint(engine.world, canDrag: (body) => body.label == 'a');
      expect(mouse.bodyAt(Vector(100, 100)), same(a), reason: 'b lies on top but may not be grabbed');
      expect(mouse.startDrag(Vector(100, 100)), isTrue);
      expect(mouse.body, same(a));
      mouse.endDrag();

      mouse.canDrag = (body) => false;
      expect(mouse.startDrag(Vector(100, 100)), isFalse);
      mouse.canDrag = null;
      expect(mouse.bodyAt(Vector(100, 100)), same(b));
    });
  });

  group('PhysicsView.onDoubleTapBody', () {
    testWidgets('reports the body tapped twice, with the position in world units', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body box = Bodies.rectangle(200, 200, 80, 80);
      engine.world.add(box);
      final doubles = <String>[];
      int singles = 0;

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 800,
            worldHeight: 600,
            onTapBody: (body, position) => singles++,
            onDoubleTapBody:
                (body, position) => doubles.add(
                  '${identical(body, box)} ${position.x.toStringAsFixed(1)} ${position.y.toStringAsFixed(1)}',
                ),
          ),
        ),
      );
      await tester.pump(_frame);

      await tester.tapAt(const Offset(100, 100));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(100, 100));
      await tester.pump(kDoubleTapTimeout);

      expect(doubles, ['true 200.0 200.0']);
      expect(singles, 0, reason: 'the two taps were one double tap');
      expect(box.position.x, closeTo(200, 1e-9), reason: 'tapping does not move the body');
      expect(engine.world.allConstraints(), isEmpty);

      // A double tap beside the body reports nothing; a single tap still arrives, a moment later.
      await tester.tapAt(const Offset(350, 250));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(350, 250));
      await tester.pump(kDoubleTapTimeout);
      expect(doubles, hasLength(1));

      await tester.tapAt(const Offset(100, 100));
      expect(singles, 0);
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 10));
      expect(singles, 1);
    });

    testWidgets('without it a single tap is reported at once', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      engine.world.add(Bodies.rectangle(100, 100, 80, 80));
      int singles = 0;

      await tester.pumpWidget(
        _host(PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, onTapBody: (body, position) => singles++)),
      );
      await tester.tapAt(const Offset(100, 100));

      expect(singles, 1, reason: 'no waiting for a second tap that nobody asked about');
    });
  });
}
