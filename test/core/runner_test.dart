import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// One 60 Hz frame in microseconds.
const int _frame60 = 16667;

/// Drives a [Runner] by hand and records what it does to its engine.
class _Harness {
  _Harness([Runner? runner]) : runner = runner ?? Runner() {
    engine.on('beforeUpdate', (event) {
      steps++;
      engineDeltas.add(event['delta'] as double);
      log.add('step');
    });
    this.runner.attach(
      engine,
      onTick: () {
        ticks++;
        log.add('tick');
      },
      onBeforeUpdate: (delta) {
        callbackDeltas.add(delta);
        log.add('before');
      },
    );
  }

  final Runner runner;
  final Engine engine = Engine.create();
  int steps = 0;
  int ticks = 0;
  final List<double> engineDeltas = [];
  final List<double> callbackDeltas = [];
  final List<String> log = [];
  int _elapsed = 0;

  /// Advances the frame clock by [micros] and returns how many engine steps that frame ran.
  int frame(int micros) {
    _elapsed += micros;
    final int before = steps;
    runner.tick(Duration(microseconds: _elapsed));
    return steps - before;
  }

  /// Ticks at an absolute frame time.
  int frameAt(int micros) {
    _elapsed = micros;
    final int before = steps;
    runner.tick(Duration(microseconds: micros));
    return steps - before;
  }
}

