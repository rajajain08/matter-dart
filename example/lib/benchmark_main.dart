// The engine benchmark as an app, for numbers from a real build on a real device.
//
//   cd example
//   flutter run --release -t lib/benchmark_main.dart                 # any connected device
//   flutter build web --release -t lib/benchmark_main.dart           # then serve build/web
//   flutter build web --release --wasm -t lib/benchmark_main.dart
//
// It runs the scenes of `benchmark/engine_benchmark.dart` (they are defined in `lib/benchmark/scenes.dart`), shows
// the table as it fills in and prints it to the console, where `flutter run` and `flutter logs` show it.
// `benchmark/run_all.sh` builds this file for macOS and for the web and collects what it prints.
//
// Options (each a `--dart-define`):
//
//   RUNS=5              timed runs per scene; the median is reported
//   QUICK=true          a short list of scenes (use it on slow devices)
//   SCENES=a,b          only the scenes with these names
//   CAPACITY=false      skip the search for the largest scene that fits a frame
//   PROFILE=true        also time the phases of the step (on the web the page must be cross-origin isolated, or
//                       the browser's clock is too coarse for it)
//   EXIT_WHEN_DONE=true quit after the last line (desktop)
//   YIELD=false         time every run in one go, as the other harnesses do, instead of in slices of 100 ms with
//                       the event loop in between. The app then does not respond while a run lasts (seconds on a
//                       desktop, far longer on a phone, where the system may offer to close it), which is why
//                       slicing is the default. On a desktop both ways gave the same numbers.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'benchmark/harness.dart';
import 'benchmark/matter_dart_world.dart';
import 'benchmark/platform_io.dart' if (dart.library.js_interop) 'benchmark/platform_web.dart';
import 'benchmark/profile.dart';
import 'benchmark/scenes.dart';

const int _runs = int.fromEnvironment('RUNS', defaultValue: 5);
const bool _quick = bool.fromEnvironment('QUICK');
const String _only = String.fromEnvironment('SCENES');
const bool _capacity = bool.fromEnvironment('CAPACITY', defaultValue: true);
const bool _profile = bool.fromEnvironment('PROFILE');
const bool _exitWhenDone = bool.fromEnvironment('EXIT_WHEN_DONE');
const bool _yield = bool.fromEnvironment('YIELD', defaultValue: true);

void main() => runApp(const BenchmarkApp());

/// Runs the benchmark once and shows its report.
class BenchmarkApp extends StatefulWidget {
  /// Creates the app.
  const BenchmarkApp({super.key});

  @override
  State<BenchmarkApp> createState() => _BenchmarkAppState();
}

