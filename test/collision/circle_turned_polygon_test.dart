// A circle that stops being a circle while it is touching something (`Body.scale` with two different factors,
// `setVertices`, `setCentre`) gets polygon contacts from then on, solved like those of any other polygon.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  ({Engine engine, Body floor, Body ball}) restingBall() {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final ball = Bodies.circle(200, 270, 30);
    engine.world.add([floor, ball]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }
    return (engine: engine, floor: floor, ball: ball);
  }

  test('a resting ball squashed into an ellipse gets polygon contacts', () {
    final scene = restingBall();
    expect(scene.engine.pairs.list.single.collision.isCircleContact, isTrue, reason: 'test setup: a circle contact');

    scene.ball.scale(1, 1.05);
    expect(scene.ball.circleRadius, isNull, reason: 'test setup: no longer a circle');
    for (int i = 0; i < 30; i++) {
      scene.engine.update();
    }

    final Pair pair = scene.engine.pairs.list.single;
    expect(pair.isActive, isTrue);
    expect(pair.collision.supports, hasLength(2), reason: 'test setup: SAT made this contact');
    expect(pair.collision.isCircleContact, isFalse);
  });

  test('a resting ball given a box outline slides like any other box', () {
    // The same box, once made out of a ball that was already lying on the floor (the pair keeps its collision
    // record) and once with the collision records thrown away first, is given the same push.
    double slide({required bool forgetContacts}) {
      final scene = restingBall();
      scene.ball.setVertices(Bodies.rectangle(0, 0, 60, 60.5).vertices);
      if (forgetContacts) scene.engine.clear();
      for (int i = 0; i < 30; i++) {
        scene.engine.update();
      }
      final double startX = scene.ball.position.x;
      scene.ball.setVelocity(Vector(4, 0));
      for (int i = 0; i < 120; i++) {
        scene.engine.update();
      }
      return scene.ball.position.x - startX;
    }

    final double fresh = slide(forgetContacts: true);
    expect(fresh, closeTo(27.3, 0.5), reason: 'test setup: polygon friction stops the box within 27 units');
    expect(slide(forgetContacts: false), closeTo(fresh, 0.5));
  });
}
