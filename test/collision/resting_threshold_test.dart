// Below a closing speed of sqrt(Resolver.restingThresh) units per step a contact is resting: the bodies are held
// together and their restitution does not apply. Above it they bounce with the full restitution.
//
// Matter.js 0.17.1 has the same threshold (`Resolver._restingThresh = 4`). With its polygon circles a slow ball
// keeps a few per cent of its speed; here a slow ball, like a slow box, keeps none.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  tearDown(() {
    Resolver.restingThresh = 4;
    Resolver.restingThreshTangent = 6;
  });

  /// A puck or a box with restitution 0.9 is sent at a static wall at [speed], without gravity. Returns the speed
  /// it comes back with, as a fraction of the speed it went in with.
  double bounceRatio(double speed, {bool box = false, double? restingThreshold}) {
    final engine = Engine.create(EngineOptions(restingThreshold: restingThreshold));
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(-30, 0, 60, 2000, BodyOptions(isStatic: true));
    final options = BodyOptions(restitution: 0.9, friction: 0, frictionStatic: 0, frictionAir: 0);
    // Twenty steps away from the wall.
    final double startX = 18 + speed * 20;
    final Body puck = box ? Bodies.rectangle(startX, 0, 36, 36, options) : Bodies.circle(startX, 0, 18, options);
    engine.world.add([wall, puck]);
    puck.setVelocity(Vector(-speed, 0));
    for (int i = 0; i < 80; i++) {
      engine.update();
    }
    return puck.velocity.x / speed;
  }

  test('the defaults are those of Matter.js', () {
    expect(Resolver.restingThresh, 4);
    expect(Resolver.restingThreshTangent, 6);
  });

  test('a ball that hits a wall faster than 2 units per step keeps 90% of its speed', () {
    expect(bounceRatio(2.1), closeTo(0.9, 1e-6));
    expect(bounceRatio(8), closeTo(0.9, 1e-6));
    expect(bounceRatio(16), closeTo(0.9, 1e-6));
  });

  test('at 2 units per step or less it does not bounce: the contact is resting', () {
    expect(bounceRatio(2.0), closeTo(0, 0.01));
    expect(bounceRatio(1.0), closeTo(0, 0.01));
    expect(bounceRatio(0.3), closeTo(0, 0.01));
  });

  test('a slow box does not bounce either', () {
    expect(bounceRatio(1.0, box: true), closeTo(0, 0.02));
    // (A fast box does: with its two contact points it keeps less of its speed than a ball, as in Matter.js.)
    expect(bounceRatio(8, box: true), greaterThan(0.3));
  });

  test('with a lower Resolver.restingThresh slow balls bounce too', () {
    Resolver.restingThresh = 0.01; // resting below 0.1 units per step

    expect(bounceRatio(2.0), closeTo(0.9, 1e-6));
    expect(bounceRatio(1.0), closeTo(0.9, 1e-6));
    expect(bounceRatio(0.3), closeTo(0.9, 1e-6));
    expect(bounceRatio(0.05), closeTo(0, 0.01));
  });

  test('with a lower threshold a glancing hit leaves at the angle it came in at', () {
    Resolver.restingThresh = 0.01;
    final engine = Engine.create();
    engine.gravity.y = 0;
    final wall = Bodies.rectangle(-30, 0, 60, 4000, BodyOptions(isStatic: true));
    final puck = Bodies.circle(
      60,
      0,
      18,
      BodyOptions(restitution: 0.9, friction: 0, frictionStatic: 0, frictionAir: 0),
    );
    engine.world.add([wall, puck]);
    puck.setVelocity(Vector(-1.5, 10)); // fast, but only 1.5 per step towards the wall
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    expect(puck.velocity.y, closeTo(10, 1e-6));
    expect(puck.velocity.x, closeTo(1.35, 1e-6));
  });

  test('a stack of bouncy balls settles with the default threshold', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final balls = [for (int i = 0; i < 4; i++) Bodies.circle(200, 280.0 - 41 * i, 20, BodyOptions(restitution: 0.9))];
    engine.world.add([floor, ...balls]);
    for (int i = 0; i < 600; i++) {
      engine.update();
    }

    for (final Body ball in balls) {
      expect(ball.speed, lessThan(0.05));
    }
    expect(balls.last.position.y, closeTo(280 - 3 * 40, 2));
  });

  group('each engine can have thresholds of its own', () {
    test('EngineOptions.restingThreshold lets slow balls bounce in that engine only', () {
      expect(bounceRatio(1.0, restingThreshold: 0.01), closeTo(0.9, 1e-6));
      expect(bounceRatio(0.3, restingThreshold: 0.01), closeTo(0.9, 1e-6));
      // Another engine, created without it, is not affected.
      expect(bounceRatio(1.0), closeTo(0, 0.01));
      expect(Resolver.restingThresh, 4);
    });

    test('the fields default to null, which means the Resolver defaults', () {
      final engine = Engine.create();
      expect(engine.restingThreshold, isNull);
      expect(engine.restingThresholdTangent, isNull);
      final tuned = Engine.create(EngineOptions(restingThreshold: 0.5, restingThresholdTangent: 2));
      expect(tuned.restingThreshold, 0.5);
      expect(tuned.restingThresholdTangent, 2);
      expect(Engine(restingThreshold: 1).restingThreshold, 1);
    });

    test('the threshold of a running engine can be changed', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(-30, 0, 60, 2000, BodyOptions(isStatic: true));
      final puck = Bodies.circle(38, 0, 18, BodyOptions(restitution: 1, friction: 0, frictionAir: 0));
      engine.world.add([wall, puck]);
      engine.restingThreshold = 0.0001;
      puck.setVelocity(Vector(-1, 0));
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      expect(puck.velocity.x, closeTo(1, 1e-6));
    });

    test('a restitution-1 ball that grazes a wall slowly keeps its speed with a low threshold', () {
      final engine = Engine.create(EngineOptions(restingThreshold: 0.0001));
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(200, 210, 4000, 20, BodyOptions(isStatic: true, restitution: 1, friction: 0));
      final ball = Bodies.circle(
        0,
        180,
        10,
        BodyOptions(restitution: 1, friction: 0, frictionStatic: 0, frictionAir: 0),
      );
      engine.world.add([wall, ball]);
      ball.setVelocity(Vector(6, 0.5)); // a shallow approach: half a unit per step towards the wall
      for (int i = 0; i < 120; i++) {
        engine.update();
      }

      expect(ball.velocity.x, closeTo(6, 1e-6));
      expect(ball.velocity.y, closeTo(-0.5, 1e-6));
      expect(ball.speed, closeTo(Vector(6, 0.5).magnitude(), 1e-6));
    });

    test('a slowed ball (Body.timeScale) bounces off a wall slowly with a low threshold as well', () {
      final engine = Engine.create(EngineOptions(restingThreshold: 0.01));
      engine.gravity.y = 0;
      final wall = Bodies.rectangle(-30, 0, 60, 2000, BodyOptions(isStatic: true));
      final puck = Bodies.circle(
        38,
        0,
        18,
        BodyOptions(restitution: 0.9, friction: 0, frictionAir: 0, timeScale: 0.25),
      );
      engine.world.add([wall, puck]);
      puck.setVelocity(Vector(-1, 0));
      for (int i = 0; i < 400; i++) {
        engine.update();
      }
      expect(puck.velocity.x, closeTo(0.9, 1e-6));
    });

    test('Resolver.solveVelocity takes the thresholds as optional arguments', () {
      final wall = Bodies.rectangle(-30, 0, 60, 2000, BodyOptions(isStatic: true));
      final puck = Bodies.circle(17, 0, 18, BodyOptions(restitution: 0.9, friction: 0, frictionAir: 0));
      puck.setVelocity(Vector(-1, 0));
      final pair = Pair(Detector.collides(wall, puck), 0);
      pair.update(pair.collision, 0);

      Resolver.preSolveVelocity([pair]);
      Resolver.solveVelocity([pair], 1, 0.01, 0.01);

      // Faster than the threshold of 0.1 per step: it bounces.
      expect(puck.position.x - puck.positionPrev.x, closeTo(0.9, 1e-9));
    });
  });
}