class _BenchmarkAppState extends State<BenchmarkApp> {
  final List<SceneResult> _results = <SceneResult>[];
  final List<CapacityResult> _capacities = <CapacityResult>[];
  final List<ProfileResult> _profiles = <ProfileResult>[];
  String _status = 'Starting';
  double _progress = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((Duration _) => _run());
  }

  void _log(String line) {
    // ignore: avoid_print
    print(line);
  }

  /// Shows [status] and gives the framework a moment to draw it.
  Future<void> _show(String status, [double? progress]) async {
    if (!mounted) return;
    setState(() {
      _status = status;
      if (progress != null) _progress = progress;
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  Future<void> _run() async {
    List<SceneSpec> scenes = _quick ? quickScenes() : allScenes();
    if (_only.isNotEmpty) {
      final Set<String> names = _only.split(',').toSet();
      scenes = allScenes().where((SceneSpec scene) => names.contains(scene.name)).toList();
    }
    final bool searchCapacity = _capacity && _only.isEmpty;
    const bool profile = _profile;
    final int stages = scenes.length + (searchCapacity ? 2 : 0) + (profile ? 1 : 0);

    _log('MODE $buildMode runs=$_runs timing=${_yield ? 'sliced' : 'continuous'} platform=${describePlatform()}');
    await _show('Warming up');
    warmUpCompiler(matterDartWorld);

    for (int i = 0; i < scenes.length; i++) {
      final SceneSpec scene = scenes[i];
      await _show('${scene.name} (${i + 1} of ${scenes.length})', i / stages);
      final SceneResult result =
          _yield
              ? await runSceneInSlices(
                scene,
                matterDartWorld,
                engine: matterDartEngine,
                runs: _runs,
                onRun: (int run) {
                  if (mounted) {
                    setState(() => _status = '${scene.name} (${i + 1} of ${scenes.length}), run ${run + 1}');
                  }
                },
              )
              : runScene(scene, matterDartWorld, engine: matterDartEngine, runs: _runs);
      _log(result.benchLine);
      _log(result.jsonLine);
      if (mounted) setState(() => _results.add(result));
    }

    if (searchCapacity) {
      int stage = scenes.length;
      for (final RainKind kind in <RainKind>[RainKind.circles, RainKind.polygons]) {
        final CapacitySearch search = CapacitySearch();
        for (int? n = search.next(); n != null; n = search.next()) {
          await _show('How many ${kind.name} fit a frame: trying $n', stage / stages);
          final SceneResult result =
              _yield
                  ? await runSceneInSlices(search.scene(kind, n), matterDartWorld, engine: matterDartEngine, runs: 1)
                  : runScene(search.scene(kind, n), matterDartWorld, engine: matterDartEngine, runs: 1);
          search.add(n, result.median);
        }
        for (final CapacityResult capacity in search.results(kind, engine: matterDartEngine)) {
          _log(capacity.jsonLine);
          if (mounted) setState(() => _capacities.add(capacity));
        }
        stage++;
      }
    }

    if (profile) {
      for (final SceneSpec scene in profileScenes()) {
        await _show('Profiling ${scene.name}', (stages - 1) / stages);
        final ProfileResult result = profileScene(scene, runs: 1);
        _log(result.jsonLine);
        if (mounted) setState(() => _profiles.add(result));
      }
    }

    _log('\n$_report');
    _log('BENCH-DONE');
    if (mounted) {
      setState(() {
        _status = 'Done';
        _progress = 1;
        _done = true;
      });
    }
    if (_exitWhenDone) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      exitProcess();
    }
  }

  String get _report {
    final StringBuffer out = StringBuffer();
    out.writeln('$matterDartEngine, $buildMode, ${describePlatform()}');
    out.writeln('Milliseconds per 1/60 s step, median of $_runs runs${_yield ? ', timed in slices of 100 ms' : ''}.');
    out.writeln();
    if (_results.isNotEmpty) {
      out.writeln('| Scene | Bodies | ms per step | min to max |');
      out.writeln('| --- | ---: | ---: | ---: |');
      for (final SceneResult result in _results) {
        out.writeln(
          '| ${result.scene.name} | ${result.scene.bodies.length} | ${formatMs(result.median)} | '
          '${formatMs(result.min)} to ${formatMs(result.max)} |',
        );
      }
    }
    if (_capacities.isNotEmpty) {
      out.writeln();
      for (final CapacityResult capacity in _capacities) {
        out.writeln(
          'About ${capacity.bodies} ${capacity.kind.name} fit a step of ${capacity.budgetMs.toStringAsFixed(1)} ms.',
        );
      }
    }
    if (_profiles.isNotEmpty) {
      out.writeln();
      out.write(profileTable(_profiles));
    }
    return out.toString();
  }

  @override
  Widget build(BuildContext context) {
    final String report = _report;
    return MaterialApp(
      title: 'matter_dart benchmark',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF4F46E5), brightness: Brightness.dark),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('matter_dart benchmark'),
          actions: <Widget>[
            IconButton(
              tooltip: 'Copy the report',
              icon: const Icon(Icons.copy),
              onPressed: () => Clipboard.setData(ClipboardData(text: report)),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: LinearProgressIndicator(value: _done ? 1 : _progress),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(_status, key: const ValueKey<String>('benchmark-status')),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  report,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
