import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Two boxes stacked on a floor, simulated until both are asleep.
({Engine engine, Body bottom, Body top}) _sleepingStack() {
  final engine = Engine.create(EngineOptions(enableSleeping: true));
  final floor = Bodies.rectangle(200, 410, 800, 20, BodyOptions(isStatic: true));
  final bottom = Bodies.rectangle(200, 380, 40, 40);
  final top = Bodies.rectangle(200, 340, 40, 40);
  engine.world.add([floor, bottom, top]);
  for (int i = 0; i < 200; i++) {
    engine.update();
  }
  expect(bottom.isSleeping && top.isSleeping, isTrue, reason: 'test setup: the stack is asleep');
  return (engine: engine, bottom: bottom, top: top);
}

void main() {
  group('a sleeping box whose support is knocked out from under it', () {
    // Found by the gallery's brick wall: bricks hung in the air after a fast ball took out the ones below. The
    // sleeper is frozen while the woken box under it sags by a step of gravity before contacts are looked for, so
    // the pair never became active and nothing told the sleeper to wake.
    for (final double kick in [25.0, 20.0, 13.0, 8.0]) {
      test('wakes and falls when the lower box leaves at $kick units per step', () {
        final scene = _sleepingStack();
        final double restY = scene.top.position.y;

        Sleeping.set(scene.bottom, false);
        scene.bottom.setVelocity(Vector(kick, 0));
        for (int i = 0; i < 180; i++) {
          scene.engine.update();
        }

        expect(scene.bottom.position.x, greaterThan(260), reason: 'test setup: the lower box is out from under it');
        expect(scene.top.position.y, greaterThan(restY + 30), reason: 'the upper box has dropped to the floor');
      });
    }

    test('wakes at once, in the step in which the lower box starts to move', () {
      final scene = _sleepingStack();

      Sleeping.set(scene.bottom, false);
      scene.bottom.setVelocity(Vector(20, 0));
      scene.engine.update();

      expect(scene.top.isSleeping, isFalse);
    });

    test('a ball that takes out the lower box brings the upper one down', () {
      final scene = _sleepingStack();
      final double restY = scene.top.position.y;
      final ball = Bodies.circle(60, 380, 15, BodyOptions(density: 0.02));
      scene.engine.world.add(ball);
      ball.setVelocity(Vector(22, 0));

      for (int i = 0; i < 240; i++) {
        scene.engine.update();
      }

      expect(scene.top.position.y, greaterThan(restY + 30));
    });
  });

  group('a sleeping tower whose bottom box is knocked out', () {
    // The chain case: the box under a sleeper was itself only just woken, and starts to fall from rest. It is slower
    // than the wake threshold when it parts from the sleeper above, so its speed tells that sleeper nothing; what
    // does is that the body it was resting on has moved out of reach.
    //
    // Before, a tower of four left its top box asleep 38.6 units above the one below it.
    ({Engine engine, Body floor, List<Body> boxes}) tower(int height) {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(400, 610, 1600, 20, BodyOptions(isStatic: true));
      // Bottom box first.
      final boxes = [for (int i = 0; i < height; i++) Bodies.rectangle(400, 580 - 40.0 * i, 40, 40)];
      engine.world.add([floor, ...boxes]);
      for (int i = 0; i < 400; i++) {
        engine.update();
      }
      expect(boxes.every((box) => box.isSleeping), isTrue, reason: 'test setup: the tower is asleep');
      return (engine: engine, floor: floor, boxes: boxes);
    }

    for (final int height in [4, 8, 12]) {
      test('of $height boxes: nothing is left asleep in mid-air', () {
        final scene = tower(height);

        Sleeping.set(scene.boxes[0], false);
        scene.boxes[0].setVelocity(Vector(12, 0));
        for (int i = 0; i < 900; i++) {
          scene.engine.update();
        }

        expect(_hanging([scene.floor, ...scene.boxes]), isEmpty);
        expect(scene.boxes.every((box) => box.isSleeping), isTrue, reason: 'and everything has gone back to sleep');
      });
    }

    test('the box above the one knocked out is back on the floor a second later', () {
      final scene = tower(4);

      Sleeping.set(scene.boxes[0], false);
      scene.boxes[0].setVelocity(Vector(12, 0));
      for (int i = 0; i < 60; i++) {
        scene.engine.update();
      }

      // One storey down: the top of the tower was at 600 - 4 * 40.
      expect(scene.boxes[3].bounds.min.y, greaterThan(600 - 4 * 40 + 30));
    });
  });

  group('a sleeping compound body', () {
    // Its pairs are those of its parts, which are never asleep themselves: the contact has to be kept for the
    // sake of the compound body. (Matter.js 0.17.1 leaves any sleeper hanging when its support goes.)
    Body lShape(double x, double y) =>
        Body.create(BodyOptions(parts: [Bodies.rectangle(x - 20, y, 40, 40), Bodies.rectangle(x + 20, y, 40, 40)]));

    test('falls when the static floor under it is removed', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final compound = lShape(200, 280);
      final simple = Bodies.rectangle(400, 280, 40, 40);
      engine.world.add([floor, compound, simple]);
      for (int i = 0; i < 400; i++) {
        engine.update();
      }
      expect(compound.isSleeping && simple.isSleeping, isTrue, reason: 'test setup: both are asleep');
      final double compoundY = compound.position.y, simpleY = simple.position.y;

      engine.world.remove(floor);
      for (int i = 0; i < 120; i++) {
        engine.update();
      }

      expect(simple.position.y - simpleY, greaterThan(100));
      expect(compound.position.y - compoundY, greaterThan(100));
    });

    test('falls when the compound body it sleeps on is knocked away', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 310, 1600, 20, BodyOptions(isStatic: true));
      final lower = lShape(200, 280);
      final upper = lShape(200, 240);
      engine.world.add([floor, lower, upper]);
      for (int i = 0; i < 400; i++) {
        engine.update();
      }
      expect(lower.isSleeping && upper.isSleeping, isTrue, reason: 'test setup: both are asleep');

      lower.setVelocity(Vector(20, 0)); // wakes it
      for (int i = 0; i < 240; i++) {
        engine.update();
      }

      expect(upper.position.y, greaterThan(270), reason: 'the upper body has come down to the floor');
    });
  });

  group('sleepers are not kept awake for nothing', () {
    test('a stack left alone stays asleep', () {
      final scene = _sleepingStack();
      for (int i = 0; i < 300; i++) {
        scene.engine.update();
      }
      expect(scene.bottom.isSleeping && scene.top.isSleeping, isTrue);
    });

    test('a body that once touched a sleeper and now moves about far away does not wake it', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(400, 410, 1600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 380, 40, 40);
      final ball = Bodies.circle(200, 345, 15, BodyOptions(restitution: 0));
      engine.world.add([floor, box, ball]);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }
      expect(box.isSleeping && ball.isSleeping, isTrue, reason: 'test setup: the ball sleeps on the box');

      // Lift the ball off and keep it bouncing along the floor well away from the box.
      ball.setPosition(Vector(600, 300));
      Sleeping.set(ball, false);
      ball.setVelocity(Vector(3, 0));
      int wakeUps = 0;
      for (int i = 0; i < 120; i++) {
        engine.update();
        if (!box.isSleeping && i > 2) wakeUps++;
      }

      expect(ball.position.x, greaterThan(650), reason: 'test setup: the ball is on the move');
      expect(wakeUps, 0, reason: 'the box may wake as the ball leaves, but not after it has gone');
    });

    test('a settled pile of 150 mixed bodies still falls asleep completely', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add([
        Bodies.rectangle(300, 610, 640, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 300, 20, 640, BodyOptions(isStatic: true)),
        Bodies.rectangle(610, 300, 20, 640, BodyOptions(isStatic: true)),
      ]);
      for (int i = 0; i < 150; i++) {
        final double x = 40 + (i % 15) * 36.0 + (i ~/ 15).isOdd.toInt() * 10;
        final double y = 60 + (i ~/ 15) * 36.0;
        engine.world.add(i % 3 == 0 ? Bodies.rectangle(x, y, 26, 26) : Bodies.circle(x, y, 13));
      }

      int step = 0;
      bool allAsleep() => engine.world.allBodies().every((body) => body.isStatic || body.isSleeping);
      while (step < 1500 && !allAsleep()) {
        engine.update();
        step++;
      }

      expect(allAsleep(), isTrue, reason: 'still awake after $step steps');
    });
  });
}

extension on bool {
  int toInt() => this ? 1 : 0;
}

/// The sleeping bodies among [bodies] that have nothing under them: no other body, lower than they are, within
/// half a unit of their bounds.
List<Body> _hanging(List<Body> bodies) {
  final List<Body> hanging = [];
  for (final Body body in bodies) {
    if (body.isStatic || !body.isSleeping) continue;
    final Bounds reach = Bounds(
      min: Vector(body.bounds.min.x - 0.5, body.bounds.min.y - 0.5),
      max: Vector(body.bounds.max.x + 0.5, body.bounds.max.y + 0.5),
    );
    final bool supported = bodies.any(
      (other) => !identical(other, body) && other.position.y > body.position.y && other.bounds.overlaps(reach),
    );
    if (!supported) hanging.add(body);
  }
  return hanging;
}
