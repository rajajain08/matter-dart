// matter_dart next to forge2d 0.15 (native Box2D v3), in one process. Run from this folder:
//
//   flutter pub get
//   flutter test compare_benchmark.dart
//
// The Dart side runs in the JIT test runner with assertions on; Box2D is compiled C either way. For release-mode
// numbers see `main.dart`.
import 'package:flutter_test/flutter_test.dart';

import 'compare.dart';

void main() {
  test('matter_dart and forge2d 0.15', runComparison, timeout: const Timeout(Duration(minutes: 60)));
}
