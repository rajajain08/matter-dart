// A grid puts every body into its buckets the first time it is used and the first time after `clear()`, whatever
// region the bodies still carry from another grid (`body.region`).
//
// Matter.js 0.17.1 (checked with node): a second engine created for a world that another engine has already run
// lets the resting box fall through the floor (y = 1686.68 after 120 updates).
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  test('a second engine created for a world that was already simulated still collides', () {
    final first = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    final ball = Bodies.circle(300, 280, 20);
    first.world.add([floor, box, ball]);
    for (int i = 0; i < 120; i++) {
      first.update();
    }
    expect(box.position.y, closeTo(280, 0.2), reason: 'test setup: the box rests on the floor');

    // For example: the app rebuilds its engine with other options and hands it the same world.
    final second = Engine.create(EngineOptions(world: first.world, enableSleeping: true));
    for (int i = 0; i < 120; i++) {
      second.update();
    }

    expect(box.position.y, closeTo(280, 0.5));
    expect(ball.position.y, closeTo(280, 0.5));
  });

  test('Grid.clear() on a running engine does not switch collisions off', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, box]);
    for (int i = 0; i < 120; i++) {
      engine.update();
    }

    engine.grid.clear();
    expect(engine.grid.buckets, isEmpty);
    for (int i = 0; i < 120; i++) {
      engine.update();
    }

    expect(box.position.y, closeTo(280, 0.5));
  });

  test('replacing the grid of a running engine keeps collisions working', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final boxes = [for (int i = 0; i < 5; i++) Bodies.rectangle(60.0 + i * 70, 280, 40, 40)];
    engine.world.add([floor, ...boxes]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    engine.grid = Grid(bucketWidth: 96, bucketHeight: 96);
    for (int i = 0; i < 120; i++) {
      engine.update();
    }

    for (final Body box in boxes) {
      expect(box.position.y, closeTo(280, 0.5));
    }
  });
}
