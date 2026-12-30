/// Builds a benchmark scene in `matter_dart`.
library;

import 'dart:typed_data';

import 'package:matter_dart/matter_dart.dart';

import '../ui/project_about.dart';
import 'harness.dart';
import 'scenes.dart';

/// The name under which `matter_dart` results are reported.
const String matterDartEngine = 'matter_dart ${ProjectAbout.version}';

/// Creates the body a [BodySpec] describes.
Body buildBody(BodySpec spec) {
  final BodyOptions options = BodyOptions(
    friction: spec.friction,
    restitution: spec.restitution,
    isStatic: spec.isStatic ? true : null,
    collisionFilter: spec.group == 0 ? null : CollisionFilter(group: spec.group),
    inertia: spec.fixedRotation ? double.infinity : null,
  );
  switch (spec.kind) {
    case BodyKind.circle:
      return Bodies.circle(spec.x, spec.y, spec.radius, options);
    case BodyKind.box:
      return Bodies.rectangle(spec.x, spec.y, spec.width, spec.height, options);
    case BodyKind.polygon:
      return Bodies.polygon(spec.x, spec.y, spec.sides, spec.radius, options);
    case BodyKind.compound:
      options.parts = <Body>[
        for (final PartSpec part in spec.parts)
          Bodies.rectangle(spec.x + part.dx, spec.y + part.dy, part.width, part.height),
      ];
      return Body.create(options);
  }
}

/// Creates an engine holding [scene]: bodies first, then the walls, with the walls added to the world first.
Engine buildEngine(SceneSpec scene) {
  final Engine engine = Engine.create(EngineOptions(enableSleeping: scene.sleeping, subSteps: scene.subSteps));
  final List<Body> bodies = <Body>[for (final BodySpec spec in scene.bodies) buildBody(spec)];
  final List<Body> walls = <Body>[for (final BodySpec spec in scene.walls) buildBody(spec)];
  engine.world.add(<Body>[...walls, ...bodies]);

  for (final ConstraintSpec spec in scene.constraints) {
    engine.world.add(
      Constraint(
        bodyA: spec.bodyA < 0 ? null : bodies[spec.bodyA],
        bodyB: bodies[spec.bodyB],
        pointA: Vector(spec.ax, spec.ay),
        pointB: Vector(spec.bx, spec.by),
        length: spec.length,
        stiffness: spec.stiffness,
      ),
    );
  }
  return engine;
}

/// A scene running in `matter_dart` with the engine's default settings.
class MatterDartWorld extends BenchWorld {
  /// Builds [scene].
  MatterDartWorld(SceneSpec scene) : engine = buildEngine(scene) {
    // The walls come first in the world; the scene's bodies follow in creation order.
    final List<Body> all = engine.world.allBodies();
    for (int i = 4; i < all.length; i++) {
      if (!all[i].isStatic) _dynamic.add(all[i]);
    }
  }

  /// The engine being measured.
  final Engine engine;

  final List<Body> _dynamic = <Body>[];

  @override
  void step() => engine.update(frameDelta, 1);

  @override
  void readPositions(Float64List xy) {
    for (int i = 0; i < _dynamic.length; i++) {
      xy[i * 2] = _dynamic[i].position.x;
      xy[i * 2 + 1] = _dynamic[i].position.y;
    }
  }

  @override
  int get awakeCount {
    int count = 0;
    for (final Body body in _dynamic) {
      if (!body.isSleeping) count++;
    }
    return count;
  }

  @override
  int get contactCount {
    int count = 0;
    for (final Pair pair in engine.pairs.list) {
      if (pair.isActive) count++;
    }
    return count;
  }
}

/// A [WorldFactory] for `matter_dart`.
BenchWorld matterDartWorld(SceneSpec scene) => MatterDartWorld(scene);
