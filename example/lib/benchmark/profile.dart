/// Where the time of an engine step goes.
///
/// [ProfiledEngine.step] is a copy of `Engine.update` (one step of 1/60 s, time scale 1, no sub-steps) with a clock
/// read between its phases. It calls the same public solver functions in the same order, and [profileScene] checks
/// after every run whether it left the bodies exactly where `Engine.update` leaves them
/// ([ProfileResult.matchesEngine]). When the engine's step loop changes, that check says so and this copy has to be
/// brought up to date.
///
/// The copy covers what the benchmark scenes need: no body is added, removed, moved by hand or made static while
/// it runs. The engine's private bookkeeping for those cases, and the part of its sleeping logic that depends on
/// it, is not copied, so scenes with sleeping enabled may not match exactly.
library;

import 'dart:convert';

import 'package:matter_dart/matter_dart.dart';

import 'harness.dart';
import 'matter_dart_world.dart';
import 'scenes.dart';

/// The phases of a step, in the order they are reported.
enum Phase {
  /// `Composite.allBodies` and `allConstraints`: the engine copies the world's lists three times per update.
  worldLists('World lists'),

  /// Putting bodies to sleep and waking them.
  sleeping('Sleeping'),

  /// Gravity, Verlet integration, bounds and vertex updates.
  integration('Integration'),

  /// Both constraint passes.
  constraints('Constraints'),

  /// The broadphase grid.
  broadphase('Broadphase grid'),

  /// Mid phase (bounds test) and narrow phase (circle maths or SAT).
  narrowphase('Narrow phase'),

  /// Creating, updating and expiring collision pairs.
  pairs('Pairs bookkeeping'),

  /// The position solver, with its pre and post steps.
  positionSolve('Position solve'),

  /// The velocity solver, with its pre step.
  velocitySolve('Velocity solve'),

  /// Clearing forces and refreshing the reported velocities.
  finish('Velocities and forces');

  const Phase(this.label);

  /// Name shown in the report.
  final String label;
}

/// An engine stepped through the instrumented copy of the step loop.
class ProfiledEngine {
  /// Wraps [engine], which must use one sub-step and a time scale of 1.
  ProfiledEngine(this.engine) : assert(engine.subSteps == 1 && engine.timing.timeScale == 1);

  /// The engine being stepped.
  final Engine engine;

  /// Clock ticks spent in each phase so far, indexed by [Phase.index].
  final List<int> ticks = List<int>.filled(Phase.values.length, 0);

  /// Candidate pairs the broadphase produced, summed over the steps.
  int broadphasePairs = 0;

  /// Candidate pairs that reached the narrow phase (not filtered out, not both at rest, bounds overlapping),
  /// summed over the steps. Counted after the clock of the narrow phase has been read.
  int narrowphaseTests = 0;

  /// Collisions the narrow phase found, summed over the steps.
  int collisions = 0;

  /// Pairs the solver iterated over (active or recently active), summed over the steps.
  int trackedPairs = 0;

  /// Steps taken since the last [reset].
  int steps = 0;

  final Stopwatch _clock = Stopwatch()..start();

  /// Forgets everything measured so far.
  void reset() {
    ticks.fillRange(0, ticks.length, 0);
    broadphasePairs = 0;
    narrowphaseTests = 0;
    collisions = 0;
    trackedPairs = 0;
    steps = 0;
  }

