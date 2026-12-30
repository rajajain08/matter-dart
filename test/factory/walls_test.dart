import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

Body _wall(Composite walls, String label) => walls.bodies.firstWhere((body) => body.label == label);

/// 200 circles and boxes scattered over the rectangle, with speeds in every direction.
List<Body> _crowd(double width, double height, math.Random random) => [
  for (int i = 0; i < 200; i++)
    () {
      final double x = 20 + random.nextDouble() * (width - 40), y = 20 + random.nextDouble() * (height - 40);
      final Body body =
          i.isEven
              ? Bodies.circle(x, y, 4 + random.nextDouble() * 8, BodyOptions(restitution: 0.6))
              : Bodies.rectangle(x, y, 8 + random.nextDouble() * 16, 8 + random.nextDouble() * 16);
      body.setVelocity(Vector((random.nextDouble() - 0.5) * 40, (random.nextDouble() - 0.5) * 40));
      return body;
    }(),
];

void _expectInside(Iterable<Body> bodies, double width, double height, String reason) {
  for (final Body body in bodies) {
    expect(body.position.x, inInclusiveRange(0, width), reason: '$reason: ${body.label} at ${body.position}');
    expect(body.position.y, inInclusiveRange(0, height), reason: '$reason: ${body.label} at ${body.position}');
  }
}

