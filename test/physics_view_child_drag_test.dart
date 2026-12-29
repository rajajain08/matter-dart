import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  /// Builds a 400x400 view of a 400x400 world (so world == local coordinates)
  /// with one body at the centre, covered by [child].
  Future<Body> pumpView(WidgetTester tester, Widget child, {VoidCallback? onPressed}) async {
    final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
    final body = Bodies.rectangle(200, 200, 120, 40, BodyOptions(frictionAir: 0.05));
    engine.world.add(body);

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 400,
              renderBodies: false,
              children: [BodyWidget(body: body, child: SizedBox(width: 120, height: 40, child: child))],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    return body;
  }

  Future<void> dragBy(WidgetTester tester, Offset from, Offset delta) async {
    final gesture = await tester.startGesture(from);
    for (int i = 1; i <= 20; i++) {
      await gesture.moveTo(from + delta * (i / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('a body covered by a plain widget can be dragged', (tester) async {
    final body = await pumpView(tester, const ColoredBox(color: Colors.blue));
    final Offset start = tester.getCenter(find.byType(PhysicsView));

    await dragBy(tester, start, const Offset(0, -120));

    expect(body.position.y, lessThan(120), reason: 'the body should have followed the pointer up');
  });

  testWidgets('a body covered by a button can still be dragged, and the button still taps', (tester) async {
    int taps = 0;
    final body = await pumpView(tester, FilledButton(onPressed: () => taps++, child: const Text('Tag')));
    final Offset start = tester.getCenter(find.byType(PhysicsView));

    await dragBy(tester, start, const Offset(0, -120));
    expect(body.position.y, lessThan(120), reason: 'dragging should win over the button once the pointer moves');
    expect(taps, 0, reason: 'a drag is not a tap');

    // Let the body come to rest, then tap it where it is now.
    for (int i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.tap(find.text('Tag'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(taps, 1);
  });
}
