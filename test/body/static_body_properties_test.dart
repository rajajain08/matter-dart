// A static body keeps what the application tells it: the material it is given in its options, and the mass
// properties set while it is static, which apply once it is made dynamic.
//
// Matter.js 0.17.1 (checked with node): `{ isStatic: true, restitution: 0.9, friction: 0.3 }` gives restitution 0
// and friction 1; `Body.setMass(box, 10)` on a static box gives it mass 10 and inverse mass 0.1 and is forgotten by
// `Body.setStatic(box, false)`; `setVertices` and `scale` while static leave the mass of the old outline.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('the material of a static body', () {
    test('defaults to restitution 0 and friction 1, as in Matter.js', () {
      final floor = Bodies.rectangle(0, 0, 400, 20, BodyOptions(isStatic: true));
      expect(floor.restitution, 0);
      expect(floor.friction, 1);
      expect(floor.frictionStatic, 0.5);
    });

    test('is what its options say', () {
      final floor = Bodies.rectangle(
        0,
        0,
        400,
        20,
        BodyOptions(isStatic: true, restitution: 0.9, friction: 0.02, frictionStatic: 3),
      );
      expect(floor.restitution, 0.9);
      expect(floor.friction, 0.02);
      expect(floor.frictionStatic, 3);
    });

    test('one of the two can be given without the other', () {
      final bouncy = Bodies.rectangle(0, 0, 400, 20, BodyOptions(isStatic: true, restitution: 0.9));
      expect(bouncy.restitution, 0.9);
      expect(bouncy.friction, 1);
      final icy = Bodies.rectangle(0, 0, 400, 20, BodyOptions(isStatic: true, friction: 0));
      expect(icy.restitution, 0);
      expect(icy.friction, 0);
    });

    /// How far a box with restitution [box] comes back up after a fall of 180 units onto a floor with [floor].
    double rebound({required double floor, required double box}) {
      final engine = Engine.create();
      final ground = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true, restitution: floor));
      final body = Bodies.rectangle(200, 100, 40, 40, BodyOptions(restitution: box, frictionAir: 0));
      engine.world.add([ground, body]);
      bool landed = false;
      double highest = double.infinity;
      for (int i = 0; i < 240; i++) {
        engine.update();
        if (body.position.y > 275) landed = true;
        if (landed && body.position.y < highest) highest = body.position.y;
      }
      return 280 - highest;
    }

    test('a bouncy static floor bounces a box exactly as a bouncy box bounces off a plain floor', () {
      expect(rebound(floor: 0, box: 0), lessThan(1), reason: 'test setup: no bounce without restitution');
      final double bouncyBox = rebound(floor: 0, box: 0.9);
      expect(bouncyBox, greaterThan(15), reason: 'test setup: a bouncy box bounces');

      expect(rebound(floor: 0.9, box: 0), closeTo(bouncyBox, 1e-9));
    });

    test('a ball rolling onto an icy static floor keeps sliding', () {
      double travelled(double floorFriction) {
        final engine = Engine.create();
        final floor = Bodies.rectangle(2000, 310, 8000, 20, BodyOptions(isStatic: true, friction: floorFriction));
        final box = Bodies.rectangle(100, 280, 40, 40, BodyOptions(friction: 0.5, frictionAir: 0));
        engine.world.add([floor, box]);
        for (int i = 0; i < 30; i++) {
          engine.update();
        }
        box.setVelocity(Vector(6, 0));
        for (int i = 0; i < 120; i++) {
          engine.update();
        }
        return box.position.x - 100;
      }

      expect(travelled(1), lessThan(100));
      expect(travelled(0), closeTo(6 * 120, 5));
    });

    test('survives a round trip through setStatic(false) and setStatic(true)', () {
      final wall = Bodies.rectangle(0, 0, 20, 400, BodyOptions(isStatic: true, restitution: 0.9, friction: 0.02));

      wall.setStatic(false);
      expect(wall.restitution, 0.9, reason: 'as a dynamic body it has the material of its options');
      expect(wall.friction, 0.02);
      wall.setStatic(true);

      expect(wall.restitution, 0.9);
      expect(wall.friction, 0.02);
    });

    test('assigned while static survives the round trip too', () {
      final wall = Bodies.rectangle(0, 0, 20, 400, BodyOptions(isStatic: true));
      wall
        ..restitution = 0.7
        ..friction = 0.3;

      wall.setStatic(false);
      expect(wall.restitution, 0, reason: 'the default of a dynamic body');
      expect(wall.friction, 0.1);
      wall.setStatic(true);

      expect(wall.restitution, 0.7);
      expect(wall.friction, 0.3);
    });

    test('a dynamic body made static gets restitution 0 and friction 1, and its own back afterwards', () {
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(restitution: 0.5, friction: 0.3));
      box.setStatic(true);
      expect(box.restitution, 0);
      expect(box.friction, 1);
      box.setStatic(false);
      expect(box.restitution, 0.5);
      expect(box.friction, 0.3);
    });

    test('calling setStatic(true) again does not undo a change made while static', () {
      final wall = Bodies.rectangle(0, 0, 20, 400, BodyOptions(isStatic: true));
      wall.restitution = 0.7;
      wall.setStatic(true);
      expect(wall.restitution, 0.7);
      expect(wall.mass, double.infinity);
    });
  });

  group('the mass of a static body', () {
    test('setMass keeps it immovable and is remembered for when it becomes dynamic', () {
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isStatic: true));
      box.setMass(10);

      expect(box.mass, double.infinity);
      expect(box.inverseMass, 0);
      box.setStatic(false);
      expect(box.mass, 10);
      expect(box.inverseMass, closeTo(0.1, 1e-15));
      // The inertia follows the mass, as it does for a dynamic body.
      expect(box.inertia, closeTo((Bodies.rectangle(0, 0, 40, 40)..setMass(10)).inertia, 1e-9));
    });

    test('setDensity and setInertia are remembered too', () {
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isStatic: true));
      box
        ..setDensity(0.01)
        ..setInertia(1234);

      expect(box.density, double.infinity);
      expect(box.inverseInertia, 0);
      box.setStatic(false);
      expect(box.density, 0.01);
      expect(box.mass, closeTo(16, 1e-12));
      expect(box.inertia, 1234);
    });

    test('setVertices on a static body leaves mass = density x area once it is dynamic', () {
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isStatic: true));
      box.setVertices(Bodies.rectangle(0, 0, 80, 80).vertices);
      expect(box.mass, double.infinity);
      box.setStatic(false);

      final reference = Bodies.rectangle(0, 0, 80, 80);
      expect(box.area, 6400);
      expect(box.mass, closeTo(reference.mass, 1e-12));
      expect(box.inertia, closeTo(reference.inertia, 1e-6));
    });

    test('the mass and inertia options of a body created static apply once it is dynamic', () {
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isStatic: true, mass: 10, inertia: 500));
      expect(box.mass, double.infinity);
      box.setStatic(false);

      expect(box.mass, 10);
      expect(box.inertia, 500);
    });

    test('a compound body scaled while static weighs the same as one scaled while dynamic', () {
      Body lShape({required bool isStatic}) => Body.create(
        BodyOptions(parts: [Bodies.rectangle(0, 0, 120, 20), Bodies.rectangle(-50, 50, 20, 80)], isStatic: isStatic),
      );

      final scaledStatic = lShape(isStatic: true)..scale(2, 2);
      scaledStatic.setStatic(false);
      final scaledDynamic = lShape(isStatic: false)..scale(2, 2);

      expect(scaledStatic.mass, closeTo(scaledDynamic.mass, 1e-9));
      expect(scaledStatic.inertia, closeTo(scaledDynamic.inertia, 1e-6));
      expect(scaledStatic.area, closeTo(scaledDynamic.area, 1e-9));
    });

    test('a static circle scaled and released has the mass of the bigger circle', () {
      final ball = Bodies.circle(0, 0, 10, BodyOptions(isStatic: true));
      ball.scale(2, 2);
      ball.setStatic(false);

      final reference = Bodies.circle(0, 0, 20);
      expect(ball.mass, closeTo(reference.mass, 1e-12));
      expect(ball.inertia, closeTo(reference.inertia, 1e-9));
    });
  });

  group('what the solver had in store for a body is dropped when it is made static', () {
    // The correction a constraint was warming up for the next step stayed on the body, and kicked it by up to 1.4
    // units when it was made dynamic again.
    test('a stone held static in a sling flies like one that was never held', () {
      // Two identical stones on identical elastics. One is held (made static) for a while first; both are then
      // released from the same place.
      ({Body stone, double storedPull}) released({required bool heldFirst}) {
        final engine = Engine.create();
        final stone = Bodies.circle(0, 40, 10, BodyOptions(frictionAir: 0.05));
        engine.world.add([stone, Constraint(pointA: Vector(0, 0), bodyB: stone, length: 0, stiffness: 0.01)]);
        double storedPull = 0;
        if (heldFirst) {
          for (int i = 0; i < 20; i++) {
            engine.update();
          }
          storedPull = Vector(stone.constraintImpulse.x, stone.constraintImpulse.y).magnitude();
          stone.setStatic(true);
        }
        stone.setPosition(Vector(-50, 0));
        stone.setStatic(false);
        stone.frictionAir = 0;
        stone.setVelocity(Vector(0, 0));
        engine.update();
        return (stone: stone, storedPull: storedPull);
      }

      final fresh = released(heldFirst: false), held = released(heldFirst: true);
      expect(held.storedPull, greaterThan(0.01), reason: 'test setup: the elastic was pulling when the stone was held');
      expect(Vector.distance(fresh.stone.position, held.stone.position), lessThan(1e-9));
    });

    test('setStatic(true) clears constraintImpulse', () {
      final engine = Engine.create();
      final stone = Bodies.circle(0, 40, 10);
      engine.world.add([stone, Constraint(pointA: Vector(0, 0), bodyB: stone, length: 0, stiffness: 0.01)]);
      for (int i = 0; i < 20; i++) {
        engine.update();
      }

      stone.setStatic(true);

      expect(stone.constraintImpulse.x, 0);
      expect(stone.constraintImpulse.y, 0);
      expect(stone.constraintImpulse.angle, 0);
    });

    test('positionImpulse is dropped as well', () {
      final box = Bodies.rectangle(0, 0, 40, 40);
      box.positionImpulse
        ..x = 0.5
        ..y = -0.5;
      box.setStatic(true);
      expect(box.positionImpulse.x, 0);
      expect(box.positionImpulse.y, 0);
    });
  });
}
