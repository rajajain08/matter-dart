// A force applied from a collision listener, which runs in the middle of an update, acts during the next update:
// in all of its sub-steps, like any force the application applies between updates.
//
// Matter.js 0.17.1 (checked with node) clears the force buffers after its collision events, so there a force applied
// in a collisionStart listener does nothing: the box stays at x = 200.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  /// A box lands on the floor; the first time it touches, [kick] is called. Returns how far it then slid.
  double slide({required int subSteps, required void Function(Engine engine, Body box) arrange}) {
    final engine = Engine.create(EngineOptions(subSteps: subSteps));
    final floor = Bodies.rectangle(200, 310, 8000, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 200, 40, 40);
    engine.world.add([floor, box]);
    arrange(engine, box);
    for (int i = 0; i < 120; i++) {
      engine.update();
    }
    return box.position.x - 200;
  }

  void kickFromListener(Engine engine, Body box) {
    bool applied = false;
    engine.onCollisionStart((pairs) {
      if (applied) return;
      applied = true;
      box.applyForce(box.position, Vector(0.05, 0));
    });
  }

  void kickBeforeTheNextUpdate(Engine engine, Body box) {
    bool touched = false, applied = false;
    engine.onCollisionStart((pairs) => touched = true);
    engine.onBeforeUpdate(() {
      if (touched && !applied) {
        applied = true;
        box.applyForce(box.position, Vector(0.05, 0));
      }
    });
  }

  for (final int subSteps in [1, 2, 4]) {
    test('a force applied in a collisionStart listener moves the body (sub-steps: $subSteps)', () {
      final double moved = slide(subSteps: subSteps, arrange: kickFromListener);
      expect(moved, greaterThan(20));
      // As far as the same force applied at the start of the update that follows.
      expect(moved, closeTo(slide(subSteps: subSteps, arrange: kickBeforeTheNextUpdate), 1e-6));
    });
  }

  test('the force acts for one update only', () {
    final engine = Engine.create(EngineOptions(subSteps: 2));
    engine.gravity.y = 0;
    final sensor = Bodies.rectangle(200, 200, 100, 100, BodyOptions(isStatic: true, isSensor: true));
    final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(frictionAir: 0));
    engine.world.add([sensor, box]);

    bool applied = false;
    engine.onCollisionStart((pairs) {
      if (applied) return;
      applied = true;
      box.applyForce(box.position, Vector(0.016, 0));
    });
    engine.update(); // the contact starts; the force waits
    expect(box.velocity.x, 0);
    engine.update(); // the force acts: F / m * delta^2 = 0.016 / 1.6 * 277.8 = 2.778 per step
    final double speed = box.velocity.x;
    expect(speed, closeTo(2.7778, 1e-3));
    engine.update();
    expect(box.velocity.x, closeTo(speed, 1e-9), reason: 'no further push');
    expect(box.force.x, 0);
  });

  test('a force applied between updates still acts in every sub-step and is then cleared', () {
    for (final int subSteps in [1, 3]) {
      final engine = Engine.create(EngineOptions(subSteps: subSteps));
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);

      box.applyForce(box.position, Vector(0.016, 0));
      engine.update();

      expect(box.velocity.x, closeTo(2.7778, 1e-3), reason: 'sub-steps: $subSteps');
      expect(box.force.x, 0);
      expect(box.torque, 0);
    }
  });

  test('a force applied in an afterUpdate listener acts during the next update', () {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(frictionAir: 0));
    engine.world.add(box);
    bool applied = false;
    engine.onAfterUpdate(() {
      if (!applied) box.applyForce(box.position, Vector(0.016, 0));
      applied = true;
    });

    engine.update();
    expect(box.velocity.x, 0);
    engine.update();
    expect(box.velocity.x, closeTo(2.7778, 1e-3));
  });

  test('a body added from a listener in the middle of an update is not given a stale force', () {
    final engine = Engine.create(EngineOptions(subSteps: 4));
    engine.gravity.y = 0;
    final sensor = Bodies.rectangle(200, 200, 100, 100, BodyOptions(isStatic: true, isSensor: true));
    final trigger = Bodies.rectangle(200, 200, 40, 40);
    final late = Bodies.rectangle(600, 200, 40, 40, BodyOptions(frictionAir: 0));
    engine.world.add([sensor, trigger]);
    engine.onCollisionStart((pairs) {
      if (!engine.world.bodies.contains(late)) engine.world.add(late);
    });

    for (int i = 0; i < 10; i++) {
      engine.update();
    }

    expect(late.position.x, 600);
    expect(late.velocity.x, 0);
  });
}
