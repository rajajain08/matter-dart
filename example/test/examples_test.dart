import 'package:example/examples/collision_events.dart';
import 'package:example/examples/custom_painter.dart';
import 'package:example/examples/mini_game.dart';
import 'package:example/examples/physics_widgets.dart';
import 'package:example/examples/quick_start.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The single-file apps in lib/examples are what the README and the pub.dev
/// "Example" tab show. These tests run each one for a while and check that it
/// does what its description says.
void main() {
  const frame = Duration(milliseconds: 16);

  Future<void> run(WidgetTester tester, int frames) async {
    for (int i = 0; i < frames; i++) {
      await tester.pump(frame);
    }
  }

  Engine engineOf(WidgetTester tester) => tester.widget<PhysicsView>(find.byType(PhysicsView)).engine;

  testWidgets('quick start: shapes fall to the floor and a tap drops a new ball', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: QuickStart()));
    final engine = engineOf(tester);
    final int initial = engine.world.allBodies().length;
    expect(initial, 7, reason: 'four walls and three shapes');

    await run(tester, 240);
    for (final body in engine.world.allBodies().where((b) => !b.isStatic)) {
      expect(body.position.y, inInclusiveRange(0, 600), reason: 'nothing fell through the floor');
      expect(body.position.x, inInclusiveRange(0, 400), reason: 'nothing escaped past the walls');
    }

    await tester.tapAt(tester.getCenter(find.byType(PhysicsView)) - const Offset(0, 100));
    await run(tester, 2);
    expect(engine.world.allBodies(), hasLength(initial + 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('collision events: balls pass through the funnel and the sensor counts them', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CollisionEvents()));
    expect(find.text('Score: 0'), findsOneWidget);

    await run(tester, 60 * 12);

    final String label = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((text) => text.startsWith('Score: '));
    final int score = int.parse(label.substring('Score: '.length));
    expect(score, greaterThan(10), reason: 'a ball is dropped every 0.4 s; most reach the goal');

    // Balls that fall out of view are removed, so the world does not fill up.
    expect(engineOf(tester).world.allBodies().length, lessThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom painter: the runner steps the engine and stops with the widget', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CustomPainterExample()));
    await run(tester, 120);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);

    // Replacing the page disposes it; a runner left running would make the
    // test binding complain about a pending ticker.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await run(tester, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('physics widgets: the tags fall, pile up inside the view and stay tappable', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PhysicsWidgets()));
    await run(tester, 60 * 8);

    expect(find.byType(FilledButton), findsNWidgets(7));
    final Rect view = tester.getRect(find.byType(PhysicsView));
    for (final element in find.byType(FilledButton).evaluate()) {
      final Offset centre = tester.getCenter(find.byWidget(element.widget));
      expect(view.inflate(1).contains(centre), isTrue, reason: 'every tag has landed inside the view');
    }

    await tester.tap(find.text('Flutter'), warnIfMissed: false);
    await run(tester, 2);
    expect(find.text('Tapped Flutter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mini game: the paddle follows the pointer, stars score, rocks cost lives, a tap restarts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MiniGame()));

    Body paddleOf(Engine engine) => engine.world.allBodies().firstWhere((b) => b.label == 'paddle');
    int number(String name) {
      final String text = tester.widget<Text>(find.textContaining('Score')).data!;
      return int.parse(RegExp('$name (\\d+)').firstMatch(text)!.group(1)!);
    }

    Engine engine = engineOf(tester);
    expect(number('Score'), 0);
    expect(number('Lives'), 3);

    // The paddle goes to the pointer, a few units a step, and stays inside the field.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(200, 300));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(390, 300));
    await run(tester, 40);
    expect(paddleOf(engine).position.x, closeTo(355, 1), reason: 'as far right as the field lets it');
    await mouse.moveTo(const Offset(120, 300));
    await run(tester, 2);
    expect(paddleOf(engine).position.x, inInclusiveRange(320, 345), reason: 'at most 14 units a step');
    await run(tester, 40);
    expect(paddleOf(engine).position.x, closeTo(120, 1));

    // Play by standing under whatever is lowest: stars are caught, rocks hit. Something of both happens within
    // half a minute, and nothing piles up for ever.
    for (int i = 0; i < 1800 && number('Lives') > 0; i++) {
      final falling =
          engine.world.allBodies().where((b) => b.label == 'star' || b.label == 'rock').toList()
            ..sort((a, b) => b.position.y.compareTo(a.position.y));
      if (falling.isNotEmpty) await mouse.moveTo(Offset(falling.first.position.x, 300));
      await tester.pump(frame);
      expect(engine.world.allBodies().length, lessThan(60), reason: 'fallen bodies are removed');
    }
    expect(number('Score'), greaterThan(3), reason: 'stars were caught');
    expect(number('Lives'), 0, reason: 'standing under every rock ends the game');
    expect(find.textContaining('Game over'), findsOneWidget);

    // Over: the world has stopped.
    final Vector frozen = paddleOf(engine).position.clone();
    await mouse.moveTo(const Offset(300, 300));
    await run(tester, 20);
    expect(paddleOf(engine).position.x, frozen.x);

    // A tap starts a new game with a new world.
    await tester.tapAt(const Offset(200, 300));
    await run(tester, 5);
    expect(engineOf(tester), isNot(same(engine)));
    engine = engineOf(tester);
    expect(number('Score'), 0);
    expect(number('Lives'), 3);
    expect(find.textContaining('Game over'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
