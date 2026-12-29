// The benchmark scenes in the published matter_dart 1.0.0. Run from this folder:
//
//   flutter pub get
//   flutter test compare_benchmark.dart
//
// This is the JIT test runner with assertions on; compare it with `flutter test benchmark/engine_benchmark.dart`
// at the root. For release-mode numbers see `main.dart`.
import 'package:flutter_test/flutter_test.dart';

import 'compare.dart';

void main() {
  test('matter_dart 1.0.0', runComparison, timeout: const Timeout(Duration(minutes: 60)));
}
