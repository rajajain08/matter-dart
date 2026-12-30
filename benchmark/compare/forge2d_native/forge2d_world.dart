/// Builds a benchmark scene in forge2d 0.15, which binds to the native Box2D v3 library (C, called through
/// `dart:ffi`; a WebAssembly build on the web).
///
/// The same choices as for forge2d 0.14 (see `../forge2d_dart/forge2d_world.dart`), with the differences Box2D v3
/// brings:
///
/// - **Scale.** World units are divided by [Forge2dNativeWorld.pixelsPerMetre]. The comparison uses 20, the scale
///   at which Box2D v3 was fastest of 20, 50 and 100 (the report shows all three).
/// - **Gravity, air friction, materials, sleeping**: as for 0.14. Gravity is the same 1000 units/s², bodies get the
///   damping that equals matter_dart's default air friction, friction and restitution are the scene's numbers,
///   sleeping is on only in the scenes that ask for it.
/// - **Solver.** Box2D v3 has no iteration counts: a step is cut into sub-steps (4 by default). Both the default
///   and a single sub-step, its cheapest setting, are measured: see [Forge2dNativeConfig].
/// - **Continuous collision** is switched off in the "1 sub-step, no CCD" configuration, because matter_dart has
///   none, and left on (the default) otherwise.
/// - **Threads.** forge2d runs Box2D on the calling thread; so does matter_dart.
/// - **Joints.** A constraint of length 0 becomes a revolute joint, any other a rigid distance joint.
/// - Box2D v3 does not report how many contacts are touching, so that column is empty for this engine.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forge2d/forge2d.dart';

import '../../../example/lib/benchmark/harness.dart';
import '../../../example/lib/benchmark/scenes.dart';

/// The name under which results are reported. Keep in step with `pubspec.yaml`.
const String forge2dNativeEngine = 'forge2d 0.15.1 (native Box2D v3)';

/// How Box2D v3 is set up for a run.
class Forge2dNativeConfig {
  /// Creates a configuration.
  const Forge2dNativeConfig(this.name, {required this.subStepCount, required this.continuous});

  /// forge2d as it ships: 4 sub-steps, continuous collision on.
  static const Forge2dNativeConfig defaults = Forge2dNativeConfig('defaults', subStepCount: 4, continuous: true);

  /// The cheapest setting: one sub-step and no continuous collision.
  static const Forge2dNativeConfig cheapest = Forge2dNativeConfig(
    '1 sub-step, no CCD',
    subStepCount: 1,
    continuous: false,
  );

  /// Label used in the report.
  final String name;

  /// Solver sub-steps per step.
  final int subStepCount;

  /// Whether continuous collision detection is on.
  final bool continuous;
}

/// A scene running in native Box2D v3 through forge2d 0.15. Call `initializeForge2D()` once before creating one.
class Forge2dNativeWorld extends BenchWorld {
  /// Builds [scene] at [pixelsPerMetre] world units to the metre.
  Forge2dNativeWorld(this.scene, this.config, {this.pixelsPerMetre = 20})
    : world = World(
        definition: WorldDef(
          gravity: Vector2(0, 1000 / pixelsPerMetre),
          enableSleep: scene.sleeping,
          enableContinuous: config.continuous,
        ),
      ) {
    final List<Body> bodies = <Body>[for (final BodySpec spec in scene.bodies) _body(spec)];
    for (final BodySpec wall in scene.walls) {
      _body(wall);
    }
    for (int i = 0; i < bodies.length; i++) {
      if (!scene.bodies[i].isStatic) _dynamic.add(bodies[i]);
    }

    final double s = pixelsPerMetre;
    Body? ground;
    for (final ConstraintSpec spec in scene.constraints) {
      final Body bodyB = bodies[spec.bodyB];
      final Body bodyA = spec.bodyA < 0 ? ground ??= world.createBody() : bodies[spec.bodyA];
      // The ground body sits at the origin, so a world position is also its local anchor.
      final Vector2 anchorA = Vector2(spec.ax / s, spec.ay / s);
      final Vector2 anchorB = Vector2(spec.bx / s, spec.by / s);
      if (spec.length == 0) {
        world.createRevoluteJoint(
          RevoluteJointDef(bodyA: bodyA, bodyB: bodyB, localAnchorA: anchorA, localAnchorB: anchorB),
        );
      } else {
        world.createDistanceJoint(
          DistanceJointDef(
            bodyA: bodyA,
            bodyB: bodyB,
            localAnchorA: anchorA,
            localAnchorB: anchorB,
            length: spec.length / s,
          ),
        );
      }
    }
  }

  /// The scene being simulated.
  final SceneSpec scene;

  /// Solver settings.
  final Forge2dNativeConfig config;

  /// World units per metre.
  final double pixelsPerMetre;

  /// The Box2D world.
  final World world;

  final List<Body> _dynamic = <Body>[];

  /// The damping that removes 1 % of a body's velocity per 1/60 s, matter_dart's default air friction.
  static const double _damping = 60 * (1 / 0.99 - 1);

  Body _body(BodySpec spec) {
    final double s = pixelsPerMetre;
    final Body body = world.createBody(
      BodyDef(
        type: spec.isStatic ? BodyType.static : BodyType.dynamic,
        position: Vector2(spec.x / s, spec.y / s),
        linearDamping: _damping,
        angularDamping: _damping,
        fixedRotation: spec.fixedRotation,
      ),
    );

    void shape(ShapeGeometry geometry) {
      body.createShape(
        geometry,
        ShapeDef(
          material: SurfaceMaterial(friction: spec.friction ?? 0.1, restitution: spec.restitution ?? 0),
          density: 1,
          filter: Filter(groupIndex: spec.group),
        ),
      );
    }

    switch (spec.kind) {
      case BodyKind.circle:
        shape(Circle(radius: spec.radius / s));
      case BodyKind.box:
        shape(Polygon.box(spec.width / 2 / s, spec.height / 2 / s));
      case BodyKind.polygon:
        // The corners Matter.Bodies.polygon would make.
        final double theta = 2 * math.pi / spec.sides;
        shape(
          Polygon(<Vector2>[
            for (int i = 0; i < spec.sides; i++)
              Vector2(
                math.cos(theta * 0.5 + i * theta) * spec.radius / s,
                math.sin(theta * 0.5 + i * theta) * spec.radius / s,
              ),
          ]),
        );
      case BodyKind.compound:
        for (final PartSpec part in spec.parts) {
          shape(Polygon.offsetBox(part.width / 2 / s, part.height / 2 / s, center: Vector2(part.dx / s, part.dy / s)));
        }
    }
    return body;
  }

  @override
  void step() {
    final int frames = scene.subSteps;
    final double dt = frameDelta / 1000 / frames;
    for (int i = 0; i < frames; i++) {
      world.step(dt, subStepCount: config.subStepCount);
    }
  }

  @override
  void readPositions(Float64List xy) {
    for (int i = 0; i < _dynamic.length; i++) {
      final Vector2 centre = _dynamic[i].worldCenterOfMass;
      xy[i * 2] = centre.x * pixelsPerMetre;
      xy[i * 2 + 1] = centre.y * pixelsPerMetre;
    }
  }

  @override
  int get awakeCount {
    int count = 0;
    for (final Body body in _dynamic) {
      if (body.isAwake) count++;
    }
    return count;
  }

  @override
  int get contactCount => -1;

  @override
  void dispose() => world.destroy();
}
