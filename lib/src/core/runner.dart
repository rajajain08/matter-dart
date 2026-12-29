import 'package:flutter/scheduler.dart';

import 'package:matter_dart/src/utils/common.dart';

import 'engine.dart';

/// Signature of the legacy [Runner.runWithCallback] callback: the frame time
/// in seconds and a time correction factor.
typedef RunnerCallback = void Function(double dt, double timeCorrection);

/// A game loop that steps an [Engine] in time with Flutter's frame clock.
///
/// ```dart
/// final runner = Runner();
/// runner.run(engine, onTick: () => setState(() {})); // repaint after each frame
/// // ...
/// runner.stop(); // in dispose()
/// ```
///
/// By default the engine advances in fixed 1/60 s steps however fast the
/// display refreshes, which keeps the simulation stable and repeatable: a
/// 120 Hz display steps every other frame and a slow frame catches up with
/// several steps (at most [maxUpdates]). Set [isFixed] to false to step once
/// per frame with the real frame time instead.
///
/// If you use `PhysicsView` you do not need a runner: the widget has its own.
/// Mirrors `Matter.Runner`.
class Runner {
  /// Creates a runner. See the fields for the meaning of each option.
  Runner({
    this.delta = Common.baseDelta,
    this.isFixed = true,
    this.maxUpdates = 4,
    this.maxFrameDelta = 1000 / 15,
    this.enabled = true,
  });

  /// The length of one engine step in milliseconds when [isFixed] is true.
  double delta;

  /// Whether the engine advances in constant steps of [delta] (true) or by
  /// the measured frame time (false).
  bool isFixed;

  /// The most engine steps a single frame may run to catch up after a slow
  /// frame. Beyond that the simulation slows down instead of stalling.
  int maxUpdates;

  /// Frame times longer than this many milliseconds are cut short, so
  /// returning from a paused tab does not produce one enormous step.
  double maxFrameDelta;

  /// Set to false to pause stepping while keeping the frame callback alive.
  bool enabled;

  Ticker? _ticker;
  Engine? _engine;
  void Function()? _onTick;
  void Function(double delta)? _onBeforeUpdate;
  RunnerCallback? _legacyCallback;
  EngineTimingOptions? _legacyTiming;

  Duration? _previous;
  double _accumulator = 0;

  // Smoothed time between display frames, and how many recent frames
  // disagreed with it (the display may have changed refresh rate).
  double _framePeriod = Common.baseDelta;
  int _periodMisses = 0;
  double _smoothedDelta = Common.baseDelta;
  double _legacyPrevDelta = Common.baseDelta / 1000;
  double _legacyPrevTimeScale = 1;
  double _fps = 60;

  /// Whether the runner is currently attached to a frame callback.
  bool get isRunning => _ticker != null;

  /// A smoothed estimate of the display's frames per second.
  double get fps => _fps;

  /// The engine being driven, if any.
  Engine? get engine => _engine;

  /// Starts stepping [engine] every frame.
  ///
  /// [onBeforeUpdate] runs before each engine step with the step length in
  /// milliseconds: use it for game logic and applying forces. [onTick] runs
  /// once per frame after stepping: use it to repaint.
  ///
  /// Requires an initialised Flutter binding (true inside any running app).
  void run(Engine engine, {void Function()? onTick, void Function(double delta)? onBeforeUpdate}) {
    attach(engine, onTick: onTick, onBeforeUpdate: onBeforeUpdate);
    _ticker?.dispose();
    _ticker = Ticker(tick)..start();
  }

  /// Sets the engine and callbacks without starting a frame callback.
  ///
  /// Use this with [tick] to drive the runner from your own `Ticker` or
  /// animation loop, or from a test.
  void attach(Engine engine, {void Function()? onTick, void Function(double delta)? onBeforeUpdate}) {
    _engine = engine;
    _onTick = onTick;
    _onBeforeUpdate = onBeforeUpdate;
    _legacyCallback = null;
    _legacyTiming = null;
    _resetClock();
  }

  /// Legacy game loop: instead of stepping an engine, calls [dtCallback]
  /// every frame with the frame time in seconds and a correction factor, and
  /// leaves calling `engine.update(dt * 1000)` to you.
  @Deprecated('Use run(engine, onTick: ...) instead')
  void runWithCallback(RunnerCallback dtCallback, {EngineTimingOptions? engineTiming}) {
    _engine = null;
    _onTick = null;
    _onBeforeUpdate = null;
    _legacyCallback = dtCallback;
    _legacyTiming = engineTiming;
    _resetClock();
    _ticker?.dispose();
    _ticker = Ticker(tick)..start();
  }

