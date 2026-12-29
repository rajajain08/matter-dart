/// The timing loop, shared by every Dart harness, so that each engine is measured by the same code.
///
/// An engine takes part by implementing [BenchWorld]. This file knows nothing about any engine.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'scenes.dart';

/// A scene built in one engine.
abstract class BenchWorld {
  /// Advances the simulation by one frame of [frameDelta] milliseconds, with the sub-steps the scene asks for.
  void step();

  /// Writes the position of every non-static body, in the order of [SceneSpec.bodies], as x, y pairs in world
  /// units (pixels) into [xy].
  void readPositions(Float64List xy);

  /// Number of non-static bodies that are awake.
  int get awakeCount;

  /// Number of touching contact pairs the engine currently tracks, or -1 if the engine does not say.
  int get contactCount;

  /// Releases what the world holds outside the Dart heap. Engines written in Dart have nothing to release.
  void dispose() {}
}

/// Builds a [BenchWorld] from a scene.
typedef WorldFactory = BenchWorld Function(SceneSpec scene);

/// Which compiler and runtime the benchmark is running under.
String get buildMode {
  if (const bool.fromEnvironment('dart.tool.dart2wasm')) return 'web-wasm';
  if (identical(0, 0.0)) return 'web-js';
  if (const bool.fromEnvironment('dart.vm.product')) return 'aot';
  bool asserts = false;
  assert(() {
    asserts = true;
    return true;
  }());
  return asserts ? 'jit' : 'jit-noasserts';
}

/// The state of a scene at one moment, measured the same way for every engine.
class SceneStats {
  /// Creates stats.
  const SceneStats({
    required this.dynamicBodies,
    required this.inside,
    required this.finite,
    required this.meanY,
    required this.topY,
    required this.maxSpeed,
    required this.meanSpeed,
    required this.awake,
    required this.contacts,
  });

  /// Number of non-static bodies.
  final int dynamicBodies;

  /// How many of them are inside the box.
  final int inside;

  /// Whether every coordinate is a finite number.
  final bool finite;

  /// Mean height of the bodies above the floor, as a fraction of the box height (0 = on the floor).
  final double meanY;

  /// Height of the pile: where the highest of the lowest 98 % of bodies is, as a fraction of the box height.
  final double topY;

  /// Fastest body, in world units per second, over the last frame.
  final double maxSpeed;

  /// Mean speed, in world units per second, over the last frame.
  final double meanSpeed;

  /// Bodies awake.
  final int awake;

  /// Touching contact pairs, or -1.
  final int contacts;

  /// The stats as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'dynamicBodies': dynamicBodies,
    'inside': inside,
    'finite': finite,
    'meanY': _round(meanY, 4),
    'topY': _round(topY, 4),
    'maxSpeed': _round(maxSpeed, 2),
    'meanSpeed': _round(meanSpeed, 3),
    'awake': awake,
    'contacts': contacts,
  };
}

double _round(double value, int digits) => value.isFinite ? double.parse(value.toStringAsFixed(digits)) : -1;

/// Steps [world] once and describes where its bodies are and how fast they moved during that frame.
SceneStats measureStats(SceneSpec scene, BenchWorld world) {
  final int n = scene.dynamicCount;
  final Float64List before = Float64List(n * 2);
  final Float64List after = Float64List(n * 2);
  world.readPositions(before);
  world.step();
  world.readPositions(after);

  int inside = 0;
  bool finite = true;
  double sumY = 0;
  double maxMove = 0;
  double sumMove = 0;
  final Float64List heights = Float64List(n);
  for (int i = 0; i < n; i++) {
    final double x = after[i * 2];
    final double y = after[i * 2 + 1];
    if (!x.isFinite || !y.isFinite) {
      finite = false;
      continue;
    }
    if (x >= 0 && x <= scene.width && y >= 0 && y <= scene.height) inside++;
    final double height = (scene.height - y) / scene.height;
    heights[i] = height;
    sumY += height;
    final double dx = x - before[i * 2];
    final double dy = y - before[i * 2 + 1];
    final double move = math.sqrt(dx * dx + dy * dy);
    if (move > maxMove) maxMove = move;
    sumMove += move;
  }
  heights.sort();
  final double top = n == 0 ? 0 : heights[((n - 1) * 0.98).floor()];
  const double framesPerSecond = 1000 / frameDelta;

  return SceneStats(
    dynamicBodies: n,
    inside: inside,
    finite: finite,
    meanY: n == 0 ? 0 : sumY / n,
    topY: top,
    maxSpeed: maxMove * framesPerSecond,
    meanSpeed: n == 0 ? 0 : sumMove / n * framesPerSecond,
    awake: world.awakeCount,
    contacts: world.contactCount,
  );
}

