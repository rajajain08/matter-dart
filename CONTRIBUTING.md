# Contributing to matter_dart

Thanks for helping. Bug reports, ideas, demos, docs and pull requests are all welcome.

## Setup

```sh
git clone https://github.com/rajajain08/matter-dart.git
cd matter-dart
flutter pub get
flutter test
```

You need Flutter 3.29 or newer. The package has no dependencies beyond the Flutter SDK.

## Before opening a pull request

```sh
dart format .                 # 120-column lines, configured in analysis_options.yaml
flutter analyze               # must report no issues
flutter test                  # package tests
tool/test_web.sh              # the same tests compiled to JavaScript, in Chrome
(cd example && flutter test)  # example app tests
```

`tool/check.sh` runs all of it, as CI does.

- Add or update tests for any behaviour you change. A bug fix should come with a test that fails without the fix.
- Give every public class and member a `///` doc comment. Class comments should include a short example.
- Add a line to `CHANGELOG.md` under the next version.

## Project layout

| Path | Contents |
| --- | --- |
| `lib/src/core/` | `Engine` (the step loop), `Runner`, events, sleeping |
| `lib/src/body/` | `Body`, `Composite`, option classes |
| `lib/src/collision/` | Broadphase grid, SAT and circle narrow phase, pairs, resolver, queries |
| `lib/src/constraint/` | `Constraint`, `MouseConstraint` |
| `lib/src/factory/` | `Bodies` and `Composites` factories |
| `lib/src/geometry/` | `Vector`, `Vertices`, `Bounds`, `Axes`, convex decomposition |
| `lib/src/render/` | `PhysicsView`, `WorldPaint`, `WorldPainter` |
| `example/lib/demos/` | One file per demo scene in the gallery |
| `example/lib/examples/` | Minimal single-file apps used in the docs |
| `test/` | Unit, simulation and widget tests |
| `tool/matterjs_parity/` | Generates the Matter.js reference trajectories for the parity test |
| `tool/screenshots/` | Renders the README and pub.dev screenshots |
| `benchmark/` | Engine step benchmark |

## Staying faithful to Matter.js

The simulation core is a port of [Matter.js](https://github.com/liabru/matter-js) 0.17, and
`test/matterjs_parity_test.dart` checks that it moves bodies exactly as Matter.js does. If you change the solver,
the integrator or the collision pipeline:

- keep the parity test passing, or
- explain in the pull request why the behaviour should differ, and update the scenes in both
  `tool/matterjs_parity/generate.js` and the test.

Performance work is welcome as long as results stay identical. Measure with:

```sh
flutter test benchmark/engine_benchmark.dart   # quick, for before and after
benchmark/run_all.sh                           # release builds and the comparisons; rewrites benchmark/RESULTS.md
```

Numbers quoted in the README and the changelog come from `benchmark/RESULTS.md`.

## Adding a demo

1. Create `example/lib/demos/your_demo.dart` exporting a `Demo` (see `example/lib/core/demo.dart` and an existing
   scene such as `chain_demo.dart`).
2. Add it to the list of its category, for example `example/lib/demos/constraints_demos.dart`.
3. Look at it without starting the app: `cd example && flutter test tool/render_demos_test.dart
   --dart-define=DEMOS=your-slug` writes frames to `build/demo_frames/`.
4. Run `dart run tool/sync_docs.dart` from the repository root: the README lists every scene.
5. Run `cd example && flutter test`, then `flutter run -d chrome` and check a narrow and a wide window.

## Reporting bugs

Open an issue with what you expected, what happened, and the smallest snippet that reproduces it. A snippet that
builds a world and steps the engine in a plain `test()` is ideal.

## Releasing (maintainers)

1. Update `version` in `pubspec.yaml` and the heading in `CHANGELOG.md`.
2. `flutter test && flutter pub publish --dry-run`
3. `dart pub global run pana .` should report full points.
4. `flutter pub publish`, then tag the release.

## Code of conduct

Be kind, assume good intent, and keep reviews about the code.