void main() {
  group('Composites.walls', () {
    test('four static bodies just outside the rectangle, overlapping at its corners', () {
      final Composite walls = Composites.walls(400, 300);

      expect(walls.label, 'Walls');
      expect(walls.bodies, hasLength(4));
      expect(walls.bodies.every((body) => body.isStatic), isTrue);

      final Bounds top = _wall(walls, 'Wall Top').bounds, bottom = _wall(walls, 'Wall Bottom').bounds;
      final Bounds left = _wall(walls, 'Wall Left').bounds, right = _wall(walls, 'Wall Right').bounds;
      expect([top.min.x, top.min.y, top.max.x, top.max.y], [-50, -50, 450, 0]);
      expect([bottom.min.x, bottom.min.y, bottom.max.x, bottom.max.y], [-50, 300, 450, 350]);
      expect([left.min.x, left.min.y, left.max.x, left.max.y], [-50, -50, 0, 350]);
      expect([right.min.x, right.min.y, right.max.x, right.max.y], [400, -50, 450, 350]);
      // Nothing of them is inside the rectangle.
      expect(Query.region(walls.bodies, Bounds.fromLTRB(1, 1, 399, 299)), isEmpty);
    });

    test('thickness, the sides to leave out, and the options', () {
      final Composite bucket = Composites.walls(
        400,
        300,
        thickness: 80,
        top: false,
        options: BodyOptions(
          restitution: 0.8,
          friction: 0.3,
          render: BodyRenderOptions(fillStyle: const Color(0xFF123456)),
        ),
      );

      expect([for (final Body body in bucket.bodies) body.label], ['Wall Bottom', 'Wall Left', 'Wall Right']);
      for (final Body body in bucket.bodies) {
        expect(body.isStatic, isTrue);
        expect(body.restitution, 0.8);
        expect(body.friction, 0.3);
        expect(body.render.fillStyle, const Color(0xFF123456));
      }
      expect(_wall(bucket, 'Wall Bottom').bounds.max.y, 380);
      expect(_wall(bucket, 'Wall Left').bounds.min.x, -80);

      // Options that would make a wall something else do not: walls are static.
      final Composite named = Composites.walls(100, 100, options: BodyOptions(isStatic: false, label: 'edge'));
      expect(named.bodies.every((body) => body.isStatic && body.label == 'edge'), isTrue);
      expect(Composites.walls(100, 100, top: false, bottom: false, left: false, right: false).bodies, isEmpty);
    });

    test('nothing leaves a box of 200 bodies', () {
      final engine = Engine.create();
      final List<Body> crowd = _crowd(600, 400, math.Random(1));
      engine.world.add([Composites.walls(600, 400), ...crowd]);

      for (int i = 0; i < 600; i++) {
        engine.update();
        if (i % 50 == 0) _expectInside(crowd, 600, 400, 'step $i');
      }
      _expectInside(crowd, 600, 400, 'after ten seconds');
    });
  });

  group('Composites.resizeWalls', () {
    test('moves the same bodies to the new rectangle', () {
      final Composite walls = Composites.walls(400, 300);
      final List<Body> before = List<Body>.of(walls.bodies);

      expect(Composites.resizeWalls(walls, 250, 500), same(walls));

      expect(walls.bodies, before);
      final Bounds bottom = _wall(walls, 'Wall Bottom').bounds, right = _wall(walls, 'Wall Right').bounds;
      final Bounds top = _wall(walls, 'Wall Top').bounds, left = _wall(walls, 'Wall Left').bounds;
      // Their inner faces are on the new rectangle. The box is 150 narrower than it was: the walls at its sides
      // are thicker by as much (the space it left), and no wall is thinner than it was made.
      expect([top.min.x, top.min.y, top.max.x, top.max.y], [-200, -50, 450, 0]);
      expect([bottom.min.x, bottom.min.y, bottom.max.x, bottom.max.y], [-200, 500, 450, 550]);
      expect([left.min.x, left.min.y, left.max.x, left.max.y], [-200, -50, 0, 550]);
      expect([right.min.x, right.min.y, right.max.x, right.max.y], [250, -50, 450, 550]);
      expect(walls.bodies.every((body) => body.isStatic && body.velocity.x == 0 && body.velocity.y == 0), isTrue);

      // Back again, and many times over: no drift.
      for (int i = 0; i < 50; i++) {
        Composites.resizeWalls(walls, 100.0 + i * 7, 900.0 - i * 3);
      }
      Composites.resizeWalls(walls, 400, 300);
      expect(_wall(walls, 'Wall Right').bounds.min.x, closeTo(400, 1e-9));
      expect(_wall(walls, 'Wall Left').bounds.max.x, closeTo(0, 1e-9));
      expect(_wall(walls, 'Wall Bottom').bounds.min.y, closeTo(300, 1e-9));
      expect(_wall(walls, 'Wall Top').bounds.max.y, closeTo(0, 1e-9));
    });

    test('after shrinking the box, every body ends inside the new walls', () {
      final engine = Engine.create();
      final Composite walls = Composites.walls(600, 400);
      final List<Body> crowd = _crowd(600, 400, math.Random(2));
      engine.world.add([walls, ...crowd]);
      _step(engine, 120);

      Composites.resizeWalls(walls, 420, 300);
      _expectInside(crowd, 420, 300, 'at once');
      for (int i = 0; i < 300; i++) {
        engine.update();
        // Pushed together, some press into a wall for a moment; none gets as far as the middle of it. (The walls
        // have grown into the space the box left: 230 thick at the sides, 150 above and below.)
        for (final Body body in crowd) {
          expect(body.position.x, inInclusiveRange(-100, 520), reason: 'step $i after shrinking');
          expect(body.position.y, inInclusiveRange(-70, 370), reason: 'step $i after shrinking');
        }
      }
      _expectInside(crowd, 420, 300, 'five seconds after shrinking');

      // And again, the other way about.
      Composites.resizeWalls(walls, 300, 420);
      _step(engine, 300);
      _expectInside(crowd, 300, 420, 'after the second change');
    });

    test('bodies asleep on a wall that moves away are woken', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final Composite walls = Composites.walls(400, 300);
      final Body box = Bodies.rectangle(200, 280, 40, 40);
      engine.world.add([walls, box]);
      _step(engine, 200);
      expect(box.isSleeping, isTrue);
      expect(box.position.y, closeTo(280, 0.5));

      Composites.resizeWalls(walls, 400, 500);
      expect(box.isSleeping, isFalse);
      _step(engine, 200);

      expect(box.position.y, closeTo(480, 0.5), reason: 'it has fallen to the floor where the floor now is');
    });

    test('bodies beyond a side that has no wall are left where they are', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final Composite bucket = Composites.walls(400, 300, top: false);
      final Body above = Bodies.rectangle(200, -500, 40, 40), inside = Bodies.rectangle(380, 150, 40, 40);
      engine.world.add([bucket, above, inside]);

      Composites.resizeWalls(bucket, 300, 300);

      expect(above.position.y, -500);
      expect(inside.position.x, closeTo(280, 1e-9), reason: 'moved in from where the right wall now stands');

      // With keepBodiesInside off, bodies are only woken.
      final Body other = Bodies.rectangle(290, 150, 40, 40);
      engine.world.add(other);
      Composites.resizeWalls(bucket, 200, 300, keepBodiesInside: false);
      expect(other.position.x, 290);
    });

    test('walls that are not in a world yet can be resized, and only walls can be', () {
      final Composite walls = Composites.walls(100, 100);
      Composites.resizeWalls(walls, 200, 50);
      expect(_wall(walls, 'Wall Bottom').bounds.min.y, closeTo(50, 1e-9));

      expect(() => Composites.resizeWalls(Composite(), 100, 100), throwsArgumentError);
    });
  });
}