/// The timings of one scene in one engine.
class SceneResult {
  /// Creates a result.
  SceneResult({
    required this.engine,
    required this.config,
    required this.scene,
    required this.settleMs,
    required this.stepMs,
    required this.stats,
  });

  /// Engine name and version, for example `matter_dart 2.0.0`.
  final String engine;

  /// How the engine was configured, for example `defaults`.
  final String config;

  /// The scene.
  final SceneSpec scene;

  /// Milliseconds per frame during the warm-up frames (bodies falling and colliding), one entry per run.
  final List<double> settleMs;

  /// Milliseconds per frame during the timed frames, one entry per run.
  final List<double> stepMs;

  /// The state of the scene after the last timed frame of the last run.
  final SceneStats stats;

  /// Median of [stepMs].
  double get median => medianOf(stepMs);

  /// Median of [settleMs].
  double get settleMedian => medianOf(settleMs);

  /// Smallest of [stepMs].
  double get min => stepMs.reduce((double a, double b) => a < b ? a : b);

  /// Largest of [stepMs].
  double get max => stepMs.reduce((double a, double b) => a > b ? a : b);

  /// The line the original benchmark printed, with the median over the runs.
  String get benchLine =>
      'BENCH ${scene.name.padRight(22)} bodies=${scene.bodies.length.toString().padLeft(4)}  '
      '${median.toStringAsFixed(3)} ms/step';

  /// One machine-readable line; `benchmark/tool/make_results.dart` builds the report from these.
  String get jsonLine => 'RESULT ${jsonEncode(toJson())}';

  /// The result as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'engine': engine,
    'config': config,
    'mode': buildMode,
    'scene': scene.name,
    'description': scene.description,
    'checksum': scene.checksum,
    'bodies': scene.bodies.length,
    'constraints': scene.constraints.length,
    'warmup': scene.warmup,
    'steps': scene.steps,
    'median': _round(median, 4),
    'min': _round(min, 4),
    'max': _round(max, 4),
    'settleMedian': _round(settleMedian, 4),
    'runs': <double>[for (final double ms in stepMs) _round(ms, 4)],
    'stats': stats.toJson(),
  };
}

