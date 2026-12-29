// matter_dart next to forge2d 0.14 (pure Dart) in a release build.
//
// A Flutter app needs a runner project for its platform, and this repository only has runners for the example app.
// `benchmark/run_all.sh` creates a throwaway macOS runner and builds this file into it:
//
//   flutter build macos --release -t <repo>/benchmark/compare/forge2d_dart/main.dart
//
// The app prints its results and exits; it never shows a frame.
import 'dart:io';

import 'compare.dart';

void main() {
  runComparison();
  exit(0);
}
