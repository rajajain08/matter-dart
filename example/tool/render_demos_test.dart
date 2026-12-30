// Renders gallery scenes to PNG files without running the app, so a scene can
// be looked at (and checked into a bug report) straight from the command line.
//
//   cd example
//   flutter test tool/render_demos_test.dart                                  every scene
//   flutter test tool/render_demos_test.dart --dart-define=DEMOS=chain,plinko
//   flutter test tool/render_demos_test.dart --dart-define=STEPS=1,60,240     which steps to capture
//   flutter test tool/render_demos_test.dart --dart-define=LAYOUT=web         mobile | web | both (default)
//
// Frames are written to build/demo_frames/<slug>_<layout>_<step>.png. One step
// is 1/60 s of simulated time. Text drawn by a scene appears as blocks (the
// test environment has no real fonts) and widgets riding on bodies
// (Demo.children) are not drawn.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:example/core/demo.dart';
import 'package:example/core/demo_session.dart';
import 'package:example/core/scene_kit.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/demo_registry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const String _demos = String.fromEnvironment('DEMOS');
const String _steps = String.fromEnvironment('STEPS', defaultValue: '1,90,240,480');
const String _layout = String.fromEnvironment('LAYOUT', defaultValue: 'both');

/// Output pixels per world unit.
const double _scale = 0.6;

Future<void> _capture(WidgetTester tester, DemoSession session, String name) async {
  final int width = (session.width * _scale).round();
  final int height = (session.height * _scale).round();
  final size = Size(width.toDouble(), height.toDouble());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  // A scene with a camera is shown through it, as its view would: the camera's position in the middle, kept
  // inside the camera's bounds. A scene without one is shown whole.
  final PhysicsCamera? camera = session.cameraIfUsed;
  final double shownWidth = session.width / (camera?.zoom ?? 1), shownHeight = session.height / (camera?.zoom ?? 1);
  double left = (camera?.position?.x ?? session.width / 2) - shownWidth / 2;
  double top = (camera?.position?.y ?? session.height / 2) - shownHeight / 2;
  final Bounds? limit = camera?.bounds;
  if (limit != null) {
    left =
        limit.max.x - limit.min.x <= shownWidth
            ? (limit.min.x + limit.max.x - shownWidth) / 2
            : left.clamp(limit.min.x, limit.max.x - shownWidth);
    top =
        limit.max.y - limit.min.y <= shownHeight
            ? (limit.min.y + limit.max.y - shownHeight) / 2
            : top.clamp(limit.min.y, limit.max.y - shownHeight);
  }
  final Rect visible = Rect.fromLTWH(left, top, shownWidth, shownHeight);

  void inWorldUnits(void Function() paint) {
    canvas.save();
    canvas.scale(size.width / visible.width, size.height / visible.height);
    canvas.translate(-visible.left, -visible.top);
    paint();
    canvas.restore();
  }

  canvas.drawRect(Offset.zero & size, Paint()..color = kStageColor);
  inWorldUnits(() => session.paintBackground(canvas, visible));
  WorldPainter(
    bodies: session.demo.renderBodies ? session.world.allBodies() : const <Body>[],
    constraints: session.demo.renderBodies ? session.world.allConstraints() : const <Constraint>[],
    worldLeft: visible.left,
    worldTop: visible.top,
    worldWidth: visible.width,
    worldHeight: visible.height,
    constraintColor: session.demo.accent,
  ).paint(canvas, size);
  inWorldUnits(() => session.paintOverlay(canvas, visible));

  final picture = recorder.endRecording();
  await tester.runAsync(() async {
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/demo_frames/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
  picture.dispose();
}

void main() {
  final Set<String> wanted = _demos.isEmpty ? <String>{} : _demos.split(',').map((s) => s.trim()).toSet();
  final List<int> steps = _steps.split(',').map((s) => int.parse(s.trim())).toList()..sort();
  final List<WorldLayout> layouts = switch (_layout) {
    'mobile' => const [WorldLayout.mobile],
    'web' => const [WorldLayout.web],
    _ => WorldLayout.values,
  };

  setUpAll(() => Directory('build/demo_frames').createSync(recursive: true));

  for (final Demo demo in demoRegistry) {
    if (wanted.isNotEmpty && !wanted.contains(demo.slug)) continue;

    for (final layout in layouts) {
      final String layoutName = layout.isWide ? 'web' : 'mobile';

      testWidgets('render ${demo.slug} ($layoutName)', (tester) async {
        final session = DemoSession(demo, layout: layout);
        addTearDown(session.dispose);

        int done = 0;
        for (final int target in steps) {
          while (done < target) {
            // No view here to move the scene's camera after each step.
            session.step(1000 / 60, true);
            done++;
          }
          await _capture(tester, session, '${demo.slug}_${layoutName}_${target.toString().padLeft(4, '0')}');
        }
      });
    }
  }
}
