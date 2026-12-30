import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Whether [point] is (numerically) one of the vertices of [body].
bool _isVertexOf(Body body, Vector point) {
  return body.vertices.any((v) => (v.x - point.x).abs() < 1e-9 && (v.y - point.y).abs() < 1e-9);
}

void _expectVector(Vector? actual, double x, double y, {double tolerance = 1e-9, String? reason}) {
  expect(actual, isNotNull, reason: reason);
  expect(actual!.x, closeTo(x, tolerance), reason: '${reason ?? 'vector'}: x');
  expect(actual.y, closeTo(y, tolerance), reason: '${reason ?? 'vector'}: y');
}

void main() {
  group('SAT.collides, basic outcomes', () {
    test('reports no collision for rectangles separated by a gap', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(141, 100, 40, 40); // 1 unit gap

      final collision = SAT.collides(a, b);

      expect(collision.collided, isFalse);
      expect(collision.supports, isEmpty);
    });

    test('treats rectangles that touch exactly (zero overlap) as not colliding, like Matter.js', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(140, 100, 40, 40); // edges coincide at x = 120

      expect(SAT.collides(a, b).collided, isFalse);
      expect(SAT.collides(b, a).collided, isFalse);
    });

    test('detects the smallest possible overlap just past touching', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(139.999, 100, 40, 40);

      final collision = SAT.collides(a, b);

      expect(collision.collided, isTrue);
      expect(collision.depth, closeTo(0.001, 1e-9));
    });

    test('reports no collision for rectangles separated only along a rotated axis', () {
      // The bounding boxes overlap, but the diamond's slanted edge clears the square's corner.
      final square = Bodies.rectangle(0, 0, 40, 40);
      final diamond = Bodies.rectangle(47, 47, 40, 40, BodyOptions(angle: math.pi / 4));
      expect(square.bounds.overlaps(diamond.bounds), isTrue, reason: 'test setup: AABBs must overlap');

      expect(SAT.collides(square, diamond).collided, isFalse);
    });
  });

  group('SAT.collides, collision geometry', () {
    test('axis-aligned overlap: depth is the smaller overlap and the normal points from bodyB towards bodyA', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40); // overlaps 10 in x, 30 in y

      final collision = SAT.collides(a, b);

      expect(collision.collided, isTrue);
      expect(identical(collision.bodyA, a), isTrue);
      expect(identical(collision.bodyB, b), isTrue);
      expect(collision.depth, closeTo(10, 1e-12));
      // b is to the right of a, so "from b towards a" is -x.
      _expectVector(collision.normal, -1, 0, reason: 'normal');
      _expectVector(collision.penetration, -10, 0, reason: 'penetration');
    });

    test('vertical overlap: a box resting in a floor gets a normal pointing up out of the floor', () {
      final box = Bodies.rectangle(200, 172, 40, 40); // bottom edge at y = 192
      final floor = Bodies.rectangle(200, 200, 400, 20); // top edge at y = 190

      final collision = SAT.collides(box, floor);

      expect(collision.collided, isTrue);
      expect(identical(collision.bodyA, box), isTrue, reason: 'box was created first so has the lower id');
      expect(collision.depth, closeTo(2, 1e-12));
      _expectVector(collision.normal, 0, -1, reason: 'normal (floor -> box is up, i.e. -y)');
    });

    test('bodyA is always the body with the lower id, whatever the argument order', () {
      final first = Bodies.rectangle(100, 100, 60, 40, BodyOptions(angle: 0.3));
      final second = Bodies.rectangle(140, 120, 50, 50, BodyOptions(angle: -0.5));
      expect(first.id, lessThan(second.id));

      final forward = SAT.collides(first, second);
      final backward = SAT.collides(second, first);

      for (final collision in [forward, backward]) {
        expect(identical(collision.bodyA, first), isTrue);
        expect(identical(collision.bodyB, second), isTrue);
        expect(identical(collision.parentA, first), isTrue);
        expect(identical(collision.parentB, second), isTrue);
      }
      expect(backward.depth, closeTo(forward.depth!, 1e-12));
      _expectVector(backward.normal, forward.normal!.x, forward.normal!.y, tolerance: 1e-12);
      _expectVector(backward.penetration, forward.penetration!.x, forward.penetration!.y, tolerance: 1e-12);
      expect(backward.supports.length, forward.supports.length);
    });

    test('face-to-face contact has two supports, corner-to-face contact has one', () {
      final floor = Bodies.rectangle(200, 200, 100, 20);
      final flat = Bodies.rectangle(200, 172, 30, 40); // bottom edge 2 units into the floor
      final diamond = Bodies.rectangle(200, 172, 30, 30, BodyOptions(angle: math.pi / 4));

      final faceContact = SAT.collides(floor, flat);
      final cornerContact = SAT.collides(floor, diamond);

      expect(faceContact.supports, hasLength(2));
      expect(cornerContact.supports, hasLength(1));
      // The single support is the diamond's lowest corner.
      final lowest = diamond.vertices.reduce((p, q) => q.y > p.y ? q : p);
      _expectVector(cornerContact.supports.single, lowest.x, lowest.y);
    });

    test('invariants hold for 400 random convex pairs', () {
      final random = math.Random(20240);
      int collided = 0;

      Body randomBody() {
        final double x = random.nextDouble() * 120;
        final double y = random.nextDouble() * 120;
        final options = BodyOptions(angle: random.nextDouble() * math.pi * 2);
        switch (random.nextInt(3)) {
          case 0:
            return Bodies.rectangle(x, y, 15 + random.nextDouble() * 50, 15 + random.nextDouble() * 50, options);
          case 1:
            return Bodies.polygon(x, y, 3 + random.nextInt(6), 12 + random.nextDouble() * 25, options);
          default:
            return Bodies.trapezoid(x, y, 30 + random.nextDouble() * 30, 20 + random.nextDouble() * 30, 0.4, options);
        }
      }

      for (int i = 0; i < 400; i++) {
        final Body first = randomBody();
        final Body second = randomBody();
        final collision = random.nextBool() ? SAT.collides(first, second) : SAT.collides(second, first);
        if (!collision.collided) continue;
        collided++;

        final String where = 'pair $i';
        final Body a = collision.bodyA, b = collision.bodyB;
        final Vector normal = collision.normal!, tangent = collision.tangent!, penetration = collision.penetration!;
        final double depth = collision.depth!;

        expect(a.id, lessThan(b.id), reason: '$where: bodyA must be the lower id');
        expect(depth, greaterThan(0), reason: '$where: depth');
        expect(normal.magnitude(), closeTo(1, 1e-12), reason: '$where: normal is a unit vector');

        // The normal points from bodyB towards bodyA.
        final double towardsA = normal.x * (a.position.x - b.position.x) + normal.y * (a.position.y - b.position.y);
        expect(towardsA, greaterThanOrEqualTo(0), reason: '$where: normal must point from bodyB towards bodyA');

        // Tangent is the normal rotated a quarter turn; penetration is normal * depth.
        expect(tangent.x, closeTo(-normal.y, 1e-12), reason: '$where: tangent.x');
        expect(tangent.y, closeTo(normal.x, 1e-12), reason: '$where: tangent.y');
        expect(Vector.dot(normal, tangent), closeTo(0, 1e-12), reason: '$where: tangent perpendicular to normal');
        expect(penetration.x, closeTo(normal.x * depth, 1e-12), reason: '$where: penetration.x');
        expect(penetration.y, closeTo(normal.y * depth, 1e-12), reason: '$where: penetration.y');

        // One or two supports, each of them a vertex of one of the two bodies.
        expect(collision.supports.length, inInclusiveRange(1, 2), reason: '$where: support count');
        for (final support in collision.supports) {
          expect(
            _isVertexOf(a, support) || _isVertexOf(b, support),
            isTrue,
            reason: '$where: support $support is not a vertex of either body',
          );
        }

        // The depth is min(maxA - minB, maxB - minA) along the normal; those two
        // terms add up to the sum of both extents, so the depth is at most half of it.
        double extent(Body body) {
          final projections = body.vertices.map((v) => v.x * normal.x + v.y * normal.y);
          return projections.reduce(math.max) - projections.reduce(math.min);
        }

        expect(depth, lessThanOrEqualTo((extent(a) + extent(b)) / 2 + 1e-9), reason: '$where: depth too large');

        // Recompute the overlap along the reported normal independently.
        double low(Body body) => body.vertices.map((v) => v.x * normal.x + v.y * normal.y).reduce(math.min);
        double high(Body body) => body.vertices.map((v) => v.x * normal.x + v.y * normal.y).reduce(math.max);
        final double overlap = math.min(high(a) - low(b), high(b) - low(a));
        expect(depth, closeTo(overlap, 1e-9), reason: '$where: depth is the projected overlap along the normal');
      }

      expect(collided, greaterThan(100), reason: 'the random scene should produce plenty of collisions');
    });

    test('moving bodyA by the penetration vector separates shallowly overlapping bodies', () {
      final random = math.Random(7);
      int checked = 0;

      for (int i = 0; i < 300; i++) {
        final a = Bodies.rectangle(
          0,
          0,
          40 + random.nextDouble() * 40,
          40 + random.nextDouble() * 40,
          BodyOptions(angle: random.nextDouble() * math.pi),
        );
        // Place b around a at a distance where they overlap only a little.
        final double direction = random.nextDouble() * math.pi * 2;
        final double distance = 45 + random.nextDouble() * 40;
        final b = Bodies.polygon(
          math.cos(direction) * distance,
          math.sin(direction) * distance,
          3 + random.nextInt(5),
          30,
          BodyOptions(angle: random.nextDouble() * math.pi),
        );

        final collision = SAT.collides(a, b);
        if (!collision.collided) continue;
        // Skip deep overlaps where a centre is inside the other body: SAT's
        // minimum translation is only meaningful for shallow contacts.
        if (Vertices.contains(a.vertices, b.position) || Vertices.contains(b.vertices, a.position)) continue;
        checked++;

        final Vector push = collision.penetration!;
        a.translate(Vector(push.x * (1 + 1e-9), push.y * (1 + 1e-9)));
        expect(SAT.collides(a, b).collided, isFalse, reason: 'pair $i still collides after applying the penetration');
      }

      expect(checked, greaterThan(50));
    });
  });

  group('SAT.collides matches Matter.js 0.17.1 SAT.collides', () {
    // Expected values produced with Matter.js 0.17.1:
    //   a = Bodies.rectangle(...); b = Bodies.rectangle(...); SAT.collides(a, b)

    test('axis-aligned rectangles', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40);

      final c = SAT.collides(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(10, 1e-9));
      _expectVector(c.normal, -1, 0, reason: 'normal');
      _expectVector(c.tangent, 0, -1, reason: 'tangent');
      _expectVector(c.penetration, -10, 0, reason: 'penetration');
      expect(c.supports, hasLength(2));
      _expectVector(c.supports[0], 110, 90, reason: 'support 0');
      _expectVector(c.supports[1], 120, 120, reason: 'support 1');
      expect(c.axisNumber, 1);
      expect(identical(c.axisBody, b), isTrue);
    });

    test('two rotated rectangles', () {
      final a = Bodies.rectangle(100, 100, 60, 40, BodyOptions(angle: 0.3));
      final b = Bodies.rectangle(140, 120, 50, 50, BodyOptions(angle: -0.5));

      final c = SAT.collides(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(21.22770630791618, 1e-9));
      _expectVector(c.normal, -0.955336489125606, -0.29552020666133955, reason: 'normal');
      _expectVector(c.tangent, 0.29552020666133955, -0.955336489125606, reason: 'tangent');
      _expectVector(c.penetration, -20.279602416394123, -6.27321615506161, reason: 'penetration');
      expect(c.supports, hasLength(2));
      _expectVector(c.supports[0], 106.0747974876356, 110.04607441784576, reason: 'support 0');
      _expectVector(c.supports[1], 122.7496905405414, 127.9723359823523, reason: 'support 1');
      expect(c.axisNumber, 1);
      expect(identical(c.axisBody, a), isTrue);
    });

    test('the same rotated rectangles with the arguments swapped', () {
      final a = Bodies.rectangle(100, 100, 60, 40, BodyOptions(angle: 0.3));
      final b = Bodies.rectangle(140, 120, 50, 50, BodyOptions(angle: -0.5));

      final c = SAT.collides(b, a);

      expect(identical(c.bodyA, a), isTrue);
      expect(c.depth, closeTo(21.22770630791618, 1e-9));
      _expectVector(c.normal, -0.955336489125606, -0.29552020666133955, reason: 'normal');
      _expectVector(c.penetration, -20.279602416394123, -6.27321615506161, reason: 'penetration');
      expect(c.supports, hasLength(2));
      _expectVector(c.supports[0], 106.0747974876356, 110.04607441784576, reason: 'support 0');
      _expectVector(c.supports[1], 122.7496905405414, 127.9723359823523, reason: 'support 1');
    });

    test('a diamond corner pressed into a flat rectangle', () {
      final a = Bodies.rectangle(200, 200, 100, 20);
      final b = Bodies.rectangle(200, 172, 30, 30, BodyOptions(angle: math.pi / 4));

      final c = SAT.collides(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(3.2132034355964265, 1e-9));
      // b sits above a, so the normal from b towards a points down (+y).
      _expectVector(c.normal, 0, 1, reason: 'normal');
      _expectVector(c.tangent, -1, 0, reason: 'tangent');
      _expectVector(c.penetration, 0, 3.2132034355964265, reason: 'penetration');
      expect(c.supports, hasLength(1));
      _expectVector(c.supports[0], 200, 193.21320343559643, reason: 'support 0');
      expect(c.axisNumber, 0);
      expect(identical(c.axisBody, a), isTrue);
    });

    test('a trapezoid and a rotated rectangle', () {
      final a = Bodies.trapezoid(300, 300, 80, 50, 0.5);
      final b = Bodies.rectangle(330, 270, 40, 40, BodyOptions(angle: 0.2));

      final c = SAT.collides(a, b);

      expect(c.collided, isTrue);
      expect(c.depth, closeTo(15.835380963513302, 1e-9));
      _expectVector(c.normal, -0.19866933079506122, 0.9800665778412416, reason: 'normal');
      _expectVector(c.tangent, -0.9800665778412416, -0.19866933079506122, reason: 'tangent');
      _expectVector(c.penetration, -3.1460045389060394, 15.519727629722825, reason: 'penetration');
      expect(c.supports, hasLength(2));
      _expectVector(c.supports[0], 306.4252818272739, 285.6279449409236, reason: 'support 0');
      _expectVector(c.supports[1], 320, 272.22222222222223, reason: 'support 1');
      expect(c.axisNumber, 0);
      expect(identical(c.axisBody, b), isTrue);
    });
  });

  group('SAT.collides, reusing a previous collision', () {
    test('a resting pair reuses the previous axis and gives the same answer as a fresh test', () {
      final a = Bodies.rectangle(100, 100, 60, 40, BodyOptions(angle: 0.3));
      final b = Bodies.rectangle(140, 120, 50, 50, BodyOptions(angle: -0.5));

      final fresh = SAT.collides(a, b);
      final double depth = fresh.depth!;
      final Vector normal = fresh.normal!.clone();
      final Vector penetration = fresh.penetration!.clone();
      final List<Vector> supports = [for (final s in fresh.supports) s.clone()];

      final reused = SAT.collides(a, b, fresh);

      expect(identical(reused, fresh), isTrue, reason: 'the previous collision object is recycled');
      expect(reused.reused, isTrue);
      expect(reused.collided, isTrue);
      expect(reused.depth, closeTo(depth, 1e-12));
      _expectVector(reused.normal, normal.x, normal.y, tolerance: 1e-12);
      _expectVector(reused.penetration, penetration.x, penetration.y, tolerance: 1e-12);
      expect(reused.supports, hasLength(supports.length));
      for (int i = 0; i < supports.length; i++) {
        _expectVector(reused.supports[i], supports[i].x, supports[i].y, tolerance: 1e-12);
      }
    });

    test('reuse also works when the arguments are passed in the other order', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40);

      final fresh = SAT.collides(a, b);
      final reused = SAT.collides(b, a, fresh);

      expect(reused.reused, isTrue);
      expect(reused.depth, closeTo(10, 1e-12));
      _expectVector(reused.normal, -1, 0);
      expect(identical(reused.bodyA, a), isTrue);
    });

    test('a reused collision tracks a small change in overlap along the cached axis', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40);
      final previous = SAT.collides(a, b);

      b.translate(Vector(-3, 0)); // 3 units deeper; translate does not change speed

      final reused = SAT.collides(a, b, previous);
      final fresh = SAT.collides(a, b);

      expect(reused.reused, isTrue);
      expect(reused.depth, closeTo(13, 1e-12));
      expect(fresh.depth, closeTo(13, 1e-12));
      _expectVector(reused.normal, fresh.normal!.x, fresh.normal!.y);
    });

    test('a reused collision reports no collision once the bodies have moved apart', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40);
      final previous = SAT.collides(a, b);
      expect(previous.collided, isTrue);

      b.translate(Vector(20, 0));

      final after = SAT.collides(a, b, previous);
      expect(after.collided, isFalse);
    });

    test('a previous collision is not reused while the bodies are moving fast', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(130, 110, 40, 40);
      final previous = SAT.collides(a, b);

      b.setVelocity(Vector(1, 0)); // speed^2 = 1 >= 0.2 motion threshold

      final next = SAT.collides(a, b, previous);
      expect(next.reused, isFalse);
      expect(next.collided, isTrue);
      expect(next.depth, closeTo(10, 1e-12));
    });

    test('a previous non-collision is never reused: a full test finds the new overlap', () {
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(200, 100, 40, 40);
      final previous = SAT.collides(a, b);
      expect(previous.collided, isFalse);

      b.translate(Vector(-65, 0)); // now overlapping by 5

      final next = SAT.collides(a, b, previous);
      expect(next.collided, isTrue);
      expect(next.reused, isFalse);
      expect(next.depth, closeTo(5, 1e-12));
      _expectVector(next.normal, -1, 0);
    });
  });
}