  /// Advances the runner to the frame time [elapsed] (time since the first
  /// frame). Called automatically after [run]; call it yourself only when
  /// driving the runner manually after [attach].
  void tick(Duration elapsed) {
    final Duration? previous = _previous;
    _previous = elapsed;

    // First frame: there is no interval to simulate yet.
    if (previous == null) return;

    double frameDelta = (elapsed - previous).inMicroseconds / 1000.0;
    if (frameDelta <= 0) return;

    _fps = _fps * 0.9 + (1000 / frameDelta) * 0.1;

    if (frameDelta > maxFrameDelta) frameDelta = maxFrameDelta;

    final RunnerCallback? legacy = _legacyCallback;
    if (legacy != null) {
      _tickLegacy(legacy, frameDelta);
      return;
    }

    final Engine? engine = _engine;
    if (engine != null && enabled) {
      if (isFixed) {
        _accumulator += _steadyFrameDelta(frameDelta);
        int updates = 0;
        while (_accumulator >= delta - 1e-6 && updates < maxUpdates) {
          _step(engine, delta);
          _accumulator -= delta;
          updates++;
        }
        // Drop any backlog we could not work off, rather than spiralling.
        if (_accumulator > delta) _accumulator = 0;
        if (_accumulator < 0) _accumulator = 0;
      } else {
        // Smooth the frame time a little so one odd frame does not jolt the
        // simulation.
        _smoothedDelta = _smoothedDelta * 0.8 + frameDelta * 0.2;
        _step(engine, _smoothedDelta);
      }
    }

    _onTick?.call();
  }

  /// Removes vsync jitter from [frameDelta].
  ///
  /// Frame times wobble around the display's refresh interval. Fed straight
  /// into the accumulator, that wobble makes the number of steps per frame
  /// irregular (visible as judder). When the display's interval is a quarter
  /// or a half step or a whole number of steps (240, 120, 60, 30 Hz for the
  /// default step), each frame is counted as a whole number of exact
  /// intervals instead. Other refresh rates (50, 75, 90, 144 Hz) are left as
  /// they are, so the simulation keeps real time on them.
  double _steadyFrameDelta(double frameDelta) {
    // Track the display's frame interval.
    final int elapsedFrames = (frameDelta / _framePeriod).round();
    final double sample = elapsedFrames >= 1 ? frameDelta / elapsedFrames : frameDelta;
    if ((sample - _framePeriod).abs() < 0.2 * _framePeriod) {
      _framePeriod += (sample - _framePeriod) * 0.05;
      _periodMisses = 0;
    } else if (++_periodMisses > 4) {
      // Several frames in a row disagree: the refresh rate has changed.
      _framePeriod = frameDelta;
      _periodMisses = 0;
    }

    // Is the display's interval a quarter step, a half step or a whole number of steps (within 4.5%, which rides
    // out jitter in the estimate and also covers the 16 ms frames commonly pumped in tests)? Other multiples of a
    // quarter step are not refresh rates anyone ships, and counting them would bend real ones: a 50 Hz display
    // (20 ms) is 4% from five quarters and would run 4% fast.
    final double quarter = delta / 4;
    final int quarters = (_framePeriod / quarter).round();
    if (quarters < 1) return frameDelta;
    if (quarters != 1 && quarters != 2 && quarters % 4 != 0) return frameDelta;
    final double steadyPeriod = quarters * quarter;
    if ((_framePeriod - steadyPeriod).abs() > 0.045 * steadyPeriod) return frameDelta;

    // Is this frame a whole number of display intervals, give or take jitter?
    final int frames = (frameDelta / _framePeriod).round();
    if (frames < 1 || (frameDelta - frames * _framePeriod).abs() > 0.15 * _framePeriod) return frameDelta;
    return frames * steadyPeriod;
  }

  void _step(Engine engine, double stepDelta) {
    _onBeforeUpdate?.call(stepDelta);
    final Stopwatch stopwatch = Stopwatch()..start();
    engine.update(stepDelta);
    engine.timing.lastElapsed = stopwatch.elapsedMicroseconds / 1000.0;
  }

  void _tickLegacy(RunnerCallback callback, double frameDelta) {
    final double deltaSeconds = frameDelta / 1000;
    double correction = _legacyPrevDelta == 0 ? 1.0 : deltaSeconds / _legacyPrevDelta;
    _legacyPrevDelta = deltaSeconds;

    final double timeScale = _legacyTiming?.timeScale ?? 1;
    if (_legacyPrevTimeScale != 0) {
      correction *= timeScale / _legacyPrevTimeScale;
    }
    if (timeScale == 0) correction = 0;
    _legacyPrevTimeScale = timeScale;

    callback(deltaSeconds, correction);
  }

  /// Forgets the time of the last frame, so the next [tick] starts a fresh
  /// interval. Call it when restarting the frame source you drive [tick]
  /// from.
  void reset() => _resetClock();

  void _resetClock() {
    _previous = null;
    _accumulator = 0;
    _smoothedDelta = delta;
    _framePeriod = delta;
    _periodMisses = 0;
  }

  /// Pauses the loop. The simulation resumes where it left off.
  void pause() {
    _ticker?.muted = true;
    _resetClock();
  }

  /// Resumes a paused loop.
  void resume() {
    _resetClock();
    _ticker?.muted = false;
  }

  /// Stops the loop and releases the frame callback. Call it from your
  /// widget's `dispose`.
  void stop() {
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _engine = null;
    _onTick = null;
    _onBeforeUpdate = null;
    _legacyCallback = null;
    _legacyTiming = null;
    _resetClock();
  }
}
