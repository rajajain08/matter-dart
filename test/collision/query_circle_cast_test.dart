import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Vector _at(Vector from, Vector to, double fraction) {
  return Vector(from.x + (to.x - from.x) * fraction, from.y + (to.y - from.y) * fraction);
}

void main() {
  group('Query.circleCast', () {
    test('against a wall: the centre stops one radius short of it', () {
      final Body wall = Bodies.rectangle(300, 200, 40, 400); // left face at x = 280
      final Vector from = Vector(100, 200), to = Vector(500, 200);

      final RaycastHit hit = Query.circleCast([wall], from, to, 15)!;

      expect(hit.body, same(wall));
      expect(_at(from, to, hit.fraction).x, closeTo(265, 1e-9));
      expect(hit.point.x, closeTo(280, 1e-9));
      expect(hit.point.y, closeTo(200, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-12));
      expect(hit.normal.y, closeTo(0, 1e-12));
    });

    test('against a wall at an angle: the contact is where the circle touches, not where its centre aims', () {
      final Body floor = Bodies.rectangle(300, 320, 600, 40); // top face at y = 300
      final Vector from = Vector(100, 100), to = Vector(300, 300);

      final RaycastHit hit = Query.circleCast([floor], from, to, 20)!;
      final Vector centre = _at(from, to, hit.fraction);

      expect(centre.y, closeTo(280, 1e-9));
      expect(centre.x, closeTo(280, 1e-9));
      expect(hit.point.x, closeTo(280, 1e-9), reason: 'straight below the centre');
      expect(hit.point.y, closeTo(300, 1e-9));
      expect(hit.normal.y, closeTo(-1, 1e-12));
    });

    test('against a circle: the centres end up the sum of the radii apart', () {
      final Body ball = Bodies.circle(300, 200, 30);
      final Vector from = Vector(100, 210), to = Vector(500, 210);

      final RaycastHit hit = Query.circleCast([ball], from, to, 10)!;
      final Vector centre = _at(from, to, hit.fraction);

      expect(Vector.distance(centre, ball.position), closeTo(40, 1e-9));
      expect(Vector.distance(hit.point, ball.position), closeTo(30, 1e-9), reason: 'the point is on the ball');
      expect(Vector.distance(hit.point, centre), closeTo(10, 1e-9), reason: 'and on the moving circle');
      expect(hit.normal.x * 10 + hit.point.x, closeTo(centre.x, 1e-9));
      expect(hit.normal.y * 10 + hit.point.y, closeTo(centre.y, 1e-9));
    });

    test('against the corner of a polygon: it touches the corner itself', () {
      final Body box = Bodies.rectangle(300, 300, 100, 100); // top left corner at (250, 250)
      // Passing above and to the left, 6 units clear of the corner if it were a point.
      final Vector from = Vector(100, 242), to = Vector(500, 242);

      final RaycastHit hit = Query.circleCast([box], from, to, 10)!;
      final Vector centre = _at(from, to, hit.fraction);

      expect(hit.point.x, closeTo(250, 1e-9));
      expect(hit.point.y, closeTo(250, 1e-9));
      expect(Vector.distance(centre, Vector(250, 250)), closeTo(10, 1e-9));
      expect(centre.x, closeTo(250 - 6, 1e-9), reason: 'sqrt(10^2 - 8^2) before the corner');
      expect(hit.normal.x, closeTo(-0.6, 1e-9));
      expect(hit.normal.y, closeTo(-0.8, 1e-9));
    });

    test('a grazing pass misses, a slightly closer one hits', () {
      final Body box = Bodies.rectangle(300, 300, 100, 100); // top face at y = 250
      final Body ball = Bodies.circle(300, 100, 30); // lowest point at y = 130

      // Along the top of the box.
      expect(Query.circleCast([box], Vector(100, 239.9), Vector(500, 239.9), 10), isNull);
      expect(Query.circleCast([box], Vector(100, 240.1), Vector(500, 240.1), 10), isNotNull);
      // Past its top left corner (250, 250) on a diagonal that comes within 50 / sqrt(2) = 35.36 of it.
      expect(Query.circleCast([box], Vector(175, 275), Vector(275, 175), 35), isNull);
      expect(Query.circleCast([box], Vector(175, 275), Vector(275, 175), 36), isNotNull);
      // Under the ball.
      expect(Query.circleCast([ball], Vector(100, 140.1), Vector(500, 140.1), 10), isNull);
      expect(Query.circleCast([ball], Vector(100, 139.9), Vector(500, 139.9), 10), isNotNull);
      // Stopping short.
      expect(Query.circleCast([box], Vector(100, 300), Vector(239, 300), 10), isNull);
      expect(Query.circleCast([box], Vector(100, 300), Vector(241, 300), 10), isNotNull);
      // Moving away.
      expect(Query.circleCast([box], Vector(200, 300), Vector(0, 300), 10), isNull);
    });

    test('starting already overlapping: reported at once, at the nearest point of the body', () {
      final Body box = Bodies.rectangle(300, 300, 100, 100);
      final Body ball = Bodies.circle(300, 100, 30);

      // The circle's edge is in the box, its centre outside.
      RaycastHit hit = Query.circleCast([box], Vector(245, 300), Vector(600, 300), 10)!;
      expect(hit.fraction, 0);
      expect(hit.point.x, closeTo(250, 1e-9));
      expect(hit.point.y, closeTo(300, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-12), reason: 'out of the box, towards the centre of the circle');

      // The centre is inside the box.
      hit = Query.circleCast([box], Vector(260, 300), Vector(600, 300), 10)!;
      expect(hit.fraction, 0);
      expect(hit.point.x, closeTo(250, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-12), reason: 'out through the nearest side');

      // Overlapping a circle.
      hit = Query.circleCast([ball], Vector(300, 135), Vector(300, 400), 10)!;
      expect(hit.fraction, 0);
      expect(hit.point.y, closeTo(130, 1e-9));
      expect(hit.normal.y, closeTo(1, 1e-12));

      // Leaving the caster out, the first other body is found.
      hit = Query.circleCast([ball, box], ball.position, Vector(300, 400), 30, where: (body) => body != ball)!;
      expect(hit.body, same(box));
      expect(_at(ball.position, Vector(300, 400), hit.fraction).y, closeTo(220, 1e-9));
    });

    test('with a radius of 0 it agrees with Query.raycast', () {
      final math.Random random = math.Random(5);
      final List<Body> scene = [
        for (int i = 0; i < 30; i++)
          switch (i % 3) {
            0 => Bodies.circle(random.nextDouble() * 600, random.nextDouble() * 400, 8 + random.nextDouble() * 30),
            1 => Bodies.rectangle(
              random.nextDouble() * 600,
              random.nextDouble() * 400,
              20 + random.nextDouble() * 60,
              20 + random.nextDouble() * 60,
              BodyOptions(angle: random.nextDouble() * 3),
            ),
            _ => Bodies.polygon(
              random.nextDouble() * 600,
              random.nextDouble() * 400,
              3 + i % 5,
              10 + random.nextDouble() * 30,
            ),
          },
      ];
      for (int i = 0; i < 300; i++) {
        final Vector from = Vector(random.nextDouble() * 600, random.nextDouble() * 400);
        final Vector to = Vector(random.nextDouble() * 600, random.nextDouble() * 400);
        final RaycastHit? ray = Query.raycast(scene, from, to), cast = Query.circleCast(scene, from, to, 0);

        expect(cast == null, ray == null, reason: 'cast $i');
        if (ray == null || cast == null) continue;
        expect(cast.body, same(ray.body));
        expect(cast.fraction, ray.fraction);
        expect(cast.point.x, ray.point.x);
        expect(cast.normal.y, ray.normal.y);
      }
    });

    test('the first touch along the way is the one found, whatever the shapes: checked by stepping along', () {
      final math.Random random = math.Random(9);
      for (int n = 0; n < 60; n++) {
        final List<Body> scene = [
          for (int i = 0; i < 12; i++)
            switch (i % 4) {
              0 => Bodies.circle(random.nextDouble() * 600, random.nextDouble() * 400, 8 + random.nextDouble() * 30),
              1 => Bodies.rectangle(
                random.nextDouble() * 600,
                random.nextDouble() * 400,
                20 + random.nextDouble() * 80,
                10 + random.nextDouble() * 60,
                BodyOptions(angle: random.nextDouble() * 3),
              ),
              2 => Bodies.polygon(
                random.nextDouble() * 600,
                random.nextDouble() * 400,
                3 + i % 5,
                10 + random.nextDouble() * 30,
              ),
              _ => Bodies.fromVertices(random.nextDouble() * 600, random.nextDouble() * 400, [
                Vector(0, 0), Vector(20, 0), Vector(20, 40), Vector(60, 40), Vector(60, 60), Vector(0, 60), //
              ], BodyOptions(angle: random.nextDouble() * 3)),
            },
        ];
        for (int k = 0; k < 10; k++) {
          final Vector from = Vector(random.nextDouble() * 600, random.nextDouble() * 400);
          final Vector to = Vector(random.nextDouble() * 600, random.nextDouble() * 400);
          final double radius = 2 + random.nextDouble() * 20;
          if (Query.circle(scene, from, radius).isNotEmpty) continue; // starts overlapping: covered elsewhere

          // Walk the circle along in small steps until it overlaps something.
          final double length = Vector.distance(from, to);
          final int steps = (length / 0.05).ceil();
          double? walked;
          for (int step = 1; step <= steps; step++) {
            if (Query.circle(scene, _at(from, to, step / steps), radius).isNotEmpty) {
              walked = step / steps;
              break;
            }
          }

          final RaycastHit? hit = Query.circleCast(scene, from, to, radius);
          final String where = 'scene $n, cast $k: from $from to $to, radius $radius';
          if (walked == null) {
            // Too slight a touch for the walk to notice is still a touch.
            if (hit != null) {
              expect(Query.circle(scene, _at(from, to, hit.fraction), radius + 0.02), isNotEmpty, reason: where);
            }
            continue;
          }
          expect(hit, isNotNull, reason: where);
          expect(hit!.fraction, lessThanOrEqualTo(walked + 1e-9), reason: where);
          expect(hit.fraction, greaterThan(walked - 0.05 / length - 1e-9), reason: where);
          // At the moment of contact the circle touches the body it names, at the point it names.
          final Vector centre = _at(from, to, hit.fraction);
          expect(Vector.distance(centre, hit.point), closeTo(radius, 1e-6), reason: where);
          expect(Query.circle([hit.body], centre, radius + 1e-6), [hit.body], reason: where);
          expect(hit.point.x + hit.normal.x * radius, closeTo(centre.x, 1e-6), reason: where);
          expect(hit.point.y + hit.normal.y * radius, closeTo(centre.y, 1e-6), reason: where);
        }
      }
    });

    test('takes a where test, reports the body and the part of a compound body, and uses up no body id', () {
      final Body wall = Bodies.rectangle(300, 200, 40, 400, BodyOptions(label: 'wall'));
      final Body sensor = Bodies.rectangle(200, 200, 40, 400, BodyOptions(label: 'sensor', isSensor: true));
      final Vector from = Vector(50, 200), to = Vector(500, 200);

      expect(Query.circleCast([wall, sensor], from, to, 10)!.body, same(sensor));
      expect(Query.circleCast([wall, sensor], from, to, 10, where: (body) => !body.isSensor)!.body, same(wall));

      final Body cup = Bodies.fromVertices(300, 300, [
        Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60), //
        Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
      ]);
      // Dropped into the cup, a ball of radius 10 comes to rest on its floor, 60 below its rim.
      final Vector top = Vector(cup.bounds.min.x + 50, cup.bounds.min.y - 50);
      final RaycastHit hit = Query.circleCast([cup], top, Vector(top.x, top.y + 300), 10)!;
      expect(hit.body, same(cup));
      expect(cup.parts.skip(1), contains(hit.part));
      expect(_at(top, Vector(top.x, top.y + 300), hit.fraction).y, closeTo(cup.bounds.min.y + 50, 1e-9));

      final int id = Bodies.rectangle(0, 0, 1, 1).id;
      for (int i = 0; i < 10; i++) {
        Query.circleCast([wall, cup], from, to, 10);
      }
      expect(Bodies.rectangle(0, 0, 1, 1).id, id + 1);
    });
  });
}
