import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

void main() {
  group('PhysicsView inside a scroll view', () {
    late Engine engine;
    late Body box;
    late ScrollController controller;
    late List<Body> started;

    Widget page() {
      return MaterialApp(
        home: ListView(
          controller: controller,
          children: [
            SizedBox(
              height: 300,
              child: PhysicsView(engine: engine, worldWidth: 800, worldHeight: 300, onDragStart: started.add),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      );
    }

    setUp(() {
      engine = Engine.create();
      engine.gravity.y = 0;
      box = Bodies.rectangle(100, 150, 40, 40);
      engine.world.add(box);
      controller = ScrollController();
      started = <Body>[];
    });

    // The scroll view would claim a vertical drag after 18 px. A press that has grabbed a body claims it first.
    testWidgets('a drag that starts on a body moves the body, along the scroll direction too', (tester) async {
      await tester.pumpWidget(page());
      await tester.pump(_frame);

      final gesture = await tester.startGesture(const Offset(100, 150));
      await tester.pump(_frame);
      for (int i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -10)); // upwards: the direction that would scroll the list
        await tester.pump(_frame);
      }
      await _frames(tester, 60);

      expect(started, [box]);
      expect(box.position.y, closeTo(50, 2), reason: 'the box follows the finger');
      expect(controller.offset, 0, reason: 'the page stays where it is');
      await gesture.up();
      await tester.pump(_frame);
    });

    testWidgets('a drag that starts beside the bodies scrolls the page', (tester) async {
      await tester.pumpWidget(page());
      await tester.pump(_frame);

      final gesture = await tester.startGesture(const Offset(400, 150)); // empty space in the view
      await tester.pump(_frame);
      for (int i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -10));
        await tester.pump(_frame);
      }
      await gesture.up();
      await _frames(tester, 5);

      expect(controller.offset, greaterThan(50));
      expect(started, isEmpty);
      expect(box.position.y, 150);
      expect(engine.world.allConstraints(), isEmpty);
    });

    testWidgets('a tap on a body is still a tap, and holds the body only while the finger is down', (tester) async {
      int taps = 0;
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
                  onTapBody: (body, position) => taps++,
                  onDragStart: started.add,
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      );
      await tester.pump(_frame);

      await tester.tapAt(const Offset(100, 150));
      await _frames(tester, 3);

      expect(taps, 1);
      expect(started, isEmpty);
      expect(engine.world.allConstraints(), isEmpty);
    });
  });

  // On a trackpad a two-finger scroll arrives as a pan / zoom gesture, which a pan recognizer takes for a drag.
  testWidgets('scrolling with two fingers on a trackpad over a body does not grab it', (tester) async {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final Body box = Bodies.rectangle(100, 100, 40, 40);
    engine.world.add(box);
    final started = <Body>[];

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, onDragStart: started.add),
          ),
        ),
      ),
    );
    await tester.pump(_frame);

    final trackpad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await trackpad.panZoomStart(const Offset(100, 100));
    await tester.pump(_frame);
    await trackpad.panZoomUpdate(const Offset(100, 100), pan: const Offset(0, 120));
    await _frames(tester, 60);
    await trackpad.panZoomEnd();
    await tester.pump(_frame);

    expect(started, isEmpty);
    expect(box.position.y, closeTo(100, 1e-9));
    expect(engine.world.allConstraints(), isEmpty);

    // A mouse drag over the same body still works.
    final mouse = await tester.startGesture(const Offset(100, 100), kind: PointerDeviceKind.mouse);
    await tester.pump(_frame);
    await mouse.moveTo(const Offset(100, 200));
    await _frames(tester, 60);
    expect(box.position.y, closeTo(200, 1));
    await mouse.up();
    await tester.pump(_frame);
  });
}
