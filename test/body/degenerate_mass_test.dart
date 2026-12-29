// A body whose mass is not a positive, finite number cannot be accelerated: it keeps its velocity, and neither
// gravity nor other bodies change it. It does not turn into NaN.
//
// Matter.js 0.17.1 (checked with node): `Body.setMass(body, 0)`, `Body.setMass(body, Infinity)` and
// `{ density: 0 }` all give a position of NaN after one update.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Body stepped(Body body, {int updates = 5}) {
    final engine = Engine.create();
    engine.world.add(body);
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
    return body;
  }

  for (final (String name, Body Function() make) in <(String, Body Function())>[
    ('a mass of zero', () => Bodies.rectangle(200, 240, 40, 40)..setMass(0)),
    ('an infinite mass', () => Bodies.rectangle(200, 240, 40, 40)..setMass(double.infinity)),
    ('a negative mass', () => Bodies.rectangle(200, 240, 40, 40)..setMass(-1)),
    ('a mass of NaN', () => Bodies.rectangle(200, 240, 40, 40)..setMass(double.nan)),
    ('a density of zero', () => Bodies.rectangle(200, 240, 40, 40, BodyOptions(density: 0))),
    ('an inertia of zero', () => Bodies.rectangle(200, 240, 40, 40)..setInertia(0)),
  ]) {
    test('a body with $name stays finite', () {
      final body = stepped(make());
      expect(body.position.x.isFinite && body.position.y.isFinite, isTrue, reason: 'position ${body.position}');
      expect(body.angle.isFinite, isTrue);
      expect(body.vertices.every((vertex) => vertex.x.isFinite && vertex.y.isFinite), isTrue);
    });
  }

  test('a body of infinite mass ignores gravity and keeps the velocity it is given', () {
    final body = Bodies.rectangle(200, 240, 40, 40, BodyOptions(frictionAir: 0))..setMass(double.infinity);
    body.setVelocity(Vector(2, 0));
    stepped(body, updates: 10);

    expect(body.position.x, closeTo(220, 1e-9));
    expect(body.position.y, 240);
    expect(body.inverseMass, 0);
  });

  test('a ball that lands on a body of infinite mass bounces off without moving it', () {
    final engine = Engine.create();
    final slab =
        Bodies.rectangle(200, 300, 200, 20)
          ..setMass(double.infinity)
          ..setInertia(double.infinity);
    final ball = Bodies.circle(200, 100, 15, BodyOptions(restitution: 0.8));
    engine.world.add([slab, ball]);
    bool landed = false;
    double highest = double.infinity;
    for (int i = 0; i < 200; i++) {
      engine.update();
      if (ball.position.y > 270) landed = true;
      if (landed && ball.position.y < highest) highest = ball.position.y;
    }

    expect(slab.position.y, 300);
    expect(slab.angle, 0);
    expect(landed, isTrue);
    expect(275 - highest, greaterThan(50));
  });

  test('a locked rotation (infinite inertia) still works as before', () {
    final body = Bodies.rectangle(200, 240, 40, 40)..setInertia(double.infinity);
    body.torque = 5;
    stepped(body, updates: 3);
    expect(body.angle, 0);
    expect(body.position.y, greaterThan(240));
  });
}
