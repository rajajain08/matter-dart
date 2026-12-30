import 'dart:ui' as ui;

import 'package:example/games/core/game_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The smallest game there is: one ball falls, and the game is lost [stepsToLose] steps in.
class _FallingBall extends PhysicsGame {
  _FallingBall({required super.preview});

  static const int stepsToLose = 5;
  late Engine _engine;
  int builds = 0;
  int steps = 0;

  @override
  Engine get engine => _engine;

  @override
  void build() {
    builds++;
    steps = 0;
    _engine = Engine.create()..world.add(Bodies.circle(0, 0, 10));
  }

  @override
  void tick(double delta) {
    steps++;
    if (steps == stepsToLose) lose();
  }

  @override
  Widget buildStage(BuildContext context) {
    return PhysicsView(
      engine: _engine,
      worldWidth: 100,
      worldHeight: 100,
      running: isRunning,
      onBeforeUpdate: beforeStep,
      onTick: afterFrame,
    );
  }
}

void main() {
  group('PhysicsGame', () {
    test('a game that is lost stops and reports it; a restart builds a new world', () {
      final game = _FallingBall(preview: false)..restart();
      addTearDown(game.dispose);
      int notified = 0;
      game.addListener(() => notified++);

      game.start();
      game.advance(steps: 20);

      expect(game.phase, GamePhase.lost);
      expect(game.steps, 5, reason: 'nothing runs after the game is over');
      expect(notified, greaterThanOrEqualTo(2), reason: 'started, then lost');

      final Engine lost = game.engine;
      game.restart();
      expect(game.phase, GamePhase.ready);
      expect(game.engine, isNot(same(lost)));
      expect(game.builds, 2);
    });

    test('a preview that is lost during a step keeps its engine until the frame is over, then starts again', () {
      final game = _FallingBall(preview: true)..restart();
      addTearDown(game.dispose);
      final Engine first = game.engine;
      int frames = 0;
      game.frame.addListener(() => frames++);

      // What a PhysicsView does for one frame of two steps: beforeStep, update, beforeStep, update, then onTick.
      for (int step = 0; step < 4; step++) {
        game.beforeStep(1000 / 60);
        first.update(1000 / 60);
      }
      game.beforeStep(1000 / 60); // the fifth step: tick() loses the game
      expect(game.engine, same(first), reason: 'the view is still in the middle of stepping this engine');
      first.update(1000 / 60);
      game.beforeStep(1000 / 60); // a second step in the same frame must not run the lost game on
      expect(game.steps, 5);
      expect(game.builds, 1);

      game.afterFrame();
      expect(game.engine, isNot(same(first)), reason: 'a fresh world once the frame is over');
      expect(game.builds, 2);
      expect(game.phase, GamePhase.playing);
      expect(game.steps, 0);
      expect(frames, 1, reason: 'painters hear about the new world');
    });

    test('played without a view, a preview that is lost starts again at once and keeps going', () {
      final game = _FallingBall(preview: true)..restart();
      addTearDown(game.dispose);

      game.advance(steps: 23);

      expect(game.phase, GamePhase.playing);
      // Lost on steps 5, 10, 15 and 20, rebuilt each time.
      expect(game.builds, 5);
      expect(game.steps, 3);
      expect(game.engine.world.bodies.single.position.y, greaterThan(0), reason: 'the new world is being stepped');
    });

    testWidgets('in a real view a preview survives losing over and over', (tester) async {
      final game = _FallingBall(preview: true)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context)),
        ),
      );
      for (int i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
      expect(game.builds, greaterThan(5));
      expect(game.phase, GamePhase.playing);
      expect(tester.widget<PhysicsView>(find.byType(PhysicsView)).engine, same(game.engine));
    });
  });

  group('GameFx', () {
    test('sparks fall by default and drift straight in a game seen from above', () {
      double meanY(GameFx fx) {
        fx.burst(Vector(0, 0), const Color(0xFFFFFFFF), count: 200, speed: 2, life: 10);
        for (int i = 0; i < 30; i++) {
          fx.update(1000 / 60);
        }
        return fx.debugMeanSparkY;
      }

      expect(meanY(GameFx()), greaterThan(5), reason: 'pulled down the screen');
      expect(meanY(GameFx(gravity: 0)).abs(), lessThan(2), reason: 'no down in a top-down game');
    });

    test('a shake dies away and popups expire', () {
      final fx =
          GameFx()
            ..shake(8)
            ..popup(Vector(10, 10), '+100');
      expect(fx.isBusy, isTrue);
      fx.update(1000 / 60);
      expect(fx.shakeOffset.distance, greaterThan(0));
      for (int i = 0; i < 120; i++) {
        fx.update(1000 / 60);
      }
      expect(fx.shakeOffset, Offset.zero);
      expect(fx.isBusy, isFalse);
    });

    test('popups can be drawn upright on a turned canvas', () {
      final fx = GameFx()..popup(Vector(0, 0), '+1');
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.rotate(1.2);
      fx.paint(canvas, canvasRotation: 1.2);
      recorder.endRecording().dispose();
    });
  });
}
