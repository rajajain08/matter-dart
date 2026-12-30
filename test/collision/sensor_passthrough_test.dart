import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Sends [mover] at 4 units a step through a sensor zone at x = 150..250 for 120 steps and returns where it ends
/// and how many contacts started and ended on the way.
({double x, double y, int started, int ended}) _through(Body mover, Body zone, {int subSteps = 1}) {
  final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0), subSteps: subSteps));
  engine.world.add([mover, zone]);
  int started = 0, ended = 0;
  engine.onCollisionStart((pairs) => started += pairs.length);
  engine.onCollisionEnd((pairs) => ended += pairs.length);
  mover.setVelocity(Vector(4, 0));
  for (int i = 0; i < 120; i++) {
    engine.update(1000 / 60);
  }
  return (x: mover.position.x, y: mover.position.y, started: started, ended: ended);
}

void main() {
  group('a sensor never changes the motion of what passes through it', () {
    for (final int subSteps in <int>[1, 2]) {
      test('a ball through a static sensor box, $subSteps sub-step(s)', () {
        final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
        final zone = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isStatic: true, isSensor: true));
        final run = _through(ball, zone, subSteps: subSteps);
        // 120 steps at 4 units a step, in a straight line.
        expect(run.x, closeTo(480, 1e-6));
        expect(run.y, closeTo(0, 1e-9));
        expect(run.started, 1);
        expect(run.ended, 1);
      });

      test('a box through a static sensor box, $subSteps sub-step(s)', () {
        final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
        final zone = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isStatic: true, isSensor: true));
        final run = _through(box, zone, subSteps: subSteps);
        expect(run.x, closeTo(480, 1e-6));
        expect(run.y, closeTo(0, 1e-9));
        expect(run.started, 1);
        expect(run.ended, 1);
      });
    }

    test('a sensor ball through a solid static box', () {
      final ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0, isSensor: true));
      final wall = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isStatic: true));
      final run = _through(ball, wall);
      expect(run.x, closeTo(480, 1e-6));
      expect(run.started, 1);
      expect(run.ended, 1);
    });

    test('a ball through a static sensor circle and a moving sensor box', () {
      final ball = Bodies.circle(0, 3, 10, BodyOptions(frictionAir: 0));
      final zone = Bodies.circle(200, 0, 50, BodyOptions(isStatic: true, isSensor: true));
      final run = _through(ball, zone);
      expect(run.x, closeTo(480, 1e-6));
      expect(run.y, closeTo(3, 1e-9));

      final second = Bodies.circle(0, 3, 10, BodyOptions(frictionAir: 0));
      final drifting = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isSensor: true, frictionAir: 0));
      final other = _through(second, drifting);
      expect(other.x, closeTo(480, 1e-6));
      expect(other.y, closeTo(3, 1e-9));
      expect(drifting.position.x, closeTo(200, 1e-9));
    });

    test('a ball that sleeps inside a static sensor is not moved when it wakes', () {
      final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0), enableSleeping: true));
      final ball = Bodies.circle(200, 10, 10);
      final zone = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isStatic: true, isSensor: true));
      engine.world.add([ball, zone]);
      for (int i = 0; i < 120; i++) {
        engine.update(1000 / 60);
      }
      expect(ball.isSleeping, isTrue);
      ball.setVelocity(Vector(0, 1));
      for (int i = 0; i < 5; i++) {
        engine.update(1000 / 60);
      }
      expect(ball.position.x, closeTo(200, 1e-9));
      expect(ball.position.y, greaterThan(10));
      expect(ball.position.y, lessThan(16));
    });
  });
}
