// A pair reads the compound bodies its two parts belong to every time it collides, so that a body which joins or
// leaves a compound body while it is touching something goes on being pushed out of what it touches.
//
// Matter.js 0.17.1 gives the same results (checked with node): the released parts stay at y = 280.02 and 280.04,
// the welded body at y = 280.05.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  Body addFloor(Engine engine) {
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    engine.world.add(floor);
    return floor;
  }

  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  test('the parts of a compound body that is broken up on the floor keep resting on the floor', () {
    final engine = Engine.create();
    addFloor(engine);
    final left = Bodies.rectangle(180, 280, 40, 40);
    final right = Bodies.rectangle(220, 280, 40, 40);
    final compound = Body.create(BodyOptions(parts: [left, right]));
    engine.world.add(compound);
    run(engine, 60);
    expect(compound.position.y, closeTo(280, 0.2), reason: 'test setup: the compound rests on the floor');

    // Break it up: the two halves become bodies of their own.
    engine.world.remove(compound);
    left.setParts([left]);
    right.setParts([right]);
    engine.world.add([left, right]);
    run(engine, 120);

    expect(left.position.y, closeTo(280, 0.5));
    expect(right.position.y, closeTo(280, 0.5));
  });

  test('two boxes resting on the floor that are welded into a compound body keep resting on the floor', () {
    final engine = Engine.create();
    addFloor(engine);
    final left = Bodies.rectangle(180, 280, 40, 40);
    final right = Bodies.rectangle(220.5, 280, 40, 40);
    engine.world.add([left, right]);
    run(engine, 60);
    expect(left.position.y, closeTo(280, 0.2), reason: 'test setup: the boxes rest on the floor');

    engine.world.remove([left, right]);
    final compound = Body.create(BodyOptions(parts: [left, right]));
    engine.world.add(compound);
    run(engine, 120);

    expect(compound.position.y, closeTo(280, 0.5));
  });

  test('parentA and parentB name the compound body after a part has joined it', () {
    final engine = Engine.create();
    final floor = addFloor(engine);
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add(box);
    run(engine, 30);
    final Pair pair = engine.pairs.list.single;
    expect(pair.other(floor), same(box));

    engine.world.remove(box);
    final compound = Body.create(BodyOptions(parts: [box, Bodies.rectangle(240, 280, 40, 40)]));
    engine.world.add(compound);
    run(engine, 2);

    expect(pair.other(floor), same(compound));
    expect(pair.involves(compound), isTrue);
  });

  group('a compound body that is a sensor', () {
    // Matter.js 0.17.1 looks at the two parts only, so there such a body rests on the floor (y = 279.97).
    test('created with isSensor: true reports sensor pairs and falls through the floor', () {
      final engine = Engine.create();
      addFloor(engine);
      final compound = Body.create(
        BodyOptions(parts: [Bodies.rectangle(180, 200, 40, 40), Bodies.rectangle(220, 200, 40, 40)], isSensor: true),
      );
      engine.world.add(compound);

      final List<bool> sensorFlags = [];
      engine.onCollisionStart((pairs) => sensorFlags.addAll(pairs.map((pair) => pair.isSensor)));
      run(engine, 200);

      expect(sensorFlags, isNotEmpty, reason: 'test setup: the body reached the floor');
      expect(sensorFlags, everyElement(isTrue));
      expect(compound.position.y, greaterThan(400));
    });

    test('made a sensor part by part works as before', () {
      final engine = Engine.create();
      addFloor(engine);
      final solid = Bodies.rectangle(180, 200, 40, 40);
      final feeler = Bodies.rectangle(180, 245, 40, 10, BodyOptions(isSensor: true));
      final compound = Body.create(BodyOptions(parts: [solid, feeler]));
      engine.world.add(compound);
      run(engine, 200);

      // The solid part rests on the floor (its lower edge at 300); the feeler hangs into it.
      expect(solid.bounds.max.y, closeTo(300, 0.5));
    });
  });
}
