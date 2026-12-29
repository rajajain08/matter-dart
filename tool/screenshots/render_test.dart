// Renders the scenes in scenes.dart to PNG frames, which make_gifs.sh turns
// into the screenshots and GIFs used in the README and on pub.dev.
//
// Run from the repository root:
//
//   flutter test tool/screenshots/render_test.dart
//   tool/screenshots/make_gifs.sh
//
// Frames are written to build/screenshots/<scene>/frame_0001.png.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

import 'scenes.dart';

/// Output pixels per world unit.
const double _scale = 1.0;

/// Record every n-th simulation step (60 steps per second of simulation).
const int _frameSkip = 2;

Future<void> _render(WidgetTester tester, Scene scene) async {
  final Directory dir = Directory('build/screenshots/${scene.name}');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);

  final int width = (sceneWidth * _scale).round();
  final int height = (sceneHeight * _scale).round();

  for (int step = 0; step < scene.warmup; step++) {
    scene.onStep?.call(step);
    scene.engine.update();
  }

  int frame = 0;
  for (int step = 0; step < scene.frames; step++) {
    scene.onStep?.call(scene.warmup + step);
    scene.engine.update();
    if (step % _frameSkip != 0) continue;
    frame++;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    WorldPainter(
      bodies: scene.engine.world.allBodies(),
      constraints: scene.engine.world.allConstraints(),
      worldWidth: sceneWidth,
      worldHeight: sceneHeight,
      background: background,
      showSleeping: false,
    ).paint(canvas, Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();

    await tester.runAsync(() async {
      final image = await picture.toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${dir.path}/frame_${frame.toString().padLeft(4, '0')}.png').writeAsBytesSync(data!.buffer.asUint8List());
      image.dispose();
    });
    picture.dispose();
  }
}

/// Fonts tried, in order, for the text on the social card. The card is
/// rendered without text if none of them exists on this machine.
const List<String> _fontCandidates = [
  '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
  '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
  'C:\\Windows\\Fonts\\arialbd.ttf',
];

/// Renders the 1200x630 social card (Open Graph image) for the demo site:
/// the package name over a pile of settled shapes.
Future<void> _renderSocialCard(WidgetTester tester) async {
  const double width = 1200, height = 630;

  String? fontFamily;
  for (final path in _fontCandidates) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final loader = FontLoader('CardFont')..addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
    await tester.runAsync(loader.load);
    fontFamily = 'CardFont';
    break;
  }

  final engine = Engine.create(EngineOptions(positionIterations: 10));
  final rng = math.Random(21);
  final wall = BodyOptions(isStatic: true, render: fill(wallColor));
  engine.world.add([
    Bodies.rectangle(width / 2, height + 30, width + 200, 60, wall),
    Bodies.rectangle(-30, height / 2, 60, height * 3, wall),
    Bodies.rectangle(width + 30, height / 2, 60, height * 3, wall),
  ]);
  for (int i = 0; i < 150; i++) {
    final double x = 40 + rng.nextDouble() * (width - 80);
    final double y = -1500 + rng.nextDouble() * 1400;
    final double size = 22 + rng.nextDouble() * 26;
    final options = BodyOptions(restitution: 0.2, friction: 0.3, angle: rng.nextDouble() * math.pi, render: colour(i));
    switch (i % 4) {
      case 0:
        engine.world.add(Bodies.circle(x, y, size * 0.7, options));
      case 1:
        engine.world.add(Bodies.rectangle(x, y, size * 1.6, size, options));
      case 2:
        engine.world.add(Bodies.polygon(x, y, 3 + rng.nextInt(4), size * 0.8, options));
      default:
        engine.world.add(Bodies.trapezoid(x, y, size * 1.6, size, 0.5, options));
    }
  }
  // Stop while the last few shapes are still in the air.
  for (int step = 0; step < 150; step++) {
    engine.update();
  }

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  WorldPainter(
    bodies: engine.world.allBodies(),
    worldWidth: width,
    worldHeight: height,
    background: background,
    showSleeping: false,
  ).paint(canvas, const Size(width, height));

  if (fontFamily != null) {
    void text(String value, double size, Color color, Offset offset, {double spacing = 0}) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(fontFamily: fontFamily, fontSize: size, color: color, letterSpacing: spacing, height: 1.1),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 140);
      painter.paint(canvas, offset);
    }

    text('matter_dart', 112, const Color(0xFFFFFFFF), const Offset(70, 56), spacing: -2);
    text('2D physics engine for Flutter', 46, const Color(0xFF60A5FA), const Offset(74, 190));
    text(
      'A Dart port of Matter.js  ·  no native code  ·  every platform',
      27,
      const Color(0xFF9CA3AF),
      const Offset(76, 258),
    );
  }

  final picture = recorder.endRecording();
  await tester.runAsync(() async {
    final image = await picture.toImage(width.toInt(), height.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/screenshots').createSync(recursive: true);
    File('build/screenshots/social_card.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
  picture.dispose();
}

void main() {
  testWidgets('render social card', _renderSocialCard);

  for (final build in <Scene Function()>[
    wreckingBall,
    mixedShapes,
    newtonsCradle,
    plinko,
    bridgeAndJelly,
    car,
    cloth,
  ]) {
    final scene = build();
    testWidgets('render ${scene.name}', (tester) async {
      await _render(tester, scene);
    });
  }
}
