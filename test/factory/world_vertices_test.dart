import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Every corner of the convex shapes [body] is made of.
List<Vector> _corners(Body body) => [
  for (final Body part in body.parts.length > 1 ? body.parts.skip(1) : body.parts) ...part.vertices,
];

void _expectOnPoints(Body body, List<Vector> points, String reason) {
  final List<Vector> corners = _corners(body);
  // Each corner of the body is one of the points given...
  for (final Vector corner in corners) {
    expect(
      points.any((p) => (p.x - corner.x).abs() < 1e-9 && (p.y - corner.y).abs() < 1e-9),
      isTrue,
      reason: '$reason: the body has a corner at $corner, which is not one of the points',
    );
  }
  // ...and each point given is a corner of the body.
  for (final Vector point in points) {
    expect(
      corners.any((c) => (c.x - point.x).abs() < 1e-9 && (c.y - point.y).abs() < 1e-9),
      isTrue,
      reason: '$reason: no corner of the body is at $point',
    );
  }
}

void main() {
  List<Vector> quad() => [Vector(300, 120), Vector(380, 140), Vector(360, 220), Vector(290, 190)];
  List<Vector> ell() => [
    Vector(500, 40), Vector(540, 40), Vector(540, 120), Vector(620, 120), Vector(620, 160), Vector(500, 160), //
  ];

  group('Bodies.fromWorldVertices leaves the body where its points are', () {
    for (final bool isStatic in [false, true]) {
      final String kind = isStatic ? 'static' : 'dynamic';

      test('a convex outline, $kind', () {
        final Body body = Bodies.fromWorldVertices(quad(), BodyOptions(isStatic: isStatic));

        expect(body.parts, hasLength(1));
        expect(body.isStatic, isStatic);
        _expectOnPoints(body, quad(), 'convex, $kind');
        final Vector centre = Vertices.centre(quad());
        expect(body.position.x, closeTo(centre.x, 1e-9), reason: 'its position is its centre of mass');
        expect(body.position.y, closeTo(centre.y, 1e-9));
      });

      test('a concave outline, $kind', () {
        final Body body = Bodies.fromWorldVertices(ell(), BodyOptions(isStatic: isStatic));

        expect(body.parts.length, greaterThan(1));
        expect(body.isStatic, isStatic);
        _expectOnPoints(body, ell(), 'concave, $kind');
        expect(body.area, closeTo(8000, 1e-9));
        // The centre of mass of the L: its two rectangles weighted by area.
        expect(body.position.x, closeTo((520 * 3200 + 560 * 4800) / 8000, 1e-9));
        expect(body.position.y, closeTo((80 * 3200 + 140 * 4800) / 8000, 1e-9));
      });
    }

    test('whichever way round the points are listed, and with a velocity', () {
      for (final List<Vector> Function() outline in [quad, ell]) {
        for (final Vector? velocity in [null, Vector(-6, -4), Vector(3, 9)]) {
          final Body body = Bodies.fromWorldVertices(outline().reversed.toList(), BodyOptions(velocity: velocity));
          _expectOnPoints(body, outline(), 'velocity $velocity');
          if (velocity != null) expect([body.velocity.x, body.velocity.y], [velocity.x, velocity.y]);
        }
      }
    });

    test('options.angle turns the finished body about its centre of mass', () {
      final Body straight = Bodies.fromWorldVertices(ell());
      final Body turned = Bodies.fromWorldVertices(ell(), BodyOptions(angle: 0.4));

      expect(turned.position.x, closeTo(straight.position.x, 1e-9));
      expect(turned.position.y, closeTo(straight.position.y, 1e-9));
      expect(turned.angle, 0.4);
      final Vector corner = _corners(straight).first.rotateAbout(0.4, straight.position);
      expect(_corners(turned).any((c) => (c.x - corner.x).abs() < 1e-9 && (c.y - corner.y).abs() < 1e-9), isTrue);
    });

    test('the same outline through fromVertices at the centre of mass is the same body', () {
      final Body inPlace = Bodies.fromWorldVertices(ell());
      final Body moved = Bodies.fromVertices(inPlace.position.x, inPlace.position.y, ell());

      expect(moved.parts.length, inPlace.parts.length);
      expect(moved.area, inPlace.area);
      expect(moved.inertia, closeTo(inPlace.inertia, 1e-6));
      expect(moved.bounds.min.x, closeTo(inPlace.bounds.min.x, 1e-9));
      expect(moved.bounds.max.y, closeTo(inPlace.bounds.max.y, 1e-9));
    });

    test('the points and the options are left alone, and a bad outline is refused as by fromVertices', () {
      final List<Vector> points = ell();
      final BodyOptions options = BodyOptions(isStatic: true);
      Bodies.fromWorldVertices(points, options);

      expect([for (final Vector p in points) '${p.x},${p.y}'], [for (final Vector p in ell()) '${p.x},${p.y}']);
      expect(options.position, isNull);
      expect(options.vertices, isNull);
      expect(() => Bodies.fromWorldVertices([Vector(0, 0), Vector(10, 0)]), throwsArgumentError);
    });

    test('terrain from a height function: what falls on it lands on the surface the function describes', () {
      double height(double x) => 420 + 40 * math.sin(x / 90);
      final Body ground = Bodies.fromWorldVertices([
        for (double x = 0; x <= 800; x += 20) Vector(x, height(x)),
        Vector(800, 600),
        Vector(0, 600),
      ], BodyOptions(isStatic: true, friction: 0.8));

      expect(ground.bounds.min.x, closeTo(0, 1e-9));
      expect(ground.bounds.max.x, closeTo(800, 1e-9));
      expect(ground.bounds.max.y, closeTo(600, 1e-9));
      // The surface is where the function puts it, all along. (Not to the last digit: corners at which the outline
      // turns by less than removeCollinear, 0.01 rad, are left out, as fromVertices does.)
      for (double x = 10; x < 800; x += 37) {
        final RaycastHit hit = Query.raycast([ground], Vector(x, 0), Vector(x, 600))!;
        final double left = (x / 20).floorToDouble() * 20;
        final double onChord = height(left) + (height(left + 20) - height(left)) * (x - left) / 20;
        expect(hit.point.y, closeTo(onChord, 0.1), reason: 'at x = $x');
      }

      final engine = Engine.create();
      // Into the dip of the hills around x = 707: y points down, so the ground is lowest where the height function
      // is largest (sin = 1 at x / 90 = 5 pi / 2). (x = 424, where this ball used to be dropped, is a crest: it only
      // stayed there while the seams between the parts of the terrain still caught rolling circles.)
      final Body ball = Bodies.circle(700, 200, 12, BodyOptions(frictionAir: 0.05));
      engine.world.add([ground, ball]);
      for (int i = 0; i < 600; i++) {
        engine.update();
      }

      expect(ball.position.x, closeTo(707, 30), reason: 'it stays in the dip');
      expect(ball.position.y, closeTo(height(ball.position.x) - 12, 1.5), reason: 'lying on the surface');
    });
  });

  group('Bodies.fromWorldVertexSets', () {
    test('several outlines become one body, each where it was drawn', () {
      final List<List<Vector>> sets = [
        [Vector(100, 300), Vector(260, 300), Vector(260, 320), Vector(100, 320)],
        [Vector(340, 240), Vector(500, 240), Vector(500, 260), Vector(340, 260)],
        ell(),
      ];
      for (final bool isStatic in [false, true]) {
        final Body body = Bodies.fromWorldVertexSets(sets, BodyOptions(isStatic: isStatic));

        expect(body.parts.length, greaterThanOrEqualTo(5));
        _expectOnPoints(body, [for (final List<Vector> set in sets) ...set], isStatic ? 'static' : 'dynamic');
        expect(body.area, closeTo(3200 + 3200 + 8000, 1e-9));
      }
    });
  });
}
