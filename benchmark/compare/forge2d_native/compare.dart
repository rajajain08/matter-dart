/// Runs every scene in matter_dart and in forge2d 0.15 (native Box2D v3) and prints the results.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:forge2d/forge2d.dart' show initializeForge2D;

import '../../../example/lib/benchmark/harness.dart';
import '../../../example/lib/benchmark/matter_dart_world.dart';
import '../../../example/lib/benchmark/scenes.dart';
import 'forge2d_world.dart';

const int _runs = int.fromEnvironment('RUNS', defaultValue: 5);
const String _only = String.fromEnvironment('SCENES');
const bool _capacity = bool.fromEnvironment('CAPACITY', defaultValue: true);
const int _maxSeconds = int.fromEnvironment('MAX_SECONDS', defaultValue: 45);
const int _pixelsPerMetre = int.fromEnvironment('PIXELS_PER_METRE', defaultValue: 20);

/// Times every scene in matter_dart, in Box2D v3 at its defaults and in Box2D v3 at its cheapest setting.
///
/// Options, each a `--dart-define`: `RUNS` (timed runs per scene, default 5), `SCENES` (comma separated names),
/// `CAPACITY=false` (skip the search for the largest scene that fits a frame), `PIXELS_PER_METRE` (default 20) and
/// `MAX_SECONDS` (default 45: an engine gets fewer runs of a scene once they would add up to more than this).
Future<void> runComparison() async {
  await initializeForge2D();

  List<SceneSpec> scenes = allScenes();
  if (_only.isNotEmpty) {
    final Set<String> names = _only.split(',').toSet();
    scenes = scenes.where((SceneSpec scene) => names.contains(scene.name)).toList();
  }

  BenchWorld box2dDefaults(SceneSpec scene) =>
      Forge2dNativeWorld(scene, Forge2dNativeConfig.defaults, pixelsPerMetre: _pixelsPerMetre.toDouble());
  BenchWorld box2dCheapest(SceneSpec scene) =>
      Forge2dNativeWorld(scene, Forge2dNativeConfig.cheapest, pixelsPerMetre: _pixelsPerMetre.toDouble());

  // ignore: avoid_print
  print('MODE $buildMode runs=$_runs pixelsPerMetre=$_pixelsPerMetre');
  warmUpCompiler(matterDartWorld);
  warmUpCompiler(box2dDefaults);

  final List<SceneResult> results = <SceneResult>[];
  for (final SceneSpec scene in scenes) {
    // The engines take turns scene by scene, so that a busy minute on the machine hits all of them.
    for (final SceneResult result in <SceneResult>[
      runScene(scene, matterDartWorld, engine: matterDartEngine, runs: _runs, maxSeconds: _maxSeconds.toDouble()),
      runScene(
        scene,
        box2dDefaults,
        engine: forge2dNativeEngine,
        config: Forge2dNativeConfig.defaults.name,
        runs: _runs,
        maxSeconds: _maxSeconds.toDouble(),
      ),
      runScene(
        scene,
        box2dCheapest,
        engine: forge2dNativeEngine,
        config: Forge2dNativeConfig.cheapest.name,
        runs: _runs,
        maxSeconds: _maxSeconds.toDouble(),
      ),
    ]) {
      results.add(result);
      // ignore: avoid_print
      print(result.jsonLine);
    }
  }
  // ignore: avoid_print
  print('\n${markdownTable(results)}');

  // How much the choice of scale matters to this engine: two scenes at three scales, default settings.
  if (_only.isEmpty) {
    for (final SceneSpec scene in scenes.where(
      (SceneSpec s) => s.name == 'circles-1000' || s.name == 'polygons-1000',
    )) {
      for (final double scale in <double>[20, 50, 100]) {
        final SceneResult result = runScene(
          scene,
          (SceneSpec s) => Forge2dNativeWorld(s, Forge2dNativeConfig.defaults, pixelsPerMetre: scale),
          engine: forge2dNativeEngine,
          config: '${scale.round()} units per metre',
          runs: math.min(_runs, 3),
          maxSeconds: _maxSeconds.toDouble(),
        );
        // ignore: avoid_print
        print('SCALE ${jsonEncode(result.toJson())}');
      }
    }
  }

  if (_capacity && _only.isEmpty) {
    for (final RainKind kind in <RainKind>[RainKind.circles, RainKind.polygons]) {
      for (final CapacityResult capacity in <CapacityResult>[
        ...findCapacity(kind, matterDartWorld, engine: matterDartEngine),
        ...findCapacity(kind, box2dDefaults, engine: forge2dNativeEngine, config: Forge2dNativeConfig.defaults.name),
        ...findCapacity(kind, box2dCheapest, engine: forge2dNativeEngine, config: Forge2dNativeConfig.cheapest.name),
      ]) {
        // ignore: avoid_print
        print(capacity.jsonLine);
      }
    }
  }
  // ignore: avoid_print
  print('BENCH-DONE');
}
