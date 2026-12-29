// matter_dart next to forge2d 0.15 (native Box2D v3) in a release build.
//
// A Flutter app needs a runner project for its platform, and this repository only has runners for the example app.
// `benchmark/run_all.sh` creates a throwaway macOS runner and builds this file into it:
//
//   flutter build macos --release -t <repo>/benchmark/compare/forge2d_native/main.dart
//
// The app prints its results and exits; it never shows a frame.
import 'dart:io';

import 'compare.dart';

Future<void> main() async {
  await runComparison();
  exit(0);
}
