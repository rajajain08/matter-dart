import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A U shape opening upwards around (200, 200): a floor bar with a post at each end, leaving a 60-wide gap.
Body _cup() {
  final base = Bodies.rectangle(200, 240, 120, 20);
  final left = Bodies.rectangle(150, 200, 20, 100);
  final right = Bodies.rectangle(250, 200, 20, 100);
  return Body.create(BodyOptions(parts: [base, left, right], isStatic: true));
}

void main() {
  group('Query.ray and circles', () {
    test('a moving circle beyond the end of the ray, exactly in line with it, is not hit', () {
      final engine = Engine.create()..gravity.y = 0;
      final ball = Bodies.circle(100, 80, 20, BodyOptions(frictionAir: 0));
      engine.world.add(ball);
      ball.setVelocity(Vector(0, -6));
      engine.update(); // the ball is now at y = 74: its top is at 54, four units past the end of the ray

      expect(ball.position.y, closeTo(74, 1e-9));
      expect(Query.ray([ball], Vector(100, 0), Vector(100, 50)), isEmpty);
      expect(Query.raycast([ball], Vector(100, 0), Vector(100, 50)), isNull);
      // Long enough to reach it: a hit.
      expect(Query.ray([ball], Vector(100, 0), Vector(100, 55)), hasLength(1));
    });

    test('a ray that ends inside, starts inside or grazes a circle is judged by distance to the segment', () {
      final circle = Bodies.circle(100, 100, 20);

      expect(Query.ray([circle], Vector(0, 100), Vector(79, 100)), isEmpty, reason: 'stops 1 unit short');
      expect(Query.ray([circle], Vector(0, 100), Vector(81, 100)), hasLength(1), reason: 'ends 1 unit inside');
      expect(Query.ray([circle], Vector(100, 100), Vector(105, 100)), hasLength(1), reason: 'wholly inside');
      expect(Query.ray([circle], Vector(0, 121), Vector(300, 121)), isEmpty, reason: 'passes 1 unit outside');
      expect(Query.ray([circle], Vector(0, 121), Vector(300, 121), 4), hasLength(1), reason: 'a 4-wide ray reaches');
    });

    test('the result names the circle that was hit, like a polygon hit does', () {
      final circle = Bodies.circle(100, 100, 20);
      final Collision hit = Query.ray([circle], Vector(0, 100), Vector(300, 100)).single;

      expect(hit.collided, isTrue);
      expect(identical(hit.bodyA, circle), isTrue);
      expect(identical(hit.bodyB, circle), isTrue);
      expect(identical(hit.parentA, circle), isTrue);
    });

    test('a compound body with a circle part reports the part and its parent', () {
      final bar = Bodies.rectangle(200, 200, 100, 10);
      final knob = Bodies.circle(260, 200, 20);
      final body = Body.create(BodyOptions(parts: [bar, knob]));

      final Collision hit = Query.ray([body], Vector(270, 100), Vector(270, 300)).single;
      expect(identical(hit.bodyA, knob), isTrue);
      expect(identical(hit.parentA, body), isTrue);
    });
  });

  group('Query.raycast from inside a body', () {
    test('the normal faces the ray origin for a circle just as it does for a box', () {
      final circle = Bodies.circle(100, 100, 20);
      final box = Bodies.rectangle(300, 100, 40, 40);

      final RaycastHit fromCircle = Query.raycast([circle], Vector(100, 100), Vector(200, 100))!;
      final RaycastHit fromBox = Query.raycast([box], Vector(300, 100), Vector(400, 100))!;

      expect(fromCircle.point.x, closeTo(120, 1e-9), reason: 'where the ray leaves the circle');
      expect(fromCircle.normal.x, closeTo(-1, 1e-9));
      expect(fromCircle.normal.y, closeTo(0, 1e-9));
      expect(fromBox.point.x, closeTo(320, 1e-9));
      expect(fromBox.normal.x, closeTo(-1, 1e-9));
    });

    test('from outside, the circle normal still points out of the circle towards the origin', () {
      final circle = Bodies.circle(100, 100, 20);
      final RaycastHit hit = Query.raycast([circle], Vector(0, 100), Vector(200, 100))!;

      expect(hit.point.x, closeTo(80, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-9));
    });
  });

  group('Query.collides with a compound probe', () {
    test('a box in the gap of a U shape touches nothing, whichever of the two is the probe', () {
      final cup = _cup();
      final box = Bodies.rectangle(200, 190, 30, 30); // inside the gap, clear of the base and both posts

      expect(Query.collides(box, [cup]), isEmpty);
      expect(Query.collides(cup, [box]), isEmpty);
    });

    test('a box overlapping one post is found, whichever of the two is the probe', () {
      final cup = _cup();
      final box = Bodies.rectangle(165, 190, 30, 30); // reaches 5 units into the left post

      expect(Query.collides(box, [cup]), hasLength(1));
      expect(Query.collides(cup, [box]), hasLength(1));
    });

    test('two compound bodies are tested part against part', () {
      final cup = _cup();
      // A plus sign whose arms fit in the gap of the cup without touching it.
      final plus = Body.create(
        BodyOptions(parts: [Bodies.rectangle(200, 190, 40, 10), Bodies.rectangle(200, 190, 10, 40)]),
      );

      expect(Query.collides(plus, [cup]), isEmpty);

      plus.translate(Vector(-25, 0)); // the left arm now reaches into the left post
      expect(Query.collides(plus, [cup]), hasLength(1));
    });
  });
}
