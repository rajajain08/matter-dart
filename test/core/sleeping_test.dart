import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

/// A 40 x 40 box dropped 10 units onto a floor whose top face is at y = 280.
/// It lands after about 9 steps and rests at y = 260.05.
///
/// Sleep timing is deliberately not compared with Matter.js 0.17.1 step for
/// step: matter_dart reports a body's real velocity after each update (0 for
/// a resting body, where Matter.js 0.17 leaves the gravity increment in
/// `speed`), so bodies doze off a couple of steps earlier.
({Engine engine, Body floor, Body box}) _scene({bool enableSleeping = true, int? sleepThreshold}) {
  final engine = Engine.create(EngineOptions(enableSleeping: enableSleeping));
  final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
  final box = Bodies.rectangle(200, 250, 40, 40, BodyOptions(sleepThreshold: sleepThreshold));
  engine.world.add([floor, box]);
  return (engine: engine, floor: floor, box: box);
}

/// Steps [engine] until [body] is asleep and returns the number of steps taken.
int _stepsUntilAsleep(Engine engine, Body body, {int limit = 1000}) {
  for (int step = 1; step <= limit; step++) {
    engine.update();
    if (body.isSleeping) return step;
  }
  fail('the body did not fall asleep within $limit steps');
}

void main() {
  group('Sleeping.set', () {
    test('putting a moving body to sleep stops it dead and marks it asleep', () {
      final body = Bodies.rectangle(0, 0, 40, 40, BodyOptions(velocity: Vector(3, 4), angularVelocity: 0.2));
      body.positionImpulse
        ..x = 1
        ..y = 2;
      body.motion = 5;

      Sleeping.set(body, true);

      expect(body.isSleeping, isTrue);
      expect(body.sleepCounter, body.sleepThreshold);
      expect(body.positionPrev.x, body.position.x);
      expect(body.positionPrev.y, body.position.y);
      expect(body.anglePrev, body.angle);
      expect(body.speed, 0);
      expect(body.angularSpeed, 0);
      expect(body.motion, 0);
      expect(body.positionImpulse.x, 0);
      expect(body.positionImpulse.y, 0);
    });

    test('waking a body clears the flag and restarts its sleep counter', () {
      final body = Bodies.rectangle(0, 0, 40, 40);
      Sleeping.set(body, true);

      Sleeping.set(body, false);

      expect(body.isSleeping, isFalse);
      expect(body.sleepCounter, 0);
    });

    test('BodyOptions(isSleeping: true) creates a body that is already asleep', () {
      final body = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isSleeping: true));
      expect(body.isSleeping, isTrue);
      expect(body.sleepThreshold, 60);
    });
  });

  group('falling asleep', () {
    test('a box that comes to rest falls asleep about sleepThreshold steps after landing', () {
      final scene = _scene();
      int? landed;
      int step = 0;
      scene.engine.onBeforeUpdate(() => step++);
      scene.engine.onCollisionStart((pairs) => landed ??= step);

      final int steps = _stepsUntilAsleep(scene.engine, scene.box);

      expect(landed, inInclusiveRange(5, 15));
      expect(scene.box.sleepThreshold, 60);
      // The counter only runs while the body is calm, so: landing + 60 steps, give or take a few.
      expect(steps - landed!, inInclusiveRange(55, 70));
      expect(scene.box.position.y, closeTo(260.05, 0.01));
    });

    test('a sleeping box does not move at all, and reports no velocity', () {
      final scene = _scene();
      _stepsUntilAsleep(scene.engine, scene.box);
      final Vector position = scene.box.position.clone();
      final double angle = scene.box.angle;
      final vertices = [for (final v in scene.box.vertices) v.clone()];

      for (int step = 0; step < 300; step++) {
        scene.engine.update();
        expect(scene.box.isSleeping, isTrue, reason: 'step $step');
        expect(scene.box.position.x, position.x, reason: 'step $step');
        expect(scene.box.position.y, position.y, reason: 'step $step');
      }

      expect(scene.box.angle, angle);
      expect(scene.box.speed, 0);
      expect(scene.box.angularSpeed, 0);
      for (int i = 0; i < vertices.length; i++) {
        expect(scene.box.vertices[i].x, vertices[i].x);
        expect(scene.box.vertices[i].y, vertices[i].y);
      }
    });

    test('a body in free fall never falls asleep', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final box = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add(box);

      for (int step = 0; step < 300; step++) {
        engine.update();
        expect(box.isSleeping, isFalse, reason: 'step $step');
      }
      expect(box.position.y, greaterThan(1000));
    });

    test('a body floating motionless in zero gravity falls asleep after sleepThreshold steps', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add(box);

      expect(_stepsUntilAsleep(engine, box), 60);
    });

    test('with sleeping disabled nothing ever sleeps', () {
      final scene = _scene(enableSleeping: false);

      for (int step = 0; step < 600; step++) {
        scene.engine.update();
        expect(scene.box.isSleeping, isFalse, reason: 'step $step');
      }
      expect(scene.box.sleepCounter, 0);
      expect(scene.box.position.y, closeTo(260.05, 0.01));
    });

    test('a body with sleepThreshold 0 never sleeps even when sleeping is enabled', () {
      final scene = _scene(sleepThreshold: 0);

      for (int step = 0; step < 600; step++) {
        scene.engine.update();
        expect(scene.box.isSleeping, isFalse, reason: 'step $step');
      }
    });

    test('a smaller sleepThreshold falls asleep sooner', () {
      final quick = _scene(sleepThreshold: 10);
      final normal = _scene();

      final int quickSteps = _stepsUntilAsleep(quick.engine, quick.box);
      final int normalSteps = _stepsUntilAsleep(normal.engine, normal.box);

      // Landing takes about 9 steps; then 10 calm steps instead of 60.
      expect(quickSteps, inInclusiveRange(15, 30));
      expect(normalSteps - quickSteps, inInclusiveRange(45, 55));
    });

    test('enableSleeping can be switched on while the engine is running', () {
      final scene = _scene(enableSleeping: false);
      _step(scene.engine, 300);
      expect(scene.box.isSleeping, isFalse);

      scene.engine.enableSleeping = true;
      final int steps = _stepsUntilAsleep(scene.engine, scene.box);

      expect(steps, inInclusiveRange(55, 70));
    });

    test('static bodies are never put to sleep', () {
      final scene = _scene();
      _step(scene.engine, 300);
      expect(scene.floor.isSleeping, isFalse);
    });

    test('a pile of 30 balls all fall asleep once it has settled, and no pair is left for the solver', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final walls = [
        Bodies.rectangle(200, 410, 400, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 200, 20, 440, BodyOptions(isStatic: true)),
        Bodies.rectangle(410, 200, 20, 440, BodyOptions(isStatic: true)),
      ];
      final balls = [
        for (int i = 0; i < 30; i++) Bodies.circle(60.0 + (i % 6) * 55 + (i ~/ 6) * 7, 40.0 + (i ~/ 6) * 45, 14),
      ];
      engine.world.add([...walls, ...balls]);

      _step(engine, 100);
      final int activeWhileSettling = engine.pairs.list.where((pair) => pair.isActive).length;
      expect(activeWhileSettling, greaterThan(40), reason: 'test setup: the pile is in full contact');
      expect(balls.where((ball) => ball.isSleeping), isEmpty);

      _step(engine, 400);
      final int asleep = balls.where((ball) => ball.isSleeping).length;
      final int activeAfter = engine.pairs.list.where((pair) => pair.isActive).length;
      expect(asleep, greaterThanOrEqualTo(27), reason: 'at least 90% of the pile should be asleep');
      expect(activeAfter, lessThan(activeWhileSettling ~/ 5), reason: 'sleeping pairs are skipped by the solver');

      // The pile is frozen: nothing moves over the next two seconds, and nothing has leaked out of the box.
      final before = [for (final ball in balls) ball.position.clone()];
      _step(engine, 120);
      for (int i = 0; i < balls.length; i++) {
        if (!balls[i].isSleeping) continue;
        expect(balls[i].position.x, before[i].x, reason: 'ball $i');
        expect(balls[i].position.y, before[i].y, reason: 'ball $i');
      }
      for (final ball in balls) {
        expect(ball.position.x, inInclusiveRange(13, 387));
        expect(ball.position.y, lessThan(387));
      }
    });
  });

  group('waking up', () {
    test('a fast body landing on a sleeping one wakes it at once; later both fall asleep again', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.isSleeping, isTrue);

      final dropper = Bodies.rectangle(200, 100, 40, 40);
      scene.engine.world.add(dropper);
      int step = 200;
      int? contact, woke, sleptAgain;
      scene.engine.onBeforeUpdate(() => step++);
      scene.engine.onCollisionStart((pairs) {
        if (pairs.any((pair) => pair.involves(dropper))) contact ??= step;
      });

      while (step < 600) {
        scene.engine.update();
        if (woke == null && !scene.box.isSleeping) woke = step;
        if (woke != null && sleptAgain == null && scene.box.isSleeping) sleptAgain = step;
      }

      // The dropper needs about 30 steps to fall the 100 units onto the box.
      expect(contact, inInclusiveRange(225, 235));
      expect(woke, isNotNull, reason: 'the impact must wake the sleeping box');
      expect(woke! - contact!, inInclusiveRange(0, 2));
      expect(sleptAgain, isNotNull);
      expect(sleptAgain! - woke, inInclusiveRange(55, 80));
      expect(dropper.isSleeping, isTrue);
      // They end up stacked on the floor.
      expect(scene.box.position.y, closeTo(260.1, 0.1));
      expect(dropper.position.y, closeTo(220.2, 0.2));
    });

    test('a body set down gently on a sleeping one does not wake it, and goes to sleep itself', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 300, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 259.9, 40, 40);
      engine.world.add([floor, box]);
      _step(engine, 200);
      expect(box.isSleeping, isTrue);

      final gentle = Bodies.rectangle(200, 219.5, 40, 40); // 0.4 above the sleeping box
      engine.world.add(gentle);
      for (int step = 0; step < 300; step++) {
        engine.update();
        expect(box.isSleeping, isTrue, reason: 'step $step');
      }

      expect(gentle.isSleeping, isTrue);
      expect(gentle.position.y, closeTo(220.1, 0.1), reason: 'resting on top of the sleeping box');
    });

    test('applyForce wakes a sleeping body on the next update and the force takes effect', () {
      final scene = _scene(sleepThreshold: 10);
      scene.engine.world.remove(scene.box);
      final box = Bodies.rectangle(300, 250, 40, 40, BodyOptions(sleepThreshold: 10));
      scene.engine.world.add(box);
      _step(scene.engine, 300);
      expect(box.isSleeping, isTrue);

      box.applyForce(box.position, Vector(0.02, 0));
      scene.engine.update();

      // F / m * delta^2 = 0.02 / 1.6 * 277.8 = 3.47 units in that first update (as in Matter.js 0.17.1).
      expect(box.isSleeping, isFalse);
      expect(box.position.x, closeTo(303.47222222222223, 1e-6));
      expect(box.velocity.x, inInclusiveRange(3, 3.5), reason: 'floor friction has taken a little off already');
    });

    test('a force too small to notice still wakes the body (any non-zero force does)', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.isSleeping, isTrue);

      scene.box.applyForce(scene.box.position, Vector(1e-9, 0));
      scene.engine.update();

      expect(scene.box.isSleeping, isFalse);
    });

    test('Sleeping.set(body, false) wakes a body, which stays on the floor and later sleeps again', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.isSleeping, isTrue);
      final double restingY = scene.box.position.y;

      Sleeping.set(scene.box, false);
      expect(scene.box.isSleeping, isFalse);

      int? sleptAgain;
      for (int step = 1; step <= 300; step++) {
        scene.engine.update();
        expect(scene.box.position.y, closeTo(restingY, 0.3), reason: 'step $step: it must not sink through the floor');
        if (sleptAgain == null && scene.box.isSleeping) sleptAgain = step;
      }

      expect(sleptAgain, isNotNull);
      expect(sleptAgain, inInclusiveRange(55, 80));
      expect(scene.box.position.y, closeTo(restingY, 0.01));
    });

    test('a constraint that pulls on a sleeping body wakes it, and the body then follows the pull', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.isSleeping, isTrue);
      final Vector start = scene.box.position.clone();

      // A spring to a point up and to the right, much shorter than the current distance of 189.
      final spring = Constraint(pointA: Vector(300, 100), bodyB: scene.box, length: 100, stiffness: 0.05);
      scene.engine.world.add(spring);
      scene.engine.update();

      expect(scene.box.isSleeping, isFalse);
      expect(scene.box.position.x, greaterThan(start.x + 5), reason: 'pulled to the right...');
      expect(scene.box.position.y, lessThan(start.y - 5), reason: '...and up off the floor');

      for (int step = 0; step < 300; step++) {
        scene.engine.update();
        expect(
          scene.box.isSleeping && spring.currentLength > 130,
          isFalse,
          reason: 'step $step: it must not doze off while the spring is still stretched',
        );
      }
      // It ends up swinging from the spring, stretched a little past its rest length by gravity,
      // well clear of the floor it was sleeping on.
      expect(spring.currentLength, inInclusiveRange(100, 110));
      expect(scene.box.position.y, inExclusiveRange(100, start.y - 40));
    });

    test('a slack constraint (already at its rest length) lets the body sleep on', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.isSleeping, isTrue);

      scene.engine.world.add(Constraint(pointA: Vector(300, 100), bodyB: scene.box, stiffness: 0.05));
      _step(scene.engine, 60);

      expect(scene.box.isSleeping, isTrue);
    });

    test('a body created asleep hangs in mid-air until it is woken', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(isSleeping: true));
      engine.world.add(box);

      _step(engine, 100);
      expect(box.position.y, 0);
      expect(box.isSleeping, isTrue);

      Sleeping.set(box, false);
      _step(engine, 30);
      expect(box.position.y, greaterThan(50));
    });

    test('the contact with the floor is taken up again after waking, without a second collisionStart', () {
      // (Matter.js 0.17.1 ends the contact when the box dozes off and starts a new one when it wakes; this used to.)
      final scene = _scene();
      int starts = 0, ends = 0;
      scene.engine
        ..onCollisionStart((pairs) => starts += pairs.length)
        ..onCollisionEnd((pairs) => ends += pairs.length);
      _step(scene.engine, 200);
      expect(starts, 1);
      expect(ends, 0);

      Sleeping.set(scene.box, false);
      _step(scene.engine, 5);

      expect(starts, 1);
      expect(ends, 0);
      expect(scene.engine.pairs.list.where((pair) => pair.isActive), hasLength(1));
    });

    test('a sleeping body wakes up and falls when the body it was resting on is removed', () {
      // Matter.js 0.17.1 leaves the sleeping box hovering at y = 270.05 here.
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true)); // top at y = 380
      final platform = Bodies.rectangle(200, 300, 100, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 260, 40, 40);
      engine.world.add([floor, platform, box]);
      _step(engine, 200);
      expect(box.isSleeping, isTrue);

      engine.world.remove(platform);
      _step(engine, 200);

      expect(box.position.y, closeTo(360.05, 0.1), reason: 'the box should have dropped onto the floor');
    });

    test('a sleeping stack wakes up when the box at the bottom is removed', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true)); // top at y = 380
      final bottom = Bodies.rectangle(200, 360, 40, 40);
      final middle = Bodies.rectangle(200, 320, 40, 40);
      final top = Bodies.rectangle(200, 280, 40, 40);
      engine.world.add([floor, bottom, middle, top]);
      _step(engine, 300);
      expect([bottom, middle, top].every((body) => body.isSleeping), isTrue, reason: 'test setup: all asleep');

      engine.world.remove(bottom);
      _step(engine, 300);

      expect(middle.position.y, closeTo(360, 0.5), reason: 'the middle box is now on the floor');
      expect(top.position.y, closeTo(320, 1), reason: 'and the top box has followed it down');
    });

    test('removing something far away does not wake a sleeping body', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(100, 360, 40, 40);
      final unrelated = Bodies.rectangle(900, 900, 40, 40, BodyOptions(isStatic: true));
      engine.world.add([floor, box, unrelated]);
      _step(engine, 200);
      expect(box.isSleeping, isTrue);
      final Vector position = box.position.clone();

      engine.world.remove(unrelated);
      _step(engine, 30);

      expect(box.position.x, position.x);
      expect(box.position.y, closeTo(position.y, 0.2), reason: 'it stays on the floor');
    });
  });
}
