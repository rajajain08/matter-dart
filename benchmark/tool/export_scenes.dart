// Writes every benchmark scene as JSON, for harnesses that are not written in Dart (`benchmark/matterjs/bench.js`).
//
//   dart run benchmark/tool/export_scenes.dart benchmark/.cache/scenes.json
import 'dart:io';

// The scenes live in the example app so that it can run them in a release build.
import '../../example/lib/benchmark/scenes.dart';

void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln('usage: dart run benchmark/tool/export_scenes.dart <output.json>');
    exitCode = 64;
    return;
  }
  final List<SceneSpec> scenes = allScenes();
  File(arguments.single)
    ..createSync(recursive: true)
    ..writeAsStringSync(scenesToJson(scenes));
  stdout.writeln('Wrote ${scenes.length} scenes to ${arguments.single}');
}
