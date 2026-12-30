// Builds benchmark/RESULTS.md from the logs the harnesses wrote. `benchmark/run_all.sh` calls it:
//
//   dart run benchmark/tool/make_results.dart benchmark/.cache benchmark/RESULTS.md
//
// Every harness prints one line per measurement: `RESULT {json}`, `CAPACITY {json}`, `PROFILE {json}` or
// `SCALE {json}`. This script only arranges them into tables. It measures nothing and rounds only for display.
import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

/// Everything one harness run printed.
class Source {
  Source(this.name, this.modified);

  final String name;
  final DateTime modified;
  final List<Json> results = <Json>[];
  final List<Json> capacities = <Json>[];
  final List<Json> profiles = <Json>[];
  final List<Json> scales = <Json>[];
  String browser = '';
  String pixelsPerMetre = '';

  String get mode => results.isEmpty ? '' : results.first['mode'] as String;

  Json? result(String scene, {String? enginePrefix, String? config}) {
    for (final Json r in results) {
      if (r['scene'] != scene) continue;
      if (enginePrefix != null && !(r['engine'] as String).startsWith(enginePrefix)) continue;
      if (config != null && r['config'] != config) continue;
      return r;
    }
    return null;
  }

  /// The (engine, config) pairs in this log, in order of first appearance.
  List<(String, String)> get columns {
    final List<(String, String)> out = <(String, String)>[];
    for (final Json r in results) {
      final (String, String) key = (r['engine'] as String, r['config'] as String);
      if (!out.contains(key)) out.add(key);
    }
    return out;
  }
}

Map<String, Source> readLogs(Directory cache) {
  final Map<String, Source> sources = <String, Source>{};
  final List<File> logs =
      cache.listSync().whereType<File>().where((File f) => f.path.endsWith('.log')).toList()
        ..sort((File a, File b) => a.path.compareTo(b.path));
  for (final File file in logs) {
    final String name = file.uri.pathSegments.last.replaceAll('.log', '');
    if (name.startsWith('build_')) continue;
    final Source source = Source(name, file.lastModifiedSync());
    for (final String line in file.readAsLinesSync()) {
      void take(String keyword, List<Json> into) {
        final int at = line.indexOf('$keyword {');
        if (at < 0) return;
        try {
          into.add(jsonDecode(line.substring(at + keyword.length + 1)) as Json);
        } on FormatException {
          // A line cut short by a crash or a kill: leave it out.
        }
      }

      take('RESULT', source.results);
      take('CAPACITY', source.capacities);
      take('PROFILE', source.profiles);
      take('SCALE', source.scales);
      final RegExpMatch? scale = RegExp(r'MODE .*pixelsPerMetre=(\d+)').firstMatch(line);
      if (scale != null) source.pixelsPerMetre = scale.group(1)!;
      final int browser = line.indexOf('BROWSER ');
      if (browser >= 0) source.browser = line.substring(browser + 8).trim();
    }
    if (source.results.isNotEmpty || source.profiles.isNotEmpty) sources[name] = source;
  }
  return sources;
}

String ms(num? value) {
  if (value == null) return '';
  final double v = value.toDouble();
  if (v >= 100) return v.toStringAsFixed(0);
  if (v >= 10) return v.toStringAsFixed(1);
  if (v >= 1) return v.toStringAsFixed(2);
  return v.toStringAsFixed(3);
}

/// How many times longer [other] takes than [base]: `3.2x`.
String times(num? other, num? base) {
  if (other == null || base == null || base == 0) return '';
  final double ratio = other / base;
  return ratio >= 10 ? '${ratio.toStringAsFixed(0)}x' : '${ratio.toStringAsFixed(1)}x';
}

String table(List<String> header, List<List<String>> rows, {int leftColumns = 1}) {
  final StringBuffer out = StringBuffer();
  out.writeln('| ${header.join(' | ')} |');
  out.writeln('| ${<String>[for (int i = 0; i < header.length; i++) i < leftColumns ? '---' : '---:'].join(' | ')} |');
  for (final List<String> row in rows) {
    out.writeln('| ${row.join(' | ')} |');
  }
  return out.toString();
}