  /// One update of 1/60 s. Mirrors `Engine.update` followed by `Engine._step`.
  void step() {
    const double delta = frameDelta;
    const double timeScale = 1;
    final Engine engine = this.engine;
    final Composite world = engine.world;
    final Pairs pairs = engine.pairs;
    final Stopwatch clock = _clock;
    int from = clock.elapsedTicks;
    int now;

    engine.timing.timestamp += delta * timeScale;
    engine.timing.lastDelta = delta * timeScale;
    final double timestamp = engine.timing.timestamp;

    // Engine.update reads the list once for Sleeping.update, once in _step and once to refresh the velocities.
    final List<Body> sleepingList = engine.enableSleeping ? world.allBodies() : const <Body>[];
    final List<Body> allBodies = world.allBodies();
    final List<Constraint> allConstraints = world.allConstraints();
    final List<Body> finishList = world.allBodies();
    now = clock.elapsedTicks;
    ticks[Phase.worldLists.index] += now - from;
    from = now;

    if (engine.enableSleeping) {
      Sleeping.update(sleepingList, timeScale);
      now = clock.elapsedTicks;
      ticks[Phase.sleeping.index] += now - from;
      from = now;
    }

    // Gravity, then integration.
    final double gravityScale = engine.gravity.scale;
    if (!((engine.gravity.x == 0 && engine.gravity.y == 0) || gravityScale == 0)) {
      final double gx = engine.gravity.x * gravityScale;
      final double gy = engine.gravity.y * gravityScale;
      for (int i = 0; i < allBodies.length; i++) {
        final Body body = allBodies[i];
        if (body.isStatic || body.isSleeping) continue;
        body.force.y += body.mass * gy;
        body.force.x += body.mass * gx;
      }
    }
    for (int i = 0; i < allBodies.length; i++) {
      final Body body = allBodies[i];
      if (body.isStatic || body.isSleeping) continue;
      body.update(delta, timeScale);
    }
    now = clock.elapsedTicks;
    ticks[Phase.integration.index] += now - from;
    from = now;

    if (allConstraints.isNotEmpty) {
      Constraint.preSolveAll(allBodies);
      for (int i = 0; i < engine.constraintIterations; i++) {
        Constraint.solveAll(allConstraints, 1);
      }
      Constraint.postSolveAll(allBodies);
      now = clock.elapsedTicks;
      ticks[Phase.constraints.index] += now - from;
      from = now;
    }

    final bool worldModified = world.isModified;
    engine.grid.update(allBodies, engine, worldModified);
    if (worldModified) world.setModified(false, false, true);
    now = clock.elapsedTicks;
    ticks[Phase.broadphase.index] += now - from;
    from = now;

    final List<Collision> found = Detector.collisions(engine.grid.pairsList, engine);
    now = clock.elapsedTicks;
    ticks[Phase.narrowphase.index] += now - from;
    from = now;

    pairs.update(found, timestamp);
    pairs.removeOld(timestamp);
    now = clock.elapsedTicks;
    ticks[Phase.pairs.index] += now - from;
    from = now;

    if (engine.enableSleeping) {
      Sleeping.afterCollisions(pairs.list, timeScale);
      Sleeping.afterSeparations(pairs.collisionEnd, timeScale);
      now = clock.elapsedTicks;
      ticks[Phase.sleeping.index] += now - from;
      from = now;
    }

    Resolver.preSolvePosition(pairs.list);
    for (int i = 0; i < engine.positionIterations; i++) {
      Resolver.solvePosition(pairs.list, timeScale);
    }
    Resolver.postSolvePosition(allBodies);
    now = clock.elapsedTicks;
    ticks[Phase.positionSolve.index] += now - from;
    from = now;

    if (allConstraints.isNotEmpty) {
      Constraint.preSolveAll(allBodies);
      for (int i = 0; i < engine.constraintIterations; i++) {
        Constraint.solveAll(allConstraints, 1);
      }
      Constraint.postSolveAll(allBodies);
      now = clock.elapsedTicks;
      ticks[Phase.constraints.index] += now - from;
      from = now;
    }

    Resolver.preSolveVelocity(pairs.list);
    for (int i = 0; i < engine.velocityIterations; i++) {
      Resolver.solveVelocity(pairs.list, 1);
    }
    now = clock.elapsedTicks;
    ticks[Phase.velocitySolve.index] += now - from;
    from = now;

    for (int i = 0; i < allBodies.length; i++) {
      final Body body = allBodies[i];
      body.force.x = 0;
      body.force.y = 0;
      body.torque = 0;
    }
    for (int i = 0; i < finishList.length; i++) {
      final Body body = finishList[i];
      if (body.isStatic || body.isSleeping) continue;
      body.updateVelocities();
    }
    now = clock.elapsedTicks;
    ticks[Phase.finish.index] += now - from;

    // Off the clock: how many of the candidates the detector had to look at closely.
    final List<GridPair> candidates = engine.grid.pairsList;
    for (int i = 0; i < candidates.length; i++) {
      final Body bodyA = candidates[i].body1, bodyB = candidates[i].body2;
      if ((bodyA.isStatic || bodyA.isSleeping) && (bodyB.isStatic || bodyB.isSleeping)) continue;
      if (!Detector.canCollide(bodyA.collisionFilter, bodyB.collisionFilter)) continue;
      if (bodyA.bounds.overlaps(bodyB.bounds)) narrowphaseTests++;
    }

    broadphasePairs += engine.grid.pairsList.length;
    collisions += found.length;
    trackedPairs += pairs.list.length;
    steps++;
  }
}

/// The profile of one scene.
class ProfileResult {
  /// Creates a result.
  ProfileResult({
    required this.scene,
    required this.msPerStep,
    required this.phaseMs,
    required this.broadphasePairs,
    required this.narrowphaseTests,
    required this.collisions,
    required this.trackedPairs,
    required this.matchesEngine,
    required this.plainMsPerStep,
  });

  /// The scene.
  final SceneSpec scene;

  /// Milliseconds per step through the instrumented copy.
  final double msPerStep;

  /// Milliseconds per step of each phase, indexed by [Phase.index].
  final List<double> phaseMs;

  /// Candidate pairs per step from the broadphase.
  final double broadphasePairs;

  /// Candidate pairs per step whose bounds overlap, the ones the narrow phase tests.
  final double narrowphaseTests;

  /// Collisions per step from the narrow phase.
  final double collisions;

  /// Pairs per step the solver iterated over.
  final double trackedPairs;

  /// Whether the copy left every body exactly where `Engine.update` did.
  final bool matchesEngine;

  /// Milliseconds per step of the real `Engine.update` over the same frames, to show what the clock reads cost.
  final double plainMsPerStep;

  /// One machine-readable line for the report.
  String get jsonLine => 'PROFILE ${jsonEncode(toJson())}';

