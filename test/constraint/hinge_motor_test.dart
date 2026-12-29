import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The square of the length of a 1/60 s step in milliseconds: a torque `t` on a body of inertia `i` adds
/// `t / i * _stepSquared` radians per step to its angular velocity in each step.
const double _stepSquared = (1000 / 60) * (1000 / 60);

/// A car on two driven wheels, on a floor if [onFloor].
({Engine engine, Body chassis, List<Body> wheels, List<Constraint> axles}) _car({
  required bool onFloor,
  required double motorSpeed,
  double? maxMotorTorque,
}) {
  final engine = Engine();
  final chassis = Bodies.rectangle(300, 300, 140, 20);
  chassis.collisionFilter.group = -1;
  final wheels = <Body>[];
  final axles = <Constraint>[];
  for (final double x in [250, 350]) {
    final wheel = Bodies.circle(x, 320, 20, BodyOptions(friction: 0.9));
    wheel.collisionFilter.group = -1;
    wheels.add(wheel);
    axles.add(
      Constraint.hinge(
        bodyA: chassis,
        bodyB: wheel,
        anchor: Vector(x, 320),
        motorSpeed: motorSpeed,
        maxMotorTorque: maxMotorTorque,
      ),
    );
  }
  engine.world.add([chassis, ...wheels, ...axles]);
  if (onFloor) {
    engine.world.add(Bodies.rectangle(5000, 360, 12000, 40, BodyOptions(isStatic: true, friction: 0.9)));
  } else {
    engine.gravity.scale = 0;
  }
  return (engine: engine, chassis: chassis, wheels: wheels, axles: axles);
}

