import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _expectVector(Vector? actual, double x, double y, {double tolerance = 1e-9, String? reason}) {
  expect(actual, isNotNull, reason: reason);
  expect(actual!.x, closeTo(x, tolerance), reason: '${reason ?? 'vector'}: x');
  expect(actual.y, closeTo(y, tolerance), reason: '${reason ?? 'vector'}: y');
}

/// The distance from [point] to the nearest edge of the polygon [body].
double _distanceToOutline(Body body, Vector point) {
  double best = double.infinity;
  final vertices = body.vertices;
  for (int i = 0; i < vertices.length; i++) {
    final Vector p = vertices[i], q = vertices[(i + 1) % vertices.length];
    final double ex = q.x - p.x, ey = q.y - p.y;
    final double t = (((point.x - p.x) * ex + (point.y - p.y) * ey) / (ex * ex + ey * ey)).clamp(0.0, 1.0);
    best = math.min(best, Vector.distance(point, Vector(p.x + ex * t, p.y + ey * t)));
  }
  return best;
}

/// Checks the conventions every narrow-phase result must follow.
void _expectConventions(Collision collision, {String where = ''}) {
  final Body a = collision.bodyA, b = collision.bodyB;
  final Vector normal = collision.normal!, tangent = collision.tangent!, penetration = collision.penetration!;
  final double depth = collision.depth!;

  expect(a.id, lessThan(b.id), reason: '$where bodyA must be the lower id');
  expect(depth, greaterThan(0), reason: '$where depth');
  expect(depth.isFinite, isTrue, reason: '$where depth finite');
  expect(normal.magnitude(), closeTo(1, 1e-12), reason: '$where normal is a unit vector');
  expect(tangent.x, closeTo(-normal.y, 1e-12), reason: '$where tangent.x');
  expect(tangent.y, closeTo(normal.x, 1e-12), reason: '$where tangent.y');
  expect(penetration.x, closeTo(normal.x * depth, 1e-12), reason: '$where penetration.x');
  expect(penetration.y, closeTo(normal.y * depth, 1e-12), reason: '$where penetration.y');
  expect(identical(collision.parentA, a.parent), isTrue, reason: '$where parentA');
  expect(identical(collision.parentB, b.parent), isTrue, reason: '$where parentB');
}