void main() {
  group('Runner defaults', () {
    test('a new runner is a fixed 60 Hz loop, enabled and not running', () {
      final runner = Runner();

      expect(runner.delta, closeTo(1000 / 60, 1e-12));
      expect(runner.isFixed, isTrue);
      expect(runner.maxUpdates, 4);
      expect(runner.maxFrameDelta, closeTo(1000 / 15, 1e-12));
      expect(runner.enabled, isTrue);
      expect(runner.isRunning, isFalse);
      expect(runner.engine, isNull);
      expect(runner.fps, 60);
    });

    test('attach sets the engine without starting a frame callback', () {
      final harness = _Harness();

      expect(harness.runner.engine, same(harness.engine));
      expect(harness.runner.isRunning, isFalse);
    });

    test('tick before attach does nothing and does not throw', () {
      final runner = Runner();
      expect(() {
        runner.tick(Duration.zero);
        runner.tick(const Duration(milliseconds: 16));
      }, returnsNormally);
    });
  });

  group('Runner in fixed mode', () {
    test('the first tick only establishes the clock: it does not step the engine', () {
      final harness = _Harness();

      expect(harness.frameAt(0), 0);
      expect(harness.steps, 0);
      expect(harness.engine.timing.timestamp, 0);
    });

    test('the first tick does not step even when it arrives late', () {
      final harness = _Harness();

      expect(harness.frameAt(5000000), 0, reason: 'elapsed starts at 5 s');
      expect(harness.frame(_frame60), 1);
    });

    test('steps exactly once per 16.667 ms frame, always with the fixed delta', () {
      final harness = _Harness();
      harness.frameAt(0);

      for (int i = 0; i < 600; i++) {
        expect(harness.frame(_frame60), 1, reason: 'frame $i');
      }

      expect(harness.steps, 600);
      expect(harness.engineDeltas.every((delta) => (delta - 1000 / 60).abs() < 1e-12), isTrue);
      expect(harness.engine.timing.timestamp, closeTo(600 * 1000 / 60, 1e-6));
    });

    test('at 120 Hz (8.333 ms frames) it steps on every other frame: two frames, one step', () {
      final harness = _Harness();
      harness.frameAt(0);

      final perFrame = <int>[for (int i = 0; i < 600; i++) harness.frame(8333)];

      expect(perFrame.every((count) => count == 0 || count == 1), isTrue);
      expect(harness.steps, inInclusiveRange(299, 300));
      // After the first step the pattern strictly alternates.
      final int first = perFrame.indexOf(1);
      for (int i = first + 1; i < perFrame.length; i++) {
        expect(perFrame[i], 1 - perFrame[i - 1], reason: 'frame $i should alternate with frame ${i - 1}');
      }
    });

    test('at 120 Hz with ordinary frame jitter (+/- 0.3 ms) it still steps on every other frame', () {
      // Without care the accumulator sits right on the step threshold and jitter decides, frame by
      // frame, whether to step: 0,0,1,1 instead of 0,1,0,1, which shows as judder.
      for (final int seed in [5, 6, 7]) {
        final harness = _Harness();
        final random = math.Random(seed);
        harness.frameAt(0);

        // Frame times jitter around a perfectly regular 120 Hz vsync.
        final perFrame = <int>[
          for (int i = 1; i <= 600; i++) harness.frameAt((i * 8333.333).round() + random.nextInt(601) - 300),
        ];

        expect(harness.steps, inInclusiveRange(299, 301), reason: 'seed $seed');
        int repeats = 0;
        for (int i = 1; i < perFrame.length; i++) {
          if (perFrame[i] == perFrame[i - 1]) repeats++;
        }
        expect(repeats, lessThanOrEqualTo(2), reason: 'seed $seed: frames that broke the step / no-step rhythm');
      }
    });

    test('at 90 Hz (11.11 ms frames, jittered) the step count still matches real time with no bursts', () {
      final harness = _Harness();
      final random = math.Random(9);
      harness.frameAt(0);

      final perFrame = <int>[
        for (int i = 1; i <= 900; i++) harness.frameAt((i * 11111.11).round() + random.nextInt(601) - 300),
      ];

      // 10 seconds of frames: 600 steps.
      expect(harness.steps, inInclusiveRange(598, 601));
      expect(perFrame.every((count) => count == 0 || count == 1), isTrue, reason: 'never two steps in one frame');
      // Two frames in three step: there is never a run of two frames without a step.
      for (int i = 2; i < perFrame.length; i++) {
        expect(perFrame[i] + perFrame[i - 1], greaterThanOrEqualTo(1), reason: 'frames ${i - 1} and $i both idle');
      }
    });

    test('a 33.3 ms frame (a dropped frame at 60 Hz) runs two steps', () {
      final harness = _Harness();
      harness.frameAt(0);

      expect(harness.frame(_frame60), 1);
      expect(harness.frame(2 * _frame60), 2);
      expect(harness.frame(_frame60), 1);
      expect(harness.steps, 4);
    });

    test('a 50 ms frame runs three steps', () {
      final harness = _Harness();
      harness.frameAt(0);

      expect(harness.frame(3 * _frame60), 3);
    });

    test('frame jitter of +/- 1 ms around 16.67 ms still gives exactly one step per frame', () {
      final harness = _Harness();
      final random = math.Random(1);
      harness.frameAt(0);

      for (int i = 0; i < 600; i++) {
        final int jitter = random.nextInt(2001) - 1000; // microseconds
        expect(harness.frame(_frame60 + jitter), 1, reason: 'frame $i (jitter $jitter us)');
      }
    });

    test('a slowly drifting frame time (16.2 ms: a 61.7 Hz display) never doubles up or skips a step', () {
      final harness = _Harness();
      harness.frameAt(0);

      for (int i = 0; i < 600; i++) {
        expect(harness.frame(16200), 1, reason: 'frame $i');
      }
    });

    test('after a huge gap it runs at most maxUpdates steps and then carries on at one step per frame', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);

      expect(harness.frame(5000000), 4, reason: 'a 5 s gap is cut to maxUpdates steps');
      for (int i = 0; i < 20; i++) {
        expect(harness.frame(_frame60), 1, reason: 'frame $i after the gap: no backlog is worked off');
      }
    });

    test('maxUpdates limits the catch-up and the unworked backlog is dropped', () {
      final harness = _Harness(Runner(maxUpdates: 2));
      harness.frameAt(0);

      expect(harness.frame(4 * _frame60), 2, reason: '4 steps of time, but only 2 allowed');
      expect(harness.frame(_frame60), 1, reason: 'the other 2 steps are forgotten, not run late');
      expect(harness.frame(_frame60), 1);
      expect(harness.steps, 4);
    });

    test('repeated slow frames never spiral: each is capped separately', () {
      final harness = _Harness(Runner(maxUpdates: 3, maxFrameDelta: 1000));
      harness.frameAt(0);

      for (int i = 0; i < 10; i++) {
        expect(harness.frame(200000), 3, reason: 'slow frame $i');
      }
      expect(harness.frame(_frame60), 1);
    });

    test('maxFrameDelta cuts a long frame short before it is turned into steps', () {
      final harness = _Harness(Runner(maxUpdates: 100, maxFrameDelta: 50));
      harness.frameAt(0);

      expect(harness.frame(1000000), 3, reason: '1 s is cut to 50 ms = 3 steps');
    });

    test('a custom delta changes the step size and rate (120 Hz physics on a 60 Hz display)', () {
      final harness = _Harness(Runner(delta: 1000 / 120));
      harness.frameAt(0);

      for (int i = 0; i < 30; i++) {
        expect(harness.frame(_frame60), 2, reason: 'frame $i');
      }
      expect(harness.engineDeltas.every((delta) => (delta - 1000 / 120).abs() < 1e-12), isTrue);
      expect(harness.engine.timing.timestamp, closeTo(500, 1e-6));
    });

    test('a frame time that does not move the clock forward is ignored', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);

      expect(harness.frame(0), 0, reason: 'same timestamp twice');
      expect(harness.frameAt(1000), 0, reason: 'clock went backwards');
      expect(harness.steps, 1);
    });

    test('the simulation advances in real time: 10 s of 60 Hz frames is 600 steps of a coasting body', () {
      final harness = _Harness();
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      harness.engine.gravity.y = 0;
      box.setVelocity(Vector(1, 0));
      harness.engine.world.add(box);
      harness.frameAt(0);

      for (int i = 0; i < 600; i++) {
        harness.frame(_frame60);
      }

      expect(box.position.x, closeTo(600, 1e-6));
    });
  });

  group('Runner callbacks', () {
    test('onBeforeUpdate runs before each engine step with the step delta; onTick once after the frame', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.log.clear();

      harness.frame(2 * _frame60);

      expect(harness.log, ['before', 'step', 'before', 'step', 'tick']);
      expect(harness.callbackDeltas, hasLength(2));
      expect(harness.callbackDeltas.every((delta) => (delta - 1000 / 60).abs() < 1e-12), isTrue);
    });

    test('a force applied in onBeforeUpdate acts in the step that follows', () {
      final runner = Runner();
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      runner.attach(engine, onBeforeUpdate: (delta) => box.applyForce(box.position, Vector(0.0016, 0)));

      runner.tick(Duration.zero);
      runner.tick(const Duration(microseconds: _frame60));
      runner.tick(const Duration(microseconds: 2 * _frame60));

      final double perStep = 0.0016 / 1.6 * (1000 / 60) * (1000 / 60);
      expect(box.velocity.x, closeTo(2 * perStep, 1e-9));
    });

    test('onTick fires on frames that run no step (120 Hz) so the view can still repaint', () {
      final harness = _Harness();
      harness.frameAt(0);

      for (int i = 0; i < 10; i++) {
        harness.frame(8333);
      }

      expect(harness.ticks, 10);
      expect(harness.steps, lessThan(10));
    });

    test('enabled = false stops stepping but onTick keeps firing; re-enabling resumes without a burst', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);
      expect(harness.steps, 1);

      harness.runner.enabled = false;
      for (int i = 0; i < 30; i++) {
        expect(harness.frame(_frame60), 0);
      }
      expect(harness.ticks, 31);
      expect(harness.callbackDeltas, hasLength(1), reason: 'onBeforeUpdate is not called while disabled');

      harness.runner.enabled = true;
      expect(harness.frame(_frame60), 1, reason: 'the paused time is not caught up');
      expect(harness.frame(_frame60), 1);
    });

    test('the engine\'s timing.lastElapsed is filled in with the cost of the step', () {
      final harness = _Harness();
      harness.engine.timing.lastElapsed = -1;
      harness.frameAt(0);

      harness.frame(_frame60);

      expect(harness.engine.timing.lastElapsed, greaterThanOrEqualTo(0));
      expect(harness.engine.timing.lastElapsed, lessThan(1000));
    });
  });

  group('Runner in variable mode', () {
    test('steps once per frame with a delta that follows the frame time', () {
      final harness = _Harness(Runner(isFixed: false));
      harness.frameAt(0);

      for (int i = 0; i < 60; i++) {
        expect(harness.frame(20000), 1, reason: 'frame $i');
      }

      // The first delta is already between the default step and the frame time...
      expect(harness.engineDeltas.first, inInclusiveRange(1000 / 60, 20));
      // ...and it converges on the frame time.
      expect(harness.engineDeltas.last, closeTo(20, 0.01));
      for (int i = 1; i < harness.engineDeltas.length; i++) {
        expect(harness.engineDeltas[i], greaterThanOrEqualTo(harness.engineDeltas[i - 1]));
      }
    });

    test('steps once per frame at 120 Hz too, with a delta near 8.33 ms', () {
      final harness = _Harness(Runner(isFixed: false));
      harness.frameAt(0);

      for (int i = 0; i < 120; i++) {
        expect(harness.frame(8333), 1);
      }

      expect(harness.engineDeltas.last, closeTo(8.333, 0.01));
    });

    test('a 5 s gap is clamped: no step is longer than maxFrameDelta', () {
      final harness = _Harness(Runner(isFixed: false));
      harness.frameAt(0);
      for (int i = 0; i < 10; i++) {
        harness.frame(_frame60);
      }

      expect(harness.frame(5000000), 1);

      expect(harness.engineDeltas.last, lessThanOrEqualTo(1000 / 15 + 1e-9));
      expect(harness.engineDeltas.last, greaterThan(1000 / 60), reason: 'the long frame does lengthen the step');
      expect(harness.engineDeltas.every((delta) => delta > 0 && delta <= 1000 / 15 + 1e-9), isTrue);
    });

    test('one odd frame is smoothed instead of jolting the simulation', () {
      final harness = _Harness(Runner(isFixed: false));
      harness.frameAt(0);
      for (int i = 0; i < 60; i++) {
        harness.frame(_frame60);
      }

      harness.frame(40000); // a single 40 ms hitch

      expect(harness.engineDeltas.last, lessThan(25), reason: 'only part of the hitch reaches the step size');
      expect(harness.engineDeltas.last, greaterThan(17));
    });

    test('the delta passed to onBeforeUpdate is the one the engine is stepped with', () {
      final harness = _Harness(Runner(isFixed: false));
      harness.frameAt(0);
      for (final int micros in [12000, 19000, 16000, 30000, 9000]) {
        harness.frame(micros);
      }

      expect(harness.callbackDeltas, harness.engineDeltas);
    });
  });

  group('Runner bookkeeping', () {
    test('the fps estimate converges on the display rate', () {
      final harness = _Harness();
      harness.frameAt(0);
      for (int i = 0; i < 100; i++) {
        harness.frame(8333);
      }
      expect(harness.runner.fps, closeTo(120, 0.5));

      for (int i = 0; i < 100; i++) {
        harness.frame(33333);
      }
      expect(harness.runner.fps, closeTo(30, 0.5));
    });

    test('the fps estimate reports the real frame rate even when frames are longer than maxFrameDelta', () {
      final harness = _Harness();
      harness.frameAt(0);
      for (int i = 0; i < 100; i++) {
        harness.frame(100000); // 10 fps
      }
      expect(harness.runner.fps, closeTo(10, 0.5));
    });

    test('reset() forgets the last frame time: the next tick starts a fresh interval instead of catching up', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);
      expect(harness.steps, 1);

      harness.runner.reset();
      expect(harness.frame(3000000), 0, reason: 'first tick after reset only sets the clock');
      expect(harness.frame(_frame60), 1);
      expect(harness.steps, 2);
    });

    test('reset() also clears a partly filled accumulator', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(12000); // 12 ms banked, no step yet
      expect(harness.steps, 0);

      harness.runner.reset();
      harness.frame(_frame60);
      expect(harness.frame(8000), 0, reason: 'only 8 ms have passed since the reset');
    });

    test('attach() to another engine redirects the steps', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);

      final other = Engine.create();
      int otherSteps = 0;
      other.onBeforeUpdate(() => otherSteps++);
      harness.runner.attach(other);
      harness.runner.tick(const Duration(seconds: 10));
      harness.runner.tick(const Duration(seconds: 10, microseconds: _frame60));

      expect(harness.steps, 1, reason: 'the old engine is no longer stepped');
      expect(otherSteps, 1);
      expect(harness.runner.engine, same(other));
    });

    test('stop() detaches the engine and callbacks: further ticks do nothing', () {
      final harness = _Harness();
      harness.frameAt(0);
      harness.frame(_frame60);

      harness.runner.stop();

      expect(harness.runner.isRunning, isFalse);
      expect(harness.runner.engine, isNull);
      final int ticks = harness.ticks;
      harness.frame(_frame60);
      harness.frame(_frame60);
      expect(harness.steps, 1);
      expect(harness.ticks, ticks);
    });

    test('stop(), pause() and resume() on a runner that was never started are harmless', () {
      expect(() => Runner().stop(), returnsNormally);
      expect(() {
        Runner()
          ..pause()
          ..resume();
      }, returnsNormally);
    });
  });

  group('Runner with the Flutter frame clock', () {
    testWidgets('run() steps the engine on every pumped frame', (tester) async {
      final engine = Engine.create();
      final box = Bodies.rectangle(0, 0, 20, 20);
      engine.world.add(box);
      final runner = Runner();
      addTearDown(runner.stop);
      int ticks = 0;
      final deltas = <double>[];

      runner.run(engine, onTick: () => ticks++, onBeforeUpdate: deltas.add);
      expect(runner.isRunning, isTrue);
      expect(runner.engine, same(engine));

      await tester.pump(); // first frame: sets the clock
      expect(box.position.y, 0);
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(deltas, hasLength(30));
      expect(deltas.every((delta) => (delta - 1000 / 60).abs() < 1e-12), isTrue);
      expect(ticks, 30);
      expect(engine.timing.timestamp, closeTo(500, 1e-6));
      expect(box.position.y, greaterThan(50));

      runner.stop(); // the test binding insists that no ticker outlives the test body
    });

    testWidgets('pause() stops the engine, resume() continues without a catch-up burst, stop() ends it', (
      tester,
    ) async {
      final engine = Engine.create();
      final box = Bodies.rectangle(0, 0, 20, 20);
      engine.world.add(box);
      final runner = Runner();
      addTearDown(runner.stop);
      int steps = 0;
      engine.onBeforeUpdate(() => steps++);

      runner.run(engine);
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(steps, 10);

      runner.pause();
      final double pausedY = box.position.y;
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(steps, 10);
      expect(box.position.y, pausedY);
      expect(runner.isRunning, isTrue, reason: 'paused, not stopped');

      runner.resume();
      await tester.pump(const Duration(milliseconds: 16)); // re-establishes the clock
      expect(steps, 10, reason: 'the 320 ms spent paused must not be simulated');
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(steps, 15);
      expect(box.position.y, greaterThan(pausedY));

      runner.stop();
      final double stoppedY = box.position.y;
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(steps, 15);
      expect(box.position.y, stoppedY);
      expect(runner.isRunning, isFalse);
    });

    testWidgets('calling run() again swaps the engine without leaking the first ticker', (tester) async {
      final first = Engine.create(), second = Engine.create();
      int firstSteps = 0, secondSteps = 0;
      first.onBeforeUpdate(() => firstSteps++);
      second.onBeforeUpdate(() => secondSteps++);
      final runner = Runner();
      addTearDown(runner.stop);

      runner.run(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      runner.run(second);
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(firstSteps, 1);
      expect(secondSteps, 5);

      runner.stop();
      await tester.pump(const Duration(milliseconds: 16));
      expect(secondSteps, 5);
    });

    testWidgets('the deprecated runWithCallback still delivers the frame time in seconds and a correction factor', (
      tester,
    ) async {
      final runner = Runner();
      addTearDown(runner.stop);
      final calls = <List<double>>[];

      // ignore: deprecated_member_use
      runner.runWithCallback((dt, correction) => calls.add([dt, correction]));
      await tester.pump();
      expect(calls, isEmpty, reason: 'the first frame has no interval');
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 32));

      expect(calls, hasLength(6));
      for (final call in calls.take(5)) {
        expect(call[0], closeTo(0.016, 1e-9), reason: 'dt is in seconds');
      }
      // Correction is this frame's dt over the previous one (the first is measured against 1/60 s).
      expect(calls[0][1], closeTo(0.016 / (1 / 60), 1e-9));
      expect(calls[1][1], closeTo(1, 1e-9));
      expect(calls[5][0], closeTo(0.032, 1e-9));
      expect(calls[5][1], closeTo(2, 1e-9));

      runner.stop();
      await tester.pump(const Duration(milliseconds: 16));
      expect(calls, hasLength(6), reason: 'stop() also ends the legacy loop');
    });

    testWidgets('runWithCallback applies the time scale of the given timing to the correction', (tester) async {
      final runner = Runner();
      addTearDown(runner.stop);
      final timing = EngineTimingOptions();
      final corrections = <double>[];

      // ignore: deprecated_member_use
      runner.runWithCallback((dt, correction) => corrections.add(correction), engineTiming: timing);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      timing.timeScale = 0.5;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      timing.timeScale = 0;
      await tester.pump(const Duration(milliseconds: 16));

      expect(corrections[1], closeTo(1, 1e-9));
      expect(corrections[2], closeTo(0.5, 1e-9), reason: 'time scale halved this frame');
      expect(corrections[3], closeTo(1, 1e-9));
      expect(corrections[4], 0, reason: 'frozen');

      runner.stop();
    });
  });
}
