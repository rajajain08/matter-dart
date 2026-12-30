/// Builds a benchmark scene in matter_dart 1.0.0, the release before 2.0.
///
/// Same scene, same order of creation, same defaults as `example/lib/benchmark/matter_dart_world.dart`. In 1.0.0
/// circles collide as polygons of 4 to 6 sides for the radii used here (true circles arrived in 2.0), and the
/// engine has no sub-steps: a scene that asks for n sub-steps gets n updates of 1/n of the frame.
library;

import 'dart:typed_data';

import 'package:matter_dart/matter_dart.dart';

import '../../../example/lib/benchmark/harness.dart';
import '../../../example/lib/benchmark/scenes.dart';

/// The name under which results are reported. Keep in step with `pubspec.yaml`.
const String matterDart1Engine = 'matter_dart 1.0.0';

Body _body(BodySpec spec) {
  // 1.0.0 writes into the options it is given, so every body gets its own.
  final BodyOptions options = BodyOptions(
    friction: spec.friction,
    restitution: spec.restitution,
    isStatic: spec.isStatic ? true : null,
    collisionFilter: spec.group == 0 ? null : CollisionFilter(category: 0x0001, mask: 0xFFFFFFFF, group: spec.group),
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
          Bodies.rectangle(spec.x + part.dx, spec.y + part.dy, part.width, part.height, BodyOptions()),
      ];
      return Body.create(options);
  }
}

/// A scene running in matter_dart 1.0.0 with the engine's default settings.
class MatterDart1World extends BenchWorld {
  /// Builds [scene]: bodies first, then the walls, with the walls added to the world first.
  MatterDart1World(this.scene) : engine = Engine.create(EngineOptions(enableSleeping: scene.sleeping)) {
    final List<Body> bodies = <Body>[for (final BodySpec spec in scene.bodies) _body(spec)];
    final List<Body> walls = <Body>[for (final BodySpec spec in scene.walls) _body(spec)];
    // In 1.0.0 the world and the pair set are nullable fields that Engine.create always fills in.
    final Composite world = engine.world!;
    world.add(<MatterObject>[...walls, ...bodies]);
    for (final ConstraintSpec spec in scene.constraints) {
      world.add(<MatterObject>[
        Constraint(
          bodyA: spec.bodyA < 0 ? null : bodies[spec.bodyA],
          bodyB: bodies[spec.bodyB],
          pointA: Vector(spec.ax, spec.ay),
          pointB: Vector(spec.bx, spec.by),
          length: spec.length,
          stiffness: spec.stiffness,
        ),
      ]);
    }
    for (final Body body in bodies) {
      if (!body.isStatic) _dynamic.add(body);
    }
  }

  /// The scene being simulated.
  final SceneSpec scene;

  /// The engine being measured.
  final Engine engine;

  final List<Body> _dynamic = <Body>[];

  @override
  void step() {
    final int subSteps = scene.subSteps;
    for (int i = 0; i < subSteps; i++) {
      engine.update(frameDelta / subSteps, 1);
    }
  }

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
    for (final Pair pair in engine.pairs!.list) {
      if (pair.isActive) count++;
    }
    return count;
  }
}
