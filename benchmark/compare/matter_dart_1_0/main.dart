// The benchmark scenes in the published matter_dart 1.0.0, in a release build.
//
// `benchmark/run_all.sh` creates a throwaway macOS runner that depends on matter_dart 1.0.0 from pub.dev and
// builds this file into it:
//
//   flutter build macos --release -t <repo>/benchmark/compare/matter_dart_1_0/main.dart
//
// The app prints its results and exits; it never shows a frame.
import 'dart:io';

import 'compare.dart';

void main() {
  runComparison();
  exit(0);
}