void main() {
  group('a motor', () {
    test('is off by default and set through the constructors', () {
      final wheel = Bodies.circle(300, 300, 30);
      final plain = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300));
      expect(plain.motorSpeed, isNull);
      expect(plain.maxMotorTorque, isNull);

      final driven = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.2, maxMotorTorque: 5);
      expect(driven.motorSpeed, 0.2);
      expect(driven.maxMotorTorque, 5);

      final byHand = Constraint(pointA: Vector(300, 300), bodyB: wheel, length: 0, motorSpeed: -0.1);
      expect(byHand.motorSpeed, -0.1);
    });

    test('without a torque limit turns a wheel on a fixed axle at the set speed from the first step', () {
      final engine = Engine();
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.2);
      engine.world.add([wheel, axle]);

      engine.update();
      expect(wheel.angularVelocity, closeTo(0.2, 1e-12));
      for (int i = 0; i < 100; i++) {
        engine.update();
      }
      expect(wheel.angularVelocity, closeTo(0.2, 1e-12));
      expect(wheel.angle, closeTo(0.2 * 101, 1e-9), reason: 'it turns by that much in every step, the first included');
      expect(axle.jointAngle, closeTo(wheel.angle, 1e-12));
      expect(wheel.position.x, closeTo(300, 1e-9));
      expect(wheel.position.y, closeTo(300, 0.2), reason: 'hanging on its axle');
    });

    test('with a torque limit spins the wheel up at the rate the torque gives, then holds the speed', () {
      final engine = Engine();
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      // A sixtieth of the speed per step: a second to get there.
      final double torque = wheel.inertia * 0.3 / 60 / _stepSquared;
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.3, maxMotorTorque: torque);
      engine.world.add([wheel, axle]);

      for (int step = 1; step <= 60; step++) {
        engine.update();
        expect(wheel.angularVelocity, closeTo(0.3 * step / 60, 1e-9), reason: 'step $step');
      }
      for (int i = 0; i < 60; i++) {
        engine.update();
        expect(wheel.angularVelocity, closeTo(0.3, 1e-9));
      }

      // And down again, and into reverse, at the same rate.
      axle.motorSpeed = -0.3;
      for (int step = 1; step <= 120; step++) {
        engine.update();
        expect(wheel.angularVelocity, closeTo(0.3 - 0.3 * step / 60, 1e-9), reason: 'step $step');
      }
      engine.update();
      expect(wheel.angularVelocity, closeTo(-0.3, 1e-9));
    });

    test('the same torque limit holds however many constraint iterations the engine runs', () {
      double speedAfterHalfASecond(int iterations) {
        final engine = Engine(constraintIterations: iterations);
        final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
        final double torque = wheel.inertia * 0.3 / 60 / _stepSquared;
        engine.world.add([
          wheel,
          Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.3, maxMotorTorque: torque),
        ]);
        for (int i = 0; i < 30; i++) {
          engine.update();
        }
        return wheel.angularVelocity;
      }

      expect(speedAfterHalfASecond(1), closeTo(0.15, 1e-9));
      expect(speedAfterHalfASecond(2), closeTo(0.15, 1e-9));
      expect(speedAfterHalfASecond(8), closeTo(0.15, 1e-9));
    });

    test('with one body on the first end drives that body', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      final axle = Constraint(bodyA: wheel, pointB: Vector(300, 300), length: 0, motorSpeed: 0.1);
      engine.world.add([wheel, axle]);

      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(wheel.angularVelocity, closeTo(0.1, 1e-12));
    });

    test('set to null lets the wheel run free again', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.2);
      engine.world.add([wheel, axle]);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }

      axle.motorSpeed = null;
      wheel.setAngularVelocity(0.05);
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(wheel.angularVelocity, closeTo(0.05, 1e-9), reason: 'nothing drives it and nothing brakes it');
    });
  });

  group('a motor between two free bodies', () {
    test('turns them against each other and keeps their angular momentum', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final frame = Bodies.rectangle(300, 300, 100, 100, BodyOptions(frictionAir: 0));
      final rotor = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      frame.collisionFilter.group = -1;
      rotor.collisionFilter.group = -1;
      final joint = Constraint.hinge(
        bodyA: frame,
        bodyB: rotor,
        anchor: Vector(300, 300),
        motorSpeed: 0.1,
        maxMotorTorque: rotor.inertia * 0.01 / _stepSquared,
      );
      engine.world.add([frame, rotor, joint]);

      for (int i = 0; i < 100; i++) {
        engine.update();
        expect(
          frame.inertia * frame.angularVelocity + rotor.inertia * rotor.angularVelocity,
          closeTo(0, 1e-9),
          reason: 'step $i',
        );
      }
      expect(rotor.angularVelocity - frame.angularVelocity, closeTo(0.1, 1e-9));
      expect(rotor.angularVelocity, greaterThan(0.09), reason: 'the light rotor does most of the turning');
      expect(frame.angularVelocity, lessThan(0), reason: 'and the frame goes the other way');
    });

    test('an arm driven round on a box that stands on the floor stays in one piece', () {
      final engine = Engine();
      final box = Bodies.rectangle(300, 400, 120, 60, BodyOptions(density: 0.005));
      final arm = Bodies.rectangle(410, 300, 100, 12);
      box.collisionFilter.group = -1;
      arm.collisionFilter.group = -1;
      final floor = Bodies.rectangle(300, 450, 2000, 40, BodyOptions(isStatic: true));
      // The arm is on a post above the box, clear of the floor all the way round.
      final joint = Constraint.hinge(bodyA: box, bodyB: arm, anchor: Vector(360, 300), motorSpeed: -0.05);
      engine.world.add([box, arm, joint, floor]);

      for (int i = 0; i < 600; i++) {
        engine.update();
        expect(joint.currentLength, lessThan(1), reason: 'step $i');
        if (i > 30) {
          expect(arm.angularVelocity - box.angularVelocity, closeTo(-0.05, 0.01), reason: 'step $i');
        }
      }
      expect(joint.jointAngle, closeTo(-0.05 * 600, 0.5));
      expect(box.position.y, closeTo(400, 3), reason: 'the box is still on the floor');
    });
  });

  group('a car on two driven wheels', () {
    test('in the air the wheels turn one way and the chassis the other', () {
      final car = _car(onFloor: false, motorSpeed: 0.2);
      for (int i = 0; i < 30; i++) {
        car.engine.update();
      }

      for (final Body wheel in car.wheels) {
        expect(wheel.angularVelocity, greaterThan(0.15), reason: 'clockwise');
        expect(wheel.angularVelocity - car.chassis.angularVelocity, closeTo(0.2, 0.01), reason: 'relative speed');
      }
      expect(car.chassis.angularVelocity, lessThan(-0.001), reason: 'the reaction: anticlockwise');
      // Nothing outside the car pushed it: its centre of mass has not moved.
      final double mass = car.chassis.mass + car.wheels[0].mass + car.wheels[1].mass;
      final double centreX =
          (car.chassis.mass * car.chassis.position.x +
              car.wheels[0].mass * car.wheels[0].position.x +
              car.wheels[1].mass * car.wheels[1].position.x) /
          mass;
      expect(centreX, closeTo(300, 1e-6));
    });

    test('on the floor the wheels spin up and drive it along', () {
      final wheelInertia = Bodies.circle(0, 0, 20).inertia;
      final car = _car(onFloor: true, motorSpeed: 0.2, maxMotorTorque: wheelInertia * 0.05 / _stepSquared);
      final double startX = car.chassis.position.x;

      final speeds = <double>[];
      for (int i = 0; i < 300; i++) {
        car.engine.update();
        if (i % 60 == 59) speeds.add(car.chassis.velocity.x);
      }

      // Clockwise wheels on a floor below them roll to the right. Rolling without slipping at 0.2 radians a step
      // on wheels of radius 20 is 4 units a step.
      expect(speeds.first, greaterThan(0.5), reason: 'under way after a second');
      expect(speeds.last, closeTo(4, 0.4), reason: 'at the speed of the motors: $speeds');
      for (final Body wheel in car.wheels) {
        expect(wheel.angularVelocity, closeTo(0.2, 0.02));
      }
      expect(car.chassis.position.x - startX, greaterThan(600));
      expect(car.chassis.angle.abs(), lessThan(0.1), reason: 'the right way up');
      expect(car.chassis.position.y, closeTo(300, 3));
      for (final Constraint axle in car.axles) {
        expect(axle.currentLength, lessThan(1), reason: 'the wheels are still on');
      }
    });

    test('reversing the motors brings it back', () {
      final car = _car(onFloor: true, motorSpeed: 0.2);
      for (int i = 0; i < 120; i++) {
        car.engine.update();
      }
      final double furthest = car.chassis.position.x;
      expect(furthest, greaterThan(500));

      for (final Constraint axle in car.axles) {
        axle.motorSpeed = -0.2;
      }
      for (int i = 0; i < 240; i++) {
        car.engine.update();
      }
      expect(car.chassis.velocity.x, closeTo(-4, 0.4));
      expect(car.chassis.position.x, lessThan(furthest - 200));
    });
  });

  group('a motor with limited torque', () {
    // A bar hanging from a hinge at its top end, which the motor tries to swing up anticlockwise and over the top.
    // Level, its weight has a moment about the hinge of weight times the 50 units to its centre.
    ({Engine engine, Body bar, Constraint hinge, double moment}) crane(double strength) {
      final engine = Engine();
      final bar = Bodies.rectangle(300, 350, 12, 100);
      final double moment = bar.mass * engine.gravity.y * engine.gravity.scale * 50;
      final hinge = Constraint.hinge(
        bodyB: bar,
        anchor: Vector(300, 300),
        motorSpeed: -0.05,
        maxMotorTorque: moment * strength,
      );
      engine.world.add([bar, hinge]);
      return (engine: engine, bar: bar, hinge: hinge, moment: moment);
    }

    test('stalls against a load it cannot lift', () {
      final scene = crane(0.3);
      double highest = 0;
      for (int i = 0; i < 900; i++) {
        scene.engine.update();
        highest = math.min(highest, scene.hinge.jointAngle);
      }
      // A third of the moment holds the bar where the sine of its angle from straight down is a third (0.34
      // radians); it swings up to twice that at first and settles there.
      expect(highest, greaterThan(-0.8), reason: 'it never got near level (a quarter turn, 1.57)');
      expect(scene.hinge.jointAngle, closeTo(-math.asin(0.3), 0.05));
      expect(scene.bar.angularSpeed, lessThan(0.002), reason: 'stalled');
    });

    test('a strong one lifts the same load over the top and keeps turning', () {
      final scene = crane(3);
      for (int i = 0; i < 900; i++) {
        scene.engine.update();
        expect(scene.bar.angularVelocity, greaterThan(-0.05 - 1e-9), reason: 'step $i: never faster than set');
      }
      expect(scene.hinge.jointAngle, lessThan(-4 * math.pi), reason: 'round and round');
      expect(scene.bar.angularVelocity, closeTo(-0.05, 0.005));
    });

    test('stalls against a fixed block, pressing on it, and turns again when the block is taken away', () {
      final engine = Engine();
      // A paddle on an axle, turning clockwise: not a fifth of a radian round, its lower end meets the side of a
      // block that cannot move.
      final block = Bodies.rectangle(250, 370, 60, 60, BodyOptions(isStatic: true));
      final paddle = Bodies.rectangle(300, 300, 12, 160);
      final axle = Constraint.hinge(
        bodyB: paddle,
        anchor: Vector(300, 300),
        motorSpeed: 0.03,
        // Enough to get up to speed in 15 steps.
        maxMotorTorque: paddle.inertia * 0.002 / _stepSquared,
      );
      engine.world.add([block, paddle, axle]);

      double angleBefore = 0;
      for (int i = 0; i < 300; i++) {
        if (i == 200) angleBefore = axle.jointAngle;
        engine.update();
        expect(axle.jointAngle, lessThan(0.25), reason: 'step $i: it does not force its way through');
        expect(axle.currentLength, lessThan(1), reason: 'step $i: nor off its axle');
      }
      expect(axle.jointAngle, greaterThan(0.15), reason: 'up against the block');
      expect(axle.jointAngle, closeTo(angleBefore, 1e-3), reason: 'stalled: no further in the last 100 steps');
      // What is left of its speed is the push of one step, which the block takes back.
      expect(paddle.angularSpeed, lessThan(0.003));
      expect(engine.areTouching(paddle, block), isTrue);

      engine.world.remove(block);
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(paddle.angularVelocity, closeTo(0.03, 1e-3));
      expect(axle.jointAngle, greaterThan(2 * math.pi));
    });

    test('at speed 0 is a brake: it slows a spinning wheel at the rate of its torque and holds it still', () {
      final engine = Engine();
      engine.gravity.scale = 0;
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      // Takes a hundredth of a radian per step off the speed in each step.
      final brake = Constraint.hinge(
        bodyB: wheel,
        anchor: Vector(300, 300),
        motorSpeed: 0,
        maxMotorTorque: wheel.inertia * 0.01 / _stepSquared,
      );
      engine.world.add([wheel, brake]);
      wheel.setAngularVelocity(0.295);

      for (int step = 1; step <= 29; step++) {
        engine.update();
        expect(wheel.angularVelocity, closeTo(0.295 - 0.01 * step, 1e-9), reason: 'step $step');
      }
      for (int i = 0; i < 30; i++) {
        engine.update();
        expect(wheel.angularVelocity, 0, reason: 'stopped, not sent the other way');
      }

      // A push it can hold: half its torque.
      final double before = wheel.angle;
      for (int i = 0; i < 60; i++) {
        wheel.torque = wheel.inertia * 0.005 / _stepSquared;
        engine.update();
      }
      expect(wheel.angularVelocity, closeTo(0, 1e-9));
      expect(wheel.angle - before, closeTo(0, 1e-9), reason: 'it has not turned at all');

      // And one it cannot: twice its torque gets through with what is left over.
      for (int step = 1; step <= 20; step++) {
        wheel.torque = wheel.inertia * 0.02 / _stepSquared;
        engine.update();
        expect(wheel.angularVelocity, closeTo(0.01 * step, 1e-9), reason: 'step $step');
      }
    });
  });

  group('a motor runs at the same speed whatever the step', () {
    // The speed of the wheel after [seconds] of simulated time, in radians per 1/60 s.
    double speedAfter(double seconds, {int subSteps = 1, double timeScale = 1, double delta = 1000 / 60}) {
      final engine = Engine(subSteps: subSteps);
      engine.timing.timeScale = timeScale;
      final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
      // A second to get to 0.3 radians per step.
      final double torque = wheel.inertia * 0.3 / 60 / _stepSquared;
      engine.world.add([
        wheel,
        Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.3, maxMotorTorque: torque),
      ]);
      final int updates = (seconds * 1000 / (delta * timeScale)).round();
      for (int i = 0; i < updates; i++) {
        engine.update(delta);
      }
      return wheel.angularVelocity;
    }

    test('half way up after half a second, at full speed after two', () {
      expect(speedAfter(0.5), closeTo(0.15, 1e-9));
      expect(speedAfter(2), closeTo(0.3, 1e-9));
    });

    test('with 4 sub-steps', () {
      expect(speedAfter(0.5, subSteps: 4), closeTo(0.15, 1e-6));
      expect(speedAfter(2, subSteps: 4), closeTo(0.3, 1e-9));
    });

    test('at half the time scale', () {
      expect(speedAfter(0.5, timeScale: 0.5), closeTo(0.15, 1e-6));
      expect(speedAfter(2, timeScale: 0.5), closeTo(0.3, 1e-9));
    });

    test('at 120 updates a second', () {
      expect(speedAfter(0.5, delta: 1000 / 120), closeTo(0.15, 1e-6));
      expect(speedAfter(2, delta: 1000 / 120), closeTo(0.3, 1e-9));
    });

    test('the angle turned in two seconds is the same too', () {
      double turned({int subSteps = 1, double timeScale = 1}) {
        final engine = Engine(subSteps: subSteps);
        engine.timing.timeScale = timeScale;
        final wheel = Bodies.circle(300, 300, 30, BodyOptions(frictionAir: 0));
        engine.world.add([wheel, Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.3)]);
        for (int i = 0; i < (120 / timeScale).round(); i++) {
          engine.update();
        }
        return wheel.angle;
      }

      // 0.3 radians per 1/60 s for 120 of them.
      expect(turned(), closeTo(0.3 * 120, 1e-6));
      expect(turned(subSteps: 4), closeTo(0.3 * 120, 1e-6));
      expect(turned(timeScale: 0.5), closeTo(0.3 * 120, 1e-6));
    });
  });

  group('a motor on a hinge with stops', () {
    test('opens a door to its stop against gravity and holds it there, then shuts it again', () {
      final engine = Engine();
      // Level to the right of its hinge; the motor lifts it anticlockwise as far as 1.2 radians.
      final door = Bodies.rectangle(250, 300, 100, 12);
      final hinge = Constraint.hinge(
        bodyB: door,
        anchor: Vector(200, 300),
        minAngle: -1.2,
        maxAngle: 0,
        motorSpeed: -0.03,
      );
      engine.world.add([door, hinge]);

      for (int i = 0; i < 30; i++) {
        engine.update();
        expect(hinge.jointAngle, greaterThan(-1.2 - 1e-9));
      }
      expect(
        hinge.jointAngle,
        closeTo(-0.03 * 30, 1e-9),
        reason: 'on its way up at the speed of the motor, load or no load',
      );
      expect(hinge.currentLength, lessThan(0.05), reason: 'turned about its hinge');

      for (int i = 0; i < 120; i++) {
        engine.update();
        expect(hinge.jointAngle, greaterThan(-1.2 - 1e-9));
      }
      expect(hinge.jointAngle, closeTo(-1.2, 2e-3), reason: 'held open at the stop');
      expect(door.angularSpeed, lessThan(1e-3), reason: 'and still: the motor does not push into the stop');
      expect(hinge.currentLength, lessThan(0.05));

      hinge.motorSpeed = 0.03;
      for (int i = 0; i < 120; i++) {
        engine.update();
        expect(hinge.jointAngle, lessThan(1e-9));
      }
      expect(hinge.jointAngle, closeTo(0, 2e-3), reason: 'shut');
      expect(door.angularSpeed, lessThan(1e-3));
    });

    test('a weak motor at a stop lets the door fall away from it', () {
      final engine = Engine();
      final door = Bodies.rectangle(250, 300, 100, 12);
      final double moment = door.mass * engine.gravity.y * engine.gravity.scale * 50;
      final hinge = Constraint.hinge(
        bodyB: door,
        anchor: Vector(200, 300),
        minAngle: -1.2,
        maxAngle: 0.5,
        motorSpeed: -0.03,
        maxMotorTorque: moment * 0.2,
      );
      engine.world.add([door, hinge]);

      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(hinge.jointAngle, closeTo(0.5, 2e-3), reason: 'its weight wins: down against the lower stop');
    });
  });

  group('a motor and sleeping', () {
    test('a running motor keeps its wheel awake, a brake lets it sleep', () {
      final engine = Engine(enableSleeping: true);
      engine.gravity.scale = 0;
      final wheel = Bodies.circle(300, 300, 30);
      final axle = Constraint.hinge(bodyB: wheel, anchor: Vector(300, 300), motorSpeed: 0.001);
      engine.world.add([wheel, axle]);

      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(wheel.angle, greaterThan(0.25), reason: 'still turning, slow as it is');

      axle.motorSpeed = 0;
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(wheel.isSleeping, isTrue);
      expect(wheel.angularVelocity, 0);
    });
  });
}
