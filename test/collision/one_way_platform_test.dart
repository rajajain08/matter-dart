import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A one-way ledge 200 wide and 12 thick whose top is at y = 294, above a solid floor whose top is at y = 480.
Body _ledge({double angle = 0}) =>
    Bodies.rectangle(200, 300, 200, 12, BodyOptions(isStatic: true, isOneWay: true, angle: angle));

Body _floor() => Bodies.rectangle(200, 500, 1200, 40, BodyOptions(isStatic: true));

void _run(Engine engine, int steps, [void Function(int step)? each]) {
  for (int i = 0; i < steps; i++) {
    engine.update(1000 / 60);
    each?.call(i);
  }
}

void main() {
  group('a one-way platform', () {
    for (final int subSteps in <int>[1, 2, 3, 4]) {
      test('lets a box and a ball jump up through it and land on it, $subSteps sub-step(s)', () {
        for (final bool round in <bool>[false, true]) {
          final engine = Engine.create(EngineOptions(subSteps: subSteps));
          final Body rider = round ? Bodies.circle(200, 465, 15) : Bodies.rectangle(200, 465, 30, 30);
          engine.world.add([_ledge(), _floor(), rider]);
          _run(engine, 30);
          expect(rider.position.y, closeTo(465, 1), reason: 'standing on the floor');

          rider.setVelocity(Vector(0, -13.5));
          double highest = rider.position.y;
          double slowestInside = double.infinity;
          _run(engine, 300, (int step) {
            if (rider.position.y < highest) highest = rider.position.y;
            // While it is on its way up through the ledge nothing slows it but gravity.
            if (rider.velocity.y < 0 && rider.position.y > 285 && rider.position.y < 320) {
              slowestInside = math.min(slowestInside, -rider.velocity.y);
            }
          });
          expect(highest, lessThan(270), reason: 'round: $round, went up through the ledge');
          expect(slowestInside, greaterThan(5), reason: 'round: $round, was not slowed on the way');
          expect(rider.position.y, closeTo(279, 1.5), reason: 'round: $round, and landed on top of it');
          expect(rider.speed, lessThan(0.5));
        }
      });
    }

    test('holds what is dropped on it, also a stack', () {
      final engine = Engine.create();
      final lower = Bodies.rectangle(200, 200, 30, 30), upper = Bodies.rectangle(200, 150, 30, 30);
      engine.world.add([_ledge(), _floor(), lower, upper]);
      _run(engine, 300);
      expect(lower.position.y, closeTo(279, 1.5));
      expect(upper.position.y, closeTo(249, 2.5));
    });

    test('lets a body that walked off its end come back up from below', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 279, 30, 30, BodyOptions(friction: 0));
      engine.world.add([_ledge(), _floor(), box]);
      _run(engine, 20);
      expect(box.position.y, closeTo(279, 1.5));

      // Off the right end, down to the floor.
      _run(engine, 200, (int step) {
        if (box.position.x < 340) box.setVelocity(Vector(3, box.velocity.y));
      });
      expect(box.position.x, greaterThan(315));
      expect(box.position.y, closeTo(465, 1.5), reason: 'it fell to the floor');

      // Back under the ledge, and up through it.
      box
        ..setPosition(Vector(200, 465))
        ..setVelocity(Vector(0, -13.5));
      _run(engine, 300);
      expect(box.position.y, closeTo(279, 1.5), reason: 'it is on the ledge again');
    });

    test('does not drop the body that rests on it when another comes up through it', () {
      final engine = Engine.create();
      final resting = Bodies.rectangle(150, 279, 30, 30);
      final jumper = Bodies.circle(250, 465, 15);
      engine.world.add([_ledge(), _floor(), resting, jumper]);
      _run(engine, 30);
      jumper.setVelocity(Vector(0, -13.5));
      _run(engine, 300, (int step) {
        expect(resting.position.y, closeTo(279, 1.5), reason: 'step $step');
      });
      expect(jumper.position.y, closeTo(279, 1.5));
    });

    test('carries its rider while it moves up, down and sideways', () {
      for (final Vector velocity in <Vector>[Vector(0, -1), Vector(0, 1), Vector(1.5, 0)]) {
        final engine = Engine.create();
        final lift = Bodies.rectangle(
          200,
          300,
          200,
          12,
          BodyOptions(isKinematic: true, isOneWay: true, velocity: velocity, friction: 1),
        );
        final rider = Bodies.rectangle(200, 279, 30, 30, BodyOptions(friction: 1));
        engine.world.add([lift, rider]);
        _run(engine, 100, (int step) {
          expect(
            rider.position.y,
            closeTo(lift.position.y - 21, 2),
            reason: 'step $step, lift moving at (${velocity.x}, ${velocity.y})',
          );
        });
        expect(lift.position.x, closeTo(200 + 100 * velocity.x, 1e-6));
        expect(rider.position.x, closeTo(lift.position.x, 12));
      }
    });

    test('moved by hand lifts its rider, and catches a body it comes up under', () {
      final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0)));
      final ledge = _ledge();
      final hovering = Bodies.rectangle(200, 240, 30, 30);
      engine.world.add([ledge, hovering]);
      _run(engine, 80, (int step) {
        ledge.setPosition(Vector(200, 300 - (step + 1) * 1.0));
      });
      // The ledge has risen 80 units: its top is at 214, and it has pushed the box up from 240.
      expect(hovering.position.y, lessThan(214 - 15 + 2));
    });

    test('turned by 30 degrees holds what comes down onto its top and lets through what comes from under it', () {
      const double angle = math.pi / 6;
      // The ledge's own up, and how high a point is above its middle line measured along it.
      final double upX = math.sin(angle), upY = -math.cos(angle);
      double height(Body body) => (body.position.x - 200) * upX + (body.position.y - 300) * upY;
      double along(Body body) => (body.position.x - 200) * math.cos(angle) + (body.position.y - 300) * math.sin(angle);

      final above = Engine.create();
      final ball = Bodies.circle(200 + upX * 80, 300 + upY * 80, 10, BodyOptions(friction: 0.5));
      above.world.add([_ledge(angle: angle), ball]);
      double lowest = double.infinity;
      bool touched = false;
      _run(above, 200, (int step) {
        if (along(ball).abs() < 95) {
          lowest = math.min(lowest, height(ball));
          if (height(ball) < 17) touched = true;
        }
      });
      expect(touched, isTrue, reason: 'the ball reached the ledge');
      expect(lowest, greaterThan(6 + 10 - 2), reason: 'and did not sink into it');

      final below = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0)));
      final riser = Bodies.circle(200 - upX * 60, 300 - upY * 60, 10, BodyOptions(frictionAir: 0));
      below.world.add([_ledge(angle: angle), riser]);
      riser.setVelocity(Vector(upX * 3, upY * 3));
      _run(below, 60);
      expect(height(riser), closeTo(-60 + 180, 1e-6), reason: 'straight through, at the speed it had');
    });

    test('lets a compound body up through it and holds it afterwards', () {
      final engine = Engine.create();
      final Body rider = Body.create(
        BodyOptions(parts: [Bodies.rectangle(200, 465, 30, 30), Bodies.rectangle(200, 440, 16, 20)]),
      );
      engine.world.add([_ledge(), _floor(), rider]);
      _run(engine, 30);
      final double standing = rider.position.y;
      rider.setVelocity(Vector(0, -14.5));
      double highest = standing;
      _run(engine, 300, (int step) => highest = math.min(highest, rider.position.y));
      expect(highest, lessThan(standing - 215), reason: 'all of it went up past the ledge');
      // On the floor its lowest point was at 480; on the ledge it is at 294.
      expect(rider.position.y, closeTo(standing - 186, 2));
    });

    test('works with sleeping on: the rider falls asleep on it, wakes and is still held', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final box = Bodies.rectangle(200, 200, 30, 30);
      final jumper = Bodies.circle(260, 465, 12);
      engine.world.add([_ledge(), _floor(), box, jumper]);
      _run(engine, 240);
      expect(box.isSleeping, isTrue);
      expect(box.position.y, closeTo(279, 1.5));

      jumper.setVelocity(Vector(0, -13.5));
      _run(engine, 300);
      expect(jumper.position.y, closeTo(294 - 12, 1.5), reason: 'the ball came up through the ledge and landed');
      expect(box.position.y, closeTo(279, 1.5));

      box.setVelocity(Vector(0.5, 0));
      _run(engine, 120);
      expect(box.position.y, closeTo(279, 1.5), reason: 'awake again, still on the ledge');
    });

    test('still reports the contact it lets through', () {
      final engine = Engine.create();
      final ledge = _ledge();
      final ball = Bodies.circle(200, 465, 15);
      engine.world.add([ledge, _floor(), ball]);
      _run(engine, 30);

      final List<bool> enabledAtStart = <bool>[];
      int active = 0, ended = 0;
      engine.onCollisionStart((pairs) {
        for (final pair in pairs.where((Pair p) => p.involves(ledge))) {
          enabledAtStart.add(pair.isEnabled);
        }
      });
      engine.onCollisionActive((pairs) => active += pairs.where((Pair p) => p.involves(ledge) && !p.isEnabled).length);
      engine.onCollisionEnd((pairs) => ended += pairs.where((Pair p) => p.involves(ledge)).length);
      ball.setVelocity(Vector(0, -13.5));
      _run(engine, 300);

      // Once from below (let through), once from above (held).
      expect(enabledAtStart, <bool>[false, true]);
      expect(active, greaterThan(3), reason: 'reported as active while passing through');
      expect(ended, 1);
    });

    test('can be switched on and off while the simulation runs', () {
      final engine = Engine.create();
      final ledge = _ledge()..isOneWay = false;
      final ball = Bodies.circle(200, 465, 15);
      engine.world.add([ledge, _floor(), ball]);
      _run(engine, 30);
      ball.setVelocity(Vector(0, -13.5));
      _run(engine, 300);
      expect(ball.position.y, closeTo(465, 1.5), reason: 'an ordinary ledge: it bounced back off the underside');

      ledge.isOneWay = true;
      ball.setVelocity(Vector(0, -13.5));
      _run(engine, 300);
      expect(ball.position.y, closeTo(279, 1.5));
    });
  });
}
