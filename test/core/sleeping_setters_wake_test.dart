// Whatever the application does to a sleeping body wakes it: moving it, giving it a velocity, a force or an impulse.
// A change of the engine's gravity wakes every sleeper.
//
// Matter.js 0.17.1 (checked with node): `Body.setVelocity` on a sleeping ball leaves it asleep and unmoved, and a
// sleeping box moved with `Body.setPosition` is not found by the broadphase at its new place (a box dropped onto it
// ends on the floor inside it).
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  ({Engine engine, Body floor, Body body}) asleep({bool ball = false}) {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true));
    final Body body = ball ? Bodies.circle(200, 280, 20) : Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, body]);
    for (int i = 0; i < 300; i++) {
      engine.update();
    }
    expect(body.isSleeping, isTrue, reason: 'test setup: the body is asleep');
    return (engine: engine, floor: floor, body: body);
  }

  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  test('setVelocity launches a ball that has fallen asleep', () {
    final s = asleep(ball: true);
    final double startX = s.body.position.x;

    s.body.setVelocity(Vector(5, -5));
    expect(s.body.isSleeping, isFalse);
    run(s.engine, 60);

    expect(s.body.position.x - startX, greaterThan(50));
  });

  test('setAngularVelocity sets a sleeping ball rolling', () {
    final s = asleep(ball: true);
    final double startX = s.body.position.x;

    s.body.setAngularVelocity(0.2);
    expect(s.body.isSleeping, isFalse);
    run(s.engine, 60);

    expect((s.body.position.x - startX).abs(), greaterThan(5));
  });

  test('setSpeed, applyForce and applyImpulse wake', () {
    for (final void Function(Body body) act in <void Function(Body)>[
      (body) => body.setSpeed(0),
      (body) => body.applyForce(body.position, Vector(0, -0.01)),
      (body) => body.applyImpulse(Vector(0, -1)),
    ]) {
      final s = asleep();
      act(s.body);
      expect(s.body.isSleeping, isFalse);
    }
  });

  test('setPosition, translate, setAngle and rotate wake', () {
    for (final void Function(Body body) act in <void Function(Body)>[
      (body) => body.setPosition(Vector(500, 100)),
      (body) => body.translate(Vector(0, -50)),
      (body) => body.setAngle(0.5),
      (body) => body.rotate(0.5),
      (body) => body.rotate(0.5, Vector(0, 0)),
      (body) => body.scale(1.5, 1.5),
      (body) => body.setVertices(Bodies.rectangle(0, 0, 60, 20).vertices),
    ]) {
      final s = asleep();
      act(s.body);
      expect(s.body.isSleeping, isFalse);
    }
  });

  test('a sleeping box lifted into the air falls back down', () {
    final s = asleep();

    s.body.setPosition(Vector(200, 100));
    run(s.engine, 200);

    expect(s.body.position.y, closeTo(280, 0.5));
  });

  test('a sleeping box moved with setPosition is solid at its new place', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(100, 280, 40, 40);
    final shelf = Bodies.rectangle(600, 100, 60, 10, BodyOptions(isStatic: true));
    final dropped = Bodies.rectangle(600, 85, 20, 20, BodyOptions(sleepThreshold: 0));
    engine.world.add([floor, box, shelf, dropped]);
    run(engine, 300);
    expect(box.isSleeping, isTrue, reason: 'test setup: the box is asleep');

    // Put the box under the shelf, then let the small box on the shelf drop onto it. (Opening the shelf through
    // its collision filter does not touch the world's structure, so the grid is not rebuilt for another reason.)
    box.setPosition(Vector(600, box.position.y));
    shelf.collisionFilter.mask = 0;
    run(engine, 200);

    expect(dropped.bounds.max.y, lessThanOrEqualTo(box.bounds.min.y + 1));
  });

  test('a body created asleep stays asleep until something wakes it, and keeps the velocity it was given', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    engine.gravity.y = 0;
    final box = Bodies.rectangle(
      200,
      200,
      40,
      40,
      BodyOptions(isSleeping: true, velocity: Vector(3, 0), frictionAir: 0),
    );
    final compound = Body.create(
      BodyOptions(
        parts: [Bodies.rectangle(400, 200, 40, 40), Bodies.rectangle(440, 200, 40, 40)],
        isSleeping: true,
        angle: 0.3,
      ),
    );
    engine.world.add([box, compound]);
    expect(box.isSleeping, isTrue);
    expect(compound.isSleeping, isTrue);
    run(engine, 30);
    expect(box.position.x, 200);

    Sleeping.set(box, false);
    run(engine, 10);
    expect(box.position.x, closeTo(230, 1e-9));
  });

  group('a change of gravity', () {
    ({Engine engine, List<Body> boxes}) pile() {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add([
        Bodies.rectangle(200, 410, 440, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(200, -10, 440, 20, BodyOptions(isStatic: true)),
        Bodies.rectangle(-10, 200, 20, 440, BodyOptions(isStatic: true)),
        Bodies.rectangle(410, 200, 20, 440, BodyOptions(isStatic: true)),
      ]);
      final boxes = [for (int i = 0; i < 5; i++) Bodies.rectangle(60.0 + i * 60, 380, 40, 40)];
      engine.world.add(boxes);
      run(engine, 300);
      expect(boxes.every((box) => box.isSleeping), isTrue, reason: 'test setup: all asleep');
      return (engine: engine, boxes: boxes);
    }

    test('turned upside down: the sleepers fall to the ceiling', () {
      final s = pile();
      s.engine.gravity.y = -1;
      run(s.engine, 300);
      for (final Body box in s.boxes) {
        expect(box.position.y, closeTo(20, 1));
      }
    });

    test('tilted sideways, or made stronger through its scale: the sleepers wake', () {
      for (final void Function(Engine engine) change in <void Function(Engine)>[
        (engine) => engine.gravity.x = 0.5,
        (engine) => engine.gravity.scale = 0.002,
      ]) {
        final s = pile();
        change(s.engine);
        s.engine.update();
        expect(s.boxes.every((box) => !box.isSleeping), isTrue);
      }
    });

    test('left alone: nobody is woken, also not on the first update of an engine', () {
      final s = pile();
      run(s.engine, 100);
      expect(s.boxes.every((box) => box.isSleeping), isTrue);

      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.gravity.y = 0.5; // set before the first update: not a change
      final sleeper = Bodies.rectangle(200, 200, 40, 40, BodyOptions(isSleeping: true));
      engine.world.add(sleeper);
      run(engine, 5);
      expect(sleeper.isSleeping, isTrue);
    });
  });
}
