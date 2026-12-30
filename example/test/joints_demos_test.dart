import 'dart:math' as math;

import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/motors_demo.dart';
import 'package:example/demos/rope_demo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Constraint _constraint(DemoSession session, String label) {
  return session.world.allConstraints().firstWhere((constraint) => constraint.label == label);
}

void main() {
  for (final WorldLayout layout in WorldLayout.values) {
    final String where = layout.isWide ? 'wide' : 'phone';

    group('Slack Rope ($where layout)', () {
      test('swinging, the rope and the rod hold their balls at the same distance', () {
        final session = DemoSession(ropeDemo, layout: layout);
        addTearDown(session.dispose);
        final Constraint rope = _constraint(session, 'rope'), rod = _constraint(session, 'rod');
        final double length = rope.maxLength!;
        expect(rod.length, closeTo(length, 1e-9));

        for (int i = 0; i < 600; i++) {
          session.step();
          expect(rope.currentLength, lessThan(length + 1.5), reason: 'step $i: the rope stretched');
          expect(rod.currentLength, closeTo(length, 1.5), reason: 'step $i: the rod changed length');
        }
      });

      test('lifted above its hook, the ball on the rope falls free and the ball on the rod does not', () {
        final session = DemoSession(ropeDemo, layout: layout);
        addTearDown(session.dispose);
        final Constraint rope = _constraint(session, 'rope'), rod = _constraint(session, 'rod');

        for (final Constraint held in [rope, rod]) {
          final Body ball = held.bodyB!;
          final Vector hook = held.pointA;
          ball.setPosition(Vector(hook.x + 10, hook.y - 20));
          ball.setVelocity(Vector(0, 0));
        }
        // A second later the rope has let its ball drop straight down past the hook (a free fall of half a second
        // covers its length), while the rod has pushed its ball out to arm's length at once.
        final double ropeX = rope.bodyB!.position.x;
        session.step();
        expect(rope.isSlack, isTrue);
        expect(rod.isSlack, isFalse, reason: 'a plain constraint has no range to be slack in');
        expect(rod.currentLength, greaterThan(rod.length * 0.5), reason: 'the rod pushes');
        expect(rope.currentLength, lessThan(40), reason: 'the rope does not');
        for (int i = 0; i < 20; i++) {
          session.step();
        }
        expect(rope.isSlack, isTrue);
        expect(rope.bodyB!.position.x, closeTo(ropeX, 1), reason: 'nothing pulled it sideways on the way down');
        expect(rope.bodyB!.position.y, greaterThan(rope.pointA.y), reason: 'it fell past the hook');

        for (int i = 0; i < 240; i++) {
          session.step();
          expect(rope.currentLength, lessThan(rope.maxLength! + 4), reason: 'step $i: caught at the end of the rope');
        }
      });

      test('the balloons rise until their strings are taut, and the crates start on a slack tether', () {
        final session = DemoSession(ropeDemo, layout: layout);
        addTearDown(session.dispose);
        final List<Constraint> strings = [
          for (final constraint in session.world.allConstraints())
            if (constraint.label == 'string') constraint,
        ];
        expect(strings, hasLength(layout.isWide ? 4 : 2));
        expect(strings.every((string) => string.isSlack), isTrue, reason: 'they start low');

        for (int i = 0; i < 400; i++) {
          session.step();
        }
        for (final Constraint string in strings) {
          expect(string.isSlack, isFalse);
          expect(string.bodyB!.position.y, lessThan(string.bodyA!.position.y - string.maxLength! * 0.9));
          expect(string.bodyA!.position.y, greaterThan(layout.innerBottom - 20), reason: 'the weight stays down');
        }
        expect(_constraint(session, 'tether').isSlack, isTrue);
      });
    });

    group('Motors & Limits ($where layout)', () {
      test('the windmill runs at its speed, and a crate on a rising blade slows it down for a while', () {
        final session = DemoSession(motorsDemo, layout: layout);
        addTearDown(session.dispose);
        final Body rotor = session.body('mill')!;
        final Constraint mill = _constraint(session, 'mill');

        // Steps until the rotor is turning at the speed of its motor, or -1 if it is not within [limit] steps.
        int stepsToSpeed(int limit) {
          for (int i = 0; i < limit; i++) {
            session.step();
            if ((rotor.angularVelocity - mill.motorSpeed!).abs() < 0.002) return i;
          }
          return -1;
        }

        // The torque limit lets the bare rotor gain a third of a thousandth of a radian per step, each step.
        expect(stepsToSpeed(300), greaterThan(30), reason: 'it spins up; it does not start at speed');

        // Wait for a blade to be level, then put a crate near the end of the one that is on its way up (the left).
        while (rotor.angle % (math.pi / 2) > 0.04) {
          session.step();
        }
        session.tap(Vector(rotor.position.x - (layout.isWide ? 80 : 64), rotor.position.y - 24));
        double slowest = double.infinity;
        for (int i = 0; i < 120; i++) {
          session.step();
          slowest = math.min(slowest, rotor.angularVelocity);
        }
        // Below seven tenths of its speed the scene's read-out says that the motor is under load.
        expect(slowest, lessThan(mill.motorSpeed! * 0.7), reason: 'the motor has a torque limit');
        expect(slowest, greaterThan(-mill.motorSpeed!), reason: 'and is not simply thrown backwards');

        expect(stepsToSpeed(600), isNot(-1), reason: 'back at speed once the crate is off');
        expect(Vector.distance(rotor.position, mill.pointA), lessThan(3), reason: 'the hub stays on its hinge');
      });

      test('the seesaw never tips past its stops, and a crate on one end takes it to a stop', () {
        final session = DemoSession(motorsDemo, layout: layout);
        addTearDown(session.dispose);
        final Constraint seesaw = _constraint(session, 'seesaw');
        final Body plank = seesaw.bodyB!;
        final double limit = seesaw.maxAngle!;
        expect(seesaw.minAngle, -limit);

        session.tap(Vector(plank.position.x + plank.bounds.width * 0.4, plank.position.y - 60));
        bool reached = false;
        for (int i = 0; i < 900; i++) {
          session.step();
          expect(seesaw.jointAngle.abs(), lessThan(limit + 0.02), reason: 'step $i');
          if (seesaw.jointAngle > limit - 0.01) reached = true;
        }
        expect(reached, isTrue, reason: 'the crate tipped it clockwise to its stop');
      });

      test('the buggy is driven by the motors in its axles, to one wall and back', () {
        final session = DemoSession(motorsDemo, layout: layout);
        addTearDown(session.dispose);
        final Composite buggy = session.world.allComposites().firstWhere((composite) => composite.label == 'Car');
        final Body chassis = buggy.bodies[0];
        expect(buggy.constraints.every((axle) => axle.motorSpeed != null && axle.maxMotorTorque != null), isTrue);

        final double start = chassis.position.x;
        double furthest = start;
        bool cameBack = false;
        for (int i = 0; i < 1500 && !cameBack; i++) {
          session.step();
          furthest = math.max(furthest, chassis.position.x);
          if (furthest > layout.innerRight - 110 && chassis.position.x < furthest - 100) cameBack = true;
        }
        expect(furthest, greaterThan(layout.innerRight - 110), reason: 'it reached the right-hand wall');
        expect(cameBack, isTrue, reason: 'and turned round there');
      });
    });
  }
}
