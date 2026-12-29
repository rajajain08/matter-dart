// matter_dart next to forge2d 0.14 (pure Dart), in one process. Run from this folder:
//
//   flutter pub get
//   flutter test compare_benchmark.dart
//
// This is the JIT test runner with assertions on. For release-mode numbers see `main.dart`.
import 'package:flutter_test/flutter_test.dart';

import 'compare.dart';

void main() {
  test('matter_dart and forge2d 0.14', runComparison, timeout: const Timeout(Duration(minutes: 60)));
}
