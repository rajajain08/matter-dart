import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_card.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/games_registry.dart';
import 'package:example/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// What every game of the gallery must get right, whatever its rules: it builds, plays itself for a long time
/// without numerical trouble or unbounded growth, restarts cleanly, and its page works on a phone and on a wide
/// screen. Each game has its own test file for its rules.
void main() {
  final List<GameInfo> playable = [
    for (final GameInfo game in gamesRegistry)
      if (game.create != null) game,
  ];

  void expectHealthy(PhysicsGame game, String when) {
    final List<Body> bodies = game.engine.world.allBodies();
    expect(bodies.length, lessThan(600), reason: '$when: the world keeps growing (${bodies.length} bodies)');
    for (final Body body in bodies) {
      expect(body.position.x.isFinite && body.position.y.isFinite, isTrue, reason: '$when: ${body.label} position');
      expect(body.angle.isFinite, isTrue, reason: '$when: ${body.label} angle');
      expect(body.velocity.x.isFinite && body.velocity.y.isFinite, isTrue, reason: '$when: ${body.label} velocity');
    }
  }

  test('slugs are unique, URL-safe and every game explains itself', () {
    final Set<String> slugs = <String>{};
    for (final GameInfo game in gamesRegistry) {
      expect(RegExp(r'^[a-z][a-z0-9-]*$').hasMatch(game.slug), isTrue, reason: game.slug);
      expect(slugs.add(game.slug), isTrue, reason: 'duplicate slug ${game.slug}');
      expect(game.name, isNotEmpty);
      expect(game.tagline.length, inInclusiveRange(10, 70), reason: '${game.slug}: tagline length');
      expect(game.description.length, greaterThan(20), reason: '${game.slug}: description');
      expect(game.howToPlay, isNotEmpty, reason: '${game.slug}: howToPlay');
      expect(game.uses, isNotEmpty, reason: '${game.slug}: uses');
      expect(gameBySlug(game.slug), same(game));
    }
    expect(playable.length, greaterThanOrEqualTo(6));
  });

  for (final GameInfo info in playable) {
    group(info.slug, () {
      test('waits for the player, then runs, and restarts from scratch', () {
        final PhysicsGame game = info.create!(preview: false)..restart();
        addTearDown(game.dispose);

        expect(game.phase, GamePhase.ready);
        expect(game.score, 0);
        expect(game.engine.world.allBodies(), isNotEmpty);

        // Nothing moves before the player starts.
        final List<double> before = [for (final body in game.engine.world.allBodies()) body.position.y];
        game.advance(steps: 30);
        expect([for (final body in game.engine.world.allBodies()) body.position.y], before);

        game.start();
        expect(game.phase, GamePhase.playing);
        game.advance(steps: 600);
        expectHealthy(game, 'after 10 s without input');

        game.pause();
        expect(game.phase, GamePhase.paused);
        final double elapsed = game.elapsed;
        game.advance(steps: 30);
        expect(game.elapsed, elapsed, reason: 'a paused game does not advance');
        game.resume();

        game.restart();
        expect(game.phase, GamePhase.ready);
        expect(game.score, 0);
        expect(game.elapsed, 0);
        expectHealthy(game, 'after restart');
      });

      test('plays itself for two minutes without breaking or filling up', () {
        final PhysicsGame game = info.create!(preview: true)..restart();
        addTearDown(game.dispose);

        expect(game.phase, GamePhase.playing, reason: 'a preview starts by itself');
        for (int second = 0; second < 120; second++) {
          game.advance(steps: 60);
          expect(game.phase, GamePhase.playing, reason: 'a preview never ends (second $second)');
          if (second % 10 == 0) expectHealthy(game, 'preview, second $second');
        }
        expectHealthy(game, 'preview, after two minutes');
      });

      test('autoplay at full size gets somewhere: it scores or finishes', () {
        final PhysicsGame game =
            info.create!(preview: false)
              ..autoplay = true
              ..restart();
        addTearDown(game.dispose);
        game.start();

        int best = 0;
        bool finished = false;
        for (int second = 0; second < 90 && !finished; second++) {
          game.advance(steps: 60);
          if (game.score > best) best = game.score;
          finished = game.phase.isOver;
        }
        expect(best > 0 || finished, isTrue, reason: 'ninety seconds of autoplay neither scored nor ended the game');
        expectHealthy(game, 'autoplay');
      });

      test('two runs with the same seed are identical', () {
        List<double> run() {
          final PhysicsGame game = info.create!(preview: true)..restart();
          game.advance(steps: 400);
          final List<double> state = [
            for (final body in game.engine.world.allBodies()) ...[body.position.x, body.position.y, body.angle],
            game.score.toDouble(),
          ];
          game.dispose();
          return state;
        }

        expect(run(), run());
      });

      for (final (String name, Size size) in const [('phone', Size(390, 780)), ('wide', Size(1280, 760))]) {
        testWidgets('page works on a $name screen', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(MatterDartDemoApp(initialRoute: info.route));
          await tester.pump();
          expect(find.byType(GamePage), findsOneWidget);
          expect(find.text(info.name), findsWidgets);
          expect(find.text('Play'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Start with the button, play a second, pause with the keyboard, restart.
          await tester.tap(find.text('Play'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300)); // the card fades out
          expect(find.text('Play'), findsNothing);
          for (int i = 0; i < 60; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(tester.takeException(), isNull);

          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await tester.pump(const Duration(milliseconds: 300));
          if (find.text('Paused').evaluate().isNotEmpty) {
            expect(find.text('Resume'), findsOneWidget);
          } else {
            // The game ended within its first second of no input: then the result card is up instead.
            expect(find.text('Play again'), findsOneWidget);
          }

          await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Play'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Leaving the page disposes the game without complaints.
          await tester.pageBack();
          for (int i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 200)); // the route slides out
          }
          expect(find.byType(GamePage), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }

  testWidgets('the home page lists every game and opens one', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MatterDartDemoApp());
    await tester.pump();
    // The row scrolls sideways: the last game is reachable.
    final Finder row = find.descendant(of: find.byType(GamesSection), matching: find.byType(Scrollable));
    await tester.ensureVisible(find.byType(GamesSection));
    await tester.pump();
    final Finder last = find.widgetWithText(GameCard, gamesRegistry.last.name);
    await tester.scrollUntilVisible(last, 200, scrollable: row);
    expect(last, findsOneWidget);
    await tester.scrollUntilVisible(find.widgetWithText(GameCard, gamesRegistry.first.name), -200, scrollable: row);

    final GameInfo first = playable.first;
    final Finder card = find.widgetWithText(GameCard, first.name);
    await tester.ensureVisible(card);
    await tester.pump();
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(GamePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one game card at a time is live, and they take turns', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GamesSection(games: gamesRegistry)))),
    );
    Iterable<String> live() => tester.widgetList<GamePreview>(find.byType(GamePreview)).where((p) => p.live).map((p) {
      return p.info.slug;
    });

    expect(live(), [playable[0].slug]);
    await tester.pump(GamesSection.turn + const Duration(milliseconds: 50));
    expect(live(), [playable[1].slug]);
  });

  test('best scores keep the better result', () {
    BestScores.clear();
    final GameInfo info = playable.first;
    expect(BestScores.of(info), isNull);
    expect(BestScores.submit(info, 10), isTrue);
    expect(BestScores.submit(info, 5), info.lowerScoreIsBetter);
    BestScores.clear();
  });
}
