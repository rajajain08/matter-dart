/// Runs every scene in matter_dart 1.0.0 and prints the results.
library;

import '../../../example/lib/benchmark/harness.dart';
import '../../../example/lib/benchmark/scenes.dart';
import 'matter_dart_1_world.dart';

const int _runs = int.fromEnvironment('RUNS', defaultValue: 5);
const String _only = String.fromEnvironment('SCENES');
const int _maxSeconds = int.fromEnvironment('MAX_SECONDS', defaultValue: 45);

/// Times every scene in matter_dart 1.0.0. The numbers for 2.0 come from the other harnesses, in the same build mode.
///
/// Options, each a `--dart-define`: `RUNS` (timed runs per scene, default 5), `SCENES` (comma separated names) and
/// `MAX_SECONDS` (default 45: fewer runs of a scene once they would add up to more than this).
void runComparison() {
  List<SceneSpec> scenes = allScenes();
  if (_only.isNotEmpty) {
    final Set<String> names = _only.split(',').toSet();
    scenes = scenes.where((SceneSpec scene) => names.contains(scene.name)).toList();
  }

  // ignore: avoid_print
  print('MODE $buildMode runs=$_runs');
  warmUpCompiler(MatterDart1World.new);

  final List<SceneResult> results = <SceneResult>[];
  for (final SceneSpec scene in scenes) {
    final SceneResult result = runScene(
      scene,
      MatterDart1World.new,
      engine: matterDart1Engine,
      runs: _runs,
      maxSeconds: _maxSeconds.toDouble(),
    );
    results.add(result);
    // ignore: avoid_print
    print(result.jsonLine);
  }
  // ignore: avoid_print
  print('\n${markdownTable(results)}');
  // ignore: avoid_print
  print('BENCH-DONE');
}