  /// The result as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'engine': matterDartEngine,
    'mode': buildMode,
    'scene': scene.name,
    'bodies': scene.bodies.length,
    'msPerStep': double.parse(msPerStep.toStringAsFixed(4)),
    'plainMsPerStep': double.parse(plainMsPerStep.toStringAsFixed(4)),
    'matchesEngine': matchesEngine,
    'broadphasePairs': broadphasePairs.round(),
    'narrowphaseTests': narrowphaseTests.round(),
    'collisions': collisions.round(),
    'trackedPairs': trackedPairs.round(),
    'phases': <String, double>{
      for (final Phase phase in Phase.values) phase.label: double.parse(phaseMs[phase.index].toStringAsFixed(4)),
    },
  };
}

String _positions(Engine engine) {
  double sum = 0;
  int index = 0;
  for (final Body body in engine.world.allBodies()) {
    index++;
    sum += body.position.x * (1 + index % 7) + body.position.y * (1 + index % 5) + body.angle * 3;
  }
  return sum.toStringAsFixed(9);
}

/// Profiles [scene]: [SceneSpec.warmup] frames untimed, then [SceneSpec.steps] frames through the instrumented copy,
/// [runs] times; the run with the median total is reported.
ProfileResult profileScene(SceneSpec scene, {int runs = 3}) {
  assert(scene.subSteps == 1, 'The instrumented copy has no sub-steps.');
  final List<ProfileResult> results = <ProfileResult>[];

  for (int run = 0; run < runs; run++) {
    final ProfiledEngine profiled = ProfiledEngine(buildEngine(scene));
    for (int i = 0; i < scene.warmup; i++) {
      profiled.step();
    }
    profiled.reset();
    for (int i = 0; i < scene.steps; i++) {
      profiled.step();
    }

    // The same frames through the real engine: the bodies must end up in the same place.
    final Engine plain = buildEngine(scene);
    for (int i = 0; i < scene.warmup; i++) {
      plain.update(frameDelta, 1);
    }
    final Stopwatch watch = Stopwatch()..start();
    for (int i = 0; i < scene.steps; i++) {
      plain.update(frameDelta, 1);
    }
    watch.stop();

    final double toMs = 1000 / Stopwatch().frequency / scene.steps;
    final List<double> phaseMs = <double>[for (final int t in profiled.ticks) t * toMs];
    results.add(
      ProfileResult(
        scene: scene,
        msPerStep: phaseMs.reduce((double a, double b) => a + b),
        phaseMs: phaseMs,
        broadphasePairs: profiled.broadphasePairs / profiled.steps,
        narrowphaseTests: profiled.narrowphaseTests / profiled.steps,
        collisions: profiled.collisions / profiled.steps,
        trackedPairs: profiled.trackedPairs / profiled.steps,
        matchesEngine: _positions(profiled.engine) == _positions(plain),
        plainMsPerStep: watch.elapsedMicroseconds / 1000 / scene.steps,
      ),
    );
  }

  results.sort((ProfileResult a, ProfileResult b) => a.msPerStep.compareTo(b.msPerStep));
  return results[results.length ~/ 2];
}

/// The scenes that are profiled by default.
List<SceneSpec> profileScenes() {
  const Set<String> names = <String>{
    'circles-800',
    'polygons-300',
    'circles-5000',
    'polygons-2000',
    'pile-2000-sleeping',
    'cloth-40x25',
  };
  return allScenes().where((SceneSpec scene) => names.contains(scene.name)).toList();
}

/// Formats [results] as a Markdown table: one column per scene, one row per phase, each cell the share of the step.
String profileTable(List<ProfileResult> results) {
  final StringBuffer out = StringBuffer();
  out.writeln('| Phase | ${results.map((ProfileResult r) => '`${r.scene.name}`').join(' | ')} |');
  out.writeln('| --- | ${results.map((ProfileResult _) => '---:').join(' | ')} |');
  for (final Phase phase in Phase.values) {
    final Iterable<String> cells = results.map((ProfileResult r) {
      final double share = r.msPerStep == 0 ? 0 : r.phaseMs[phase.index] / r.msPerStep * 100;
      return share < 0.05 ? '-' : '${share.toStringAsFixed(1)} %';
    });
    out.writeln('| ${phase.label} | ${cells.join(' | ')} |');
  }
  out.writeln('| **ms per step** | ${results.map((ProfileResult r) => '**${formatMs(r.msPerStep)}**').join(' | ')} |');
  out.writeln(
    '| Broadphase pairs per step | ${results.map((ProfileResult r) => '${r.broadphasePairs.round()}').join(' | ')} |',
  );
  out.writeln(
    '| of which reach the narrow phase | ${results.map((ProfileResult r) => '${r.narrowphaseTests.round()}').join(' | ')} |',
  );
  out.writeln('| Collisions per step | ${results.map((ProfileResult r) => '${r.collisions.round()}').join(' | ')} |');
  out.writeln(
    '| Pairs the solver walks | ${results.map((ProfileResult r) => '${r.trackedPairs.round()}').join(' | ')} |',
  );
  return out.toString();
}
