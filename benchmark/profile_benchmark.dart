// Where the time of an engine step goes, phase by phase. Run with:
//
//   flutter test benchmark/profile_benchmark.dart
//
// The step loop is copied into `example/lib/benchmark/profile.dart` with a clock read between its phases; every
// scene is checked against `Engine.update` and marked when the copy no longer moves the bodies exactly as the
// engine does. JIT test runner, assertions on: read the shares, not the milliseconds. `benchmark/run_all.sh`
// repeats the profile in a release build.
//
// Options (each a `--dart-define`): `RUNS=3`, `SCENES=a,b`.
import 'package:flutter_test/flutter_test.dart';

// The shared benchmark code lives in the example app, so that the app can run it in a release build.
import '../example/lib/benchmark/harness.dart';
import '../example/lib/benchmark/matter_dart_world.dart';
import '../example/lib/benchmark/profile.dart';
import '../example/lib/benchmark/scenes.dart';

const int _runs = int.fromEnvironment('RUNS', defaultValue: 3);
const String _only = String.fromEnvironment('SCENES');

void main() {
  test('engine step profile', () {
    List<SceneSpec> scenes = profileScenes();
    if (_only.isNotEmpty) {
      final Set<String> names = _only.split(',').toSet();
      scenes = allScenes().where((SceneSpec scene) => names.contains(scene.name)).toList();
    }

    // ignore: avoid_print
    print('MODE $buildMode runs=$_runs');
    warmUpCompiler(matterDartWorld);

    final List<ProfileResult> results = <ProfileResult>[];
    for (final SceneSpec scene in scenes) {
      final ProfileResult result = profileScene(scene, runs: _runs);
      results.add(result);
      // ignore: avoid_print
      print(result.jsonLine);
      if (!result.matchesEngine) {
        // Reported, not fatal: the table marks the scene, and the other scenes stay usable.
        // ignore: avoid_print
        print(
          'WARNING the instrumented copy of the step loop (example/lib/benchmark/profile.dart) does not move the '
          'bodies of ${scene.name} exactly as Engine.update does. Its shares are approximate until the copy is '
          'brought up to date.',
        );
      }
    }
    // ignore: avoid_print
    print('\n${profileTable(results)}');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
