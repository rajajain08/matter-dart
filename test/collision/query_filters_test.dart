import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  late Body near, glass, far, ball, sensor;
  late List<Body> bodies;

  setUp(() {
    near = Bodies.rectangle(100, 100, 20, 60, BodyOptions(label: 'near'));
    glass = Bodies.rectangle(200, 100, 20, 60, BodyOptions(label: 'glass'));
    ball = Bodies.circle(300, 100, 20, BodyOptions(label: 'ball'));
    far = Bodies.rectangle(400, 100, 20, 60, BodyOptions(label: 'far'));
    sensor = Bodies.rectangle(150, 100, 20, 60, BodyOptions(label: 'sensor', isSensor: true));
    bodies = [far, ball, glass, sensor, near]; // not in order of distance
  });

  group('Query.raycast with where', () {
    test('leaves out the bodies the test refuses', () {
      final Vector from = Vector(0, 100), to = Vector(500, 100);

      expect(Query.raycast(bodies, from, to)!.body, same(near));
      expect(Query.raycast(bodies, from, to, where: (body) => body != near)!.body, same(sensor));
      expect(Query.raycast(bodies, from, to, where: (body) => body != near && !body.isSensor)!.body, same(glass));
      expect(Query.raycast(bodies, from, to, where: (body) => body.isCircle)!.point.x, closeTo(280, 1e-9));
      expect(Query.raycast(bodies, from, to, where: (body) => false), isNull);
    });

    test('casting from inside a body: leave the caster out', () {
      final Vector from = near.position.clone(), to = Vector(500, 100);

      // Without the filter the ray "hits" the body it starts in, where it leaves it.
      expect(Query.raycast(bodies, from, to)!.body, same(near));
      final RaycastHit hit = Query.raycast(bodies, from, to, where: (body) => body != near && !body.isSensor)!;
      expect(hit.body, same(glass));
      expect(hit.point.x, closeTo(190, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-9));
    });
  });

  group('Query.raycastAll', () {
    test('returns one hit per body the ray meets, nearest first', () {
      final List<RaycastHit> hits = Query.raycastAll(bodies, Vector(0, 100), Vector(500, 100));

      expect([for (final hit in hits) hit.body.label], ['near', 'sensor', 'glass', 'ball', 'far']);
      expect([for (final hit in hits) hit.point.x], [90, 140, 190, 280, 390].map((x) => closeTo(x, 1e-9)).toList());
      for (int i = 1; i < hits.length; i++) {
        expect(hits[i].fraction, greaterThan(hits[i - 1].fraction));
      }
      expect(hits.first.fraction, closeTo(Query.raycast(bodies, Vector(0, 100), Vector(500, 100))!.fraction, 1e-12));
    });

    test('stops at the end of the ray, takes a where test, and is empty when nothing is in the way', () {
      expect(
        [for (final hit in Query.raycastAll(bodies, Vector(0, 100), Vector(250, 100))) hit.body.label],
        ['near', 'sensor', 'glass'],
      );
      expect(
        [
          for (final hit in Query.raycastAll(bodies, Vector(0, 100), Vector(500, 100), where: (b) => !b.isSensor))
            hit.body.label,
        ],
        ['near', 'glass', 'ball', 'far'],
      );
      expect(Query.raycastAll(bodies, Vector(0, 300), Vector(500, 300)), isEmpty);
    });

    test('a compound body is one hit, at the first of its parts the ray reaches', () {
      final Body cup = Bodies.fromVertices(300, 300, [
        Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60), //
        Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
      ]);
      final List<RaycastHit> hits = Query.raycastAll(
        [cup],
        Vector(0, cup.bounds.min.y + 10),
        Vector(600, cup.bounds.min.y + 10),
      );

      expect(hits, hasLength(1));
      expect(hits.single.body, same(cup));
      expect(hits.single.point.x, closeTo(cup.bounds.min.x, 1e-9));
    });
  });

  group('Query.ray with where', () {
    test('leaves out the bodies the test refuses, with or without a width', () {
      final Vector from = Vector(0, 100), to = Vector(500, 100);
      List<String> labels(List<Collision> hits) => [for (final hit in hits) hit.parentA!.label]..sort();

      expect(labels(Query.ray(bodies, from, to)), ['ball', 'far', 'glass', 'near', 'sensor']);
      expect(labels(Query.ray(bodies, from, to, null, (body) => !body.isSensor)), ['ball', 'far', 'glass', 'near']);
      expect(labels(Query.ray(bodies, from, to, 4, (body) => body.label == 'far')), ['far']);
    });
  });

  group('Query.circle', () {
    test('returns the bodies that overlap the disc, by their real shape', () {
      List<String> labels(Vector centre, double radius) =>
          [for (final b in Query.circle(bodies, centre, radius)) b.label]..sort();

      expect(labels(Vector(100, 100), 5), ['near'], reason: 'the centre is inside the body');
      expect(labels(Vector(125, 100), 16), ['near', 'sensor'], reason: 'it reaches the edges of both');
      expect(labels(Vector(125, 100), 14), isEmpty, reason: 'one unit short of either');
      expect(labels(Vector(300, 100), 300), ['ball', 'far', 'glass', 'near', 'sensor']);
      expect(labels(Vector(300, 60), 21), ['ball'], reason: 'circle against circle: 40 apart, radii 20 and 21');
      expect(labels(Vector(300, 60), 19), isEmpty);
    });

    test('goes by the outline, not by the bounding box', () {
      // A square turned 45 degrees: its bounding box reaches (129, 129), its outline does not.
      final Body diamond = Bodies.rectangle(100, 100, 60, 60, BodyOptions(angle: math.pi / 4));
      expect(diamond.bounds.max.x, greaterThan(140));

      expect(Query.circle([diamond], Vector(138, 138), 5), isEmpty);
      expect(Query.circle([diamond], Vector(120, 120), 5), [diamond]);
      // A circle body against the corner of its bounding box.
      final Body ball = Bodies.circle(300, 300, 30);
      expect(Query.circle([ball], Vector(328, 328), 5), isEmpty);
      expect(Query.circle([ball], Vector(322, 322), 5), [ball]);
    });

    test('tests compound bodies part by part and reports the body once', () {
      final Body cup = Bodies.fromVertices(300, 300, [
        Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60), //
        Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
      ]);
      final Vector hollow = Vector(cup.bounds.min.x + 50, cup.bounds.min.y + 20);

      expect(Query.circle([cup], hollow, 10), isEmpty, reason: 'the disc fits into the hollow of the cup');
      expect(Query.circle([cup], hollow, 35), [cup]);
    });

    test('takes a where test, and a radius of zero is a point', () {
      expect(Query.circle(bodies, Vector(125, 100), 16, where: (body) => !body.isSensor), [near]);
      expect(Query.circle(bodies, Vector(100, 100), 0), [near]);
      expect(Query.circle(bodies, Vector(125, 100), 0), isEmpty);
      expect(Query.circle(bodies, Vector(100, 100), -1), isEmpty);
    });

    test('agrees with Query.collides for a circle probe', () {
      final math.Random random = math.Random(3);
      final List<Body> scene = [
        for (int i = 0; i < 40; i++)
          switch (i % 3) {
            0 => Bodies.circle(random.nextDouble() * 400, random.nextDouble() * 400, 5 + random.nextDouble() * 30),
            1 => Bodies.rectangle(
              random.nextDouble() * 400,
              random.nextDouble() * 400,
              10 + random.nextDouble() * 60,
              10 + random.nextDouble() * 60,
              BodyOptions(angle: random.nextDouble() * 3),
            ),
            _ => Bodies.polygon(
              random.nextDouble() * 400,
              random.nextDouble() * 400,
              3 + i % 5,
              10 + random.nextDouble() * 30,
            ),
          },
      ];
      for (int i = 0; i < 200; i++) {
        final Vector centre = Vector(random.nextDouble() * 400, random.nextDouble() * 400);
        final double radius = 2 + random.nextDouble() * 60;
        final Set<Body> expected = {
          for (final Collision hit in Query.collides(Bodies.circle(centre.x, centre.y, radius), scene)) hit.parentA!,
          for (final Collision hit in Query.collides(Bodies.circle(centre.x, centre.y, radius), scene)) hit.parentB!,
        }..removeWhere((body) => !scene.contains(body));
        expect(Query.circle(scene, centre, radius).toSet(), expected, reason: 'disc $i at $centre, radius $radius');
      }
    });
  });
}
