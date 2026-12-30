# matter_dart example app

An interactive gallery of physics demos and seven complete games built with
[`matter_dart`](https://pub.dev/packages/matter_dart), plus a few minimal single-file apps. Try it in the browser at
**https://matter-dart.vercel.app**.

```sh
flutter run                 # the gallery, on a device or desktop
flutter run -d chrome       # the gallery, in a browser
flutter run -t lib/examples/quick_start.dart   # one minimal example
flutter run --release -t lib/benchmark_main.dart   # time the engine on this device
```

| Path | Contents |
| --- | --- |
| `lib/demos/` | One file per gallery scene (50 of them, in nine categories). Copy one as a starting point for your own. |
| `lib/examples/` | Minimal complete apps: quick start, collision events, custom painter, physics-driven widgets, and a whole small game in one file. |
| `lib/games/` | Seven games, one folder each: `tower`, `siege`, `puck`, `rover`, `putt`, `bricks` and `suika`. `core/` holds what they share: `PhysicsGame` (rules and world, playable without any widget), the page around it, and the effects kit. |
| `lib/benchmark/` | The scenes and timing loop behind the numbers in `benchmark/RESULTS.md`. |
| `lib/core/`, `lib/ui/` | The gallery shell: the `Demo` description of a scene, its session, pages and layout. |
| `tool/` | `render_demos_test.dart` and `render_games_test.dart` draw scenes and games to PNG files without running the app. |

See [`example.md`](example.md) for the single-file examples with their full source.
