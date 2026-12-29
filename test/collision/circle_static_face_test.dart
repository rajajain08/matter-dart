import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('a circle on a face of a static body', () {
    test('is not pressed through it by a load far beyond what the solver can carry', () {
      // A small ball in the corner between a floor and a wall, with a hundred times its weight in balls dropped
      // on it and a steady force driving it into the corner.
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 420, 600, 40, BodyOptions(isStatic: true));
      final wall = Bodies.rectangle(-20, 200, 40, 400, BodyOptions(isStatic: true));
      final ball = Bodies.circle(8, 392, 8);
      final List<Body> load = <Body>[
        for (int i = 0; i < 12; i++) Bodies.circle(30 + (i % 3) * 4, 340 - i * 62, 30, BodyOptions(density: 0.01)),
      ];
      engine.world.add([floor, wall, ball, ...load]);

      for (int i = 0; i < 600; i++) {
        ball.applyForce(ball.position, Vector(-0.0005, 0.0005));
        engine.update(1000 / 60);
        expect(ball.position.x, greaterThan(0), reason: 'step $i: in front of the wall');
        expect(ball.position.y, lessThan(400), reason: 'step $i: above the floor');
      }
    });

    test('rolls off the end of a ledge and falls below it', () {
      final engine = Engine.create();
      final ledge = Bodies.rectangle(100, 220, 200, 40, BodyOptions(isStatic: true));
      final ball = Bodies.circle(150, 190, 10, BodyOptions(frictionAir: 0));
      engine.world.add([ledge, ball]);
      ball.setVelocity(Vector(0.4, 0));

      double lowestWhileNearCorner = 0;
      for (int i = 0; i < 400; i++) {
        engine.update(1000 / 60);
        if (ball.position.x > 200 && ball.position.x < 215 && ball.position.y > lowestWhileNearCorner) {
          lowestWhileNearCorner = ball.position.y;
        }
      }
      // The top of the ledge is at y = 200. Past its end the ball swings round the corner and drops: it is not held
      // up at the level of the top.
      expect(ball.position.y, greaterThan(400));
      expect(ball.position.x, greaterThan(200));
      expect(lowestWhileNearCorner, greaterThan(200));
    });

    test('that starts inside the body leaves through the nearest face and stays out', () {
      final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0)));
      final block = Bodies.rectangle(0, 0, 200, 100, BodyOptions(isStatic: true));
      // 8 units below the top face, far from the others.
      final ball = Bodies.circle(20, -42, 5);
      engine.world.add([block, ball]);
      for (int i = 0; i < 60; i++) {
        engine.update(1000 / 60);
      }
      expect(ball.position.y, lessThan(-50), reason: 'out through the top');
      expect(ball.position.x, closeTo(20, 1e-6));
    });
  });
}
