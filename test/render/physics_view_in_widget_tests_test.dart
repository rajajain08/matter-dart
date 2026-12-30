import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

int _steps(Engine engine) => (engine.timing.timestamp / (1000 / 60)).round();

Widget _view(Engine engine, {bool running = true}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600, running: running),
  );
}

void main() {
  // What the documentation of PhysicsView says about testing a widget that contains one.
  group('PhysicsView on the clock of a widget test', () {
    testWidgets('the first frame starts the clock; every 16 ms pump after it is exactly one step', (tester) async {
      final engine = Engine.create();
      final ball = Bodies.circle(200, 0, 20);
      engine.world.add(ball);

      await tester.pumpWidget(_view(engine));
      expect(_steps(engine), 0);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_steps(engine), 0, reason: 'the first frame after the view appears only starts its clock');

      for (int i = 1; i <= 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(_steps(engine), i);
      }

      // The same second of simulation, stepped by hand.
      final reference = Engine.create();
      final referenceBall = Bodies.circle(200, 0, 20);
      reference.world.add(referenceBall);
      for (int i = 0; i < 60; i++) {
        reference.update();
      }
      expect(ball.position.y, referenceBall.position.y);
    });

    testWidgets('pumps of 17 ms and of 1/60 s are one step each as well', (tester) async {
      for (final Duration frame in const [Duration(milliseconds: 17), Duration(microseconds: 16667)]) {
        final engine = Engine.create();
        await tester.pumpWidget(_view(engine));
        await tester.pump(frame);
        for (int i = 0; i < 30; i++) {
          await tester.pump(frame);
        }
        expect(_steps(engine), 30, reason: '$frame');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a longer pump runs the steps that fit into it, at most four', (tester) async {
      final engine = Engine.create();
      await tester.pumpWidget(_view(engine));
      await tester.pump(const Duration(milliseconds: 16));

      await tester.pump(const Duration(milliseconds: 50));
      expect(_steps(engine), 3);

      await tester.pump(const Duration(seconds: 2));
      expect(_steps(engine), 7, reason: 'Runner.maxUpdates steps, however long the frame took');
    });

    testWidgets('a pump without a duration does not advance the engine', (tester) async {
      final engine = Engine.create();
      await tester.pumpWidget(_view(engine));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(_steps(engine), 1);

      await tester.pump();
      await tester.pump();
      expect(_steps(engine), 1);
    });

    testWidgets('with running: false the test steps the engine itself', (tester) async {
      final engine = Engine.create();
      await tester.pumpWidget(_view(engine, running: false));
      await tester.pump(const Duration(seconds: 1));
      expect(_steps(engine), 0);

      engine.update();
      engine.update();
      await tester.pump();
      expect(_steps(engine), 2);

      // A paused view asks for no frames, so pumpAndSettle returns.
      await tester.pumpAndSettle();
    });

    testWidgets('a running view never settles', (tester) async {
      final engine = Engine.create();
      await tester.pumpWidget(_view(engine));

      await expectLater(
        () => tester.pumpAndSettle(
          const Duration(milliseconds: 16),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 1),
        ),
        throwsA(isA<FlutterError>()),
      );
    });
  });
}
