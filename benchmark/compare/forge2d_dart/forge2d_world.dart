/// Builds a benchmark scene in forge2d 0.14, the pure Dart port of Box2D 2.x.
///
/// Every choice that could favour one engine is written down here:
///
/// - **Scale.** Box2D works in metres and is tuned for bodies of 0.1 to 10 m, so world units are divided by
///   [Forge2dWorld.pixelsPerMetre]. The comparison uses 100: the circles are 0.06 to 0.14 m in radius, the boxes
///   0.14 to 0.32 m. No scale suits forge2d best everywhere. Of 20, 50 and 100, its circle piles were fastest at
///   100 (by a quarter), its chains and compound bodies at 20; the report shows two scenes at all three.
/// - **Gravity.** matter_dart's default gravity is 0.001 units/ms², which is 1000 units/s². forge2d gets the same
///   acceleration, 1000 / pixelsPerMetre m/s² (10 m/s² at the default scale, Box2D's usual gravity), so bodies
///   fall the same distance in the same number of frames.
/// - **Air friction.** matter_dart bodies lose 1 % of their velocity per frame by default. forge2d bodies get the
///   linear and angular damping that does the same (0.606 per second).
/// - **Materials.** Friction and restitution are the scene's numbers (0.1 and 0 where the scene gives none, the
///   matter_dart defaults). The engines combine the two sides of a contact differently (matter_dart: the smaller
///   friction; Box2D: the geometric mean), so mixed contacts differ slightly. Density is uniform in both.
/// - **Iterations.** forge2d's defaults are 10 velocity and 10 position iterations; matter_dart's are 4 and 6. Both
///   are measured: see [Forge2dConfig].
/// - **Sleeping.** On only in the scenes that ask for it, in both engines. (Out of the box forge2d allows sleeping
///   and matter_dart does not.)
/// - **Continuous collision.** Always on in forge2d 0.14 (there is no public switch); matter_dart has none.
/// - **Joints.** A constraint of length 0 becomes a revolute joint, any other a rigid distance joint. matter_dart's
///   constraints are springs with the scene's stiffness, so a forge2d cloth stretches less.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forge2d/forge2d.dart';
import 'package:forge2d/forge2d.dart' as forge2d show velocityIterations, positionIterations;

import '../../../example/lib/benchmark/harness.dart';
import '../../../example/lib/benchmark/scenes.dart';

/// The name under which forge2d results are reported. Keep in step with `pubspec.yaml`.
const String forge2dEngine = 'forge2d 0.14.2+1';

/// How forge2d is set up for a run.
class Forge2dConfig {
  /// Creates a configuration.
  const Forge2dConfig(this.name, {required this.velocityIterations, required this.positionIterations});

  /// forge2d as it ships: 10 velocity and 10 position iterations.
  static const Forge2dConfig defaults = Forge2dConfig('defaults', velocityIterations: 10, positionIterations: 10);

  /// The iteration counts matter_dart uses by default: 4 velocity, 6 position.
  static const Forge2dConfig matched = Forge2dConfig('4 + 6 iterations', velocityIterations: 4, positionIterations: 6);

  /// Label used in the report.
  final String name;

  /// Velocity solver iterations per step.
  final int velocityIterations;

  /// Position solver iterations per step.
  final int positionIterations;
}

/// A scene running in forge2d.
class Forge2dWorld extends BenchWorld {
  /// Builds [scene] at [pixelsPerMetre] world units to the metre.
  Forge2dWorld(this.scene, this.config, {this.pixelsPerMetre = 100})
    : world = World(Vector2(0, 1000 / pixelsPerMetre)) {
    world.setAllowSleep(scene.sleeping);

    final List<Body> bodies = <Body>[for (final BodySpec spec in scene.bodies) _body(spec)];
    for (final BodySpec wall in scene.walls) {
      _body(wall);
    }
    for (final Body body in bodies) {
      if (body.bodyType != BodyType.static) _dynamic.add(body);
    }

    Body? ground;
    for (final ConstraintSpec spec in scene.constraints) {
      final Body bodyB = bodies[spec.bodyB];
      final Body bodyA = spec.bodyA < 0 ? ground ??= world.createBody(BodyDef()) : bodies[spec.bodyA];
      final Vector2 anchorA = spec.bodyA < 0
          ? Vector2(spec.ax / pixelsPerMetre, spec.ay / pixelsPerMetre)
          : bodyA.worldPoint(Vector2(spec.ax / pixelsPerMetre, spec.ay / pixelsPerMetre));
      final Vector2 anchorB = bodyB.worldPoint(Vector2(spec.bx / pixelsPerMetre, spec.by / pixelsPerMetre));
      if (spec.length == 0) {
        world.createJoint(RevoluteJoint(RevoluteJointDef<Body, Body>()..initialize(bodyA, bodyB, anchorB)));
      } else {
        final DistanceJointDef<Body, Body> def = DistanceJointDef<Body, Body>()
          ..initialize(bodyA, bodyB, anchorA, anchorB);
        def.length = spec.length / pixelsPerMetre;
        world.createJoint(DistanceJoint(def));
      }
    }
  }

  /// The scene being simulated.
  final SceneSpec scene;

  /// Iteration counts.
  final Forge2dConfig config;

  /// World units per metre.
  final double pixelsPerMetre;

  /// The forge2d world.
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
    final Filter filter = Filter()..groupIndex = spec.group;

    void fixture(Shape shape) {
      body.createFixture(
        FixtureDef(
          shape,
          friction: spec.friction ?? 0.1,
          restitution: spec.restitution ?? 0,
          density: 1,
          filter: filter,
        ),
      );
    }

    switch (spec.kind) {
      case BodyKind.circle:
        fixture(CircleShape(radius: spec.radius / s));
      case BodyKind.box:
        fixture(PolygonShape()..setAsBoxXY(spec.width / 2 / s, spec.height / 2 / s));
      case BodyKind.polygon:
        // The corners Matter.Bodies.polygon would make.
        final double theta = 2 * math.pi / spec.sides;
        fixture(
          PolygonShape()..set(<Vector2>[
            for (int i = 0; i < spec.sides; i++)
              Vector2(
                math.cos(theta * 0.5 + i * theta) * spec.radius / s,
                math.sin(theta * 0.5 + i * theta) * spec.radius / s,
              ),
          ]),
        );
      case BodyKind.compound:
        for (final PartSpec part in spec.parts) {
          fixture(
            PolygonShape()..setAsBox(part.width / 2 / s, part.height / 2 / s, Vector2(part.dx / s, part.dy / s), 0),
          );
        }
    }
    return body;
  }

  @override
  void step() {
    // The iteration counts are globals in forge2d 0.14.
    forge2d.velocityIterations = config.velocityIterations;
    forge2d.positionIterations = config.positionIterations;
    final int subSteps = scene.subSteps;
    final double dt = frameDelta / 1000 / subSteps;
    for (int i = 0; i < subSteps; i++) {
      world.stepDt(dt);
    }
  }

  @override
  void readPositions(Float64List xy) {
    for (int i = 0; i < _dynamic.length; i++) {
      final Vector2 centre = _dynamic[i].worldCenter;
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
  int get contactCount {
    int count = 0;
    for (final Contact contact in world.contactManager.contacts) {
      if (contact.isTouching()) count++;
    }
    return count;
  }
}