void main() {
  group('CircleCollision.circleCircle', () {
    test('reports no collision for circles separated by a gap', () {
      final a = Bodies.circle(0, 0, 10);
      final b = Bodies.circle(25, 0, 10);

      expect(CircleCollision.circleCircle(a, b).collided, isFalse);
    });

    test('treats circles that touch exactly as not colliding (same rule as SAT)', () {
      final a = Bodies.circle(0, 0, 10);
      final b = Bodies.circle(20, 0, 10);

      expect(CircleCollision.circleCircle(a, b).collided, isFalse);
    });

    test('overlap along x: exact depth, normal from bodyB towards bodyA, contact on bodyA facing bodyB', () {
      final a = Bodies.circle(0, 0, 10);
      final b = Bodies.circle(15, 0, 10);

      final c = CircleCollision.circleCircle(a, b);

      expect(c.collided, isTrue);
      expect(identical(c.bodyA, a), isTrue);
      expect(identical(c.bodyB, b), isTrue);
      expect(c.depth, closeTo(5, 1e-12));
      _expectVector(c.normal, -1, 0, reason: 'normal (b is right of a, so b -> a is -x)');
      _expectVector(c.tangent, 0, -1, reason: 'tangent');
      _expectVector(c.penetration, -5, 0, reason: 'penetration');
      expect(c.supports, hasLength(1));
      _expectVector(c.supports.single, 10, 0, reason: 'contact point');
      _expectConventions(c);
    });

    test('overlap along a 3-4-5 diagonal gives the exact depth and normal', () {
      final a = Bodies.circle(100, 100, 10);
      final b = Bodies.circle(109, 112, 10); // centres 15 apart

      final c = CircleCollision.circleCircle(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(5, 1e-12));
      _expectVector(c.normal, -0.6, -0.8, tolerance: 1e-12, reason: 'normal');
      // On a's surface, 10 units from its centre towards b.
      _expectVector(c.supports.single, 106, 108, tolerance: 1e-12, reason: 'contact point');
      _expectConventions(c);
    });

    test('circles of different radii: depth is (rA + rB) - distance', () {
      final big = Bodies.circle(0, 0, 30);
      final small = Bodies.circle(0, 33, 5); // below the big one

      final c = CircleCollision.circleCircle(big, small);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(2, 1e-12));
      _expectVector(c.normal, 0, -1, reason: 'normal (small is below, so small -> big is -y)');
      _expectVector(c.supports.single, 0, 30, reason: 'contact on the big circle');
    });

    test('bodyA is the lower id whatever the argument order, with an identical result', () {
      final first = Bodies.circle(0, 0, 12);
      final second = Bodies.circle(7, -9, 8);

      final forward = CircleCollision.circleCircle(first, second);
      final backward = CircleCollision.circleCircle(second, first);

      for (final c in [forward, backward]) {
        expect(identical(c.bodyA, first), isTrue);
        expect(identical(c.bodyB, second), isTrue);
        _expectConventions(c);
      }
      expect(backward.depth, closeTo(forward.depth!, 1e-12));
      _expectVector(backward.normal, forward.normal!.x, forward.normal!.y, tolerance: 1e-12);
      _expectVector(backward.supports.single, forward.supports.single.x, forward.supports.single.y, tolerance: 1e-12);
    });

    test('the contact point is on the surface of bodyA and inside bodyB', () {
      final a = Bodies.circle(40, 60, 14);
      final b = Bodies.circle(52, 51, 9);

      final c = CircleCollision.circleCircle(a, b);
      final Vector contact = c.supports.single;

      expect(c.collided, isTrue);
      expect(Vector.distance(contact, a.position), closeTo(14, 1e-9), reason: 'on the surface of bodyA');
      expect(Vector.distance(contact, b.position), lessThan(9), reason: 'inside bodyB');
      // On the line joining the two centres.
      expect(Vector.cross3(a.position, b.position, contact), closeTo(0, 1e-9));
    });

    test('concentric circles give a finite unit normal and a depth of rA + rB', () {
      final a = Bodies.circle(50, 50, 10);
      final b = Bodies.circle(50, 50, 6);

      final c = CircleCollision.circleCircle(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(16, 1e-12));
      expect(c.normal!.x.isFinite && c.normal!.y.isFinite, isTrue);
      expect(c.supports.single.x.isFinite && c.supports.single.y.isFinite, isTrue);
      _expectConventions(c);
    });

    test('moving bodyA by the penetration vector leaves the circles exactly touching', () {
      final a = Bodies.circle(0, 0, 10);
      final b = Bodies.circle(11, 7, 10);
      final c = CircleCollision.circleCircle(a, b);
      expect(c.collided, isTrue);

      a.translate(c.penetration!);

      expect(Vector.distance(a.position, b.position), closeTo(20, 1e-9));
    });

    test('a previous collision object is recycled and updated in place', () {
      final a = Bodies.circle(0, 0, 10);
      final b = Bodies.circle(15, 0, 10);
      final first = CircleCollision.circleCircle(a, b);

      b.translate(Vector(2, 0));
      final second = CircleCollision.circleCircle(a, b, first);

      expect(identical(second, first), isTrue);
      expect(second.collided, isTrue);
      expect(second.depth, closeTo(3, 1e-12));
      _expectVector(second.supports.single, 10, 0);

      b.translate(Vector(10, 0));
      final third = CircleCollision.circleCircle(a, b, second);
      expect(third.collided, isFalse);
    });
  });

  group('CircleCollision.circlePolygon', () {
    test('circle resting in a face (circle has the lower id): exact depth, normal out of the face', () {
      final circle = Bodies.circle(5, -8, 10); // bottom at y = 2
      final box = Bodies.rectangle(0, 20, 40, 40); // top face at y = 0

      final c = CircleCollision.circlePolygon(circle, box);

      expect(c.collided, isTrue);
      expect(identical(c.bodyA, circle), isTrue);
      expect(c.depth, closeTo(2, 1e-12));
      _expectVector(c.normal, 0, -1, reason: 'normal (box -> circle is up)');
      _expectVector(c.penetration, 0, -2, reason: 'penetration');
      // The contact is the closest point of the polygon outline to the circle centre.
      expect(c.supports, hasLength(1));
      _expectVector(c.supports.single, 5, 0, reason: 'contact point');
      _expectConventions(c);
    });

    test('circle resting in a face (polygon has the lower id): the normal is reversed', () {
      final box = Bodies.rectangle(0, 20, 40, 40);
      final circle = Bodies.circle(5, -8, 10);

      final c = CircleCollision.circlePolygon(box, circle);

      expect(c.collided, isTrue);
      expect(identical(c.bodyA, box), isTrue);
      expect(identical(c.bodyB, circle), isTrue);
      expect(c.depth, closeTo(2, 1e-12));
      _expectVector(c.normal, 0, 1, reason: 'normal (circle -> box is down)');
      _expectVector(c.supports.single, 5, 0, reason: 'contact point');
      _expectConventions(c);
    });

    test('the circle may be passed as either argument', () {
      final circle = Bodies.circle(23, -4, 10);
      final box = Bodies.rectangle(0, 20, 40, 40);

      final one = CircleCollision.circlePolygon(circle, box);
      final depth = one.depth!;
      final normal = one.normal!.clone();
      final other = CircleCollision.circlePolygon(box, circle);

      expect(identical(other.bodyA, circle), isTrue);
      expect(other.depth, closeTo(depth, 1e-12));
      _expectVector(other.normal, normal.x, normal.y, tolerance: 1e-12);
    });

    test('no collision when the circle is clear of the face, or touches it exactly', () {
      final box = Bodies.rectangle(0, 20, 40, 40);

      expect(CircleCollision.circlePolygon(Bodies.circle(0, -10.5, 10), box).collided, isFalse, reason: 'gap of 0.5');
      expect(CircleCollision.circlePolygon(Bodies.circle(0, -10, 10), box).collided, isFalse, reason: 'touching');
      expect(CircleCollision.circlePolygon(Bodies.circle(0, -9.999, 10), box).collided, isTrue);
    });

    test('corner contact: the normal runs from the corner to the circle centre', () {
      final circle = Bodies.circle(23, -4, 10); // 5 units from the corner at (20, 0)
      final box = Bodies.rectangle(0, 20, 40, 40);

      final c = CircleCollision.circlePolygon(circle, box);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(5, 1e-12));
      _expectVector(c.normal, 0.6, -0.8, tolerance: 1e-12, reason: 'normal');
      _expectVector(c.supports.single, 20, 0, tolerance: 1e-12, reason: 'contact is the corner itself');
      _expectConventions(c);
    });

    test('no collision when only the bounding boxes overlap near a corner', () {
      // A square approximation of the circle would report a hit here.
      final circle = Bodies.circle(28, -8, 10); // sqrt(128) = 11.3 from the corner at (20, 0)
      final box = Bodies.rectangle(0, 20, 40, 40);
      expect(circle.bounds.overlaps(box.bounds), isTrue, reason: 'test setup: AABBs must overlap');

      expect(CircleCollision.circlePolygon(circle, box).collided, isFalse);
    });

    test('against a rotated rectangle the normal is the face normal', () {
      const double angle = math.pi / 6;
      final box = Bodies.rectangle(100, 100, 80, 40, BodyOptions(angle: angle));
      // Outward normal of the rotated "top" face, and a circle 1 unit into it.
      final Vector faceNormal = Vector(math.sin(angle), -math.cos(angle));
      const double distance = 20 + 10 - 1;
      final circle = Bodies.circle(100 + faceNormal.x * distance, 100 + faceNormal.y * distance, 10);

      final c = CircleCollision.circlePolygon(box, circle);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(1, 1e-9));
      // box has the lower id, so the normal points from the circle towards the box.
      _expectVector(c.normal, -faceNormal.x, -faceNormal.y, tolerance: 1e-9, reason: 'normal');
      _expectVector(c.supports.single, 100 + faceNormal.x * 20, 100 + faceNormal.y * 20, tolerance: 1e-9);
    });

    test('on a long floor the normal is vertical however far the ball is from the floor centre', () {
      final floor = Bodies.rectangle(0, 310, 6000, 20, BodyOptions(isStatic: true)); // top at y = 300
      for (final double x in [-2990, -1500, 0, 13.37, 2990]) {
        final ball = Bodies.circle(x, 281, 20);

        final c = CircleCollision.circlePolygon(floor, ball);

        expect(c.collided, isTrue, reason: 'x = $x');
        expect(c.depth, closeTo(1, 1e-9), reason: 'x = $x');
        _expectVector(c.normal, 0, 1, tolerance: 1e-12, reason: 'normal at x = $x');
        _expectVector(c.supports.single, x, 300, tolerance: 1e-9, reason: 'contact at x = $x');
      }
    });

    test('circle centre inside a rectangle: depth is radius + distance to the nearest face, pushed out through it', () {
      final circle = Bodies.circle(4, 3, 10); // 3 units below the top face
      final box = Bodies.rectangle(0, 20, 40, 40);

      final c = CircleCollision.circlePolygon(circle, box);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(13, 1e-12));
      _expectVector(c.normal, 0, -1, reason: 'normal (circle leaves through the top face)');
      _expectVector(c.supports.single, 4, 0, reason: 'contact on the top face');

      // Moving the circle by the penetration vector leaves it exactly touching the face from outside.
      circle.translate(c.penetration!);
      expect(circle.position.y, closeTo(-10, 1e-9));
    });

    test(
      'circle centre inside an asymmetric polygon, beyond its centroid: still pushed out through the nearest face',
      () {
        // A flat triangle: base y = 10 from x = -60..60, apex (0, -20), centroid (0, 0).
        final circle = Bodies.circle(0, -2, 10);
        final triangle = Bodies.trapezoid(0, 0, 120, 30, 1);
        expect(triangle.position.y, closeTo(0, 1e-9));
        expect(triangle.bounds.max.y, closeTo(10, 1e-9));

        final c = CircleCollision.circlePolygon(circle, triangle);

        // Nearest face is the base, 12 units below the centre (the slanted faces are ~16 away).
        expect(c.collided, isTrue);
        expect(c.depth, closeTo(22, 1e-9));
        _expectVector(c.supports.single, 0, 10, reason: 'contact on the base');
        // The circle (bodyA) must leave downwards through the base: normal = +y. Deciding the
        // direction from the two body centres would give -y here, because the circle centre is
        // above the triangle's centroid.
        _expectVector(c.normal, 0, 1, reason: 'normal');

        // The same with the polygon as bodyA: the normal is reversed.
        final triangle2 = Bodies.trapezoid(0, 0, 120, 30, 1);
        final circle2 = Bodies.circle(0, -2, 10);
        final reversed = CircleCollision.circlePolygon(circle2, triangle2);
        expect(identical(reversed.bodyA, triangle2), isTrue);
        _expectVector(reversed.normal, 0, -1, reason: 'normal with the polygon as bodyA');
      },
    );

    test('circle centre exactly on a face: depth is the radius and the normal is finite', () {
      final circle = Bodies.circle(7, 0, 10); // centre on the top face
      final box = Bodies.rectangle(0, 20, 40, 40);

      final c = CircleCollision.circlePolygon(circle, box);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(10, 1e-9));
      expect(c.normal!.x.isFinite && c.normal!.y.isFinite, isTrue);
      expect(c.normal!.y, lessThan(0), reason: 'the circle must be pushed up and out, away from the box centre');
      _expectConventions(c);
    });

    test('invariants hold for random circle / polygon pairs with the circle centre outside the polygon', () {
      final random = math.Random(99);
      int checked = 0;

      for (int i = 0; i < 400; i++) {
        final polygon =
            random.nextBool()
                ? Bodies.rectangle(
                  0,
                  0,
                  30 + random.nextDouble() * 60,
                  20 + random.nextDouble() * 40,
                  BodyOptions(angle: random.nextDouble() * math.pi),
                )
                : Bodies.polygon(
                  0,
                  0,
                  3 + random.nextInt(6),
                  25 + random.nextDouble() * 20,
                  BodyOptions(angle: random.nextDouble() * math.pi),
                );
        final double direction = random.nextDouble() * math.pi * 2;
        final double distance = 20 + random.nextDouble() * 50;
        final double radius = 5 + random.nextDouble() * 20;
        final circle = Bodies.circle(math.cos(direction) * distance, math.sin(direction) * distance, radius);
        if (Vertices.contains(polygon.vertices, circle.position)) continue;

        final c =
            random.nextBool()
                ? CircleCollision.circlePolygon(polygon, circle)
                : CircleCollision.circlePolygon(circle, polygon);
        if (!c.collided) continue;
        checked++;

        final String where = 'pair $i:';
        _expectConventions(c, where: where);
        expect(identical(c.bodyA, polygon), isTrue, reason: '$where polygon was created first');

        // The contact lies on the polygon outline, inside the circle, at distance (radius - depth) from its centre.
        final Vector contact = c.supports.single;
        expect(Vector.distance(contact, circle.position), closeTo(radius - c.depth!, 1e-9), reason: '$where contact');
        expect(_distanceToOutline(polygon, contact), closeTo(0, 1e-9), reason: '$where contact must be on the outline');

        // The normal points from bodyB (the circle) towards bodyA (the polygon): the circle sits on the far side.
        final Vector normal = c.normal!;
        final double side = normal.x * (circle.position.x - contact.x) + normal.y * (circle.position.y - contact.y);
        expect(side, lessThan(0), reason: '$where normal must point from the circle towards the polygon');

        // Pushing the polygon by the penetration vector (plus a hair) separates the two.
        polygon.translate(Vector(c.penetration!.x * (1 + 1e-9), c.penetration!.y * (1 + 1e-9)));
        expect(CircleCollision.circlePolygon(polygon, circle).collided, isFalse, reason: '$where still colliding');
      }

      expect(checked, greaterThan(80));
    });
  });

  group('Detector.collides dispatch', () {
    test('uses exact circle maths when either body is a circle and SAT otherwise', () {
      final circleA = Bodies.circle(0, 0, 10);
      final circleB = Bodies.circle(12, 16, 12); // centres 20 apart, radii sum 22
      final box = Bodies.rectangle(0, 29, 40, 40); // top face at y = 9
      final otherBox = Bodies.rectangle(30, 29, 40, 40);

      final circles = Detector.collides(circleA, circleB);
      expect(circles.collided, isTrue);
      expect(circles.depth, closeTo(2, 1e-12), reason: 'a polygon approximation would not give exactly 2');
      expect(circles.axisBody, isNull);

      final mixed = Detector.collides(box, circleA);
      expect(mixed.collided, isTrue);
      expect(mixed.depth, closeTo(1, 1e-12));
      expect(mixed.supports, hasLength(1));

      final polygons = Detector.collides(box, otherBox);
      expect(polygons.collided, isTrue);
      expect(polygons.depth, closeTo(10, 1e-12));
      expect(polygons.axisBody, isNotNull);
    });

    test('a circle is a true circle: it does not collide through the gaps a polygon outline would leave', () {
      // Two circles whose coarse vertex outlines (8 sides for r = 20) do not overlap but whose true shapes do.
      final a = Bodies.circle(0, 0, 20);
      final b = Bodies.circle(39.5, 0, 20);
      expect(a.isCircle && b.isCircle, isTrue);

      final c = Detector.collides(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(0.5, 1e-12));
    });
  });

  group('circles in a running engine', () {
    /// Rolls a ball of [radius] along a long floor and returns samples of
    /// (x, velocity.x, angularVelocity) taken every 100 steps.
    List<List<double>> roll(double radius, {int steps = 1200}) {
      final engine = Engine.create();
      final floor = Bodies.rectangle(4000, 310, 10000, 20, BodyOptions(isStatic: true)); // top at y = 300
      final ball = Bodies.circle(0, 300 - radius, radius, BodyOptions(friction: 0.5, frictionAir: 0));
      ball.setVelocity(Vector(4, 0));
      engine.world.add([floor, ball]);

      final samples = <List<double>>[];
      for (int step = 1; step <= steps; step++) {
        engine.update();
        if (step % 100 == 0) samples.add([ball.position.x, ball.velocity.x, ball.angularVelocity]);
      }
      return samples;
    }

    for (final double radius in [10, 20, 40]) {
      test(
        'a ball of radius $radius pushed along a floor settles into rolling and keeps rolling far from first contact',
        () {
          final samples = roll(radius);

          expect(samples.last[0], greaterThan(3000), reason: 'the ball should have travelled a long way');
          for (final sample in samples) {
            final double x = sample[0], v = sample[1], omega = sample[2];
            // A solid disc that starts sliding at v0 ends up rolling at 2/3 v0 (angular momentum about the contact).
            expect(v, closeTo(4 * 2 / 3, 0.05), reason: 'speed at x = $x');
            // Rolling without slipping: omega = v / r, clockwise (positive) when moving in +x.
            expect(omega, greaterThan(0), reason: 'spin direction at x = $x');
            expect(omega / (v / radius), closeTo(1, 0.05), reason: 'omega vs v/r at x = $x');
          }
        },
      );
    }

    test('a ball pushed to the left spins anticlockwise', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(0, 310, 4000, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(0, 280, 20, BodyOptions(friction: 0.5, frictionAir: 0));
      ball.setVelocity(Vector(-3, 0));
      engine.world.add([floor, ball]);

      for (int step = 0; step < 200; step++) {
        engine.update();
      }

      expect(ball.velocity.x, closeTo(-2, 0.05));
      expect(ball.angularVelocity, closeTo(ball.velocity.x / 20, 0.01));
      expect(ball.angle, lessThan(-10));
    });

    test('a frictionless ball slides without picking up any spin', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(0, 310, 4000, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(0, 280, 20, BodyOptions(friction: 0, frictionAir: 0));
      ball.setVelocity(Vector(3, 0));
      engine.world.add([floor, ball]);

      for (int step = 0; step < 200; step++) {
        engine.update();
      }

      expect(ball.velocity.x, closeTo(3, 1e-6));
      expect(ball.angularVelocity, closeTo(0, 1e-9));
    });

    /// Drops a ball of [radius] straight down onto a floor and lets it rest.
    Body dropAndRest(double radius) {
      final engine = Engine.create();
      final floor = Bodies.rectangle(0, 310, 600, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(13.37, 300 - radius - 10, radius);
      engine.world.add([floor, ball]);
      for (int step = 0; step < 600; step++) {
        engine.update();
      }
      return ball;
    }

    for (final double radius in [5, 10, 20, 40]) {
      test('a ball of radius $radius dropped straight down comes to rest without drifting or spinning', () {
        final ball = dropAndRest(radius);

        // Matter.js 0.17.1 (polygon circle) keeps x at exactly 13.37 and the angle at exactly 0.
        expect(ball.position.x, closeTo(13.37, 1e-9));
        expect(ball.angle, closeTo(0, 1e-9));
        expect(ball.velocity.x, closeTo(0, 1e-9));
        expect(ball.angularVelocity, closeTo(0, 1e-9));
        // Resting on the floor (top at y = 300), sunk in by no more than a fraction of a unit.
        expect(ball.position.y, inInclusiveRange(300 - radius - 0.5, 300 - radius + 0.5));
      });
    }

    test('a ball resting on top of another ball stays balanced', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(0, 310, 600, 20, BodyOptions(isStatic: true));
      final lower = Bodies.circle(0, 279, 20);
      final upper = Bodies.circle(0, 238, 20);
      engine.world.add([floor, lower, upper]);

      for (int step = 0; step < 300; step++) {
        engine.update();
      }

      expect(lower.position.x, closeTo(0, 1e-9));
      expect(upper.position.x, closeTo(0, 1e-9));
      // Each ball rests on what is below it with only a small overlap.
      expect(300 - (lower.position.y + 20), inInclusiveRange(-0.5, 0.05), reason: 'lower ball vs floor');
      expect(lower.position.y - upper.position.y, inInclusiveRange(39.5, 40.05), reason: 'ball vs ball');
    });
  });
}
