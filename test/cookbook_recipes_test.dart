import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The recipes in doc/cookbook.md, exercised for real. If one of these fails,
/// the cookbook is telling people something that does not work.
void main() {
  void step(Engine engine, int steps) {
    for (int i = 0; i < steps; i++) {
      engine.update();
    }
  }

  group('world setup', () {
    test('an enclosure of walls keeps bouncing bodies inside', () {
      final engine = Engine.create();
      final balls = [
        for (int i = 0; i < 12; i++)
          Bodies.circle(60.0 + i * 25, 100.0 + (i % 3) * 60, 10, BodyOptions(restitution: 0.9)),
      ];
      for (int i = 0; i < balls.length; i++) {
        balls[i].setVelocity(Vector(i.isEven ? 12 : -12, -8));
      }
      engine.world.add([Composites.walls(400, 600), ...balls]);
      step(engine, 600);

      for (final ball in balls) {
        expect(ball.position.x, inInclusiveRange(0, 400));
        expect(ball.position.y, inInclusiveRange(0, 600));
      }
    });

    test('a bucket is open at the top and its walls take the options given', () {
      final bucket = Composites.walls(400, 600, top: false, options: BodyOptions(restitution: 0.8));

      expect(bucket.bodies.map((wall) => wall.label), ['Wall Bottom', 'Wall Left', 'Wall Right']);
      expect(bucket.bodies.every((wall) => wall.isStatic && wall.restitution == 0.8), isTrue);
    });

    testWidgets('a world the size of the widget: the walls move with it and nothing is left outside', (tester) async {
      final engine = Engine.create();
      final walls = Composites.walls(400, 600);
      final balls = [for (int i = 0; i < 10; i++) Bodies.circle(30.0 + i * 38, 560, 12)];
      engine.world.add([walls, ...balls]);

      Widget app(Size size) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  Composites.resizeWalls(walls, constraints.maxWidth, constraints.maxHeight);
                  return PhysicsView(
                    engine: engine,
                    worldWidth: constraints.maxWidth,
                    worldHeight: constraints.maxHeight,
                  );
                },
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(app(const Size(400, 600)));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }

      // The window is made smaller: the row of balls along the floor no longer fits side by side.
      await tester.pumpWidget(app(const Size(240, 360)));
      for (int i = 0; i < 120; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }

      expect(walls.bodies, hasLength(4), reason: 'the same four bodies, moved');
      for (final ball in balls) {
        expect(ball.position.x, inInclusiveRange(0, 240));
        expect(ball.position.y, inInclusiveRange(0, 360));
      }
    });

    test('a top-down world has no gravity and air friction stops bodies', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final puck = Bodies.circle(200, 300, 20, BodyOptions(frictionAir: 0.05, restitution: 0.9));
      engine.world.add(puck);
      puck.setVelocity(Vector(6, 0));
      step(engine, 300);

      expect(puck.position.y, closeTo(300, 1e-9), reason: 'nothing pulls it down');
      expect(puck.position.x, greaterThan(250));
      expect(puck.speed, lessThan(0.01), reason: 'air friction brought it to rest');
    });

    test('timeScale 0 freezes the world and keeps momentum', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final body = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0));
      engine.world.add(body);
      body.setVelocity(Vector(3, 0));
      step(engine, 10);
      final double x = body.position.x;

      engine.timing.timeScale = 0;
      step(engine, 30);
      expect(body.position.x, x);

      engine.timing.timeScale = 1;
      step(engine, 10);
      expect(body.position.x, closeTo(x + 30, 1e-6));
    });

    test('wrap-around brings a body that left on one side back in on the other, at the same velocity', () {
      final engine = Engine.create()..gravity.scale = 0;
      final body = Bodies.circle(380, 100, 10, BodyOptions(frictionAir: 0, velocity: Vector(5, 0)));
      engine.world.add(body);
      final screen = Bounds.fromLTRB(0, 0, 400, 600);
      engine.onAfterUpdate(() {
        for (final body in engine.world.allBodies()) {
          Forces.wrap(body, screen);
        }
      });
      step(engine, 20);

      expect(body.position.x, inInclusiveRange(-10, 100));
      expect(body.velocity.x, closeTo(5, 1e-9));
    });
  });

  group('moving things', () {
    test('a one-way ledge lets the player up through it and holds it; dropping switches that contact off', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 425, 400, 50, BodyOptions(isStatic: true));
      final ledge = Bodies.rectangle(200, 300, 160, 12, BodyOptions(isStatic: true, isOneWay: true, label: 'ledge'));
      final player = Bodies.rectangle(200, 375, 30, 50, BodyOptions(inertia: double.infinity, label: 'player'));
      engine.world.add([floor, ledge, player]);

      bool dropping = false;
      engine.onBeforeSolve((pairs) {
        if (!dropping) return;
        for (final pair in pairs) {
          if (pair.involves(player) && pair.other(player)!.label == 'ledge') pair.disableUntilSeparated();
        }
      });

      step(engine, 30);
      expect(player.bounds.max.y, closeTo(400, 1), reason: 'standing on the floor, under the ledge');

      // A jump: up through the ledge, and down onto it.
      player.applyImpulse(Vector(0, -11) * player.mass);
      double highest = player.position.y;
      for (int i = 0; i < 120; i++) {
        engine.update();
        if (player.position.y < highest) highest = player.position.y;
      }
      expect(highest, lessThan(260), reason: 'it went up past the ledge');
      expect(player.bounds.max.y, closeTo(294, 1), reason: 'and stands on top of it');
      expect(player.speed, lessThan(0.05));

      // "Down" is held: the player falls through the ledge it is standing on, back to the floor.
      dropping = true;
      step(engine, 10);
      dropping = false; // let go at once: the contact stays off until the two have parted
      step(engine, 110);
      expect(player.bounds.max.y, closeTo(400, 1));
    });

    test('pair.isEnabled = false lets two bodies through each other for as long as the listener says so', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final wall = Bodies.rectangle(200, 200, 20, 200, BodyOptions(isStatic: true));
      final ghost = Bodies.circle(100, 200, 10, BodyOptions(frictionAir: 0));
      engine.world.add([wall, ghost]);
      int reported = 0;
      engine.onCollisionStart((pairs) => reported += pairs.length);
      engine.onBeforeSolve((pairs) {
        for (final pair in pairs) {
          if (pair.involves(ghost)) pair.isEnabled = false;
        }
      });

      ghost.setVelocity(Vector(4, 0));
      step(engine, 60);
      expect(ghost.position.x, closeTo(340, 1e-6), reason: 'straight through, at the speed it had');
      expect(reported, 1, reason: 'and the contact was still reported');
    });

    test('a bullet is stopped by a thin wall that an ordinary shot flies through', () {
      Body shoot({required bool isBullet}) {
        final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
        final wall = Bodies.rectangle(300, 200, 4, 300, BodyOptions(isStatic: true));
        final from = Vector(100, 200), to = Vector(500, 200);
        final bullet = Bodies.circle(
          from.x,
          from.y,
          4,
          BodyOptions(isBullet: isBullet, frictionAir: 0, restitution: 0.4),
        );
        bullet.setVelocity((to - from).normalise() * 24);
        engine.world.add([wall, bullet]);
        for (int i = 0; i < 40; i++) {
          engine.update();
          if (isBullet) expect(bullet.position.x, lessThan(300), reason: 'step $i');
        }
        return bullet;
      }

      final Body plain = shoot(isBullet: false);
      expect(plain.position.x, greaterThan(500), reason: 'the control: 24 units a step clears a 4 unit wall');

      final Body bullet = shoot(isBullet: true);
      expect(bullet.velocity.x, closeTo(-24 * 0.4, 0.5), reason: 'it bounced off with its restitution');
    });

    test('a player with locked rotation can run and only jumps from the ground', () {
      final engine = Engine.create();
      final ground = Bodies.rectangle(300, 420, 800, 40, BodyOptions(isStatic: true));
      final player = Bodies.rectangle(
        100,
        300,
        30,
        50,
        BodyOptions(inertia: double.infinity, friction: 0.05, frictionAir: 0.02, label: 'player'),
      );
      engine.world.add([ground, player]);

      bool onGround = false;
      engine.onBeforeUpdate(() => onGround = false);
      engine.onCollisionActive((pairs) {
        for (final pair in pairs) {
          if (!pair.involves(player) || pair.isSensor) continue;
          if (pair.normalFor(player).y < -0.5) onGround = true;
        }
      });

      void control({required bool left, required bool right, required bool jump}) {
        final double vx = right ? 4 : (left ? -4 : player.velocity.x * 0.8);
        player.setVelocity(Vector(vx, player.velocity.y));
        if (jump && onGround) player.applyImpulse(Vector(0, -9) * player.mass);
      }

      // Falling: not on the ground, so a jump request does nothing.
      step(engine, 2);
      expect(onGround, isFalse);
      final double fallingVy = player.velocity.y;
      control(left: false, right: false, jump: true);
      expect(player.velocity.y, fallingVy);

      // Land.
      step(engine, 120);
      expect(onGround, isTrue);
      expect(player.position.y, closeTo(375, 1.5), reason: 'standing on the ground');
      expect(player.angle, 0, reason: 'rotation is locked');

      // Run right for a second.
      final double startX = player.position.x;
      for (int i = 0; i < 60; i++) {
        control(left: false, right: true, jump: false);
        engine.update();
      }
      expect(player.position.x - startX, greaterThan(150));
      expect(player.angle, 0);

      // Jump: leaves the ground, comes back.
      control(left: false, right: false, jump: true);
      double highest = player.position.y;
      bool leftGround = false;
      for (int i = 0; i < 150; i++) {
        control(left: false, right: false, jump: false);
        engine.update();
        if (player.position.y < highest) highest = player.position.y;
        if (!onGround) leftGround = true;
      }
      expect(leftGround, isTrue);
      expect(highest, lessThan(375 - 60), reason: 'a jump of -9 clears more than a body height');
      expect(player.position.y, closeTo(375, 1.5), reason: 'landed again');
      expect(onGround, isTrue);
    });

    test('steering force accelerates a body towards a target', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final body = Bodies.circle(0, 0, 10);
      engine.world.add(body);
      final target = Vector(300, 0);
      engine.onBeforeUpdate(() {
        final direction = (target - body.position).normalise();
        body.applyForce(body.position, direction * (0.0006 * body.mass));
      });
      step(engine, 120);

      expect(body.position.x, greaterThan(100));
      expect(body.position.y, closeTo(0, 1e-9));
    });

    test('a launched projectile flies at the given speed', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final from = Vector(0, 0), to = Vector(30, 40);
      final shot = Bodies.circle(from.x, from.y, 8, BodyOptions(frictionAir: 0, restitution: 0.4));
      shot.setVelocity((to - from).normalise() * 18);
      engine.world.add(shot);
      step(engine, 10);

      expect(shot.position.x, closeTo(108, 1e-6)); // 18 * 0.6 * 10
      expect(shot.position.y, closeTo(144, 1e-6)); // 18 * 0.8 * 10
      expect(shot.speed, closeTo(18, 1e-9));
    });

    test('an explosion pushes nearby bodies away and leaves distant ones alone', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final near = Bodies.rectangle(250, 200, 20, 20);
      final far = Bodies.rectangle(600, 200, 20, 20);
      final fixed = Bodies.rectangle(200, 240, 20, 20, BodyOptions(isStatic: true));
      engine.world.add([near, far, fixed]);

      final thrown = Forces.explosion(engine.world.allBodies(), Vector(200, 200), radius: 200, speed: 14);
      expect(thrown, [near]);
      step(engine, 30);

      expect(near.position.x, greaterThan(300), reason: 'thrown to the right');
      expect(far.position.x, closeTo(600, 1e-9));
      expect(fixed.position.x, 200);
    });

    test('bodies are attracted to a point', () {
      final engine = Engine.create();
      engine.gravity.scale = 0;
      final body = Bodies.circle(0, 300, 10, BodyOptions(frictionAir: 0.05));
      engine.world.add(body);
      engine.onBeforeUpdate(() {
        for (final body in engine.world.allBodies()) {
          Forces.attract(body, Vector(200, 300), strength: 0.0005);
        }
      });
      step(engine, 600);

      expect(Vector.distance(body.position, Vector(200, 300)), lessThan(60));
    });

    test('wind pushes only the bodies in its zone', () {
      final engine = Engine.create()..gravity.scale = 0;
      final high = Bodies.circle(0, 100, 10);
      final low = Bodies.circle(0, 300, 10);
      engine.world.add([high, low]);
      engine.onBeforeUpdate(() {
        for (final body in engine.world.allBodies()) {
          if (body.position.y < 200) Forces.accelerate(body, Vector(0.0006, 0));
        }
      });
      step(engine, 60);

      expect(high.position.x, greaterThan(20));
      expect(low.position.x, 0);
    });

    test('cork floats high, a crate half under, an anvil sinks', () {
      final engine = Engine.create();
      const double waterline = 420;
      engine.onBeforeUpdate(() {
        for (final body in engine.world.allBodies()) {
          Forces.buoyancy(body, surfaceY: waterline);
        }
      });
      final cork = Bodies.circle(120, 300, 18, BodyOptions(density: 0.0005));
      final crate = Bodies.rectangle(200, 300, 50, 50);
      final anvil = Bodies.rectangle(280, 300, 40, 30, BodyOptions(density: 0.004));
      final bottom = Bodies.rectangle(200, 720, 600, 40, BodyOptions(isStatic: true));
      engine.world.add([cork, crate, anvil, bottom]);
      step(engine, 1500);

      expect(cork.position.y, lessThan(waterline), reason: 'most of the cork is above the water');
      expect(crate.position.y, closeTo(waterline, 2), reason: 'half under');
      expect(anvil.bounds.max.y, closeTo(700, 1), reason: 'on the bottom');
    });

    test('a kinematic platform patrols by itself and carries what stands on it', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true, friction: 1));
      platform.setVelocity(Vector(1.5, 0));
      final crate = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 0.8));
      engine.world.add([platform, crate]);
      int sinceTurn = 0;
      engine.onBeforeUpdate(() {
        sinceTurn++;
        if (platform.position.x > 320 && platform.velocity.x > 0) {
          platform.setVelocity(Vector(-1.5, 0));
          sinceTurn = 0;
        }
        if (platform.position.x < 80 && platform.velocity.x < 0) {
          platform.setVelocity(Vector(1.5, 0));
          sinceTurn = 0;
        }
      });

      double leftmost = 200, rightmost = 200;
      int settledChecks = 0;
      for (int i = 0; i < 900; i++) {
        engine.update();
        leftmost = math.min(leftmost, platform.position.x);
        rightmost = math.max(rightmost, platform.position.x);
        // The crate stays on, and upright, all the way: an instant reversal rocks it by a few degrees.
        expect((crate.position.x - platform.position.x).abs(), lessThan(30), reason: 'step $i: left behind');
        expect(crate.angle.abs(), lessThan(0.25), reason: 'step $i: tipped over');
        // Well after a turn it has settled flat on the platform again.
        if (sinceTurn > 100) {
          expect(crate.position.y, closeTo(270, 0.2), reason: 'step $i: not resting on the platform');
          expect(crate.angle.abs(), lessThan(0.02), reason: 'step $i: still rocking');
          settledChecks++;
        }
      }

      expect(rightmost, inInclusiveRange(320, 323), reason: 'it turned round at the right end of its track');
      expect(leftmost, inInclusiveRange(77, 80), reason: 'and at the left end');
      expect(platform.position.y, 300, reason: 'gravity and the crate do not move it');
      expect(settledChecks, greaterThan(200));
    });

    test('on a platform that keeps going one way, a box creeps back by about one part in a hundred', () {
      // Known limit, stated in the cookbook: a polygon riding a moving body is not held perfectly by friction (the
      // same solver trait that lets boxes creep on slopes, as in Matter.js). A patrolling platform hides it,
      // because the creep reverses with the platform.
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true, friction: 1));
      platform.setVelocity(Vector(1.5, 0));
      final crate = Bodies.rectangle(200, 270, 40, 40, BodyOptions(friction: 0.8));
      engine.world.add([platform, crate]);

      step(engine, 100);
      final double offsetEarly = crate.position.x - platform.position.x;
      step(engine, 800);
      final double offsetLate = crate.position.x - platform.position.x;

      final double travelled = 1.5 * 800;
      expect(platform.position.x, closeTo(200 + 1.5 * 900, 1e-6));
      expect(offsetLate, lessThan(offsetEarly), reason: 'it falls behind, never ahead');
      expect((offsetEarly - offsetLate) / travelled, inInclusiveRange(0.002, 0.02), reason: 'about 1% of the way');
      expect(crate.position.y, closeTo(270, 0.2));
    });

    test('a kinematic spinner keeps turning and bats a ball away', () {
      final engine = Engine.create()..gravity.scale = 0;
      final spinner = Bodies.rectangle(200, 150, 140, 16, BodyOptions(isKinematic: true));
      spinner.setAngularVelocity(0.05);
      final ball = Bodies.circle(250, 120, 10, BodyOptions(frictionAir: 0));
      engine.world.add([spinner, ball]);

      step(engine, 120);

      expect(spinner.angle, closeTo(0.05 * 120, 1e-6));
      expect(spinner.position.x, 200);
      expect(ball.speed, greaterThan(1), reason: 'the blade struck it');
    });

    test('a paddle moved by hand strikes while it moves, and no longer once it has stopped', () {
      final engine = Engine.create()..gravity.scale = 0;
      final paddle = Bodies.rectangle(100, 200, 20, 100, BodyOptions(isStatic: true));
      final struck = Bodies.circle(150, 200, 10, BodyOptions(frictionAir: 0));
      engine.world.add([paddle, struck]);

      // Follows a pointer that sweeps to the right at 5 units an update.
      Vector pointer = Vector(100, 200);
      engine.onBeforeUpdate(() => paddle.setPosition(Vector(pointer.x, paddle.position.y), true));
      for (int i = 0; i < 12; i++) {
        pointer = Vector(pointer.x + 5, 200);
        engine.update();
      }
      expect(struck.velocity.x, greaterThan(4), reason: 'knocked on by the moving paddle');

      // The pointer stops: the paddle is still set to the same place every update, and has no velocity left.
      step(engine, 3);
      expect(paddle.velocity.x, 0);
      final drifter = Bodies.circle(paddle.position.x + 40, 200, 10, BodyOptions(frictionAir: 0));
      drifter.setVelocity(Vector(-1, 0));
      engine.world.add(drifter);
      step(engine, 120);
      expect(drifter.velocity.x.abs(), lessThan(1.5), reason: 'a paddle at rest does not fling what drifts into it');
    });

    test('a conveyor belt drags bodies resting on it', () {
      final engine = Engine.create();
      final belt = Bodies.rectangle(200, 400, 2000, 20, BodyOptions(isStatic: true, friction: 1));
      belt.setVelocity(Vector(2, 0));
      final crate = Bodies.rectangle(200, 370, 40, 40, BodyOptions(friction: 0.8));
      engine.world.add([belt, crate]);
      step(engine, 240);

      expect(belt.position.x, 200, reason: 'the belt itself does not move');
      expect(crate.position.x, greaterThan(400), reason: 'the crate is carried along');
      expect(crate.velocity.x, closeTo(2, 0.3));
    });
  });

  group('joints', () {
    test('a pendulum on a rod swings and keeps its length', () {
      final engine = Engine.create();
      final bob = Bodies.circle(300, 300, 20, BodyOptions(frictionAir: 0.001));
      final rod = Constraint(pointA: Vector(200, 100), bodyB: bob);
      engine.world.add([bob, rod]);
      final double length = rod.length;

      double minX = bob.position.x, maxX = bob.position.x;
      for (int i = 0; i < 600; i++) {
        engine.update();
        if (bob.position.x < minX) minX = bob.position.x;
        if (bob.position.x > maxX) maxX = bob.position.x;
        expect(rod.currentLength, closeTo(length, length * 0.05));
      }
      expect(minX, lessThan(130), reason: 'it swung through to the other side');
      expect(maxX, closeTo(300, 2), reason: 'and never higher than where it started');
    });

    test('a rope holds its ball at arm\'s length, goes slack when the ball is lifted, and can be reeled in', () {
      final engine = Engine.create();
      final ball = Bodies.circle(300, 250, 20);
      final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball);
      engine.world.add([ball, rope]);
      expect(rope.maxLength, 150, reason: 'as long as the gap was');

      step(engine, 120);
      expect(rope.isSlack, isFalse, reason: 'the ball hangs on it');
      expect(ball.position.y, closeTo(250, 0.5));

      // Lifted to just under the hook, the ball falls as if there were no rope until it is taut again.
      ball.setPosition(Vector(300, 130));
      ball.setVelocity(Vector(0, 0));
      final free = Bodies.circle(600, 130, 20);
      engine.world.add(free);
      for (int i = 0; i < 20; i++) {
        engine.update();
        expect(rope.isSlack, isTrue);
        expect(ball.position.y, closeTo(free.position.y, 1e-9), reason: 'step $i: free fall');
      }
      step(engine, 240);
      expect(ball.position.y, closeTo(250, 2), reason: 'caught at the end of the rope and at rest again');
      expect(free.position.y, greaterThan(2000), reason: 'the ball without a rope kept falling');

      rope.maxLength = 90;
      step(engine, 240);
      expect(ball.position.y, closeTo(190, 2), reason: 'reeled in');
    });

    test('a tether lets two boxes touch but not drift further apart than its length', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final boxA = Bodies.rectangle(100, 200, 40, 40, BodyOptions(frictionAir: 0));
      final boxB = Bodies.rectangle(200, 200, 40, 40, BodyOptions(frictionAir: 0));
      final tether = Constraint.rope(bodyA: boxA, bodyB: boxB, maxLength: 200);
      engine.world.add([boxA, boxB, tether]);
      expect(tether.isSlack, isTrue);

      boxB.setVelocity(Vector(5, 0));
      double furthest = 0;
      for (int i = 0; i < 300; i++) {
        engine.update();
        furthest = math.max(furthest, tether.currentLength);
      }
      expect(furthest, inInclusiveRange(199, 202), reason: 'it ran to the end of the tether and no further');
      expect(boxA.velocity.x, greaterThan(1), reason: 'and took the other box along');
    });

    test('a hinged door opens a quarter turn and stops there', () {
      final engine = Engine.create();
      final door = Bodies.rectangle(250, 300, 100, 12);
      final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: math.pi / 2);
      engine.world.add([door, hinge]);

      double most = 0;
      for (int i = 0; i < 300; i++) {
        engine.update();
        most = math.max(most, hinge.jointAngle);
        expect(hinge.jointAngle, greaterThan(-0.02));
      }
      expect(Vector.distance(hinge.worldPointB, Vector(200, 300)), lessThan(1.5), reason: 'still on its hinge');
      expect(most, inInclusiveRange(math.pi / 2 - 0.02, math.pi / 2 + 0.02), reason: 'gravity swung it to the stop');
      expect(door.angle, closeTo(math.pi / 2, 0.02), reason: 'where it hangs, at rest');
      expect(door.angularSpeed, lessThan(0.001), reason: 'it does not bounce off the stop');
    });

    test('a seesaw with stops tips under an off-centre weight, as far as its stop', () {
      final engine = Engine.create();
      final plank = Bodies.rectangle(200, 400, 240, 12);
      final pivot = Constraint.hinge(bodyB: plank, anchor: plank.position, minAngle: -0.3, maxAngle: 0.3);
      final weight = Bodies.rectangle(290, 360, 30, 30);
      engine.world.add([plank, pivot, weight]);

      for (int i = 0; i < 300; i++) {
        engine.update();
        expect(plank.angle.abs(), lessThan(0.32), reason: 'step $i');
      }
      expect(Vector.distance(plank.position, Vector(200, 400)), lessThan(2), reason: 'the pivot holds the centre');
      expect(plank.angle, closeTo(0.3, 0.02), reason: 'the right side went down (clockwise is positive) to the stop');
    });

    test('an elbow between two bodies bends one way only', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final group = Body.nextGroup(true);
      BodyOptions arm() => BodyOptions(frictionAir: 0, collisionFilter: CollisionFilter(group: group));
      final boxA = Bodies.rectangle(250, 200, 100, 16, arm());
      final boxB = Bodies.rectangle(350, 200, 100, 16, arm());
      final elbow = Constraint.hinge(bodyA: boxA, bodyB: boxB, anchor: Vector(300, 200), minAngle: 0, maxAngle: 2.6);
      engine.world.add([boxA, boxB, elbow]);

      // Pushed the wrong way, it stays straight; pushed the right way, it bends.
      boxB.setAngularVelocity(-0.1);
      step(engine, 60);
      expect(elbow.jointAngle, closeTo(0, 0.02));

      boxB.setAngularVelocity(0.1);
      step(engine, 20);
      expect(elbow.jointAngle, greaterThan(0.5));
      step(engine, 200);
      expect(elbow.jointAngle, lessThan(2.62), reason: 'and no further than the other stop');
    });

    test('a motor turns a rotor at its speed, is slower to get there with a torque limit, brakes and switches off', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final rotor = Bodies.rectangle(300, 200, 200, 14, BodyOptions(frictionAir: 0));
      final motor = Constraint.hinge(bodyB: rotor, anchor: rotor.position, motorSpeed: 0.05);
      engine.world.add([rotor, motor]);

      engine.update();
      expect(rotor.angularVelocity, closeTo(0.05, 1e-6), reason: 'without a limit it is at speed in one step');
      step(engine, 125);
      expect(rotor.angle, closeTo(0.05 * 126, 0.01), reason: 'about one turn in two seconds');

      // With the limit of the recipe it takes about half a second from rest.
      rotor.setAngularVelocity(0);
      motor.maxMotorTorque = rotor.inertia * 0.05 / 30 / 278;
      step(engine, 15);
      expect(rotor.angularVelocity, closeTo(0.025, 0.004), reason: 'half way there after a quarter of a second');
      step(engine, 30);
      expect(rotor.angularVelocity, closeTo(0.05, 1e-3));

      motor.motorSpeed = 0;
      step(engine, 45);
      expect(rotor.angularVelocity.abs(), lessThan(1e-3), reason: 'the brake stops it in the same half second');

      rotor.setAngularVelocity(0.08);
      motor.motorSpeed = null;
      step(engine, 60);
      expect(rotor.angularVelocity, closeTo(0.08, 1e-3), reason: 'switched off, the rotor turns freely');
      expect(Vector.distance(rotor.position, Vector(300, 200)), lessThan(1), reason: 'still on its hinge');
    });

    test('a damped spring settles at its rest length', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final boxA = Bodies.rectangle(100, 100, 30, 30);
      final boxB = Bodies.rectangle(300, 100, 30, 30);
      final spring = Constraint(bodyA: boxA, bodyB: boxB, stiffness: 0.02, damping: 0.05, length: 80);
      engine.world.add([boxA, boxB, spring]);

      step(engine, 20);
      expect(spring.currentLength, lessThan(200), reason: 'it is pulling the boxes together');
      step(engine, 1500);
      expect(spring.currentLength, closeTo(80, 2));
    });

    test('a slingshot lets go at the anchor and loads the next rock once the first is clear', () {
      final engine = Engine.create();
      final anchor = Vector(150, 400);
      Body rock = Bodies.circle(anchor.x, anchor.y, 14, BodyOptions(density: 0.004));
      final elastic = Constraint(pointA: anchor, bodyB: rock, stiffness: 0.05, length: 0);
      engine.world.add([rock, elastic]);

      Body? inFlight;
      final List<Body> released = [];
      double closestApproach = double.infinity;

      engine.onAfterUpdate(() {
        final Body? fired = inFlight;
        if (fired == null) {
          if (rock.speed > 6 && rock.position.x > anchor.x) {
            engine.world.remove(elastic);
            inFlight = rock;
            released.add(rock);
          }
        } else if (Vector.distance(fired.position, anchor) > 40) {
          rock = Bodies.circle(anchor.x, anchor.y, 14, BodyOptions(density: 0.004));
          elastic.bodyB = rock;
          engine.world.add([rock, elastic]);
          inFlight = null;
          closestApproach = Vector.distance(fired.position, rock.position);
        }
      });

      // Pull the rock back and let go.
      rock.setPosition(Vector(40, 440));
      step(engine, 120);

      expect(released, hasLength(1));
      expect(released.single.position.x, greaterThan(300), reason: 'the released rock flew off to the right');
      expect(closestApproach, greaterThan(28), reason: 'the new rock was not created on top of the old one');
      expect(Vector.distance(rock.position, anchor), lessThan(20), reason: 'a fresh rock sits in the sling');
      expect(engine.world.allConstraints(), [elastic], reason: 'the elastic is back in the world, on the new rock');
      expect(identical(elastic.bodyB, rock), isTrue);
    });
  });

  group('composite recipes', () {
    test('a chain of links hangs from a fixed point; fixing both ends makes a bridge', () {
      final engine = Engine.create(EngineOptions(constraintIterations: 4));
      final group = Body.nextGroup(true);
      final links = Composites.stack(100, 100, 10, 1, 4, 0, (x, y, column, row, lastBody, i) {
        return Bodies.rectangle(x, y, 40, 14, BodyOptions(collisionFilter: CollisionFilter(group: group)));
      });
      Composites.chain(links, 0.5, 0, -0.5, 0, stiffness: 0.9, length: 2);
      expect(links.bodies, hasLength(10));
      expect(links.constraints, hasLength(9));

      final first = links.bodies.first;
      final startAnchor = Vector(first.position.x - 25, first.position.y);
      links.addConstraint(Constraint(pointA: startAnchor, bodyB: first, pointB: Vector(-20, 0), stiffness: 0.9));
      final last = links.bodies.last;
      final endAnchor = Vector(last.position.x + 25, last.position.y);
      links.addConstraint(Constraint(pointA: endAnchor, bodyB: last, pointB: Vector(20, 0), stiffness: 0.9));
      engine.world.add(links);

      step(engine, 600);

      // Both ends are still held near their anchors and the middle sags.
      expect(Vector.distance(first.position, startAnchor), lessThan(40));
      expect(Vector.distance(last.position, endAnchor), lessThan(40));
      final double middleY = links.bodies[5].position.y;
      expect(middleY, greaterThan(first.position.y + 5), reason: 'the bridge sags in the middle');
      expect(middleY, lessThan(300), reason: 'but does not stretch away');
      for (final c in links.constraints) {
        expect(c.currentLength, lessThan(c.length + 12), reason: 'no joint is pulled far apart');
      }
    });

    test('spinning the wheels drives a car forwards', () {
      final engine = Engine.create();
      final ground = Bodies.rectangle(2000, 400, 6000, 40, BodyOptions(isStatic: true));
      final car = Composites.car(150, 300, 120, 24, 22);
      engine.world.add([ground, car]);
      step(engine, 90); // settle on the ground
      final double startX = car.bodies.first.position.x;

      engine.onBeforeUpdate(() {
        for (final wheel in car.bodies.where((body) => body.isCircle)) {
          wheel.setAngularVelocity(0.3);
        }
      });
      step(engine, 180);

      final wheels = car.bodies.where((body) => body.isCircle).toList();
      expect(wheels, hasLength(2));
      // Rolling without slipping at 0.3 rad per step on wheels of radius 22
      // is 6.6 units per step: about 1190 units in 180 steps.
      expect(car.bodies.first.position.x - startX, greaterThan(800), reason: 'the wheels grip and the car moves');
      expect(wheels.first.position.y, closeTo(358, 3), reason: 'still on the ground');
    });

    test('motors in the axles drive a car, to the right for a negative speed, and brake it', () {
      final engine = Engine.create();
      final ground = Bodies.rectangle(2000, 400, 6000, 40, BodyOptions(isStatic: true));
      final car = Composites.car(150, 300, 120, 24, 22);
      engine.world.add([ground, car]);
      step(engine, 90); // settle on the ground
      final double startX = car.bodies.first.position.x;

      for (final axle in car.constraints) {
        axle.motorSpeed = -0.3;
        axle.maxMotorTorque = car.bodies[1].inertia * 0.3 / 20 / 278;
      }
      step(engine, 180);

      final Body wheel = car.bodies[1];
      expect(wheel.angularVelocity, greaterThan(0.15), reason: 'the wheels turn clockwise');
      expect(car.bodies.first.position.x - startX, greaterThan(400), reason: 'which drives the car to the right');
      expect(wheel.position.y, closeTo(358, 3), reason: 'still on the ground');

      for (final axle in car.constraints) {
        axle.motorSpeed = 0;
      }
      step(engine, 240);
      expect(car.bodies.first.speed, lessThan(0.3), reason: 'braked to a stop');
    });

    test('a soft body lands in one piece and a cloth hangs from its pinned row', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(300, 500, 1000, 40, BodyOptions(isStatic: true));
      final jelly = Composites.softBody(120, 100, 5, 5, 0, 0, true, 14, stiffness: 0.4);

      final group = Body.nextGroup(true);
      final cloth = Composites.stack(400, 80, 12, 8, 6, 6, (x, y, column, row, lastBody, i) {
        return Bodies.circle(
          x,
          y,
          5,
          BodyOptions(isStatic: row == 0, frictionAir: 0.02, collisionFilter: CollisionFilter(group: group)),
        );
      });
      Composites.mesh(cloth, 12, 8, false, stiffness: 0.3);
      engine.world.add([floor, jelly, cloth]);
      final double clothTop = cloth.bodies.first.position.y;

      step(engine, 400);

      expect(jelly.bodies, hasLength(25));
      for (final particle in jelly.bodies) {
        expect(particle.position.y, lessThan(481), reason: 'no particle sank into the floor');
        expect(particle.position.y, greaterThan(300), reason: 'the block fell to the floor');
      }
      final jellyBounds = jelly.bounds();
      expect(jellyBounds.width, inInclusiveRange(100, 220), reason: 'it kept roughly its shape');

      expect(cloth.bodies.take(12).every((b) => b.isStatic && b.position.y == clothTop), isTrue);
      final double lowest = cloth.bodies.map((b) => b.position.y).reduce((a, b) => a > b ? a : b);
      expect(lowest, greaterThan(clothTop + 80), reason: 'the cloth hangs down');
      expect(lowest, lessThan(460), reason: 'and is held up by the pinned row');
    });
  });

  group('collisions', () {
    test('a sensor coin is collected once and does not block the player', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final player = Bodies.circle(100, 300, 12, BodyOptions(frictionAir: 0, label: 'player'));
      final coin = Bodies.circle(240, 300, 10, BodyOptions(isStatic: true, isSensor: true, label: 'coin'));
      engine.world.add([player, coin]);
      player.setVelocity(Vector(4, 0));

      int score = 0;
      engine.onCollisionStart((pairs) {
        for (final pair in pairs) {
          if (!pair.involves(player)) continue;
          final other = pair.other(player)!;
          if (other.label == 'coin') {
            engine.world.remove(other);
            score++;
          }
        }
      });
      step(engine, 100);

      expect(score, 1);
      expect(engine.world.allBodies(), isNot(contains(coin)));
      expect(player.position.x, closeTo(500, 1e-6), reason: 'the sensor did not slow the player down');
    });

    test('impact speed can be read from the pair', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final a = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0, label: 'a'));
      final b = Bodies.rectangle(300, 100, 40, 40, BodyOptions(frictionAir: 0, label: 'b'));
      a.setVelocity(Vector(10, 0));
      engine.world.add([a, b]);

      double? impactSpeed;
      Vector? where;
      engine.onCollisionStart((pairs) {
        for (final pair in pairs) {
          impactSpeed = pair.impactSpeed;
          where = pair.contactPoint;
        }
      });
      step(engine, 30);

      expect(impactSpeed, isNotNull);
      expect(impactSpeed!, closeTo(10, 0.5));
      // They met where a's right face (x = 280 when it arrives) touches b's left face.
      expect(where!.x, closeTo(280, 6));
      expect(where!.y, closeTo(100, 21));
    });

    test('impact speed and velocities in a callback do not depend on the number of sub-steps', () {
      double measured(int subSteps) {
        final engine = Engine.create(EngineOptions(subSteps: subSteps))..gravity.scale = 0;
        final a = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0));
        final b = Bodies.rectangle(300, 100, 40, 40, BodyOptions(frictionAir: 0));
        a.setVelocity(Vector(10, 0));
        engine.world.add([a, b]);
        double? speed;
        engine.onCollisionStart((pairs) => speed = pairs.first.impactSpeed);
        step(engine, 30);
        return speed!;
      }

      expect(measured(1), closeTo(10, 0.5));
      expect(measured(4), closeTo(10, 0.5));
    });

    test('the engine tells what a body is touching, and when everything has come to rest', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 420, 400, 40, BodyOptions(isStatic: true));
      final lift = Bodies.rectangle(100, 390, 80, 20, BodyOptions(isStatic: true));
      final player = Bodies.rectangle(100, 300, 30, 50, BodyOptions(inertia: double.infinity));
      final zone = Bodies.rectangle(100, 340, 200, 200, BodyOptions(isStatic: true, isSensor: true));
      engine.world.add([floor, lift, player, zone]);

      step(engine, 2);
      expect(engine.areTouching(player, lift), isFalse, reason: 'still falling');
      expect(engine.isAtRest, isFalse);

      step(engine, 240);
      final bool standing = engine.bodiesTouching(player).any((other) => !other.isSensor);
      expect(standing, isTrue);
      expect(engine.areTouching(player, lift), isTrue);
      expect(engine.areTouching(player, floor), isFalse, reason: 'it stands on the lift, above the floor');
      expect(engine.bodiesTouching(player), containsAll([lift, zone]), reason: 'sensors count as touching');
      expect(engine.isAtRest, isTrue);
    });

    test('a coin inside a child composite is removed with a deep remove', () {
      final engine = Engine.create();
      final coins = Composite.create();
      final coin = Bodies.circle(240, 300, 10, BodyOptions(isStatic: true, isSensor: true, label: 'coin'));
      coins.add(coin);
      engine.world.add(coins);

      engine.world.remove(coin);
      expect(engine.world.allBodies(), contains(coin), reason: 'a plain remove only looks at the world itself');
      engine.world.remove(coin, true);
      expect(engine.world.allBodies(), isNot(contains(coin)));
    });

    test('category and mask decide what collides', () {
      const int wallBit = 0x0001, playerBit = 0x0002, enemyBit = 0x0004, bulletBit = 0x0008;
      final hero = CollisionFilter(category: playerBit, mask: wallBit | enemyBit);
      final bullet = CollisionFilter(category: bulletBit, mask: wallBit | enemyBit);
      final enemy = CollisionFilter(category: enemyBit, mask: wallBit | playerBit | bulletBit);
      final wall = CollisionFilter(category: wallBit);

      expect(Detector.canCollide(hero, bullet), isFalse);
      expect(Detector.canCollide(hero, enemy), isTrue);
      expect(Detector.canCollide(bullet, enemy), isTrue);
      expect(Detector.canCollide(hero, wall), isTrue);
      expect(Detector.canCollide(bullet, wall), isTrue);
    });

    test('a body can be removed inside the collision callback that reports it', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true));
      final glass = Bodies.rectangle(200, 360, 120, 10, BodyOptions(label: 'glass'));
      final rock = Bodies.circle(200, 100, 15, BodyOptions(density: 0.01, frictionAir: 0));
      engine.world.add([floor, glass, rock]);
      step(engine, 20); // let the glass settle

      engine.onCollisionStart((pairs) {
        for (final pair in pairs) {
          for (final body in [pair.parentA, pair.parentB]) {
            if (body.label == 'glass' && pair.other(body)!.speed > 6) engine.world.remove(body);
          }
        }
      });
      step(engine, 200);

      expect(engine.world.allBodies(), isNot(contains(glass)));
      expect(rock.position.y, closeTo(365, 2), reason: 'the rock ended up on the floor where the glass was');
    });
  });

  group('queries', () {
    test('ray cast finds the first obstacle and reflects off it', () {
      final wall = Bodies.rectangle(300, 200, 20, 400, BodyOptions(isStatic: true, label: 'wall'));
      final behind = Bodies.rectangle(400, 200, 20, 400, BodyOptions(isStatic: true, label: 'behind'));
      final from = Vector(100, 100), to = Vector(500, 300);

      final hit = Query.raycast([behind, wall], from, to)!;
      expect(hit.body.label, 'wall');
      expect(hit.point.x, closeTo(290, 1e-9));
      expect(hit.point.y, closeTo(195, 1e-9));
      expect(hit.normal.x, closeTo(-1, 1e-9));

      final d = (to - from).normalise();
      final double dot = d.x * hit.normal.x + d.y * hit.normal.y;
      final reflected = Vector(d.x - 2 * dot * hit.normal.x, d.y - 2 * dot * hit.normal.y);
      expect(reflected.x, closeTo(-d.x, 1e-9));
      expect(reflected.y, closeTo(d.y, 1e-9));

      expect(Query.raycast([behind, wall], from, Vector(200, 150)), isNull);
    });

    test('a ray cast can leave bodies out, and can report everything it crosses', () {
      final player = Bodies.circle(100, 200, 15, BodyOptions(label: 'player'));
      final zone = Bodies.rectangle(200, 200, 40, 400, BodyOptions(isStatic: true, isSensor: true, label: 'zone'));
      final wall = Bodies.rectangle(300, 200, 20, 400, BodyOptions(isStatic: true, label: 'wall'));
      final behind = Bodies.rectangle(400, 200, 20, 400, BodyOptions(isStatic: true, label: 'behind'));
      final bodies = [behind, wall, zone, player];
      final from = player.position.clone(), to = Vector(500, 200);

      // Unfiltered, the ray starts inside the shooter and reports it.
      expect(Query.raycast(bodies, from, to)!.body.label, 'player');

      final hit = Query.raycast(bodies, from, to, where: (body) => !identical(body, player) && !body.isSensor);
      expect(hit!.body.label, 'wall');

      final crossed = Query.raycastAll(bodies, from, to, where: (body) => !identical(body, player));
      expect([for (final h in crossed) h.body.label], ['zone', 'wall', 'behind'], reason: 'nearest first');
    });

    test('a circle cast tells where the centre of a ball is when it first touches', () {
      final wall = Bodies.rectangle(300, 200, 20, 400, BodyOptions(isStatic: true)); // left face at x = 290
      final ball = Bodies.circle(100, 200, 12);
      final target = Vector(500, 200);

      final touch = Query.circleCast([wall], ball.position, target, ball.circleRadius!)!;
      final centreAtImpact = ball.position + (target - ball.position) * touch.fraction;

      expect(centreAtImpact.x, closeTo(290 - 12, 1e-6), reason: 'one radius short of the wall');
      expect(centreAtImpact.y, closeTo(200, 1e-6));
      // A plain ray gets all the way to the face.
      expect(Query.raycast([wall], ball.position, target)!.point.x, closeTo(290, 1e-9));
    });

    test('a disc query tells whether a spot is free', () {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(200, 200, 100, 100, BodyOptions(isStatic: true)));

      bool isFree(Engine engine, Vector position, double radius) {
        return Query.circle(engine.world.allBodies(), position, radius).isEmpty;
      }

      expect(isFree(engine, Vector(200, 200), 10), isFalse);
      expect(isFree(engine, Vector(259, 200), 10), isFalse);
      expect(isFree(engine, Vector(261, 200), 10), isTrue);
      expect(isFree(engine, Vector(400, 400), 10), isTrue);

      // Any other shape: test a body that is never added to the world.
      expect(Query.collides(Bodies.rectangle(259, 200, 40, 40), engine.world.allBodies()), isNotEmpty);
      expect(Query.collides(Bodies.rectangle(280, 200, 40, 40), engine.world.allBodies()), isEmpty);
      expect(engine.world.allBodies(), hasLength(1), reason: 'the probes were never added');
    });

    test('the topmost body under a point is the last one added', () {
      final engine = Engine.create();
      final below = Bodies.rectangle(100, 100, 80, 80);
      final above = Bodies.circle(100, 100, 20);
      engine.world.add([below, above]);

      final hits = Query.point(engine.world.allBodies(), Vector(105, 100));
      expect(hits, [below, above]);
      expect(hits.last, above);
    });
  });

  group('shapes', () {
    test('chamfered rectangles keep their size and gain vertices', () {
      final pill = Bodies.rectangle(100, 100, 120, 40, BodyOptions(chamfer: ChamferOptions(radius: [20])));
      expect(pill.vertices.length, greaterThan(8));
      expect(pill.bounds.width, closeTo(120, 1e-6));
      expect(pill.bounds.height, closeTo(40, 1e-6));

      final softBox = Bodies.rectangle(100, 200, 60, 60, BodyOptions(chamfer: ChamferOptions(radius: [10, 10, 0, 0])));
      expect(softBox.bounds.width, closeTo(60, 1e-6));
      expect(softBox.area, lessThan(3600));
      expect(softBox.area, greaterThan(3500));
    });

    test('terrain from world points is where the points are, and holds a ball', () {
      final outline = <Vector>[
        for (double x = 0; x <= 800; x += 40) Vector(x, 400 - 30 * math.sin(x / 90)),
        Vector(800, 520),
        Vector(0, 520),
      ];
      final ground = Bodies.fromWorldVertices(outline, BodyOptions(isStatic: true));

      // The body is not re-centred: every corner it has is one of the points given...
      final pieces = ground.parts.length == 1 ? ground.parts : ground.parts.skip(1).toList();
      for (final Body piece in pieces) {
        for (final Vector corner in piece.vertices) {
          expect(
            outline.any((p) => (p.x - corner.x).abs() < 1e-6 && (p.y - corner.y).abs() < 1e-6),
            isTrue,
            reason: 'the body has a corner at $corner that is not one of the points',
          );
        }
      }
      // ...and every point given lies on the body's surface. (A point that is almost in line with its
      // neighbours, as on the straight stretch of this curve, is dropped as a corner; the edge still passes
      // through it to within a fraction of a unit.)
      double distanceToSurface(Vector p) {
        double best = double.infinity;
        for (final Body piece in pieces) {
          final List<Vector> v = piece.vertices;
          for (int i = 0; i < v.length; i++) {
            final Vector a = v[i], b = v[(i + 1) % v.length];
            final double abx = b.x - a.x, aby = b.y - a.y;
            final double t = (((p.x - a.x) * abx + (p.y - a.y) * aby) / (abx * abx + aby * aby)).clamp(0.0, 1.0);
            best = math.min(best, math.sqrt(math.pow(p.x - a.x - abx * t, 2) + math.pow(p.y - a.y - aby * t, 2)));
          }
        }
        return best;
      }

      for (final Vector point in outline) {
        expect(distanceToSurface(point), lessThan(0.25), reason: 'the surface is off the point $point');
      }

      final engine = Engine.create();
      final ball = Bodies.circle(400, 300, 12, BodyOptions(friction: 0.5));
      engine.world.add([ground, ball]);
      step(engine, 600);
      expect(ball.position.y, inInclusiveRange(340, 420), reason: 'resting on the surface, not fallen through');
      expect(ball.position.x, inInclusiveRange(0, 800));
    });

    test('bodies from a Path, a ShapeBorder and SVG path data', () {
      final track =
          Path()
            ..moveTo(0, 300)
            ..quadraticBezierTo(200, 420, 400, 300)
            ..lineTo(400, 460)
            ..lineTo(0, 460)
            ..close();
      final bowl = Bodies.fromPath(track, options: BodyOptions(isStatic: true));
      final star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(100, 40, 80, 80));
      final pill = Bodies.fromShapeBorder(const StadiumBorder(), const Rect.fromLTWH(40, 200, 120, 40));
      final heart = Bodies.fromSvgPath(
        200,
        120,
        'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z',
        scale: 0.6,
      );

      // The bowl is where the path is; the others fall into it and stay there.
      expect(bowl.bounds.min.x, closeTo(0, 0.5));
      expect(bowl.bounds.max.y, closeTo(460, 0.5));
      final engine = Engine.create();
      engine.world.add([bowl, star, pill, heart]);
      step(engine, 600);
      for (final body in [star, pill, heart]) {
        expect(body.position.y, inInclusiveRange(250, 420), reason: 'resting in the bowl');
        expect(body.position.x, inInclusiveRange(0, 400));
      }
    });

    test('a compound hammer is one rigid body with combined mass', () {
      final handle = Bodies.rectangle(200, 200, 20, 120);
      final head = Bodies.rectangle(200, 140, 80, 40);
      final double total = handle.mass + head.mass;
      final hammer = Body.create(BodyOptions(parts: [handle, head]));

      expect(hammer.mass, closeTo(total, 1e-9));
      expect(hammer.parts, hasLength(3));
      expect(hammer.position.y, lessThan(200), reason: 'the heavy head pulls the centre of mass up');
    });
  });

  group('rendering', () {
    Future<void> frames(WidgetTester tester, int count) async {
      for (int i = 0; i < count; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
    }

    testWidgets('a camera follows a body through a world larger than the view, and stops at the end of the level', (
      tester,
    ) async {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final car = Bodies.rectangle(200, 300, 60, 30, BodyOptions(frictionAir: 0));
      engine.world.add(car);
      car.setVelocity(Vector(8, 0));

      final camera = PhysicsCamera();
      addTearDown(camera.dispose);
      camera.follow(car, lookAhead: 12, smoothing: 0.9, bounds: Bounds.fromLTRB(0, 0, 3200, 600));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600, camera: camera),
            ),
          ),
        ),
      );

      await frames(tester, 150);
      expect(car.position.x, greaterThan(1300), reason: 'three views along');
      expect(camera.visibleWorld.contains(Offset(car.position.x, car.position.y)), isTrue);
      expect(camera.position!.x, greaterThan(car.position.x), reason: 'it looks ahead of the car');
      // Where the car is on the screen, and back.
      final Offset onScreen = camera.worldToScreen(car.position);
      expect(onScreen.dx, inInclusiveRange(0, 400));
      expect(camera.screenToWorld(onScreen).x, closeTo(car.position.x, 1e-6));

      // The car drives on past the end of the level; the view stops there.
      await frames(tester, 300);
      expect(car.position.x, greaterThan(3200));
      expect(camera.visibleWorld.right, closeTo(3200, 1e-6));

      // A cut, a zoom and a shake.
      camera.stopFollowing();
      camera.lookAt(Vector(1200, 300));
      camera.zoom = 2;
      await tester.pump();
      expect(camera.visibleWorld.center.dx, closeTo(1200, 1e-6));
      expect(camera.visibleWorld.width, closeTo(200, 1e-6), reason: 'twice the size: half as much on show');
      camera.shake(6);
      await frames(tester, 1);
      expect((camera.visibleWorld.center - const Offset(1200, 300)).distance, inExclusiveRange(0, 6 * 1.42));
      expect(camera.position!.x, 1200, reason: 'a shake moves the picture, not the camera');
      await frames(tester, 60);
      expect(camera.visibleWorld.center.dx, closeTo(1200, 1e-6), reason: 'the shake has died away');
    });

    testWidgets('paintBackground and paintForeground draw in world units, under and over the bodies', (tester) async {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      engine.world.add(Bodies.rectangle(200, 300, 40, 40));
      final camera = PhysicsCamera(position: Vector(1000, 300));
      addTearDown(camera.dispose);
      final List<String> order = <String>[];
      Rect? shown;
      Matrix4? transform;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200, // half size: one world unit is half a pixel
              height: 300,
              child: PhysicsView(
                engine: engine,
                worldWidth: 400,
                worldHeight: 600,
                camera: camera,
                paintBackground: (canvas, visibleWorld) {
                  order.add('background');
                  shown = visibleWorld;
                  transform = Matrix4.fromFloat64List(canvas.getTransform());
                },
                paintForeground: (canvas, visibleWorld) => order.add('foreground'),
              ),
            ),
          ),
        ),
      );
      await frames(tester, 2);

      expect(order.take(2), ['background', 'foreground']);
      expect(shown, const Rect.fromLTWH(800, 0, 400, 600));
      // The world point in the middle of the view lands in the middle of the widget.
      final Offset centre = MatrixUtils.transformPoint(transform!, const Offset(1000, 300));
      expect(centre.dx, closeTo(100, 1e-6));
      expect(centre.dy, closeTo(150, 1e-6));
    });

    testWidgets('BodyWidget.auto gives a widget a body of its own size', (tester) async {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      Body? cardBody;

      Widget app({required bool withChip, double cardWidth = 160}) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: PhysicsView(
                engine: engine,
                worldWidth: 400,
                worldHeight: 600,
                renderBodies: false,
                children: [
                  BodyWidget.auto(
                    key: const ValueKey('card'),
                    position: Vector(200, 80),
                    options: BodyOptions(restitution: 0.3),
                    onBodyCreated: (body) => cardBody = body,
                    child: SizedBox(width: cardWidth, height: 90),
                  ),
                  if (withChip)
                    BodyWidget.auto(
                      key: const ValueKey('chip'),
                      position: Vector(120, 300),
                      shape: BodyWidgetShape.circle,
                      child: const SizedBox(width: 60, height: 40),
                    ),
                ],
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(app(withChip: true));
      await frames(tester, 3);

      expect(engine.world.allBodies(), hasLength(2));
      final Body card = cardBody!;
      expect(card.position.x, closeTo(200, 1e-6));
      expect(card.bounds.max.x - card.bounds.min.x, closeTo(160, 1e-6));
      expect(card.bounds.max.y - card.bounds.min.y, closeTo(90, 1e-6));
      expect(card.restitution, 0.3);
      final Body chip = engine.world.allBodies().firstWhere((body) => !identical(body, card));
      expect(chip.circleRadius, closeTo(20, 1e-6), reason: 'a circle as wide as the shorter side');

      // The widget grows: the same body, resized. The chip leaves the tree: its body leaves the world.
      await tester.pumpWidget(app(withChip: false, cardWidth: 220));
      await frames(tester, 3);
      expect(engine.world.allBodies(), [same(card)]);
      expect(card.bounds.max.x - card.bounds.min.x, closeTo(220, 1e-6));
    });
  });

  test('simulations are deterministic', () {
    List<double> run() {
      final engine = Engine.create();
      final bodies = [
        for (int i = 0; i < 20; i++)
          Bodies.rectangle(100.0 + (i % 5) * 35, 50.0 + (i ~/ 5) * 45, 30, 30, BodyOptions(angle: i * 0.3)),
      ];
      engine.world.add([Bodies.rectangle(200, 420, 600, 40, BodyOptions(isStatic: true)), ...bodies]);
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      return [
        for (final body in bodies) ...[body.position.x, body.position.y, body.angle],
      ];
    }

    expect(run(), run());
  });
}
