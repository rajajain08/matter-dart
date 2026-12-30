// Checks that every ```dart code block in the docs compiles against the
// current API.
//
//   dart run tool/check_doc_snippets.dart
//
// Each block is written to a file under test/generated_doc_snippets/ and
// analysed. A block that declares a class or a `main` is treated as a whole
// file; anything else is wrapped in a function, with the variables listed in
// [_prelude] in scope (docs refer to things like `engine`, `player` or `ball`
// without declaring them).
import 'dart:io';

const List<String> _docs = [
  'README.md',
  'doc/cookbook.md',
  'doc/matterjs-migration.md',
  'skills/matter-dart-physics/SKILL.md',
];

const String _outDir = 'test/generated_doc_snippets';

const String _imports = '''
// ignore_for_file: unused_local_variable, unused_element, unused_import, prefer_const_constructors, avoid_print
// ignore_for_file: prefer_const_declarations, prefer_const_literals_to_create_immutables, curly_braces_in_flow_control_structures
// ignore_for_file: unused_field, dead_code, no_leading_underscores_for_local_identifiers
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';
''';

/// Names the docs use without declaring them.
const String _prelude = '''
late Engine engine;
late Composite world;
late Body body, ball, bob, box, boxA, boxB, a, b, floor, wall, player, coin, rocket, platform, door, ghost, goal, hero;
late Body cardBody, chipBody, car, planet, bullet, crate, paddle, anchor, lift, enemy, sensor, ground, link;
late Body bomb, sun, spinner, boat;
late Constraint rope, spring, constraint, hinge, sling;
late Composite composite, bridge, stack, cloth;
late Vector from, to, point, position, force, worldPoint, pointer, origin, mouse, target;
late List<Body> bodies, tags, balls;
late List<Vector> points;
late Runner runner;
late MouseConstraint mouseConstraint;
late PhysicsCamera camera;
late WorldTransform transform;
late Size size;
late Offset localPosition;
late ValueNotifier<int> frame;
late double x, y, width, height, radius, slope, delta, dx, dy, speed, columnGap, rowGap, xOffsetA, yOffsetA, xOffsetB, yOffsetB;
late double particleRadius, wheelSize, ballSize, length, l, t, r, b2, w, h;
late int sides, score, columns, rows, number, i;
late bool thrusting, thrust, leftPressed, rightPressed, jumpPressed, crossBrace, paused, onGround;
late BodyOptions options;
late StackCallback callback;
void setState(void Function() fn) {}
void collect(Body body) {}
''';

class _Block {
  _Block(this.doc, this.line, this.code);
  final String doc;
  final int line;
  final String code;
}

List<_Block> _extract(String path) {
  final file = File(path);
  if (!file.existsSync()) return const [];
  final lines = file.readAsLinesSync();
  final blocks = <_Block>[];
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].trim() != '```dart') continue;
    final int start = i + 1;
    final buffer = StringBuffer();
    i++;
    while (i < lines.length && lines[i].trim() != '```') {
      buffer.writeln(lines[i]);
      i++;
    }
    blocks.add(_Block(path, start + 1, buffer.toString()));
  }
  return blocks;
}

bool _isWholeFile(String code) {
  return RegExp(r'^(void main\(|class |import |mixin |extension |enum |typedef )', multiLine: true).hasMatch(code);
}

/// Whether [code] is one bare expression such as `PhysicsView(...)`, shown
/// without a trailing semicolon.
bool _isSingleExpression(String code) {
  final String text = code.trim();
  if (!text.endsWith(')')) return false;
  if (!RegExp(r'^[A-Z][A-Za-z0-9_.]*\(').hasMatch(text)) return false;

  // The parenthesis opened by the leading call must be the one closed last.
  int depth = 0;
  for (int i = text.indexOf('('); i < text.length; i++) {
    final String char = text[i];
    if (char == '(') depth++;
    if (char == ')') depth--;
    if (depth == 0) return i == text.length - 1;
  }
  return false;
}

String _wrap(_Block block, int index) {
  final String code = block.code;
  final String origin = '// ${block.doc}:${block.line}';

  if (_isWholeFile(code)) {
    // Hoist the block's own imports above the prelude.
    final lines = code.split('\n');
    final ownImports = lines.where((line) => line.startsWith('import ')).toSet();
    final rest = lines.where((line) => !line.startsWith('import ')).join('\n');
    final ourLines = _imports.split('\n');
    final ignores = ourLines.where((line) => line.startsWith('//')).join('\n');
    final imports = {...ourLines.where((line) => line.startsWith('import ')), ...ownImports}.toList()..sort();
    final String prelude = code.contains('void main(') ? '' : _prelude;
    return '$origin\n$ignores\n${imports.join('\n')}\n\n$prelude\n$rest';
  }

  // Signatures shown for reference (e.g. `Bodies.circle(x, y, radius, [options]);`).
  String body = code.replaceAll(RegExp(r',\s*\[options\]'), '').replaceAll('<Vector>[...]', 'points');
  if (_isSingleExpression(body)) body = 'final Object? shown = ${body.trim()};';
  return '$origin\n$_imports\n$_prelude\nFuture<void> snippet$index() async {\n$body\n}\n';
}

void main() {
  final dir = Directory(_outDir);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);

  final blocks = [for (final doc in _docs) ..._extract(doc)];
  for (int i = 0; i < blocks.length; i++) {
    File('$_outDir/snippet_${i.toString().padLeft(3, '0')}.dart').writeAsStringSync(_wrap(blocks[i], i));
  }
  stdout.writeln('Checking ${blocks.length} dart snippets from ${_docs.join(', ')}');

  final result = Process.runSync('dart', ['analyze', _outDir]);
  final String output = '${result.stdout}${result.stderr}';
  final errors = output.split('\n').where((line) => line.contains('error -') || line.contains('error •')).toList();

  if (errors.isEmpty) {
    stdout.writeln('All snippets compile.');
    dir.deleteSync(recursive: true);
    return;
  }

  // Map each error back to the doc and line it came from.
  for (final error in errors) {
    final match = RegExp(r'snippet_(\d+)\.dart:(\d+)').firstMatch(error);
    if (match == null) {
      stderr.writeln(error);
      continue;
    }
    final block = blocks[int.parse(match.group(1)!)];
    stderr.writeln('${block.doc}:${block.line} (snippet ${match.group(1)})\n  ${error.trim()}');
  }
  stderr.writeln('\n${errors.length} error(s). Generated files are kept in $_outDir for inspection.');
  exit(1);
}
