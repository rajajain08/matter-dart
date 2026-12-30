// Renders the games to PNG files without running the app, so a game can be looked at straight from the command
// line while it is being written.
//
//   cd example
//   flutter test tool/render_games_test.dart                                   every game, stage only
//   flutter test tool/render_games_test.dart --dart-define=GAMES=tower,puck
//   flutter test tool/render_games_test.dart --dart-define=STEPS=1,120,600     which steps to capture
//   flutter test tool/render_games_test.dart --dart-define=VIEW=page           stage | card | page | all
//   flutter test tool/render_games_test.dart --dart-define=SIZES=phone         phone | wide | both (default)
//
// Frames are written to build/game_frames/<slug>_<view>_<size>_<step>.png. One step is 1/60 s. The game plays
// itself (`PhysicsGame.autoplay`), so what is captured is the autoplay; "page" shows it inside the real page with
// the score bar, starting with the "ready" card (step 0) and ending with whatever card is up at the last step.
// Stage and card frames are taken at exactly the step asked for; page frames about fifteen steps later, because
// the page's cards are given a quarter of a second to fade.
//
//   stage  the playfield alone, full detail, at 390x640 (phone) and 960x640 (wide)
//   card   the home page miniature (`preview: true`), at 300x230
//   page   the whole GamePage at 390x780 (phone) and 1280x760 (wide)
//
// To record a clip for a GIF (see tool/screenshots/make_gifs.sh in the repository root):
//
//   flutter test tool/render_games_test.dart --dart-define=RECORD=8              seconds of autoplay per game
//   flutter test tool/render_games_test.dart --dart-define=RECORD=8 --dart-define=RECORD_SIZE=480x360
//   flutter test tool/render_games_test.dart --dart-define=RECORD=8 --dart-define=RECORD_FROM=600
//
// writes every second step, from step RECORD_FROM on, to build/game_clips/<slug>/frame_0001.png and so on.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:example/core/scene_kit.dart';
import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/games_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _games = String.fromEnvironment('GAMES');
const String _steps = String.fromEnvironment('STEPS', defaultValue: '1,180,600,1500');
const String _view = String.fromEnvironment('VIEW', defaultValue: 'stage');
const String _sizes = String.fromEnvironment('SIZES', defaultValue: 'both');
const int _recordSeconds = int.fromEnvironment('RECORD');
const String _recordSize = String.fromEnvironment('RECORD_SIZE', defaultValue: '480x360');
const int _recordFrom = int.fromEnvironment('RECORD_FROM', defaultValue: 120);

const Key _boundary = ValueKey<String>('render-boundary');

/// Loads the real Roboto and Material Icons fonts from the Flutter SDK, so text is readable in the pictures.
Future<void> _loadFonts() async {
  final String? root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final Directory fonts = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!fonts.existsSync()) return;
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final String name in files) {
      final File file = File('${fonts.path}/$name');
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

Future<void> _pump(WidgetTester tester, Size size, Widget child) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ).copyWith(scaffoldBackgroundColor: const Color(0xFF0B0C14)),
      home: RepaintBoundary(key: _boundary, child: child),
    ),
  );
}

/// Writes the current picture. With [settle], first lets the cards of the page fade in or out, during which a
/// running game moves on by about fifteen steps; the stage and card views have nothing to fade and are captured
/// at exactly the step asked for.
Future<void> _capture(WidgetTester tester, String name, {bool settle = false}) async {
  await tester.pump();
  if (settle) await tester.pump(const Duration(milliseconds: 250));
  await _write(tester, 'build/game_frames/$name.png');
}

