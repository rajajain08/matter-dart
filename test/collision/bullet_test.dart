import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Engine _space({int subSteps = 1}) =>
    Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0), subSteps: subSteps));

/// A wall 2 units thick whose faces are at x = 299 and x = 301.
Body _wall({BodyOptions? options}) => Bodies.rectangle(300, 300, 2, 2000, options ?? BodyOptions(isStatic: true));

Body _shot(double x, double y, {bool bullet = true, double restitution = 0, CollisionFilter? filter}) => Bodies.circle(
  x,
  y,
  4,
  BodyOptions(isBullet: bullet, frictionAir: 0, restitution: restitution, collisionFilter: filter),
);

void main() {
  late double speedLimit;
  setUp(() {
    speedLimit = Body.maxVelocity;
    Body.maxVelocity = 400;
  });
  tearDown(() => Body.maxVelocity = speedLimit);

  group('a bullet', () {
    for (final int subSteps in <int>[1, 3]) {
      test('of radius 4 never passes a wall 2 units thick, at any speed, angle or distance, $subSteps sub-step(s)', () {
        for (final double speed in <double>[30, 90, 200, 399]) {
          for (int degrees = -60; degrees <= 60; degrees += 15) {
            for (final double startX in <double>[100, 137.3, 251.7, 290]) {
              final engine = _space(subSteps: subSteps);
              final shot = _shot(startX, 300);
              engine.world.add([_wall(), shot]);
              final double angle = degrees * math.pi / 180;
              shot.setVelocity(Vector(speed * math.cos(angle), speed * math.sin(angle)));
              for (int step = 0; step < 12; step++) {
                engine.update(1000 / 60);
                expect(
                  shot.position.x,
                  lessThan(299),
                  reason: 'speed $speed, $degrees degrees, from x = $startX, step $step',
                );
              }
              // (Those that had the time to get there no longer move into the wall: these shots do not bounce.)
              if (speed * math.cos(angle) * 12 > 250) {
                expect(shot.velocity.x, lessThan(1e-6), reason: 'speed $speed, $degrees degrees: it was stopped');
              }
            }
          }
        }
      });
    }

    test('that lies against a thin wall and is knocked into it does not go through', () {
      // A wall 3 units thick whose near face is at x = 240.5; a bullet that just touches it, or already overlaps
      // it by a little (it was stopped there), is given a speed into it, as by a second shot from behind.
      for (final double startX in <double>[236.5, 236.55, 236.8, 237.5]) {
        for (final double speed in <double>[6, 12, 18, 25]) {
          final engine = _space();
          final wall = Bodies.rectangle(242, 300, 3, 200, BodyOptions(isStatic: true));
          final shot = _shot(startX, 300);
          engine.world.add([wall, shot]);
          shot.setVelocity(Vector(speed, 0));
          for (int step = 0; step < 4; step++) {
            engine.update(1000 / 60);
            expect(shot.position.x, lessThan(240.5), reason: 'from x = $startX at speed $speed, step $step');
          }
        }
      }
    });

    test('that lies against a wall is not held back when it moves away from it or along it', () {
      for (final Vector velocity in <Vector>[Vector(-18, 0), Vector(0, 18), Vector(-10, 10)]) {
        final engine = _space();
        final wall = Bodies.rectangle(242, 300, 3, 2000, BodyOptions(isStatic: true, friction: 0));
        final shot = Bodies.circle(236.5, 300, 4, BodyOptions(isBullet: true, frictionAir: 0, friction: 0));
        engine.world.add([wall, shot]);
        shot.setVelocity(velocity);
        for (int step = 0; step < 5; step++) {
          engine.update(1000 / 60);
        }
        expect(
          shot.position.x,
          closeTo(236.5 + 5 * velocity.x, 1e-6),
          reason: 'velocity (${velocity.x}, ${velocity.y})',
        );
        expect(shot.position.y, closeTo(300 + 5 * velocity.y, 1e-6), reason: 'velocity (${velocity.x}, ${velocity.y})');
      }

      // Sliding fast along a floor under gravity: it presses into the floor a little in every step, and still
      // moves on.
      final engine = Engine.create();
      final floor = Bodies.rectangle(1000, 310, 4000, 20, BodyOptions(isStatic: true, friction: 0));
      final puck = Bodies.circle(100, 296, 4, BodyOptions(isBullet: true, frictionAir: 0, friction: 0));
      engine.world.add([floor, puck]);
      for (int step = 0; step < 20; step++) {
        engine.update(1000 / 60);
      }
      puck.setVelocity(Vector(20, 0));
      for (int step = 0; step < 30; step++) {
        engine.update(1000 / 60);
      }
      expect(puck.position.x, closeTo(100 + 30 * 20, 1));
      expect(puck.position.y, closeTo(296, 0.5));
    });

    test('that is not marked as one goes straight through (the control)', () {
      final engine = _space();
      final shot = _shot(100, 300, bullet: false);
      engine.world.add([_wall(), shot]);
      shot.setVelocity(Vector(90, 0));
      for (int step = 0; step < 6; step++) {
        engine.update(1000 / 60);
      }
      expect(shot.position.x, closeTo(640, 1e-6));
    });

    test('bounces off with its restitution', () {
      for (final double restitution in <double>[0.5, 0.8, 1]) {
        final engine = _space();
        final shot = _shot(100, 300, restitution: restitution);
        engine.world.add([_wall(), shot]);
        shot.setVelocity(Vector(100, 0));
        for (int step = 0; step < 4; step++) {
          engine.update(1000 / 60);
        }
        expect(
          shot.velocity.x,
          closeTo(-100 * restitution, 100 * restitution * 0.02),
          reason: 'restitution $restitution',
        );
        expect(shot.velocity.y.abs(), lessThan(1e-6));
      }
    });

    test('passes sensors and bodies its collision filter leaves out', () {
      final engine = _space();
      final first = _shot(100, 300), second = _shot(100, 340, filter: CollisionFilter(group: -3));
      engine.world.add([
        _wall(options: BodyOptions(isStatic: true, isSensor: true)),
        Bodies.rectangle(400, 300, 2, 2000, BodyOptions(isStatic: true, collisionFilter: CollisionFilter(group: -3))),
        second,
      ]);
      second.setVelocity(Vector(90, 0));
      for (int step = 0; step < 6; step++) {
        engine.update(1000 / 60);
      }
      expect(second.position.x, closeTo(640, 1e-6), reason: 'through the sensor and the wall of its own group');

      final other = _space();
      other.world.add([_wall(options: BodyOptions(isStatic: true, isSensor: true)), first]);
      first.setVelocity(Vector(90, 0));
      for (int step = 0; step < 6; step++) {
        other.update(1000 / 60);
      }
      expect(first.position.x, closeTo(640, 1e-6));
    });

    test('is stopped by a wall that is turned, whatever way it comes', () {
      const double turn = 35 * math.pi / 180;
      // The wall's normal, pointing to its far side.
      final double normalX = math.cos(turn), normalY = math.sin(turn);
      for (final double speed in <double>[60, 250]) {
        for (int degrees = -40; degrees <= 40; degrees += 20) {
          final engine = _space();
          final wall = Bodies.rectangle(300, 300, 2, 2000, BodyOptions(isStatic: true, angle: turn));
          final shot = _shot(300 - 150 * normalX, 300 - 150 * normalY);
          engine.world.add([wall, shot]);
          final double angle = turn + degrees * math.pi / 180;
          shot.setVelocity(Vector(speed * math.cos(angle), speed * math.sin(angle)));
          for (int step = 0; step < 10; step++) {
            engine.update(1000 / 60);
            final double side = (shot.position.x - 300) * normalX + (shot.position.y - 300) * normalY;
            expect(side, lessThan(-1), reason: 'speed $speed, $degrees degrees off the normal, step $step');
          }
        }
      }
    });

    test('is stopped at the corner where two thin walls meet', () {
      // One wall up from (300, 300), one to the right of it: the bullets are aimed at the corner and next to it.
      for (final double aim in <double>[-6, -2, 0, 2, 6]) {
        final engine = _space();
        final shot = _shot(100, 500);
        engine.world.add([
          Bodies.rectangle(300, 150, 2, 300, BodyOptions(isStatic: true)),
          Bodies.rectangle(450, 300, 300, 2, BodyOptions(isStatic: true)),
          shot,
        ]);
        final Vector way = Vector(300 + aim - 100, 300 + aim - 500).normalise();
        shot.setVelocity(Vector(way.x * 170, way.y * 170));
        for (int step = 0; step < 10; step++) {
          engine.update(1000 / 60);
          expect(
            shot.position.x > 301 && shot.position.y < 299,
            isFalse,
            reason: 'aimed $aim off the corner, step $step',
          );
        }
      }
    });

    test('is stopped by a kinematic paddle that comes towards it', () {
      for (final int subSteps in <int>[1, 3]) {
        final engine = _space(subSteps: subSteps);
        final paddle = Bodies.rectangle(520, 300, 4, 200, BodyOptions(isKinematic: true, velocity: Vector(-30, 0)));
        final shot = _shot(100, 300);
        engine.world.add([paddle, shot]);
        shot.setVelocity(Vector(60, 0));
        for (int step = 0; step < 8; step++) {
          engine.update(1000 / 60);
          expect(shot.position.x, lessThan(paddle.position.x), reason: '$subSteps sub-step(s), step $step');
        }
      }
    });

    test('is stopped inside the notch of a concave static body', () {
      // Two thin plates that meet at (400, 300) and open towards the left.
      for (final double y in <double>[300, 262, 341]) {
        final engine = _space();
        final Body notch = Body.create(
          BodyOptions(
            isStatic: true,
            parts: [
              Bodies.rectangle(350, 250, 2, 142, BodyOptions(angle: -math.pi / 4)),
              Bodies.rectangle(350, 350, 2, 142, BodyOptions(angle: math.pi / 4)),
            ],
          ),
        );
        final shot = _shot(100, y);
        engine.world.add([notch, shot]);
        shot.setVelocity(Vector(220, 0));
        for (int step = 0; step < 10; step++) {
          engine.update(1000 / 60);
          expect(
            shot.position.x + (shot.position.y - 300).abs(),
            lessThan(400),
            reason: 'shot along y = $y, step $step',
          );
        }
      }
    });

    test('that is a box is stopped as well', () {
      for (final double speed in <double>[40, 150, 380]) {
        final engine = _space();
        final box = Bodies.rectangle(100, 300, 8, 8, BodyOptions(isBullet: true, frictionAir: 0));
        engine.world.add([_wall(), box]);
        box.setVelocity(Vector(speed, 0));
        for (int step = 0; step < 10; step++) {
          engine.update(1000 / 60);
          expect(box.position.x, lessThan(299), reason: 'speed $speed, step $step');
        }
      }
    });

    test('lands on a one-way platform from above and passes it from below', () {
      Body ledge() => Bodies.rectangle(300, 300, 400, 2, BodyOptions(isStatic: true, isOneWay: true));
      final down = _space();
      final falling = _shot(300, 100);
      down.world.add([ledge(), falling]);
      falling.setVelocity(Vector(0, 70));
      for (int step = 0; step < 10; step++) {
        down.update(1000 / 60);
        expect(falling.position.y, lessThan(299), reason: 'step $step');
      }

      final up = _space();
      final rising = _shot(300, 500);
      up.world.add([ledge(), rising]);
      rising.setVelocity(Vector(0, -70));
      for (int step = 0; step < 6; step++) {
        up.update(1000 / 60);
      }
      expect(rising.position.y, closeTo(500 - 6 * 70, 1e-6));
    });

    test('that moves slowly behaves exactly like any other body', () {
      List<double> run(bool bullet) {
        final engine = Engine.create();
        final ball = Bodies.circle(200, 100, 10, BodyOptions(isBullet: bullet, restitution: 0.5));
        final box = Bodies.rectangle(230, 60, 20, 20, BodyOptions(isBullet: bullet));
        engine.world.add([Bodies.rectangle(200, 300, 600, 40, BodyOptions(isStatic: true)), ball, box]);
        for (int step = 0; step < 240; step++) {
          engine.update(1000 / 60);
        }
        return <double>[ball.position.x, ball.position.y, ball.angle, box.position.x, box.position.y, box.angle];
      }

      expect(run(true), run(false));
    });
  });
}
