import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Randomised scenes run for a long time: whatever is thrown into a closed
/// box, the simulation must stay finite, keep everything inside, calm down,
/// and never throw. Seeds are fixed, so a failure can be replayed.
void main() {
  const double width = 600, height = 500, wall = 60;

  List<Body> box() {
    final options = BodyOptions(isStatic: true);
    return [
      Bodies.rectangle(width / 2, height + wall / 2, width + 2 * wall, wall, options),
      Bodies.rectangle(width / 2, -wall / 2, width + 2 * wall, wall, options),
      Bodies.rectangle(-wall / 2, height / 2, wall, height + 2 * wall, options),
      Bodies.rectangle(width + wall / 2, height / 2, wall, height + 2 * wall, options),
    ];
  }

  Body randomBody(math.Random rng) {
    final double x = 60 + rng.nextDouble() * (width - 120);
    final double y = 60 + rng.nextDouble() * (height - 160);
    final double size = 10 + rng.nextDouble() * 26;
    final options = BodyOptions(
      angle: rng.nextDouble() * math.pi * 2,
      restitution: rng.nextDouble() * 0.9,
      friction: rng.nextDouble(),
      frictionAir: rng.nextDouble() * 0.03,
      density: 0.0005 + rng.nextDouble() * 0.004,
      velocity: Vector((rng.nextDouble() - 0.5) * 30, (rng.nextDouble() - 0.5) * 30),
      angularVelocity: (rng.nextDouble() - 0.5) * 0.4,
    );

    switch (rng.nextInt(7)) {
      case 0:
        return Bodies.circle(x, y, size / 2, options);
      case 1:
        return Bodies.rectangle(x, y, size * (0.5 + rng.nextDouble() * 1.5), size, options);
      case 2:
        return Bodies.polygon(x, y, 3 + rng.nextInt(6), size * 0.6, options);
      case 3:
        return Bodies.trapezoid(x, y, size * 1.5, size, rng.nextDouble(), options);
      case 4:
        return Bodies.rectangle(x, y, size * 1.6, size, options..chamfer = ChamferOptions(radius: [size * 0.2]));
      case 5:
        // A concave "L".
        return Bodies.fromVertices(x, y, [
          Vector(0, 0),
          Vector(size, 0),
          Vector(size, size * 0.4),
          Vector(size * 0.4, size * 0.4),
          Vector(size * 0.4, size),
          Vector(0, size),
        ], options);
      default:
        // A compound "T".
        return Body.create(
          options
            ..parts = [
              Bodies.rectangle(x, y, size * 1.4, size * 0.4),
              Bodies.rectangle(x, y + size * 0.5, size * 0.4, size),
            ],
        );
    }
  }

  void expectHealthy(Engine engine, List<Body> bodies, String label) {
    for (final body in bodies) {
      final String what = '$label: ${body.label} #${body.id}';
      expect(body.position.x.isFinite && body.position.y.isFinite, isTrue, reason: '$what has a finite position');
      expect(body.angle.isFinite, isTrue, reason: '$what has a finite angle');
      expect(body.velocity.x.isFinite && body.velocity.y.isFinite, isTrue, reason: '$what has a finite velocity');
      expect(body.position.x, inInclusiveRange(-5.0, width + 5), reason: '$what stayed in the box (x)');
      expect(body.position.y, inInclusiveRange(-5.0, height + 5), reason: '$what stayed in the box (y)');
      for (final Vertex vertex in body.vertices) {
        expect(vertex.x.isFinite && vertex.y.isFinite, isTrue, reason: '$what has finite vertices');
      }
    }
  }

  for (final ({int seed, int subSteps, bool sleeping}) config in [
    (seed: 1, subSteps: 1, sleeping: false),
    (seed: 2, subSteps: 1, sleeping: true),
    (seed: 3, subSteps: 3, sleeping: false),
    (seed: 4, subSteps: 2, sleeping: true),
    (seed: 5, subSteps: 1, sleeping: false),
    (seed: 6, subSteps: 1, sleeping: true),
  ]) {
    test('random scene ${config.seed} (subSteps ${config.subSteps}, sleeping ${config.sleeping}) stays sane', () {
      final rng = math.Random(config.seed);
      final engine = Engine.create(EngineOptions(subSteps: config.subSteps, enableSleeping: config.sleeping));
      final bodies = <Body>[for (int i = 0; i < 60; i++) randomBody(rng)];
      engine.world.add([...box(), ...bodies]);

      // Tie a few of them together with rods, springs and a pin to the world.
      final constraints = <Constraint>[
        for (int i = 0; i < 8; i++)
          Constraint(
            bodyA: bodies[rng.nextInt(bodies.length)],
            bodyB: bodies[rng.nextInt(bodies.length)],
            stiffness: rng.nextBool() ? 1 : 0.01 + rng.nextDouble() * 0.2,
            damping: rng.nextDouble() * 0.1,
          ),
        Constraint(pointA: Vector(width / 2, 60), bodyB: bodies.first, stiffness: 0.9),
      ];
      // A constraint from a body to itself has no meaning; drop those.
      engine.world.add(constraints.where((c) => !identical(c.bodyA, c.bodyB)));

      int collisionStarts = 0, collisionEnds = 0;
      engine.onCollisionStart((pairs) => collisionStarts += pairs.length);
      engine.onCollisionEnd((pairs) => collisionEnds += pairs.length);

      for (int step = 1; step <= 1500; step++) {
        // Stir the scene now and then: forces, teleports, removals, additions.
        if (step % 200 == 0) {
          final body = bodies[rng.nextInt(bodies.length)];
          body.applyForce(body.position, Vector((rng.nextDouble() - 0.5) * 0.2 * body.mass, -0.2 * body.mass));
        }
        if (step % 350 == 0) {
          final removed = bodies.removeAt(rng.nextInt(bodies.length));
          engine.world.remove(removed);
          final added = randomBody(rng);
          bodies.add(added);
          engine.world.add(added);
        }
        engine.update();
        if (step % 100 == 0) expectHealthy(engine, bodies, 'seed ${config.seed}, step $step');
      }

      // Leave it alone for a while: everything should have come to rest.
      for (int step = 0; step < 900; step++) {
        engine.update();
      }
      expectHealthy(engine, bodies, 'seed ${config.seed}, settled');
      final double fastest = bodies.map((b) => b.speed).reduce(math.max);
      expect(fastest, lessThan(3), reason: 'nothing is still flying around after 15 quiet seconds');
      expect(collisionStarts, greaterThan(60));
      expect(collisionEnds, lessThanOrEqualTo(collisionStarts));
    });
  }
}