/// The middle value of [values] (the mean of the two middle values for an even count).
double medianOf(List<double> values) {
  final List<double> sorted = <double>[...values]..sort();
  final int mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

/// Builds [scene] with [factory] and times it [runs] times.
///
/// Every run builds a fresh world, simulates [SceneSpec.warmup] frames, then times [SceneSpec.steps] frames with one
/// stopwatch around the whole loop. The scene is deterministic, so the runs do the same work and differ only by
/// what else the machine was doing.
///
/// With [maxSeconds] the runs stop early (after at least one) once another run would take the scene past that many
/// seconds: an engine that needs a minute per run is timed once, not five times. The result lists the runs made.
SceneResult runScene(
  SceneSpec scene,
  WorldFactory factory, {
  required String engine,
  String config = 'defaults',
  int runs = 5,
  double? maxSeconds,
}) {
  final List<double> settle = <double>[];
  final List<double> timed = <double>[];
  late SceneStats stats;
  final Stopwatch watch = Stopwatch();
  final Stopwatch total = Stopwatch()..start();

  for (int run = 0; run < runs; run++) {
    final BenchWorld world = factory(scene);

    watch
      ..reset()
      ..start();
    for (int i = 0; i < scene.warmup; i++) {
      world.step();
    }
    watch.stop();
    settle.add(scene.warmup == 0 ? 0 : watch.elapsedMicroseconds / 1000 / scene.warmup);

    watch
      ..reset()
      ..start();
    for (int i = 0; i < scene.steps; i++) {
      world.step();
    }
    watch.stop();
    timed.add(watch.elapsedMicroseconds / 1000 / scene.steps);

    final bool last =
        run == runs - 1 || (maxSeconds != null && total.elapsedMicroseconds / 1e6 * (run + 2) / (run + 1) > maxSeconds);
    if (last) stats = measureStats(scene, world);
    world.dispose();
    if (last) break;
  }

  return SceneResult(engine: engine, config: config, scene: scene, settleMs: settle, stepMs: timed, stats: stats);
}

/// [runScene] for a thread that must not be blocked for long: the UI thread of an app, a browser tab.
///
/// The frames are simulated in slices of about [sliceMs] milliseconds. Between slices the stopwatch is stopped and
/// the event loop gets a turn, so the app can draw a frame and the platform does not report it as hung. Only the
/// time spent inside the slices is counted. [onRun] is called before every run with its index.
Future<SceneResult> runSceneInSlices(
  SceneSpec scene,
  WorldFactory factory, {
  required String engine,
  String config = 'defaults',
  int runs = 5,
  int sliceMs = 100,
  void Function(int run)? onRun,
}) async {
  final List<double> settle = <double>[];
  final List<double> timed = <double>[];
  late SceneStats stats;

  Future<double> frames(BenchWorld world, int count) async {
    if (count == 0) return 0;
    final Stopwatch watch = Stopwatch();
    int done = 0;
    while (done < count) {
      watch.start();
      final int sliceEnd = watch.elapsedMicroseconds + sliceMs * 1000;
      do {
        world.step();
        done++;
      } while (done < count && watch.elapsedMicroseconds < sliceEnd);
      watch.stop();
      if (done < count) await Future<void>.delayed(Duration.zero);
    }
    return watch.elapsedMicroseconds / 1000 / count;
  }

  for (int run = 0; run < runs; run++) {
    onRun?.call(run);
    await Future<void>.delayed(Duration.zero);
    final BenchWorld world = factory(scene);
    settle.add(await frames(world, scene.warmup));
    timed.add(await frames(world, scene.steps));
    if (run == runs - 1) stats = measureStats(scene, world);
    world.dispose();
  }

  return SceneResult(engine: engine, config: config, scene: scene, settleMs: settle, stepMs: timed, stats: stats);
}

/// Runs a couple of small scenes without reporting them, so that a JIT compiler has compiled the engine before the
/// first measured scene.
void warmUpCompiler(WorldFactory factory) {
  for (final SceneSpec scene in <SceneSpec>[
    rain(RainKind.mixed, 300, seed: 99),
    rain(RainKind.mixed, 300, seed: 98, sleeping: true),
    compounds(60),
    cloth(12, 8),
  ]) {
    final BenchWorld world = factory(scene);
    for (int i = 0; i < 400; i++) {
      world.step();
    }
    world.dispose();
  }
}

/// The result of a [findCapacity] search.
class CapacityResult {
  /// Creates a result.
  CapacityResult({
    required this.engine,
    required this.config,
    required this.kind,
    required this.budgetMs,
    required this.bodies,
    required this.samples,
  });

  /// Engine name and version.
  final String engine;

  /// How the engine was configured.
  final String config;

  /// What the scene was made of.
  final RainKind kind;

  /// The time one frame of simulation was allowed to take.
  final double budgetMs;

  /// The largest body count measured that stayed within the budget. 0 if even the smallest scene did not.
  final int bodies;

  /// Every body count that was measured, with its milliseconds per frame.
  final Map<int, double> samples;

  /// One machine-readable line for the report.
  String get jsonLine => 'CAPACITY ${jsonEncode(toJson())}';

  /// The result as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'engine': engine,
    'config': config,
    'mode': buildMode,
    'kind': kind.name,
    'budgetMs': _round(budgetMs, 3),
    'bodies': bodies,
    'samples': <String, double>{
      for (final MapEntry<int, double> sample in samples.entries) '${sample.key}': _round(sample.value, 3),
    },
  };
}

/// The search behind [findCapacity], one measurement at a time, so that a caller can run the measurements however
/// it has to (in one go, or in slices on a UI thread).
///
/// ```dart
/// final CapacitySearch search = CapacitySearch();
/// for (int? n = search.next(); n != null; n = search.next()) {
///   search.add(n, measure(n));
/// }
/// ```
class CapacitySearch {
  /// Creates a search for the largest body count whose frame fits each of [budgetsMs].
  CapacitySearch({
    this.budgetsMs = const <double>[frameDelta, frameDelta / 2],
    this.start = 500,
    this.limit = 64000,
    this.warmup = 240,
    this.steps = 120,
  });

  /// The frame budgets, in milliseconds.
  final List<double> budgetsMs;

  /// The first body count that is measured.
  final int start;

  /// The search never measures more bodies than this.
  final int limit;

  /// Frames simulated before the stopwatch starts.
  final int warmup;

  /// Frames that are timed.
  final int steps;

  /// Milliseconds per frame of every body count measured so far.
  final Map<int, double> samples = <int, double>{};

  /// The scene to measure for a body count: `rain(kind, n)` with this search's [warmup] and [steps].
  SceneSpec scene(RainKind kind, int n) {
    final SceneSpec base = rain(kind, n, seed: 21);
    return SceneSpec(
      name: base.name,
      description: base.description,
      width: base.width,
      height: base.height,
      bodies: base.bodies,
      warmup: warmup,
      steps: steps,
    );
  }

