import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

int _steps(Engine engine) => (engine.timing.timestamp / (1000 / 60)).round();

/// A painter that only counts how often it is asked to paint.
class _Counting extends CustomPainter {
  _Counting(this.onPaint, Listenable repaint) : super(repaint: repaint);
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

Widget _row(List<Widget> views) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Row(children: [for (final view in views) Expanded(child: view)]),
  );
}

void main() {
  group('several PhysicsViews of one engine', () {
    testWidgets('the engine advances by one step per frame, however many views show it', (tester) async {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(100, 0, 40, 40));

      await tester.pumpWidget(
        _row([
          PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300),
          PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300),
          PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300),
        ]),
      );
      await _frames(tester, 61);

      expect(_steps(engine), 60, reason: '60 frames are one second of simulation');
      expect(tester.takeException(), isNull);
    });

    testWidgets('every running view gets its callbacks and repaints on every frame', (tester) async {
      final engine = Engine.create();
      int beforeA = 0, beforeB = 0, ticksA = 0, ticksB = 0, paintsA = 0, paintsB = 0;

      await tester.pumpWidget(
        _row([
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            onBeforeUpdate: (delta) => beforeA++,
            onTick: () => ticksA++,
            painterBuilder: (engine, repaint) => _Counting(() => paintsA++, repaint),
          ),
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            onBeforeUpdate: (delta) => beforeB++,
            onTick: () => ticksB++,
            painterBuilder: (engine, repaint) => _Counting(() => paintsB++, repaint),
          ),
        ]),
      );
      await _frames(tester, 31);

      expect(_steps(engine), 30);
      expect([beforeA, beforeB], [30, 30]);
      expect([ticksA, ticksB], [30, 30]);
      expect(paintsA, greaterThanOrEqualTo(30));
      expect(paintsB, greaterThanOrEqualTo(30));
    });

    testWidgets('views that share one Runner: it is advanced once per frame and both views hear of it', (tester) async {
      final engine = Engine.create();
      final runner = Runner();
      int ticksA = 0, ticksB = 0, beforeA = 0, beforeB = 0;

      await tester.pumpWidget(
        _row([
          PhysicsView(
            engine: engine,
            runner: runner,
            worldWidth: 400,
            worldHeight: 300,
            onBeforeUpdate: (delta) => beforeA++,
            onTick: () => ticksA++,
          ),
          PhysicsView(
            engine: engine,
            runner: runner,
            worldWidth: 400,
            worldHeight: 300,
            onBeforeUpdate: (delta) => beforeB++,
            onTick: () => ticksB++,
          ),
        ]),
      );
      await _frames(tester, 31);

      expect(_steps(engine), 30);
      expect([ticksA, ticksB], [30, 30]);
      expect([beforeA, beforeB], [30, 30]);
    });

    testWidgets('when the view that steps the engine is paused or removed, another takes over', (tester) async {
      final engine = Engine.create();
      Widget build({required bool first, bool firstRunning = true}) {
        return _row([
          if (first)
            PhysicsView(
              key: const ValueKey('first'),
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              running: firstRunning,
            ),
          PhysicsView(key: const ValueKey('second'), engine: engine, worldWidth: 400, worldHeight: 300),
        ]);
      }

      await tester.pumpWidget(build(first: true));
      await _frames(tester, 11);
      expect(_steps(engine), 10);

      // Paused: the second view carries on (its first frame as the one in charge only restarts the clock).
      await tester.pumpWidget(build(first: true, firstRunning: false));
      await _frames(tester, 11);
      expect(_steps(engine), 20);

      // Running again: back to the first, still one step per frame.
      await tester.pumpWidget(build(first: true));
      await _frames(tester, 11);
      expect(_steps(engine), inInclusiveRange(29, 30));
      final int before = _steps(engine);

      // Removed.
      await tester.pumpWidget(build(first: false));
      await _frames(tester, 11);
      expect(_steps(engine) - before, inInclusiveRange(9, 10));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a paused view of an engine that something else steps still shows it', (tester) async {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(100, 0, 40, 40));
      int paints = 0;

      await tester.pumpWidget(
        _row([
          PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            running: false,
            painterBuilder: (engine, repaint) => _Counting(() => paints++, repaint),
          ),
        ]),
      );
      await _frames(tester, 3);
      final int atRest = paints;

      // The app steps the engine itself.
      for (int i = 0; i < 5; i++) {
        engine.update();
        await tester.pump(_frame);
      }

      expect(_steps(engine), 5, reason: 'the paused view steps nothing itself');
      expect(paints - atRest, 5, reason: 'but it repaints each time the engine has moved on');
    });

    testWidgets('views of different engines each run their own', (tester) async {
      final one = Engine.create(), two = Engine.create();

      await tester.pumpWidget(
        _row([
          PhysicsView(engine: one, worldWidth: 400, worldHeight: 300),
          PhysicsView(engine: two, worldWidth: 400, worldHeight: 300),
        ]),
      );
      await _frames(tester, 21);

      expect(_steps(one), 20);
      expect(_steps(two), 20);
    });
  });
}
