// Reads the repository's files, so it cannot run in a browser (`flutter test --platform chrome` skips it).
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/sync_docs.dart' as sync_docs;

/// The code shown in README.md and example/example.md is generated from the
/// runnable apps in example/lib/examples/, and the README's table of gallery
/// scenes from example/lib/demos/, so neither can drift out of date.
/// If this fails, run: dart run tool/sync_docs.dart
void main() {
  test('example/example.md matches the example apps', () {
    expect(
      File('example/example.md').readAsStringSync(),
      sync_docs.buildExampleMd(),
      reason: 'run: dart run tool/sync_docs.dart',
    );
  });

  test('the README quick start and its table of gallery scenes match the example app', () {
    final String readme = File('README.md').readAsStringSync();
    expect(readme, sync_docs.buildReadme(readme), reason: 'run: dart run tool/sync_docs.dart');
  });

  test('the scene table names every scene file of the gallery', () {
    final String table = sync_docs.buildDemoTable();
    final Iterable<File> sceneFiles = Directory(
      'example/lib/demos',
    ).listSync().whereType<File>().where((file) => file.path.endsWith('_demo.dart'));

    expect(sceneFiles, isNotEmpty);
    for (final File file in sceneFiles) {
      final String slug = RegExp(r"slug:\s*'([^']+)'").firstMatch(file.readAsStringSync())!.group(1)!;
      expect(table, contains('/#/demo/$slug)'), reason: '${file.path} is not in the list of its category');
    }
  });

  test('the games table names every game folder of the gallery', () {
    final String table = sync_docs.buildGamesTable();
    // Every folder under games/ is a game, except the shared page and helpers in core/.
    final Iterable<String> gameFolders = Directory('example/lib/games')
        .listSync()
        .whereType<Directory>()
        .map((dir) => dir.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty))
        .where((name) => name != 'core');

    expect(gameFolders.length, greaterThanOrEqualTo(7));
    for (final String folder in gameFolders) {
      expect(
        table,
        anyOf(contains('/#/game/$folder)'), contains('/#/$folder)')),
        reason: 'example/lib/games/$folder is not in gamesRegistry',
      );
    }
    expect(table, isNot(contains('Coming soon')), reason: 'a placeholder game is still registered');
  });
}
