import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:matter_dart/matter_dart.dart';

import 'demo.dart';
import 'scene_kit.dart';
import 'walls.dart';
import 'world_dimensions.dart';

/// One run of a [Demo]: its engine, its world and the state of its hooks.
///
/// The session knows nothing about widgets. A stage widget hands
/// [engine] to a `PhysicsView` and forwards the view's callbacks to
/// [beforeUpdate], [tap], [paintBackground] and [paintOverlay]; tests drive the same scene
/// headlessly with [step]. Resetting a scene means disposing the session
/// and creating a new one.
///
/// ```dart
/// final session = DemoSession(chainDemo, layout: WorldLayout.mobile);
/// for (int i = 0; i < 300; i++) {
///   session.step();
/// }
/// session.dispose();
/// ```
class DemoSession implements DemoContext {
  DemoSession(this.demo, {required this.layout, this.seed = 42, this.isPreview = false}) : rng = math.Random(seed) {
    final EngineGravityOptions? gravity = demo.gravity;
    engine = Engine.create(
      EngineOptions(
        // Copied: the engine's gravity is mutable and the demo's is shared.
        gravity: gravity == null ? null : EngineGravityOptions(x: gravity.x, y: gravity.y, scale: gravity.scale),
        positionIterations: demo.positionIterations,
        velocityIterations: demo.velocityIterations,
        constraintIterations: demo.constraintIterations,
        subSteps: demo.subSteps,
        enableSleeping: demo.enableSleeping,
      ),
    );
    _bound(() {
      if (demo.walls) Walls.addTo(engine.world, layout);
      demo.build(engine.world, rng);
      demo.onSetup?.call(this);
    });

    // Captured after setup, which may have adjusted it.
    sceneGravity = EngineGravityOptions(x: engine.gravity.x, y: engine.gravity.y, scale: engine.gravity.scale);
  }

  @override
  final Demo demo;

  @override
  final WorldLayout layout;

  /// Seed of [rng]. The same seed replays the same scene.
  final int seed;

  @override
  final bool isPreview;

  @override
  final math.Random rng;

  @override
  late final Engine engine;

  /// The gravity the scene started with (after its setup hook), for
  /// restoring after the user has changed it.
  late final EngineGravityOptions sceneGravity;

  @override
  final Map<String, Object?> data = <String, Object?>{};

  @override
  Vector? pointer;

  @override
  Body? draggedBody;

  PhysicsCamera? _camera;

  // The shake has its own seeded source: drawing from [rng] would make a run
  // with a view differ from the same run without one. Never disposed: the
  // view of a scene that is being reset may still hold it for a frame.
  @override
  PhysicsCamera get camera => _camera ??= PhysicsCamera(random: math.Random(seed));

  /// The scene's camera if it asked for one, for the stage to hand to its
  /// `PhysicsView`. Null shows the whole world, fitted to the view.
  PhysicsCamera? get cameraIfUsed => _camera;

  // Whoever paints the scene says what it is showing: see [paintBackground] and [paintOverlay].
  @override
  late Rect visibleWorld = Offset.zero & layout.size;

  final List<VoidCallback> _disposers = <VoidCallback>[];
  final List<_Timer> _timers = <_Timer>[];
  final List<Body> _spawned = <Body>[];
  final _Signal _rebuilds = _Signal();
  int _stepCount = 0;
  bool _disposed = false;

  /// How many tap-spawned bodies are kept before the oldest is removed.
  static const int maxSpawned = 60;

  /// Fires when the scene asks for its widgets to be rebuilt.
  Listenable get rebuilds => _rebuilds;

  @override
  Composite get world => engine.world;

  @override
  double get width => layout.width;

  @override
  double get height => layout.height;

  @override
  Size get size => layout.size;

  @override
  double get elapsed => engine.timing.timestamp / 1000;

  @override
  int get stepCount => _stepCount;

  /// Runs the scene's per-step logic: due timers, then [Demo.onBeforeUpdate].
  /// Call it right before every `engine.update` (a `PhysicsView` does, via
  /// its `onBeforeUpdate`).
  void beforeUpdate(double delta) {
    if (_disposed) return;
    _bound(() {
      if (_timers.isNotEmpty) _fireTimers();
      demo.onBeforeUpdate?.call(this, delta);
    });
    _stepCount++;
  }

