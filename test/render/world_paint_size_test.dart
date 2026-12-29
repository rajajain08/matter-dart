import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('WorldPaint without a size', () {
    final List<Body> bodies = [Bodies.rectangle(100, 100, 40, 40)];

    testWidgets('fills the body of a Scaffold instead of collapsing to nothing', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: WorldPaint(bodies: bodies, worldWidth: 1600, worldHeight: 1200))),
      );

      expect(tester.getSize(find.byType(WorldPaint)), const Size(800, 600));
    });

    testWidgets('fills a Center and a Stack as well', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: WorldPaint(bodies: bodies, worldWidth: 400, worldHeight: 300)),
        ),
      );
      expect(tester.getSize(find.byType(WorldPaint)), const Size(800, 600));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(children: [WorldPaint(bodies: bodies, worldWidth: 400, worldHeight: 300)]),
        ),
      );
      expect(tester.getSize(find.byType(WorldPaint)), const Size(800, 600));
    });

    testWidgets('a GestureDetector around it can be hit (the cookbook recipe for custom gestures)', (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GestureDetector(
              onTap: () => taps++,
              child: WorldPaint(bodies: bodies, worldWidth: 800, worldHeight: 600),
            ),
          ),
        ),
      );

      await tester.tapAt(const Offset(400, 300));
      expect(taps, 1);
    });

    testWidgets('uses the world size in a direction its parent leaves unbounded', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ListView(children: [WorldPaint(bodies: bodies, worldWidth: 400, worldHeight: 300)]),
        ),
      );

      expect(tester.getSize(find.byType(WorldPaint)), const Size(800, 300));
    });

    testWidgets('an explicit size and a child keep deciding the size as before', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: WorldPaint(bodies: bodies, worldWidth: 400, worldHeight: 300, size: const Size(200, 150)),
          ),
        ),
      );
      expect(tester.getSize(find.byType(WorldPaint)), const Size(200, 150));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: WorldPaint(
              bodies: bodies,
              worldWidth: 400,
              worldHeight: 300,
              child: const SizedBox(width: 120, height: 90),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(WorldPaint)), const Size(120, 90));
    });
  });
}
