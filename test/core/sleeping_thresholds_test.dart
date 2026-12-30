// When a body counts as calm enough to fall asleep: `Sleeping.motionSleepThreshold`, `Sleeping.motionWakeThreshold`,
// and the rule that a body which is still gaining speed is not settling.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  tearDown(() {
    Sleeping.motionSleepThreshold = 0.08;
    Sleeping.motionWakeThreshold = 0.18;
  });

  test('the defaults are those of Matter.js', () {
    expect(Sleeping.motionSleepThreshold, 0.08);
    expect(Sleeping.motionWakeThreshold, 0.18);
    expect(Bodies.rectangle(0, 0, 10, 10).sleepThreshold, 60);
  });

  group('a body that is tipping over', () {
    /// A plank 20 wide and 200 high stands on end, leaning [lean] radians. Its balance point is at 0.0997.
    ({Body plank, int? sleptAt, double sleptAngle}) plank(double lean) {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(400, 610, 1600, 20, BodyOptions(isStatic: true, friction: 1));
      final plank = Bodies.rectangle(400, 500, 20, 200, BodyOptions(angle: lean, friction: 0.8));
      plank.setPosition(Vector(400, 600 - (plank.bounds.max.y - plank.position.y)));
      engine.world.add([floor, plank]);
      int? sleptAt;
      double sleptAngle = 0;
      for (int i = 0; i < 900; i++) {
        engine.update();
        if (plank.isSleeping && sleptAt == null) {
          sleptAt = i;
          sleptAngle = plank.angle;
        }
      }
      return (plank: plank, sleptAt: sleptAt, sleptAngle: sleptAngle);
    }

    for (final double lean in [0.102, 0.105, 0.11, 0.12, 0.15]) {
      test('leaning $lean radians, past its balance point, falls flat before it sleeps', () {
        // Matter.js 0.17.1 has no such rule. Before, the plank dozed off after 59 updates, while it was still
        // slower than the sleep threshold, and hung there at an angle of 0.11 to 0.17.
        final result = plank(lean);
        expect(result.sleptAt, isNotNull);
        expect(result.sleptAngle, closeTo(math.pi / 2, 0.02));
        expect(result.plank.angle, closeTo(math.pi / 2, 0.02));
      });
    }

    test('leaning less than its balance point, it settles upright and sleeps', () {
      final result = plank(0.05);
      expect(result.sleptAt, isNotNull);
      expect(result.plank.angle.abs(), lessThan(0.06));
      expect(result.plank.isSleeping, isTrue);
    });
  });

  group('bodies that move steadily or slow down still fall asleep', () {
    test('a box creeping down a slope dozes off after about a second and stays where it is', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final slope = Bodies.rectangle(300, 400, 600, 20, BodyOptions(isStatic: true, angle: 0.35));
      final box = Bodies.rectangle(300, 360, 40, 40, BodyOptions(angle: 0.35, friction: 1, frictionStatic: 10));
      engine.world.add([slope, box]);

      int asleepAfter = 0;
      while (!box.isSleeping && asleepAfter < 600) {
        engine.update();
        asleepAfter++;
      }
      expect(asleepAfter, lessThan(200));

      final Vector place = box.position.clone();
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(Vector.distance(place, box.position), 0);
    });

    test('a ball that rolls to a stop sleeps', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(2000, 310, 6000, 20, BodyOptions(isStatic: true));
      final ball = Bodies.circle(100, 290, 10);
      engine.world.add([floor, ball]);
      ball.setVelocity(Vector(3, 0));
      for (int i = 0; i < 1500 && !ball.isSleeping; i++) {
        engine.update();
      }
      expect(ball.isSleeping, isTrue);
    });
  });

  group('the thresholds can be set', () {
    /// A box sliding along at a steady [speed] on a frictionless floor: does it fall asleep within two seconds?
    bool sleepsAt(double speed) {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(2000, 310, 8000, 20, BodyOptions(isStatic: true, friction: 0));
      final box = Bodies.rectangle(100, 280, 40, 40, BodyOptions(friction: 0, frictionAir: 0));
      engine.world.add([floor, box]);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      box.setVelocity(Vector(speed, 0));
      for (int i = 0; i < 120; i++) {
        engine.update();
      }
      return box.isSleeping;
    }

    test('by default a body slower than about 0.28 units per step counts as calm', () {
      expect(sleepsAt(0.2), isTrue);
      expect(sleepsAt(0.4), isFalse);
    });

    test('a lower motionSleepThreshold keeps slow movers awake', () {
      Sleeping.motionSleepThreshold = 0.005; // calm below 0.07 units per step
      expect(sleepsAt(0.2), isFalse);
      expect(sleepsAt(0.05), isTrue);
    });

    test('a lower motionWakeThreshold lets a light touch wake a sleeper', () {
      bool wokenBy(double speed) {
        final engine = Engine.create(EngineOptions(enableSleeping: true));
        final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true, friction: 0));
        final sleeper = Bodies.rectangle(300, 280, 40, 40);
        engine.world.add([floor, sleeper]);
        for (int i = 0; i < 200; i++) {
          engine.update();
        }
        expect(sleeper.isSleeping, isTrue);
        final toucher = Bodies.rectangle(250, 280, 40, 40, BodyOptions(friction: 0, frictionAir: 0, density: 0.00001));
        engine.world.add(toucher);
        toucher.setVelocity(Vector(speed, 0));
        // Until it has touched and stopped: before a steady push could count.
        for (int i = 0; i < 4 + (9 / speed).ceil(); i++) {
          engine.update();
          if (!sleeper.isSleeping) return true;
        }
        return false;
      }

      expect(wokenBy(0.3), isFalse, reason: 'slower than the default wake threshold of 0.42 per step');
      Sleeping.motionWakeThreshold = 0.05;
      Sleeping.motionSleepThreshold = 0.02;
      expect(wokenBy(0.3), isTrue);
    });
  });
}