  /// Advances the scene by one engine update, hooks included, and records
  /// how long the update took in `engine.timing.lastElapsed`.
  ///
  /// A `PhysicsView` moves the scene's camera after every update of the
  /// engine it shows. Pass `moveCamera: true` when there is no view (tests,
  /// headless renders), so that a following camera keeps up there too.
  void step([double delta = 1000 / 60, bool moveCamera = false]) {
    beforeUpdate(delta);
    final stopwatch = Stopwatch()..start();
    engine.update(delta);
    engine.timing.lastElapsed = stopwatch.elapsedMicroseconds / 1000;
    if (moveCamera) _camera?.update();
  }

  /// Handles a tap at [worldPosition]: [Demo.onTap], or [spawn] by default.
  void tap(Vector worldPosition) {
    if (_disposed) return;
    _bound(() {
      final DemoTap? onTap = demo.onTap;
      if (onTap != null) {
        onTap(this, worldPosition);
      } else {
        spawn(worldPosition);
      }
    });
  }

  /// Calls [Demo.backgroundPainter]. [canvas] must already be in world coordinates; [visibleWorld] is the part of
  /// the world it shows.
  void paintBackground(Canvas canvas, Rect visibleWorld) {
    final DemoBackgroundPainter? painter = demo.backgroundPainter;
    this.visibleWorld = visibleWorld;
    if (painter == null || _disposed) return;
    _bound(() => painter(this, canvas, visibleWorld));
  }

  /// Calls [Demo.overlayPainter]. [canvas] must already be in world coordinates; [visibleWorld] is the part of
  /// the world it shows (the whole world if left out).
  void paintOverlay(Canvas canvas, [Rect? visibleWorld]) {
    this.visibleWorld = visibleWorld ?? Offset.zero & layout.size;
    final DemoOverlayPainter? painter = demo.overlayPainter;
    if (painter == null || _disposed) return;
    _bound(() => painter(this, canvas));
  }

  /// Calls [Demo.children].
  List<BodyWidget> buildChildren() {
    final DemoChildrenBuilder? builder = demo.children;
    if (builder == null || _disposed) return const <BodyWidget>[];
    return _bound(() => builder(this));
  }

  /// Runs the registered disposers. The session must not be used afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final dispose in _disposers.reversed) {
      dispose();
    }
    _disposers.clear();
    _timers.clear();
    _rebuilds.dispose();
  }

  @override
  void addDisposer(VoidCallback dispose) => _disposers.add(dispose);

  @override
  void after(double seconds, VoidCallback callback) {
    _timers.add(_Timer(elapsed + seconds, null, callback));
  }

  @override
  void every(double seconds, VoidCallback callback, {double? delay}) {
    assert(seconds > 0, 'every() needs a positive interval');
    _timers.add(_Timer(elapsed + (delay ?? seconds), seconds, callback));
  }

  @override
  Body? body(String label) {
    for (final body in world.allBodies()) {
      if (body.label == label) return body;
    }
    return null;
  }

  @override
  Body spawn(Vector position) {
    final Body body = randomBody(rng, position.x, position.y, color: demo.accent);
    _spawned.add(body);
    if (_spawned.length > maxSpawned) world.remove(_spawned.removeAt(0), true);
    world.add(body);
    return body;
  }

  @override
  void markNeedsBuild() {
    if (!_disposed) _rebuilds.notify();
  }

  void _fireTimers() {
    final double now = elapsed + 1e-9;
    // Callbacks may register timers; those start on a later step.
    for (final timer in List<_Timer>.of(_timers)) {
      if (timer.at > now) continue;
      final double? interval = timer.interval;
      if (interval == null) {
        _timers.remove(timer);
      } else {
        timer.at += interval;
      }
      timer.callback();
    }
  }

  T _bound<T>(T Function() body) => WorldDimensions.runWith(layout, body, isPreview: isPreview);
}

class _Timer {
  _Timer(this.at, this.interval, this.callback);

  double at;
  final double? interval;
  final VoidCallback callback;
}

class _Signal extends ChangeNotifier {
  void notify() => notifyListeners();
}
