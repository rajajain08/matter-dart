// A static body that is moving (moved by hand with a velocity, kinematic, or a conveyor belt) wakes the sleeping
// bodies it touches or carries, and a sleeper whose static support moves away or is released wakes up too.
//
// Matter.js 0.17.1 (checked with node): the paddle ends at x = 400 with the box still asleep at x = 300, and the box
// stays asleep in the air when the lift goes down.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Engine sleepingEngine() => Engine.create(EngineOptions(enableSleeping: true));

  void settle(Engine engine) {
    for (int i = 0; i < 300; i++) {
      engine.update();
    }
  }

  test('a static paddle moved with setPosition(..., true) pushes a sleeping box out of its way', () {
    final engine = sleepingEngine();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(300, 280, 40, 40);
    final paddle = Bodies.rectangle(100, 280, 20, 40, BodyOptions(isStatic: true));
    engine.world.add([floor, box, paddle]);
    settle(engine);
    expect(box.isSleeping, isTrue, reason: 'test setup: the box is asleep');

    // Sweep the paddle from x = 100 to x = 400, right across the box at x = 300.
    for (int i = 0; i < 150; i++) {
      paddle.setPosition(Vector(paddle.position.x + 2, paddle.position.y), true);
      engine.update();
    }

    expect(box.position.x, greaterThan(400));
  });

  test('a kinematic pusher wakes a sleeping pile and shoves it along', () {
    final engine = sleepingEngine();
    final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true));
    final boxes = [
      for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++) Bodies.rectangle(300.0 + column * 41, 280.0 - row * 40, 40, 40),
    ];
    final pusher = Bodies.rectangle(100, 250, 20, 100, BodyOptions(isKinematic: true));
    engine.world.add([floor, ...boxes, pusher]);
    settle(engine);
    expect(boxes.every((box) => box.isSleeping), isTrue, reason: 'test setup: the pile is asleep');

    pusher.setVelocity(Vector(2, 0));
    for (int i = 0; i < 200; i++) {
      engine.update();
    }

    expect(pusher.position.x, closeTo(500, 1e-6));
    for (final Body box in boxes) {
      expect(box.position.x, greaterThan(510), reason: 'every box is ahead of the pusher');
    }
  });

  test('a sleeping box follows the static lift it stands on when the lift goes down', () {
    final engine = sleepingEngine();
    final lift = Bodies.rectangle(200, 310, 200, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([lift, box]);
    settle(engine);
    expect(box.isSleeping, isTrue, reason: 'test setup: the box is asleep');
    final double startY = box.position.y;

    for (int i = 0; i < 100; i++) {
      lift.setPosition(Vector(200, lift.position.y + 1), true);
      engine.update();
    }
    for (int i = 0; i < 30; i++) {
      engine.update();
    }

    expect(box.position.y - startY, closeTo(100, 1));
  });

  test('a sleeping box is carried along when the static platform under it starts to move sideways', () {
    final engine = sleepingEngine();
    final platform = Bodies.rectangle(200, 310, 200, 20, BodyOptions(isStatic: true, friction: 1));
    final box = Bodies.rectangle(200, 280, 40, 40, BodyOptions(friction: 1, frictionStatic: 2));
    engine.world.add([platform, box]);
    settle(engine);
    expect(box.isSleeping, isTrue);

    for (int i = 0; i < 100; i++) {
      platform.setPosition(Vector(platform.position.x + 1.5, platform.position.y), true);
      engine.update();
    }

    expect(box.position.x - platform.position.x, closeTo(0, 12));
  });

  test('a box on a conveyor belt does not stay asleep', () {
    final engine = sleepingEngine();
    final belt = Bodies.rectangle(2000, 310, 6000, 20, BodyOptions(isStatic: true, friction: 1));
    final box = Bodies.rectangle(100, 280, 40, 40, BodyOptions(friction: 1, frictionStatic: 2));
    engine.world.add([belt, box]);
    settle(engine);
    expect(box.isSleeping, isTrue, reason: 'test setup: asleep on the belt while it stands still');

    belt.setVelocity(Vector(2, 0));
    for (int i = 0; i < 120; i++) {
      engine.update();
    }

    expect(box.isSleeping, isFalse);
    expect(box.position.x, greaterThan(250));
  });

  test('a sleeping box falls with a platform that is switched from static to dynamic', () {
    // (In Matter.js 0.17.1 static bodies fall asleep themselves, so there the released platform never falls.)
    final engine = sleepingEngine();
    final platform = Bodies.rectangle(200, 310, 200, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([platform, box]);
    settle(engine);
    expect(box.isSleeping, isTrue, reason: 'test setup: the box is asleep');
    final double startY = box.position.y;

    platform.setStatic(false);
    for (int i = 0; i < 200; i++) {
      engine.update();
    }

    expect(platform.position.y, greaterThan(1000), reason: 'test setup: the platform fell away');
    expect(box.position.y - startY, greaterThan(1000));
  });

  test('a static body that does not move wakes nothing', () {
    final engine = sleepingEngine();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final wall = Bodies.rectangle(260.05, 280, 20, 40, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(230, 280, 40, 40);
    engine.world.add([floor, wall, box]);
    settle(engine);
    expect(box.isSleeping, isTrue);

    // Teleported without a velocity: it is somewhere else, but it is not moving.
    wall.setPosition(Vector(600, 280));
    int awake = 0;
    for (int i = 0; i < 120; i++) {
      engine.update();
      if (!box.isSleeping) awake++;
    }

    expect(awake, 0);
  });
}