Future<void> _write(WidgetTester tester, String path) async {
  final RenderRepaintBoundary boundary = tester.renderObject(find.byKey(_boundary));
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage();
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  final Set<String> wanted = _games.isEmpty ? <String>{} : _games.split(',').map((s) => s.trim()).toSet();
  final List<int> steps = _steps.split(',').map((s) => int.parse(s.trim())).toList()..sort();
  final bool phone = _sizes != 'wide';
  final bool wide = _sizes != 'phone';
  bool shows(String view) => _view == 'all' || _view == view;

  setUpAll(() async {
    Directory('build/game_frames').createSync(recursive: true);
    await _loadFonts();
  });

  for (final GameInfo info in gamesRegistry) {
    if (info.create == null) continue;
    if (wanted.isNotEmpty && !wanted.contains(info.slug)) continue;

    /// Advances [game] to each wanted step and captures it.
    Future<void> run(WidgetTester tester, PhysicsGame game, String prefix, {bool settle = false}) async {
      int done = 0;
      for (final int target in steps) {
        if (game.phase == GamePhase.ready) game.start();
        game.advance(steps: target - done);
        done = target;
        await _capture(tester, '${prefix}_${target.toString().padLeft(4, '0')}', settle: settle);
      }
    }

    if (_recordSeconds > 0) {
      testWidgets('record ${info.slug}', (tester) async {
        addTearDown(tester.view.reset);
        final List<String> wh = _recordSize.split('x');
        final Directory dir = Directory('build/game_clips/${info.slug}');
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        dir.createSync(recursive: true);

        final PhysicsGame game =
            info.create!(preview: false)
              ..autoplay = true
              ..restart();
        addTearDown(game.dispose);
        await _pump(
          tester,
          Size(double.parse(wh[0]), double.parse(wh[1])),
          ColoredBox(
            color: kStageColor,
            child: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context)),
          ),
        );
        game.start();
        game.advance(steps: _recordFrom);
        for (int frame = 1; frame <= _recordSeconds * 30; frame++) {
          // An autoplayed game that ends starts over, so the clip never shows a frozen field.
          if (game.phase.isOver) {
            game.restart();
            game.start();
          }
          game.advance(steps: 2);
          await tester.pump();
          await _write(tester, '${dir.path}/frame_${frame.toString().padLeft(4, '0')}.png');
        }
      }, timeout: const Timeout(Duration(minutes: 10)));
      continue;
    }

    final Map<String, Size> stageSizes = <String, Size>{
      if (phone) 'phone': const Size(390, 640),
      if (wide) 'wide': const Size(960, 640),
    };
    final Map<String, Size> pageSizes = <String, Size>{
      if (phone) 'phone': const Size(390, 780),
      if (wide) 'wide': const Size(1280, 760),
    };

    if (shows('stage')) {
      for (final MapEntry<String, Size> size in stageSizes.entries) {
        testWidgets('render ${info.slug} stage (${size.key})', (tester) async {
          addTearDown(tester.view.reset);
          final PhysicsGame game =
              info.create!(preview: false)
                ..autoplay = true
                ..restart();
          addTearDown(game.dispose);
          await _pump(
            tester,
            size.value,
            ColoredBox(
              color: kStageColor,
              child: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context)),
            ),
          );
          await run(tester, game, '${info.slug}_stage_${size.key}');
        });
      }
    }

    if (shows('card')) {
      testWidgets('render ${info.slug} card', (tester) async {
        addTearDown(tester.view.reset);
        final PhysicsGame game = info.create!(preview: true)..restart();
        addTearDown(game.dispose);
        await _pump(
          tester,
          const Size(300, 230),
          ColoredBox(
            color: kStageColor,
            child: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context)),
          ),
        );
        await run(tester, game, '${info.slug}_card');
      });
    }

    if (shows('page')) {
      for (final MapEntry<String, Size> size in pageSizes.entries) {
        testWidgets('render ${info.slug} page (${size.key})', (tester) async {
          addTearDown(tester.view.reset);
          final PhysicsGame game =
              info.create!(preview: false)
                ..autoplay = true
                ..restart();
          addTearDown(game.dispose);
          await _pump(tester, size.value, GamePage(info: info, game: game));
          await _capture(tester, '${info.slug}_page_${size.key}_0000', settle: true);
          await run(tester, game, '${info.slug}_page_${size.key}', settle: true);
        });
      }
    }
  }
}
