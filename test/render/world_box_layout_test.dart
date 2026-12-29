import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Widget _topLeft(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.topLeft, child: child));
}

void main() {
  group('PhysicsView and WorldPaint can be measured', () {
    // A LayoutBuilder cannot answer when a parent asks how large its child would like to be, which is what an
    // AlertDialog, IntrinsicHeight / IntrinsicWidth and a Table with intrinsic columns do.
    testWidgets('PhysicsView as the content of an AlertDialog is as wide as its world', (tester) async {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(100, 100, 40, 40));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AlertDialog(
              title: const Text('Physics'),
              content: PhysicsView(engine: engine, worldWidth: 300, worldHeight: 200),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)).width, 300);
    });

    testWidgets('in a Row made equally tall with IntrinsicHeight, PhysicsView asks for the height of its world', (
      tester,
    ) async {
      final engine = Engine.create();

      await tester.pumpWidget(
        _topLeft(
          SizedBox(
            width: 600,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(width: 100, height: 50),
                  Expanded(child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300)),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)), const Size(500, 300));
    });

    testWidgets('WorldPaint without a size works inside IntrinsicHeight and IntrinsicWidth', (tester) async {
      await tester.pumpWidget(
        _topLeft(
          IntrinsicWidth(
            child: IntrinsicHeight(child: WorldPaint(bodies: const [], worldWidth: 320, worldHeight: 240)),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(WorldPaint)), const Size(320, 240));
    });
  });

  group('PhysicsView needs no Directionality', () {
    // Nothing in the view depends on the reading direction, so it can be the root widget of an app without a
    // MaterialApp or WidgetsApp around it.
    testWidgets('it builds as the root widget, with children and an overlay', (tester) async {
      final engine = Engine.create();
      final Body box = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(box);

      await tester.pumpWidget(
        PhysicsView(
          engine: engine,
          worldWidth: 400,
          worldHeight: 300,
          children: [BodyWidget(body: box, child: const SizedBox(width: 40, height: 40))],
          child: const SizedBox(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.takeException(), isNull);
    });

    testWidgets('so does WorldPaint', (tester) async {
      await tester.pumpWidget(
        WorldPaint(bodies: [Bodies.rectangle(100, 100, 40, 40)], worldWidth: 400, worldHeight: 300),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('PhysicsView maps the pointer by the size it really has', () {
    // In a direction its parent leaves unbounded the view takes the size of the world, unless the parent also
    // sets a minimum that is larger (the usual way to make scrollable content at least as large as the viewport).
    testWidgets('a tap on the spot where a body is drawn reports that body, under a larger minimum width', (
      tester,
    ) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body box = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(box);
      Body? tappedBody;
      Vector? tappedAt, tappedWorld;

      await tester.pumpWidget(
        _topLeft(
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 800),
              child: SizedBox(
                height: 300,
                child: PhysicsView(
                  engine: engine,
                  worldWidth: 400,
                  worldHeight: 300,
                  fit: BoxFit.fill,
                  onTapBody: (body, position) {
                    tappedBody = body;
                    tappedAt = position;
                  },
                  onTapWorld: (position) => tappedWorld = position,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      // 800 x 300 showing a 400 x 300 world with BoxFit.fill: world (100, 100) is drawn at (200, 100).
      expect(tester.getSize(find.byType(PhysicsView)), const Size(800, 300));
      await tester.tapAt(const Offset(200, 100));
      await tester.pump(const Duration(milliseconds: 16));

      expect(tappedWorld, isNull);
      expect(tappedBody, same(box));
      expect(tappedAt!.x, closeTo(100, 1e-9));
      expect(tappedAt!.y, closeTo(100, 1e-9));
    });

    testWidgets('a drag follows the pointer there too', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Body box = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(box);

      await tester.pumpWidget(
        _topLeft(
          SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 600),
              child: SizedBox(width: 400, child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300)),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      // 400 x 600 showing a 400 x 300 world with BoxFit.contain: the world is centred, 150 px down.
      expect(tester.getSize(find.byType(PhysicsView)), const Size(400, 600));
      final gesture = await tester.startGesture(const Offset(100, 250));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveTo(const Offset(300, 250));
      for (int i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(box.position.x, closeTo(300, 1));
      expect(box.position.y, closeTo(100, 1));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
    });
  });
}
