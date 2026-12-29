// Benchmark for the engine step. Run with:
//
//   flutter test benchmark/engine_benchmark.dart
//
// Numbers come from the JIT test runner with assertions on, so treat them as relative (before and after a change),
// not as frame budgets. For release-mode numbers build `example/lib/benchmark_main.dart`, or run
// `benchmark/run_all.sh`, which also compares against Matter.js and forge2d and writes `benchmark/RESULTS.md`.
//
// Options (each a `--dart-define`):
//
//   RUNS=5           timed runs per scene; the median is reported
//   SCENES=a,b       only the scenes with these names
//   QUICK=true       a short list of scenes
//   CAPACITY=false   skip the search for the largest scene that fits a frame
//
// The scenes live in `example/lib/benchmark/scenes.dart`, where the example app and the other harnesses share them.
// The first six are the scenes this file has always had.
import 'package:flutter_test/flutter_test.dart';

// The shared scene and timing code lives in the example app, so that the app can run the same benchmark in a
// release build. It is not part of the published package.
import '../example/lib/benchmark/harness.dart';
import '../example/lib/benchmark/matter_dart_world.dart';
import '../example/lib/benchmark/scenes.dart';

const int _runs = int.fromEnvironment('RUNS', defaultValue: 5);
const String _only = String.fromEnvironment('SCENES');
const bool _quick = bool.fromEnvironment('QUICK');
const bool _capacity = bool.fromEnvironment('CAPACITY', defaultValue: true);

void main() {
  test('engine step benchmark', () {
    List<SceneSpec> scenes = _quick ? quickScenes() : allScenes();
    if (_only.isNotEmpty) {
      final Set<String> names = _only.split(',').toSet();
      scenes = allScenes().where((SceneSpec scene) => names.contains(scene.name)).toList();
    }

    // ignore: avoid_print
    print('MODE $buildMode runs=$_runs');
    warmUpCompiler(matterDartWorld);

    final List<SceneResult> results = <SceneResult>[];
    for (final SceneSpec scene in scenes) {
      final SceneResult result = runScene(scene, matterDartWorld, engine: matterDartEngine, runs: _runs);
      results.add(result);
      // ignore: avoid_print
      print(result.benchLine);
      // ignore: avoid_print
      print(result.jsonLine);
    }

    // ignore: avoid_print
    print('\n${markdownTable(results)}');

    if (_capacity && _only.isEmpty) {
      for (final RainKind kind in <RainKind>[RainKind.circles, RainKind.polygons]) {
        for (final CapacityResult capacity in findCapacity(kind, matterDartWorld, engine: matterDartEngine)) {
          // ignore: avoid_print
          print(
            'CAPACITY-LINE ${kind.name}: ${capacity.bodies} bodies fit ${capacity.budgetMs.toStringAsFixed(2)} ms '
            'per frame',
          );
          // ignore: avoid_print
          print(capacity.jsonLine);
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