  /// Records that a scene of [n] bodies took [ms] milliseconds per frame.
  void add(int n, double ms) => samples[n] = ms;

  (int, int) _bracket(double budget) {
    int low = 0;
    int high = 0;
    final List<int> counts = samples.keys.toList()..sort();
    for (final int n in counts) {
      if (samples[n]! <= budget) {
        low = n;
      } else {
        high = n;
        break;
      }
    }
    return (low, high);
  }

  /// The next body count to measure, or null when every budget is answered.
  ///
  /// The count is doubled from [start] until the largest budget is exceeded (or [limit] is reached); then each
  /// budget is narrowed by bisection until its answer is known to within 5 %.
  int? next() {
    final double largest = budgetsMs.reduce((double a, double b) => a > b ? a : b);
    for (int n = start; n <= limit; n *= 2) {
      final double? ms = samples[n];
      if (ms == null) return n;
      if (ms > largest) break;
    }
    for (final double budget in budgetsMs) {
      final (int low, int high) = _bracket(budget);
      // Every measured count fits: the doubling stopped at the limit.
      if (high == 0) continue;
      if (high - low <= 50 || (high - low) / high <= 0.05) continue;
      final int mid = ((low + high) / 2 / 50).round() * 50;
      if (mid > low && mid < high && !samples.containsKey(mid)) return mid;
    }
    return null;
  }

  /// The largest measured body count within [budget] milliseconds per frame. 0 if even [start] bodies did not fit.
  int answer(double budget) => _bracket(budget).$1;

  /// The answers as [CapacityResult]s, one per budget.
  List<CapacityResult> results(RainKind kind, {required String engine, String config = 'defaults'}) => <CapacityResult>[
    for (final double budget in budgetsMs)
      CapacityResult(
        engine: engine,
        config: config,
        kind: kind,
        budgetMs: budget,
        bodies: answer(budget),
        samples: Map<int, double>.of(samples),
      ),
  ];
}

/// Finds how many bodies of [kind] fit into a frame: see [CapacitySearch].
///
/// For a body count n the scene is `rain(kind, n)`, simulated for 240 frames and then timed for 120. One timing per
/// count: expect the answer to move by a few percent between runs.
List<CapacityResult> findCapacity(
  RainKind kind,
  WorldFactory factory, {
  required String engine,
  String config = 'defaults',
  CapacitySearch? search,
}) {
  search ??= CapacitySearch();
  final Stopwatch watch = Stopwatch();
  for (int? n = search.next(); n != null; n = search.next()) {
    final SceneSpec scene = search.scene(kind, n);
    final BenchWorld world = factory(scene);
    for (int i = 0; i < scene.warmup; i++) {
      world.step();
    }
    watch
      ..reset()
      ..start();
    for (int i = 0; i < scene.steps; i++) {
      world.step();
    }
    watch.stop();
    world.dispose();
    search.add(n, watch.elapsedMicroseconds / 1000 / scene.steps);
  }
  return search.results(kind, engine: engine, config: config);
}

/// Formats [results] as a Markdown table: one row per scene, one column per (engine, config) in order of first
/// appearance.
String markdownTable(List<SceneResult> results) {
  final List<String> columns = <String>[];
  final List<SceneSpec> scenes = <SceneSpec>[];
  final Map<String, SceneResult> cells = <String, SceneResult>{};
  for (final SceneResult result in results) {
    final String column = result.config == 'defaults' ? result.engine : '${result.engine} (${result.config})';
    if (!columns.contains(column)) columns.add(column);
    if (!scenes.any((SceneSpec scene) => scene.name == result.scene.name)) scenes.add(result.scene);
    cells['${result.scene.name}|$column'] = result;
  }

  final StringBuffer out = StringBuffer();
  out.writeln('| Scene | Bodies | ${columns.join(' | ')} |');
  out.writeln('| --- | ---: | ${columns.map((String _) => '---:').join(' | ')} |');
  for (final SceneSpec scene in scenes) {
    final Iterable<String> values = columns.map((String column) {
      final SceneResult? result = cells['${scene.name}|$column'];
      return result == null ? '' : formatMs(result.median);
    });
    out.writeln('| `${scene.name}` | ${scene.bodies.length} | ${values.join(' | ')} |');
  }
  return out.toString();
}

/// Formats a duration in milliseconds with three significant digits.
String formatMs(double ms) {
  if (ms >= 100) return ms.toStringAsFixed(0);
  if (ms >= 10) return ms.toStringAsFixed(1);
  if (ms >= 1) return ms.toStringAsFixed(2);
  return ms.toStringAsFixed(3);
}