const Map<String, String> modeNames = <String, String>{
  'jit': 'JIT test runner',
  'jit-noasserts': 'JIT',
  'aot': 'macOS release (AOT)',
  'web-js': 'Web, dart2js',
  'web-wasm': 'Web, WebAssembly',
};

bool hasCircleContacts(String scene) =>
    scene.startsWith('circles') || scene.startsWith('mixed') || scene.startsWith('pile');

String day(DateTime time) =>
    '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} '
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

void main(List<String> arguments) {
  if (arguments.length != 2) {
    stderr.writeln('usage: dart run benchmark/tool/make_results.dart <log folder> <output.md>');
    exitCode = 64;
    return;
  }
  final Directory cache = Directory(arguments[0]);
  final Map<String, Source> sources = readLogs(cache);
  if (sources.isEmpty) {
    stderr.writeln('No results in ${cache.path}. Run benchmark/run_all.sh first.');
    exitCode = 1;
    return;
  }

  final Map<String, String> machine = <String, String>{};
  final File machineFile = File('${cache.path}/machine.txt');
  if (machineFile.existsSync()) {
    for (final String line in machineFile.readAsLinesSync()) {
      final int at = line.indexOf('=');
      if (at > 0) machine[line.substring(0, at)] = line.substring(at + 1);
    }
  }

  // The scenes, in the order the first matter_dart log lists them.
  final List<Json> scenes = <Json>[];
  for (final Source source in sources.values) {
    for (final Json r in source.results) {
      if (!scenes.any((Json s) => s['scene'] == r['scene'])) scenes.add(r);
    }
  }
  final Source? jit = sources['matter_dart_jit'];
  final Source? aot = sources['matter_dart_aot'];
  final Source? webJs = sources['matter_dart_web_js'];
  final Source? webWasm = sources['matter_dart_web_wasm'];
  final Source? matter20 = sources['matterjs_0.20'];
  final Source? matter17 = sources['matterjs_0.17'];
  final Source? matter20Chrome = sources['matterjs_0.20_chrome'];
  final Source? matter17Chrome = sources['matterjs_0.17_chrome'];
  final Source? forgeDart = sources['forge2d_dart_aot'] ?? sources['forge2d_dart_jit'];
  final Source? forgeNative = sources['forge2d_native_aot'] ?? sources['forge2d_native_jit'];
  final Source? previous = sources['matter_dart_1_0_aot'] ?? sources['matter_dart_1_0_jit'];
  final Source? native = aot ?? jit;
  final String chrome = webJs?.browser ?? webWasm?.browser ?? '';

  final StringBuffer out = StringBuffer();
  out.writeln('# matter_dart benchmarks');
  out.writeln();
  out.writeln(
    'Written by `benchmark/run_all.sh` on ${machine['date'] ?? day(DateTime.now())}. Do not edit this file: '
    'rerun the script.',
  );
  out.writeln();
  out.writeln('All numbers are **milliseconds per simulation step of 1/60 s; lower is better**. A 60 fps frame is');
  out.writeln('16.7 ms long, and the step has to share it with building, layout and painting.');
  out.writeln();

  // --- Machine --------------------------------------------------------------------------------------------------
  out.writeln('## Machine');
  out.writeln();
  out.write(
    table(
      <String>['', ''],
      <List<String>>[
        <String>['CPU', '${machine['cpu'] ?? '?'} (${machine['cores'] ?? '?'})'],
        <String>['Memory', machine['memory'] ?? '?'],
        <String>['OS', machine['os'] ?? '?'],
        <String>['Flutter', machine['flutter'] ?? '?'],
        <String>['Dart', machine['dart'] ?? '?'],
        <String>['Node', machine['node'] ?? '?'],
        if (chrome.isNotEmpty) <String>['Chrome', '$chrome (headless)'],
        <String>['Load average when the run started', machine['load'] ?? '?'],
      ],
      leftColumns: 2,
    ),
  );
  out.writeln();
  out.writeln('Logs this report was built from:');
  out.writeln();
  out.write(
    table(
      <String>['Log', 'Written', 'Measurements'],
      <List<String>>[
        for (final Source source in sources.values)
          <String>[
            '`${source.name}.log`',
            day(source.modified),
            '${source.results.length + source.capacities.length + source.profiles.length + source.scales.length}',
          ],
      ],
      leftColumns: 2,
    ),
  );
  out.writeln();

  // --- Method ---------------------------------------------------------------------------------------------------
  out.writeln('## Method');
  out.writeln();
  out.writeln('- **One description of every scene** (`example/lib/benchmark/scenes.dart`). The Dart harnesses build');
  out.writeln('  their worlds from it directly; Matter.js reads the same description as JSON. Each result carries a');
  out.writeln('  checksum of the scene it simulated.');
  out.writeln('- **A run** builds a fresh world, simulates the warm-up frames without timing them (bodies fall and');
  out.writeln('  pile up), then times the following frames with one clock around the whole loop. The first six');
  out.writeln('  scenes use 60 warm-up and 300 timed frames, as the benchmark always has; the others 240 and 240.');
  out.writeln('- **The number reported** is the median of ${machine['runs'] ?? 'several'} runs. Scenes are');
  out.writeln('  deterministic, so runs differ only by what else the machine was doing; see [Noise](#noise).');
  out.writeln('- **matter_dart runs with its defaults**: 6 position, 4 velocity and 2 constraint iterations, one');
  out.writeln('  sub-step, sleeping off unless the scene name says otherwise. Matter.js has the same defaults.');
  out.writeln('- **Circles.** matter_dart collides true circles. Matter.js has none: `Bodies.circle` makes a polygon');
  out.writeln('  of 10 to 14 sides for these radii. Scenes with circle contacts are therefore reported apart from');
  out.writeln('  the scenes where both engines do the same work.');
  out.writeln('- **The JIT column** is `flutter test` with assertions on: good for before and after, not for');
  out.writeln('  budgets. Release numbers come from a macOS app (AOT) and from web builds in headless Chrome.');
  out.writeln();
  out.writeln('The scenes:');
  out.writeln();
  out.write(
    table(
      <String>['Scene', 'Bodies', 'Constraints', 'What'],
      <List<String>>[
        for (final Json s in scenes)
          <String>['`${s['scene']}`', '${s['bodies']}', '${s['constraints']}', '${s['description']}'],
      ],
    ).replaceFirst('| --- | ---: | ---: | ---: |', '| --- | ---: | ---: | --- |'),
  );
  out.writeln();

  // Scene identity.
  final List<String> mismatches = <String>[];
  for (final Json s in scenes) {
    final Set<String> sums = <String>{};
    for (final Source source in sources.values) {
      for (final Json r in source.results) {
        if (r['scene'] == s['scene']) sums.add(r['checksum'] as String);
      }
    }
    if (sums.length > 1) mismatches.add('`${s['scene']}`');
  }
  out.writeln(
    mismatches.isEmpty
        ? 'Scene checksums agree across all ${sources.length} logs: every harness simulated the same scenes.'
        : '**WARNING: scene checksums differ between harnesses for ${mismatches.join(', ')}. Those rows do not '
            'compare like with like.**',
  );
  out.writeln();

  // --- 1. matter_dart by build ----------------------------------------------------------------------------------
  final List<Source> builds = <Source?>[jit, aot, webJs, webWasm].whereType<Source>().toList();
  if (builds.isNotEmpty) {
    out.writeln('## matter_dart, by build');
    out.writeln();
    out.write(
      table(
        <String>['Scene', 'Bodies', for (final Source b in builds) modeNames[b.mode] ?? b.mode],
        <List<String>>[
          for (final Json s in scenes)
            if (builds.any((Source b) => b.result(s['scene'] as String) != null))
              <String>[
                '`${s['scene']}`',
                '${s['bodies']}',
                for (final Source b in builds) ms(b.result(s['scene'] as String)?['median'] as num?),
              ],
        ],
      ),
    );
    out.writeln();
  }

  // --- matter_dart 1.0.0 ----------------------------------------------------------------------------------------
  if (previous != null) {
    // The current package in the same build mode, from another process.
    final Source? current =
        previous.mode == 'aot'
            ? (aot ?? sources['forge2d_dart_aot'] ?? sources['forge2d_native_aot'])
            : (jit ?? sources['forge2d_dart_jit'] ?? sources['forge2d_native_jit']);
    out.writeln('## matter_dart 2.0 and the published 1.0.0');
    out.writeln();
    out.writeln('The same scenes in matter_dart 1.0.0 from pub.dev (`benchmark/compare/matter_dart_1_0`), same build');
    out.writeln('mode (${modeNames[previous.mode] ?? previous.mode}), separate processes. 1.0.0 collides circles as');
    out.writeln('polygons of 4 to 6 sides; 2.0 collides true circles.');
    out.writeln();
    out.write(
      table(
        <String>['Scene', 'Bodies', 'matter_dart 1.0.0', 'matter_dart 2.0', '1.0.0 / 2.0'],
        <List<String>>[
          for (final Json s in scenes)
            if (previous.result(s['scene'] as String) != null)
              <String>[
                '`${s['scene']}`',
                '${s['bodies']}',
                ms(previous.result(s['scene'] as String)?['median'] as num?),
                ms(current?.result(s['scene'] as String, enginePrefix: 'matter_dart 2')?['median'] as num?),
                times(
                  previous.result(s['scene'] as String)?['median'] as num?,
                  current?.result(s['scene'] as String, enginePrefix: 'matter_dart 2')?['median'] as num?,
                ),
              ],
        ],
      ),
    );
    out.writeln();
  }

  // --- Capacity -------------------------------------------------------------------------------------------------
  final List<List<String>> capacityRows = <List<String>>[];
  void capacityRow(String label, Source? source, {String? enginePrefix, String? config}) {
    if (source == null) return;
    String cell(String kind, bool whole) {
      for (final Json c in source.capacities) {
        if (c['kind'] != kind) continue;
        if (enginePrefix != null && !(c['engine'] as String).startsWith(enginePrefix)) continue;
        if (config != null && c['config'] != config) continue;
        final bool isWhole = (c['budgetMs'] as num) > 12;
        if (isWhole == whole) return '${c['bodies']}';
      }
      return '';
    }

    final List<String> row = <String>[
      label,
      cell('circles', false),
      cell('circles', true),
      cell('polygons', false),
      cell('polygons', true),
    ];
    if (row.skip(1).any((String c) => c.isNotEmpty)) capacityRows.add(row);
  }

  for (final Source b in builds) {
    capacityRow('matter_dart, ${modeNames[b.mode] ?? b.mode}', b, enginePrefix: 'matter_dart');
  }
  capacityRow('Matter.js 0.20.0, Node', matter20);
  capacityRow('Matter.js 0.20.0, Chrome', matter20Chrome);
  capacityRow('Matter.js 0.17.1, Node', matter17);
  capacityRow('Matter.js 0.17.1, Chrome', matter17Chrome);
  for (final Source? compare in <Source?>[forgeDart, forgeNative]) {
    if (compare == null) continue;
    for (final (String engine, String config) in compare.columns) {
      if (engine.startsWith('matter_dart')) continue;
      capacityRow(
        '$engine${config == 'defaults' ? '' : ', $config'}, ${modeNames[compare.mode] ?? compare.mode}',
        compare,
        enginePrefix: engine,
        config: config,
      );
    }
  }
  if (capacityRows.isNotEmpty) {
    out.writeln('## How many bodies fit a frame');
    out.writeln();
    out.writeln('The largest pile whose step stays within half a 60 fps frame (8.3 ms, leaving the other half to');
    out.writeln('Flutter) and within a whole frame (16.7 ms, physics alone). The scene is the `circles-N` or');
    out.writeln('`polygons-N` pile at growing N: 240 frames to settle, 120 timed, one run per size, bisected to');
    out.writeln('within 5 %. Read the answers as "about".');
    out.writeln();
    out.write(
      table(<String>[
        'Engine and build',
        'Circles in 8.3 ms',
        'Circles in 16.7 ms',
        'Polygons in 8.3 ms',
        'Polygons in 16.7 ms',
      ], capacityRows),
    );
    out.writeln();
  }

  // --- 2. Matter.js ---------------------------------------------------------------------------------------------
  if (matter20 != null || matter17 != null || matter20Chrome != null) {
    out.writeln('## matter_dart and Matter.js');
    out.writeln();
    out.writeln(
      'matter_dart is a port of Matter.js 0.17. Matter.js 0.20 has since replaced the broadphase grid with a',
    );
    out.writeln('sort-and-sweep and reworked how collisions are cached. Two comparisons: each engine where it runs');
    out.writeln('best (matter_dart as a native release build, Matter.js under Node ${machine['node'] ?? ''}), and');
    out.writeln('both in the same browser. The ratio columns say how many times longer Matter.js 0.20 takes than');
    out.writeln('matter_dart: above 1x matter_dart is faster, below 1x Matter.js is.');
    out.writeln();

    void matterTables(String heading, List<(String, Source?, String?)> columns, List<(String, int, int)> ratios) {
      final List<(String, Source, String?)> present = <(String, Source, String?)>[
        for (final (String, Source?, String?) c in columns)
          if (c.$2 != null) (c.$1, c.$2!, c.$3),
      ];
      if (present.length < 2) return;
      out.writeln('### $heading');
      out.writeln();
      for (final bool circles in <bool>[true, false]) {
        out.writeln(
          circles
              ? 'Scenes with circle contacts (true circles in matter_dart, 10 to 14 sided polygons in Matter.js):'
              : 'Polygon, compound and constraint scenes (the same work in both engines):',
        );
        out.writeln();
        final List<List<String>> rows = <List<String>>[];
        for (final Json s in scenes) {
          final String name = s['scene'] as String;
          if (hasCircleContacts(name) != circles) continue;
          num? value(int column) {
            if (column >= columns.length || columns[column].$2 == null) return null;
            return columns[column].$2!.result(name, enginePrefix: columns[column].$3)?['median'] as num?;
          }

          rows.add(<String>[
            '`$name`',
            '${s['bodies']}',
            for (final (String, Source, String?) c in present)
              ms(c.$2.result(name, enginePrefix: c.$3)?['median'] as num?),
            for (final (String, int, int) r in ratios)
              if (columns[r.$2].$2 != null && columns[r.$3].$2 != null) times(value(r.$2), value(r.$3)),
          ]);
        }
        out.write(
          table(<String>[
            'Scene',
            'Bodies',
            for (final (String, Source, String?) c in present) c.$1,
            for (final (String, int, int) r in ratios)
              if (columns[r.$2].$2 != null && columns[r.$3].$2 != null) r.$1,
          ], rows),
        );
        out.writeln();
      }
    }

    matterTables(
      'Native build and Node',
      <(String, Source?, String?)>[
        ('matter_dart, ${modeNames[native?.mode] ?? '?'}', native, 'matter_dart'),
        ('Matter.js 0.20.0, Node', matter20, null),
        ('Matter.js 0.17.1, Node', matter17, null),
      ],
      <(String, int, int)>[('Matter.js 0.20 / matter_dart', 1, 0)],
    );
    matterTables(
      'Both in Chrome',
      <(String, Source?, String?)>[
        ('matter_dart, dart2js', webJs, null),
        ('matter_dart, WebAssembly', webWasm, null),
        ('Matter.js 0.20.0', matter20Chrome, null),
        ('Matter.js 0.17.1', matter17Chrome, null),
      ],
      <(String, int, int)>[('Matter.js 0.20 / dart2js', 2, 0), ('Matter.js 0.20 / WebAssembly', 2, 1)],
    );
  }

  // --- 3. forge2d -----------------------------------------------------------------------------------------------
  void compareSection(Source? compare, String title, List<String> intro) {
    if (compare == null) return;
    out.writeln('## $title');
    out.writeln();
    for (final String line in intro) {
      out.writeln(line);
    }
    out.writeln();
    final List<(String, String)> columns = compare.columns;
    final (String, String) ours = columns.firstWhere(((String, String) c) => c.$1.startsWith('matter_dart'));
    final List<(String, String)> others =
        columns.where(((String, String) c) => !c.$1.startsWith('matter_dart')).toList();
    String label((String, String) c) => c.$2 == 'defaults' ? '${c.$1}, defaults' : '${c.$1}, ${c.$2}';

    out.write(
      table(
        <String>[
          'Scene',
          'Bodies',
          ours.$1,
          for (final (String, String) c in others) label(c),
          '${others.first.$1.split(' ').first} defaults / matter_dart',
        ],
        <List<String>>[
          for (final Json s in scenes)
            if (compare.result(s['scene'] as String) != null)
              <String>[
                '`${s['scene']}`',
                '${s['bodies']}',
                ms(compare.result(s['scene'] as String, enginePrefix: ours.$1)?['median'] as num?),
                for (final (String, String) c in others)
                  ms(compare.result(s['scene'] as String, enginePrefix: c.$1, config: c.$2)?['median'] as num?),
                times(
                  compare.result(
                        s['scene'] as String,
                        enginePrefix: others.first.$1,
                        config: others.first.$2,
                      )?['median']
                      as num?,
                  compare.result(s['scene'] as String, enginePrefix: ours.$1)?['median'] as num?,
                ),
              ],
        ],
      ),
    );
    out.writeln();
    out.writeln('Build: ${modeNames[compare.mode] ?? compare.mode}, both engines in one process, taking turns scene');
    out.writeln('by scene. An engine that needs more than 45 s for the runs of a scene is given fewer runs.');
    out.writeln();

    out.writeln(
      '<details><summary>Are the piles comparable? The state of every scene after the last timed frame</summary>',
    );
    out.writeln();
    out.writeln('Inside: bodies whose centre is inside the box. Pile height: where the top of the pile is, as a');
    out.writeln('share of the box height. Speed: mean distance moved during one more frame, in world units per');
    out.writeln('second (a pile at rest is near 0). Contacts: touching pairs, where the engine reports them.');
    out.writeln();
    final List<List<String>> rows = <List<String>>[];
    for (final Json s in scenes) {
      for (final (String, String) c in columns) {
        final Json? r = compare.result(s['scene'] as String, enginePrefix: c.$1, config: c.$2);
        if (r == null) continue;
        final Json stats = r['stats'] as Json;
        rows.add(<String>[
          '`${s['scene']}`',
          c.$1.startsWith('matter_dart') ? c.$1 : label(c),
          '${stats['inside']} of ${stats['dynamicBodies']}${stats['finite'] == true ? '' : ' (NaN!)'}',
          ((stats['topY'] as num) * 100).toStringAsFixed(0),
          (stats['meanSpeed'] as num).toStringAsFixed(1),
          (stats['contacts'] as num) < 0 ? '' : '${stats['contacts']}',
          '${stats['awake']}',
          '${(r['runs'] as List<dynamic>).length}',
        ]);
      }
    }
    out.write(
      table(
        <String>['Scene', 'Engine', 'Inside', 'Pile height %', 'Mean speed', 'Contacts', 'Awake', 'Runs'],
        rows,
        leftColumns: 2,
      ),
    );
    out.writeln();
    out.writeln('</details>');
    out.writeln();

    if (compare.scales.isNotEmpty) {
      out.writeln('Box2D works in metres and is tuned for bodies of 0.1 to 10 m, so the world has to be scaled.');
      out.writeln(
        'The table above uses ${compare.pixelsPerMetre.isEmpty ? '?' : compare.pixelsPerMetre} world units per metre '
        '(`PIXELS_PER_METRE`). The same engine at three scales',
      );
      out.writeln('(gravity scaled with it, so that bodies fall alike), default settings:');
      out.writeln();
      final List<String> scaleNames = <String>[];
      final List<String> scaleScenes = <String>[];
      for (final Json r in compare.scales) {
        if (!scaleNames.contains(r['config'])) scaleNames.add(r['config'] as String);
        if (!scaleScenes.contains(r['scene'])) scaleScenes.add(r['scene'] as String);
      }
      out.write(
        table(
          <String>['Scene', ...scaleNames],
          <List<String>>[
            for (final String scene in scaleScenes)
              <String>[
                '`$scene`',
                for (final String scale in scaleNames)
                  ms(
                    compare.scales.firstWhere(
                          (Json r) => r['scene'] == scene && r['config'] == scale,
                          orElse: () => <String, dynamic>{},
                        )['median']
                        as num?,
                  ),
              ],
          ],
        ),
      );
      out.writeln();
    }
  }

  compareSection(forgeDart, 'matter_dart and forge2d 0.14 (pure Dart)', <String>[
    'forge2d is the Box2D port of the Flame project. 0.14.2+1 is its last release written in Dart (a port of',
    'Box2D 2.x). It is measured twice: as it ships (10 velocity and 10 position iterations) and with the',
    'iteration counts matter_dart uses (4 and 6). Every other choice (scale, gravity, damping, materials,',
    'sleeping, joints) is written down in `benchmark/compare/forge2d_dart/forge2d_world.dart`.',
  ]);
  compareSection(forgeNative, 'matter_dart and forge2d 0.15 (native Box2D v3)', <String>[
    'Since 0.15 forge2d is no longer a Dart engine: it compiles the C library Box2D v3 with a build hook and',
    'calls it through `dart:ffi` (a WebAssembly build on the web). Box2D v3 is written for SIMD and has a',
    'different solver, so this is Dart against optimised C. It is measured as it ships (4 sub-steps, continuous',
    'collision on) and at its cheapest setting (1 sub-step, no continuous collision; note in the details below',
    'how much softer its piles get). forge2d 0.15.1 is the newest release that resolves with the Flutter SDK',
    'used here. Choices: `benchmark/compare/forge2d_native/forge2d_world.dart`.',
  ]);

  // --- 4. Profile -----------------------------------------------------------------------------------------------
  final List<Source> profiled = sources.values.where((Source s) => s.profiles.isNotEmpty).toList();
  if (profiled.isNotEmpty) {
    out.writeln('## Where the time goes');
    out.writeln();
    out.writeln('The share of a matter_dart step spent in each phase, from a copy of the step loop with a clock read');
    out.writeln('between phases (`example/lib/benchmark/profile.dart`). Every run checks that the copy leaves the');
    out.writeln('bodies exactly where `Engine.update` does.');
    out.writeln();
    // A release build says more than the test runner; show the test runner only when it is all there is.
    final bool haveRelease = profiled.any((Source s) => !s.name.endsWith('_jit'));
    for (final Source source in profiled) {
      if (haveRelease && source.name.endsWith('_jit')) continue;
      final List<Json> list = source.profiles;
      final String mode = list.first['mode'] as String;
      out.writeln(
        '**${modeNames[mode] ?? mode}**${mode.startsWith('web') ? ' (browser clock: 5 µs steps at best)' : ''}',
      );
      out.writeln();
      final List<String> phases = (list.first['phases'] as Json).keys.toList();
      final List<List<String>> rows = <List<String>>[
        for (final String phase in phases)
          <String>[
            phase,
            for (final Json p in list)
              () {
                final double total = (p['msPerStep'] as num).toDouble();
                final double share = total == 0 ? 0 : ((p['phases'] as Json)[phase] as num) / total * 100;
                return share < 0.05 ? '-' : '${share.toStringAsFixed(1)} %';
              }(),
          ],
        <String>['**ms per step, instrumented**', for (final Json p in list) '**${ms(p['msPerStep'] as num)}**'],
        <String>['ms per step, plain `Engine.update`', for (final Json p in list) ms(p['plainMsPerStep'] as num)],
        <String>['Bodies', for (final Json p in list) '${p['bodies']}'],
        <String>['Broadphase pairs per step', for (final Json p in list) '${p['broadphasePairs']}'],
        <String>['of which reach the narrow phase', for (final Json p in list) '${p['narrowphaseTests'] ?? ''}'],
        <String>['Collisions per step', for (final Json p in list) '${p['collisions']}'],
        <String>['Pairs the solver walks', for (final Json p in list) '${p['trackedPairs']}'],
        <String>[
          'Copy matches `Engine.update`',
          for (final Json p in list) p['matchesEngine'] == true ? 'yes' : '**NO**',
        ],
      ];
      out.write(table(<String>['Phase', for (final Json p in list) '`${p['scene']}`'], rows));
      out.writeln();
    }
  }

  // --- 5. Noise -------------------------------------------------------------------------------------------------
  out.writeln('## Noise');
  out.writeln();
  out.writeln('Spread of a scene = (slowest run - fastest run) / median. A quiet machine gives a few percent.');
  out.writeln();
  final List<List<String>> noiseRows = <List<String>>[];
  for (final Source source in sources.values) {
    final List<(double, String)> spreads = <(double, String)>[];
    for (final Json r in source.results) {
      final num median = r['median'] as num;
      if (median <= 0 || (r['runs'] as List<dynamic>).length < 2) continue;
      spreads.add((((r['max'] as num) - (r['min'] as num)) / median * 100, '${r['scene']} (${r['engine']})'));
    }
    if (spreads.isEmpty) continue;
    spreads.sort(((double, String) a, (double, String) b) => a.$1.compareTo(b.$1));
    final (double, String) worst = spreads.last;
    noiseRows.add(<String>[
      '`${source.name}.log`',
      '${spreads[spreads.length ~/ 2].$1.toStringAsFixed(0)} %',
      '${worst.$1.toStringAsFixed(0)} %',
      worst.$2,
    ]);
  }
  out.write(table(<String>['Log', 'Median spread', 'Largest spread', 'in'], noiseRows));
  out.writeln();

  // The same engine, build and scenes measured in separate processes.
  final List<Source> sameBuild = <Source>[
    for (final Source source in sources.values)
      if (source.mode == 'aot' && source.result('circles-800', enginePrefix: 'matter_dart 2') != null) source,
  ];
  if (sameBuild.length > 1) {
    out.writeln('matter_dart in the same release build, measured in ${sameBuild.length} separate processes (the');
    out.writeln('difference between columns is what a busy machine does to a number):');
    out.writeln();
    out.write(
      table(
        <String>['Scene', for (final Source s in sameBuild) '`${s.name}.log`'],
        <List<String>>[
          for (final String scene in <String>[
            'circles-800',
            'polygons-300',
            'circles-2000',
            'polygons-1000',
            'polygons-2000',
            'circles-5000',
          ])
            <String>[
              '`$scene`',
              for (final Source s in sameBuild) ms(s.result(scene, enginePrefix: 'matter_dart 2')?['median'] as num?),
            ],
        ],
      ),
    );
    out.writeln();
  }

  // --- Reproduce ------------------------------------------------------------------------------------------------
  out.writeln('## Reproduce');
  out.writeln();
  out.writeln('```sh');
  out.writeln('benchmark/run_all.sh             # everything; --help lists the parts and what they need');
  out.writeln('flutter test benchmark/engine_benchmark.dart                          # matter_dart only, JIT');
  out.writeln('(cd example && flutter run --release -t lib/benchmark_main.dart)      # matter_dart on a device');
  out.writeln('```');

  File(arguments[1]).writeAsStringSync(out.toString());
  stdout.writeln('Wrote ${arguments[1]} from ${sources.length} logs.');
}
