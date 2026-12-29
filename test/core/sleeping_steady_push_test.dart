// A sleeping body wakes when something awake keeps pressing on it harder than when it fell asleep, even though the
// body that presses is standing still (it is blocked by the sleeper, which nothing can move). Weight does not count:
// a body resting on a sleeper presses it down onto whatever the sleeper itself rests on.
//
// Matter.js 0.17.1 looks only at the speed of the awake body, so a steady push never wakes anything.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  group('a steady push', () {
    /// A box is pushed sideways, with a force as strong as its weight, against a crate standing next to it.
    /// Returns how far the crate has moved after five seconds.
    double pushed({required bool enableSleeping, int subSteps = 1, double crateDensity = 0.001}) {
      final engine = Engine.create(EngineOptions(enableSleeping: enableSleeping, subSteps: subSteps));
      final pusher = Bodies.rectangle(100, 180, 40, 40, BodyOptions(sleepThreshold: 0));
      final crate = Bodies.rectangle(141, 180, 40, 40, BodyOptions(density: crateDensity));
      engine.world.add([pusher, crate, Bodies.rectangle(500, 220, 2000, 40, BodyOptions(isStatic: true))]);
      run(engine, 120);
      expect(crate.isSleeping, enableSleeping, reason: 'test setup');
      final double start = crate.position.x;
      for (int i = 0; i < 300; i++) {
        pusher.applyForce(pusher.position, Vector(0.001 * pusher.mass, 0));
        engine.update();
      }
      return crate.position.x - start;
    }

    test('moves a sleeping crate almost as far as one that is awake', () {
      final double awake = pushed(enableSleeping: false);
      expect(awake, greaterThan(50), reason: 'test setup: the push moves the crate');

      expect(pushed(enableSleeping: true), closeTo(awake, awake * 0.2));
    });

    test('wakes the crate within a second', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final pusher = Bodies.rectangle(100, 180, 40, 40, BodyOptions(sleepThreshold: 0));
      final crate = Bodies.rectangle(141, 180, 40, 40);
      engine.world.add([pusher, crate, Bodies.rectangle(500, 220, 2000, 40, BodyOptions(isStatic: true))]);
      run(engine, 120);
      expect(crate.isSleeping, isTrue);

      int? wokeAfter;
      for (int i = 0; i < 60 && wokeAfter == null; i++) {
        pusher.applyForce(pusher.position, Vector(0.001 * pusher.mass, 0));
        engine.update();
        if (!crate.isSleeping) wokeAfter = i;
      }

      expect(wokeAfter, isNotNull);
    });

    test('works with sub-steps', () {
      // (How far the crate slides depends on the sub-step count, awake or not: polygon friction is not a constant.)
      expect(pushed(enableSleeping: false, subSteps: 3), greaterThan(10), reason: 'test setup: the push moves it');
      expect(pushed(enableSleeping: true, subSteps: 3), greaterThan(10));
    });

    test('a row of sleeping crates is pushed along one after the other', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final pusher = Bodies.rectangle(100, 180, 40, 40, BodyOptions(sleepThreshold: 0));
      final crates = [for (int i = 0; i < 3; i++) Bodies.rectangle(141.0 + i * 41, 180, 40, 40)];
      engine.world.add([pusher, ...crates, Bodies.rectangle(500, 220, 2000, 40, BodyOptions(isStatic: true))]);
      run(engine, 200);
      expect(crates.every((crate) => crate.isSleeping), isTrue);
      final double start = crates.last.position.x;

      for (int i = 0; i < 600; i++) {
        pusher.applyForce(pusher.position, Vector(0.004 * pusher.mass, 0));
        engine.update();
      }

      expect(crates.last.position.x - start, greaterThan(30));
    });

    test('a vehicle driven by its wheels pushes a sleeping crate out of its way', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(2000, 250, 8000, 100, BodyOptions(isStatic: true));
      final car = Composites.car(200, 170, 120, 24, 24);
      final crate = Bodies.rectangle(420, 180, 40, 40);
      engine.world.add([floor, car, crate]);
      run(engine, 200);
      expect(crate.isSleeping, isTrue);
      final double start = crate.position.x;

      final wheels = car.bodies.where((body) => body.isCircle).toList();
      for (int i = 0; i < 600; i++) {
        for (final Body wheel in wheels) {
          wheel.setAngularVelocity(0.15);
        }
        engine.update();
      }

      expect(crate.position.x - start, greaterThan(40));
    });

    test('a crate that cannot give way goes back to sleep, and stays asleep under the same push', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final pusher = Bodies.rectangle(100, 180, 40, 40, BodyOptions(sleepThreshold: 0));
      final crate = Bodies.rectangle(141, 180, 40, 40);
      final wall = Bodies.rectangle(171.5, 150, 20, 200, BodyOptions(isStatic: true));
      engine.world.add([pusher, crate, wall, Bodies.rectangle(500, 220, 2000, 40, BodyOptions(isStatic: true))]);
      run(engine, 120);

      int wakeUps = 0;
      bool wasSleeping = crate.isSleeping;
      for (int i = 0; i < 1200; i++) {
        pusher.applyForce(pusher.position, Vector(0.001 * pusher.mass, 0));
        engine.update();
        if (wasSleeping && !crate.isSleeping) wakeUps++;
        wasSleeping = crate.isSleeping;
      }

      expect(wakeUps, lessThanOrEqualTo(2));
      expect(crate.isSleeping, isTrue);
    });
  });

  group('settled piles are left alone', () {
    test('a pile of 30 boxes falls asleep and stays asleep for ten seconds', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add([
        Bodies.rectangle(300, 610, 640, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 300, 20, 640, BodyOptions(isStatic: true)),
        Bodies.rectangle(610, 300, 20, 640, BodyOptions(isStatic: true)),
      ]);
      final boxes = [
        for (int i = 0; i < 30; i++)
          Bodies.rectangle(60.0 + (i % 6) * 90 + (i ~/ 6) * 7, 100.0 + (i ~/ 6) * 60, 40, 40),
      ];
      engine.world.add(boxes);

      int settledAfter = 0;
      while (settledAfter < 1200 && !boxes.every((box) => box.isSleeping)) {
        engine.update();
        settledAfter++;
      }
      expect(boxes.every((box) => box.isSleeping), isTrue, reason: 'still awake after $settledAfter updates');

      int awake = 0;
      for (int i = 0; i < 600; i++) {
        engine.update();
        awake += boxes.where((box) => !box.isSleeping).length;
      }
      expect(awake, 0);
    });

    test('a ball pit of 80 circles falls asleep and stays asleep for ten seconds', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add([
        Bodies.rectangle(200, 610, 440, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 300, 20, 640, BodyOptions(isStatic: true)),
        Bodies.rectangle(410, 300, 20, 640, BodyOptions(isStatic: true)),
      ]);
      final balls = [
        for (int i = 0; i < 80; i++)
          Bodies.circle(30.0 + (i % 10) * 38 + (i ~/ 10).isOdd.toInt() * 9, 80.0 + (i ~/ 10) * 40, 16),
      ];
      engine.world.add(balls);

      int settledAfter = 0;
      while (settledAfter < 1800 && !balls.every((ball) => ball.isSleeping)) {
        engine.update();
        settledAfter++;
      }
      expect(balls.every((ball) => ball.isSleeping), isTrue, reason: 'still awake after $settledAfter updates');

      int awake = 0;
      for (int i = 0; i < 600; i++) {
        engine.update();
        awake += balls.where((ball) => !ball.isSleeping).length;
      }
      expect(awake, 0);
    });

    test('a box that will not sleep, lying on a sleeping pile, does not keep the pile awake', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add(Bodies.rectangle(300, 610, 640, 20, BodyOptions(isStatic: true)));
      final boxes = [for (int i = 0; i < 4; i++) Bodies.rectangle(300, 580.0 - i * 40, 40, 40)];
      final restless = Bodies.rectangle(300, 420, 40, 40, BodyOptions(sleepThreshold: 0));
      engine.world.add([...boxes, restless]);
      run(engine, 400);
      expect(boxes.every((box) => box.isSleeping), isTrue);
      expect(restless.isSleeping, isFalse);

      int awake = 0;
      for (int i = 0; i < 600; i++) {
        engine.update();
        awake += boxes.where((box) => !box.isSleeping).length;
      }
      expect(awake, 0);
    });

    test('a body set down gently on a sleeping one does not wake it', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 259.9, 40, 40);
      engine.world.add([floor, box]);
      run(engine, 200);
      expect(box.isSleeping, isTrue);

      engine.world.add(Bodies.rectangle(200, 219.5, 40, 40, BodyOptions(density: 0.01))); // ten times as heavy
      for (int i = 0; i < 300; i++) {
        engine.update();
        expect(box.isSleeping, isTrue, reason: 'update $i');
      }
    });
  });
}

extension on bool {
  int toInt() => this ? 1 : 0;
}
