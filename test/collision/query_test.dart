import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _expectVector(Vector actual, double x, double y, {double tolerance = 1e-9, String? reason}) {
  expect(actual.x, closeTo(x, tolerance), reason: '${reason ?? 'vector'}: x');
  expect(actual.y, closeTo(y, tolerance), reason: '${reason ?? 'vector'}: y');
}

/// A plus-shaped compound body centred on (200, 200): a 120 x 20 bar and a 20 x 120 bar.
({Body cross, Body horizontal, Body vertical}) _cross() {
  final horizontal = Bodies.rectangle(200, 200, 120, 20);
  final vertical = Bodies.rectangle(200, 200, 20, 120);
  final cross = Body.create(BodyOptions(parts: [horizontal, vertical]));
  return (cross: cross, horizontal: horizontal, vertical: vertical);
}

void main() {
  group('Query.point', () {
    test('returns the rectangle containing the point and nothing for a point outside', () {
      final box = Bodies.rectangle(100, 100, 40, 20);
      final other = Bodies.rectangle(300, 100, 40, 20);
      final bodies = [box, other];

      expect(Query.point(bodies, Vector(110, 105)), [box]);
      expect(Query.point(bodies, Vector(100, 111)), isEmpty);
      expect(Query.point(bodies, Vector(200, 100)), isEmpty);
      expect(Query.point([], Vector(0, 0)), isEmpty);
    });

    test('uses the exact radius for circles: the corner of the bounding box is a miss', () {
      final circle = Bodies.circle(100, 100, 20);
      final bodies = [circle];
      expect(circle.bounds.contains(Vector(117, 117)), isTrue, reason: 'test setup: the point is inside the AABB');

      expect(Query.point(bodies, Vector(117, 117)), isEmpty, reason: '24 units from the centre');
      expect(Query.point(bodies, Vector(114, 114)), [circle], reason: '19.8 units from the centre');
      expect(Query.point(bodies, Vector(100, 100)), [circle]);
    });

    test('a circle is hit right up to its true edge, beyond the corners of its coarse polygon outline', () {
      final circle = Bodies.circle(0, 0, 20); // its vertices form an octagon
      // On the axis the octagon's flat side is at cos(22.5 deg) * 20 = 18.5, so (19.5, 0) is outside it.
      expect(Vertices.contains(circle.vertices, Vector(19.5, 0)), isFalse, reason: 'test setup');

      expect(Query.point([circle], Vector(19.5, 0)), [circle]);
      expect(Query.point([circle], Vector(20.5, 0)), isEmpty);
    });

    test('tests the rotated outline, not the bounding box', () {
      final plank = Bodies.rectangle(100, 100, 100, 10, BodyOptions(angle: math.pi / 4));
      expect(plank.bounds.contains(Vector(120, 80)), isTrue, reason: 'test setup: inside the AABB');

      expect(Query.point([plank], Vector(120, 80)), isEmpty, reason: 'off the diagonal');
      expect(Query.point([plank], Vector(120, 120)), [plank], reason: 'on the diagonal');
    });

    test('ignores the part of the bounds that is only there because the body is moving', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      box.setVelocity(Vector(30, 0));
      box.updateBounds(box.velocity);
      expect(box.bounds.max.x, 150);

      expect(Query.point([box], Vector(140, 100)), isEmpty);
    });

    test('returns every overlapping body, in the order they were given', () {
      final bottom = Bodies.rectangle(100, 100, 80, 80);
      final middle = Bodies.circle(100, 100, 30);
      final top = Bodies.rectangle(110, 110, 20, 20);
      final elsewhere = Bodies.rectangle(500, 500, 20, 20);

      expect(Query.point([bottom, elsewhere, middle, top], Vector(105, 105)), [bottom, middle, top]);
      expect(Query.point([top, middle, bottom], Vector(105, 105)), [top, middle, bottom]);
    });

    test('a compound body is returned once (as the parent), even where two parts overlap', () {
      final shape = _cross();
      final bodies = [shape.cross];

      expect(Query.point(bodies, Vector(200, 200)), [shape.cross], reason: 'inside both bars');
      expect(Query.point(bodies, Vector(250, 200)), [shape.cross], reason: 'inside the horizontal bar only');
      expect(Query.point(bodies, Vector(200, 145)), [shape.cross], reason: 'inside the vertical bar only');
    });

    test('a point inside a compound body\'s convex hull but outside every part is a miss', () {
      final shape = _cross();
      // In the notch between the two bars; the hull is the octagon around the plus.
      final notch = Vector(235, 230);
      expect(Vertices.contains(shape.cross.vertices, notch), isTrue, reason: 'test setup: inside the hull');

      expect(Query.point([shape.cross], notch), isEmpty);
    });
  });

  group('Query.containsPoint', () {
    test('includes the boundary of a circle and excludes points just beyond it', () {
      final circle = Bodies.circle(10, 10, 5);

      expect(Query.containsPoint(circle, Vector(15, 10)), isTrue);
      expect(Query.containsPoint(circle, Vector(15.0001, 10)), isFalse);
      expect(Query.containsPoint(circle, Vector(13, 14)), isTrue, reason: 'a 3-4-5 triangle: exactly on the edge');
    });
  });

  group('Query.region', () {
    final region = Bounds.fromLTRB(0, 0, 100, 100);

    test('returns the bodies whose bounds overlap the region', () {
      final inside = Bodies.rectangle(50, 50, 20, 20);
      final straddling = Bodies.circle(105, 50, 10);
      final outside = Bodies.rectangle(200, 50, 20, 20);
      final bodies = [inside, straddling, outside];

      expect(Query.region(bodies, region), [inside, straddling]);
    });

    test('with outside: true returns exactly the other bodies', () {
      final inside = Bodies.rectangle(50, 50, 20, 20);
      final straddling = Bodies.circle(105, 50, 10);
      final outside = Bodies.rectangle(200, 50, 20, 20);
      final above = Bodies.rectangle(50, -200, 20, 20);
      final bodies = [inside, straddling, outside, above];

      expect(Query.region(bodies, region, true), [outside, above]);
      expect(Query.region(bodies, region, false), [inside, straddling]);
    });

    test('bounds that only touch the region edge count as overlapping', () {
      final touching = Bodies.rectangle(110, 50, 20, 20); // left edge exactly at x = 100
      final justClear = Bodies.rectangle(110.001, 50, 20, 20);

      expect(Query.region([touching, justClear], region), [touching]);
    });

    test('uses bounds, so a circle whose corner of the AABB pokes in is included', () {
      final circle = Bodies.circle(115, 115, 20); // AABB reaches (95, 95); the circle itself does not
      expect(Query.region([circle], region), [circle]);
    });
  });

  group('Query.collides', () {
    test('finds the polygons and circles a probe rectangle overlaps', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      final circle = Bodies.circle(160, 100, 20);
      final far = Bodies.rectangle(400, 100, 40, 40);
      final probe = Bodies.rectangle(130, 100, 40, 10); // spans x = 110..150

      final hits = Query.collides(probe, [box, circle, far]);

      expect(hits, hasLength(2));
      expect(hits.every((collision) => collision.collided), isTrue);
      expect(hits.map((c) => identical(c.bodyA, probe) ? c.bodyB : c.bodyA), unorderedEquals([box, circle]));
      final Collision boxHit = hits.firstWhere((c) => identical(c.bodyA, box) || identical(c.bodyB, box));
      expect(boxHit.depth, closeTo(10, 1e-9));
    });

    test('works with a circle as the probe', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      final circle = Bodies.circle(160, 100, 20);
      final probe = Bodies.circle(130, 100, 12); // reaches x = 118..142

      final hits = Query.collides(probe, [box, circle]);

      expect(hits, hasLength(2));
      final Collision circleHit = hits.firstWhere((c) => identical(c.bodyA, circle) || identical(c.bodyB, circle));
      expect(circleHit.depth, closeTo(2, 1e-9), reason: 'radii 12 + 20, centres 30 apart');
    });

    test('a circle probe near a box corner is a miss even though the bounds overlap', () {
      final box = Bodies.rectangle(100, 100, 40, 40); // corner at (120, 80)
      final probe = Bodies.circle(128, 72, 10);
      expect(probe.bounds.overlaps(box.bounds), isTrue, reason: 'test setup');

      expect(Query.collides(probe, [box]), isEmpty);
    });

    test('never reports the probe body itself', () {
      final probe = Bodies.rectangle(100, 100, 40, 40);
      final other = Bodies.rectangle(120, 100, 40, 40);

      final hits = Query.collides(probe, [probe, other]);

      expect(hits, hasLength(1));
      expect({hits.single.bodyA, hits.single.bodyB}, {probe, other});
    });

    test('answers "is this spot free?" for a body that is not in any world', () {
      final engine = Engine.create();
      final wall = Bodies.rectangle(200, 200, 40, 200, BodyOptions(isStatic: true));
      engine.world.add(wall);

      final blocked = Bodies.rectangle(210, 150, 30, 30);
      final free = Bodies.rectangle(300, 150, 30, 30);

      expect(Query.collides(blocked, engine.world.allBodies()), hasLength(1));
      expect(Query.collides(free, engine.world.allBodies()), isEmpty);
      expect(engine.world.allBodies(), [wall], reason: 'the query must not add anything to the world');
    });

    test('reports a compound body once, through the part that is hit', () {
      final shape = _cross();
      final probe = Bodies.rectangle(200, 200, 10, 10); // overlaps both bars

      final hits = Query.collides(probe, [shape.cross]);

      expect(hits, hasLength(1));
      final Body hitPart = identical(hits.single.bodyA, probe) ? hits.single.bodyB : hits.single.bodyA;
      expect(identical(hitPart.parent, shape.cross), isTrue);
    });

    test('a probe in the notch of a compound body (inside its hull only) is a miss', () {
      final shape = _cross();
      final probe = Bodies.rectangle(236, 231, 6, 6);

      expect(Query.collides(probe, [shape.cross]), isEmpty);
    });
  });

  group('Query.ray', () {
    test('returns the bodies the segment crosses and not the ones beside or beyond it', () {
      final near = Bodies.rectangle(100, 100, 40, 40);
      final far = Bodies.rectangle(300, 100, 40, 40);
      final beside = Bodies.rectangle(200, 160, 40, 40); // 40 units below the ray
      final beyond = Bodies.rectangle(500, 100, 40, 40); // past the end
      final behind = Bodies.rectangle(-100, 100, 40, 40); // before the start
      final bodies = [near, far, beside, beyond, behind];

      final hits = Query.ray(bodies, Vector(0, 100), Vector(400, 100));

      expect(hits.map((collision) => collision.bodyA), unorderedEquals([near, far]));
    });

    test('sets bodyA, bodyB and the parents to the body that was hit', () {
      final box = Bodies.rectangle(100, 100, 40, 40);

      final Collision hit = Query.ray([box], Vector(0, 100), Vector(400, 100)).single;

      expect(identical(hit.bodyA, box), isTrue);
      expect(identical(hit.bodyB, box), isTrue);
      expect(identical(hit.parentA, box), isTrue);
      expect(identical(hit.parentB, box), isTrue);
      expect(hit.collided, isTrue);
    });

    test('a segment that stops short of a body, or starts after it, misses', () {
      final box = Bodies.rectangle(100, 100, 40, 40); // x = 80..120

      expect(Query.ray([box], Vector(0, 100), Vector(79, 100)), isEmpty);
      expect(Query.ray([box], Vector(121, 100), Vector(300, 100)), isEmpty);
      expect(Query.ray([box], Vector(0, 100), Vector(81, 100)), hasLength(1));
    });

    test('works in both directions and vertically', () {
      final box = Bodies.rectangle(100, 100, 40, 40);

      expect(Query.ray([box], Vector(400, 100), Vector(0, 100)), hasLength(1));
      expect(Query.ray([box], Vector(100, -50), Vector(100, 300)), hasLength(1));
      expect(Query.ray([box], Vector(100, 300), Vector(100, -50)), hasLength(1));
      expect(Query.ray([box], Vector(130, -50), Vector(130, 300)), isEmpty);
    });

    test('diagonal rays hit what lies on the diagonal only', () {
      final onDiagonal = Bodies.rectangle(100, 100, 20, 20);
      final offDiagonal = Bodies.rectangle(100, 140, 20, 20);
      final alsoOn = Bodies.circle(200, 200, 10);
      final bodies = [onDiagonal, offDiagonal, alsoOn];

      final hits = Query.ray(bodies, Vector(0, 0), Vector(300, 300));

      expect(hits.map((collision) => collision.bodyA), unorderedEquals([onDiagonal, alsoOn]));
    });

    test('a ray passing a box corner inside its bounding box but outside the rotated outline misses', () {
      final diamond = Bodies.rectangle(100, 100, 40, 40, BodyOptions(angle: math.pi / 4)); // reaches y = 71.7..128.3
      // Horizontal ray at y = 75 crosses the AABB corner region; the diamond is only 3.3 wide there.
      expect(Query.ray([diamond], Vector(0, 75), Vector(90, 75)), isEmpty, reason: 'stops left of the outline');
      expect(Query.ray([diamond], Vector(0, 75), Vector(200, 75)), hasLength(1));
    });

    test('hits circles by their true radius', () {
      final circle = Bodies.circle(100, 100, 20);

      expect(Query.ray([circle], Vector(0, 100), Vector(300, 100)), hasLength(1), reason: 'through the centre');
      expect(Query.ray([circle], Vector(0, 119), Vector(300, 119)), hasLength(1), reason: '1 unit inside the edge');
      expect(Query.ray([circle], Vector(0, 121), Vector(300, 121)), isEmpty, reason: '1 unit outside the edge');
      // Diagonal ray that clips the AABB corner (within 24 of the centre) but not the circle.
      expect(Query.ray([circle], Vector(100, 66), Vector(134, 100)), isEmpty);
    });

    test('a wider ray catches bodies a thin ray passes by', () {
      final box = Bodies.rectangle(100, 130, 40, 40); // top edge at y = 110

      expect(Query.ray([box], Vector(0, 100), Vector(300, 100)), isEmpty);
      expect(Query.ray([box], Vector(0, 100), Vector(300, 100), 30), hasLength(1), reason: 'the ray reaches y = 115');
      expect(Query.ray([box], Vector(0, 100), Vector(300, 100), 10), isEmpty, reason: 'the ray reaches y = 105');
    });

    test('a ray that starts inside a body hits it', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      final circle = Bodies.circle(300, 100, 20);

      expect(Query.ray([box], Vector(100, 100), Vector(500, 300)), hasLength(1));
      expect(Query.ray([circle], Vector(300, 100), Vector(305, 100)), hasLength(1), reason: 'entirely inside');
    });

    test('reports the part of a compound body that was hit, with the compound as its parent', () {
      final shape = _cross();

      final Collision hit = Query.ray([shape.cross], Vector(0, 250), Vector(400, 250)).single;

      // y = 250 only crosses the vertical bar.
      expect(identical(hit.bodyA, shape.vertical), isTrue);
      expect(identical(hit.parentA, shape.cross), isTrue);
      expect(Query.ray([shape.cross], Vector(0, 235), Vector(180, 235)), isEmpty, reason: 'ends in the notch');
    });
  });

  group('Query.raycast', () {
    test('returns null when nothing is in the way', () {
      final box = Bodies.rectangle(100, 100, 40, 40);

      expect(Query.raycast([], Vector(0, 0), Vector(100, 100)), isNull);
      expect(Query.raycast([box], Vector(0, 200), Vector(400, 200)), isNull, reason: 'passes below');
      expect(Query.raycast([box], Vector(0, 100), Vector(79.9, 100)), isNull, reason: 'stops short');
      expect(Query.raycast([box], Vector(200, 100), Vector(400, 100)), isNull, reason: 'points away');
    });

    test('axis-aligned box: exact hit point, fraction and normal', () {
      final box = Bodies.rectangle(100, 100, 40, 40); // left face at x = 80

      final RaycastHit hit = Query.raycast([box], Vector(0, 100), Vector(200, 100))!;

      expect(identical(hit.body, box), isTrue);
      expect(identical(hit.part, box), isTrue);
      _expectVector(hit.point, 80, 100, reason: 'point');
      expect(hit.fraction, closeTo(0.4, 1e-12));
      _expectVector(hit.normal, -1, 0, reason: 'normal faces the ray origin');
    });

    test('the same box from above and from the right', () {
      final box = Bodies.rectangle(100, 100, 40, 40);

      final RaycastHit fromAbove = Query.raycast([box], Vector(110, 0), Vector(110, 400))!;
      _expectVector(fromAbove.point, 110, 80, reason: 'point');
      expect(fromAbove.fraction, closeTo(0.2, 1e-12));
      _expectVector(fromAbove.normal, 0, -1, reason: 'normal');

      final RaycastHit fromRight = Query.raycast([box], Vector(220, 90), Vector(20, 90))!;
      _expectVector(fromRight.point, 120, 90, reason: 'point');
      expect(fromRight.fraction, closeTo(0.5, 1e-12));
      _expectVector(fromRight.normal, 1, 0, reason: 'normal');
    });

    test('circle: the entry point, fraction and normal match the analytic solution', () {
      final circle = Bodies.circle(100, 100, 20);

      // Horizontal ray 10 units below the centre enters at x = 100 - sqrt(20^2 - 10^2).
      final RaycastHit hit = Query.raycast([circle], Vector(0, 110), Vector(200, 110))!;

      final double entryX = 100 - math.sqrt(300);
      expect(identical(hit.body, circle), isTrue);
      _expectVector(hit.point, entryX, 110, reason: 'point');
      expect(hit.fraction, closeTo(entryX / 200, 1e-12));
      _expectVector(hit.normal, -math.sqrt(300) / 20, 0.5, reason: 'normal is radial');
      expect(Vector.distance(hit.point, circle.position), closeTo(20, 1e-9), reason: 'on the true circle');
    });

    test('circle: a ray just outside the radius misses although it crosses the coarse outline\'s bounds', () {
      final circle = Bodies.circle(100, 100, 20);

      expect(Query.raycast([circle], Vector(0, 120.01), Vector(200, 120.01)), isNull);
      expect(Query.raycast([circle], Vector(0, 119.99), Vector(200, 119.99)), isNotNull);
      expect(Query.raycast([circle], Vector(100, 66), Vector(134, 100)), isNull, reason: 'clips the AABB corner');
    });

    test('circle: a diagonal ray through the centre hits at radius distance with a normal along the ray', () {
      final circle = Bodies.circle(100, 100, 20);

      final RaycastHit hit = Query.raycast([circle], Vector(0, 0), Vector(200, 200))!;

      final double offset = 20 / math.sqrt2;
      _expectVector(hit.point, 100 - offset, 100 - offset, reason: 'point');
      expect(hit.fraction, closeTo((100 - offset) / 200, 1e-12));
      _expectVector(hit.normal, -1 / math.sqrt2, -1 / math.sqrt2, reason: 'normal');
    });

    test('rotated box: the hit lies on the slanted face and the normal is that face\'s normal', () {
      final diamond = Bodies.rectangle(100, 100, 40, 40, BodyOptions(angle: math.pi / 4));
      final double halfDiagonal = 20 * math.sqrt2;

      // A horizontal ray 10 units above the centre meets the upper-left face, where x - 100 = -(halfDiagonal - 10).
      final RaycastHit hit = Query.raycast([diamond], Vector(0, 90), Vector(200, 90))!;

      _expectVector(hit.point, 100 - (halfDiagonal - 10), 90, reason: 'point');
      expect(hit.fraction, closeTo((100 - (halfDiagonal - 10)) / 200, 1e-9));
      _expectVector(hit.normal, -1 / math.sqrt2, -1 / math.sqrt2, reason: 'normal');
    });

    test('returns the nearest of several bodies whatever their order in the list', () {
      final near = Bodies.rectangle(100, 100, 40, 40);
      final middle = Bodies.circle(200, 100, 20);
      final far = Bodies.rectangle(300, 100, 40, 40);

      for (final bodies in [
        [near, middle, far],
        [far, middle, near],
        [middle, far, near],
      ]) {
        final RaycastHit hit = Query.raycast(bodies, Vector(0, 100), Vector(400, 100))!;
        expect(identical(hit.body, near), isTrue);
        expect(hit.fraction, closeTo(0.2, 1e-12));
      }

      // From the other end the nearest is the far box, hit on its right face.
      final RaycastHit reverse = Query.raycast([near, middle, far], Vector(400, 100), Vector(0, 100))!;
      expect(identical(reverse.body, far), isTrue);
      _expectVector(reverse.point, 320, 100, reason: 'point');

      // With the near box removed, the circle is next.
      final RaycastHit second = Query.raycast([middle, far], Vector(0, 100), Vector(400, 100))!;
      expect(identical(second.body, middle), isTrue);
      _expectVector(second.point, 180, 100, reason: 'point');
    });

    test('the normal always faces back towards the ray origin and has unit length', () {
      final random = math.Random(11);
      final bodies = <Body>[
        Bodies.rectangle(0, 0, 60, 30, BodyOptions(angle: 0.4)),
        Bodies.polygon(90, 20, 5, 30),
        Bodies.circle(-80, 40, 25),
        Bodies.trapezoid(10, 100, 70, 40, 0.5, BodyOptions(angle: 2)),
      ];
      int hits = 0;

      for (int i = 0; i < 300; i++) {
        final double angle = random.nextDouble() * math.pi * 2;
        final start = Vector(math.cos(angle) * 300, math.sin(angle) * 300);
        final end = Vector(random.nextDouble() * 200 - 100, random.nextDouble() * 200 - 50);
        final RaycastHit? hit = Query.raycast(bodies, start, end);
        if (hit == null) continue;
        hits++;

        final Vector direction = Vector.sub(end, start);
        expect(hit.normal.magnitude(), closeTo(1, 1e-9), reason: 'ray $i');
        expect(Vector.dot(hit.normal, direction), lessThan(0), reason: 'ray $i: normal must oppose the ray');
        expect(hit.fraction, inInclusiveRange(0, 1), reason: 'ray $i');
        _expectVector(
          hit.point,
          start.x + direction.x * hit.fraction,
          start.y + direction.y * hit.fraction,
          reason: 'ray $i: point = start + direction * fraction',
        );
        // Nothing is hit before that point: a ray that stops just short hits nothing.
        final Vector shortEnd = Vector(
          start.x + direction.x * (hit.fraction - 1e-6),
          start.y + direction.y * (hit.fraction - 1e-6),
        );
        expect(Query.raycast(bodies, start, shortEnd), isNull, reason: 'ray $i: something is nearer than the hit');
        // The hit agrees with the boolean Query.point just inside the surface.
        final Vector inside = Vector(hit.point.x - hit.normal.x * 1e-6, hit.point.y - hit.normal.y * 1e-6);
        expect(Query.point([hit.body], inside), [hit.body], reason: 'ray $i: just behind the hit is inside the body');
      }

      expect(hits, greaterThan(150));
    });

    test('a ray that starts inside a box reports where it leaves it', () {
      final box = Bodies.rectangle(100, 100, 40, 40);

      final RaycastHit hit = Query.raycast([box], Vector(100, 100), Vector(300, 100))!;

      expect(identical(hit.body, box), isTrue);
      _expectVector(hit.point, 120, 100, reason: 'exit point on the right face');
      expect(hit.fraction, closeTo(0.1, 1e-12));
      expect(hit.normal.magnitude(), closeTo(1, 1e-12));
    });

    test('a ray that starts inside a circle reports where it leaves it', () {
      final circle = Bodies.circle(100, 100, 20);

      final RaycastHit hit = Query.raycast([circle], Vector(100, 100), Vector(100, 300))!;

      expect(identical(hit.body, circle), isTrue);
      _expectVector(hit.point, 100, 120, reason: 'exit point');
      expect(hit.fraction, closeTo(0.1, 1e-12));
    });

    test('a segment entirely inside a body hits nothing', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      final circle = Bodies.circle(300, 100, 20);

      expect(Query.raycast([box], Vector(95, 95), Vector(105, 105)), isNull);
      expect(Query.raycast([circle], Vector(295, 100), Vector(305, 100)), isNull);
    });

    test('a ray tangent to a circle touches it at exactly one point', () {
      final circle = Bodies.circle(100, 100, 20);

      final RaycastHit hit = Query.raycast([circle], Vector(0, 120), Vector(200, 120))!;

      _expectVector(hit.point, 100, 120, tolerance: 1e-6, reason: 'tangent point');
      _expectVector(hit.normal, 0, 1, tolerance: 1e-6, reason: 'normal');
    });

    test('a compound body reports the parent as body and the convex piece as part', () {
      final shape = _cross();

      final RaycastHit fromLeft = Query.raycast([shape.cross], Vector(0, 200), Vector(400, 200))!;
      expect(identical(fromLeft.body, shape.cross), isTrue);
      expect(identical(fromLeft.part, shape.horizontal), isTrue);
      _expectVector(fromLeft.point, 140, 200, reason: 'left end of the horizontal bar');
      expect(fromLeft.fraction, closeTo(0.35, 1e-12));

      final RaycastHit fromTop = Query.raycast([shape.cross], Vector(205, 0), Vector(205, 400))!;
      expect(identical(fromTop.part, shape.vertical), isTrue);
      _expectVector(fromTop.point, 205, 140, reason: 'top end of the vertical bar');
    });

    test('a ray through the notch of a compound body passes its hull and hits the part behind', () {
      final shape = _cross();

      // Vertical ray at x = 240: inside the hull from y ~ 170, but the first part it meets is the horizontal bar.
      final RaycastHit hit = Query.raycast([shape.cross], Vector(240, 0), Vector(240, 400))!;

      expect(identical(hit.part, shape.horizontal), isTrue);
      _expectVector(hit.point, 240, 190, reason: 'top face of the horizontal bar');
    });

    test('a zero-length ray never hits and does not throw', () {
      final box = Bodies.rectangle(100, 100, 40, 40);
      final circle = Bodies.circle(300, 100, 20);

      expect(Query.raycast([box, circle], Vector(100, 100), Vector(100, 100)), isNull);
      expect(Query.raycast([box, circle], Vector(300, 100), Vector(300, 100)), isNull);
    });

    test('a ray running exactly along a box face hits the box at the near corner', () {
      final box = Bodies.rectangle(100, 100, 40, 40); // top face y = 80, x = 80..120

      final RaycastHit hit = Query.raycast([box], Vector(0, 80), Vector(200, 80))!;

      _expectVector(hit.point, 80, 80, reason: 'near corner');
      expect(hit.fraction, closeTo(0.4, 1e-12));
    });

    test('works for bodies simulated by an engine (line of sight to a falling box)', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor, box]);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }

      final RaycastHit hit = Query.raycast(engine.world.allBodies(), Vector(0, 280), Vector(400, 280))!;

      expect(identical(hit.body, box), isTrue);
      _expectVector(hit.point, 180, 280, tolerance: 1e-6, reason: 'left face of the resting box');
      // Straight down from above the box: the box top, not the floor.
      final RaycastHit down = Query.raycast(engine.world.allBodies(), Vector(200, 0), Vector(200, 400))!;
      expect(identical(down.body, box), isTrue);
      expect(down.point.y, closeTo(box.position.y - 20, 1e-6));
    });
  });
}
