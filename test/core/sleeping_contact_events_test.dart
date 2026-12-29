// A contact does not end because its bodies fall asleep, and does not start again when they wake up still touching.
//
// Matter.js 0.17.1 (checked with node, first scene): `collisionEnd` for zone-box and floor-box at update 88, while the
// box lies asleep inside the zone, and a new `collisionStart` when it is woken.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  test('a box that falls asleep inside a static sensor zone is still in it', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true, label: 'floor'));
    final zone = Bodies.rectangle(200, 250, 200, 100, BodyOptions(isStatic: true, isSensor: true, label: 'zone'));
    final box = Bodies.rectangle(200, 200, 40, 40, BodyOptions(label: 'box'));
    engine.world.add([floor, zone, box]);

    // Zone tracking as in the cookbook.
    final Set<String> inside = {};
    final List<String> ended = [];
    engine.onCollisionStart((pairs) {
      for (final Pair pair in pairs) {
        if (pair.involves(zone)) inside.add(pair.other(zone)!.label);
      }
    });
    engine.onCollisionEnd((pairs) {
      for (final Pair pair in pairs) {
        ended.add('${pair.bodyA.label}-${pair.bodyB.label}');
        if (pair.involves(zone)) inside.remove(pair.other(zone)!.label);
      }
    });
    for (int i = 0; i < 300; i++) {
      engine.update();
    }

    expect(box.isSleeping, isTrue, reason: 'test setup: the box is asleep');
    expect(ended, isEmpty);
    expect(inside, contains('box'));
  });

  test('a box that never leaves the floor gets one collisionStart, however often it sleeps and wakes', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, box]);

    int starts = 0, ends = 0, activeSteps = 0;
    engine
      ..onCollisionStart((pairs) => starts += pairs.length)
      ..onCollisionEnd((pairs) => ends += pairs.length)
      ..onCollisionActive((pairs) => activeSteps++);

    for (int round = 0; round < 3; round++) {
      for (int i = 0; i < 200; i++) {
        engine.update();
      }
      expect(box.isSleeping, isTrue, reason: 'round $round');
      final int activeWhileAsleep = activeSteps;
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(activeSteps, activeWhileAsleep, reason: 'nothing is reported for a sleeping contact');
      Sleeping.set(box, false);
    }
    engine.update();

    expect(starts, 1);
    expect(ends, 0);
    expect(engine.pairs.list.single.isActive, isTrue);
  });

  test('the contact is on hold while the body sleeps, and active again when it wakes', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, box]);
    for (int i = 0; i < 200; i++) {
      engine.update();
    }

    final Pair pair = engine.pairs.list.single;
    expect(pair.isSuspended, isTrue);
    expect(pair.isActive, isFalse);

    Sleeping.set(box, false);
    engine.update();
    expect(pair.isSuspended, isFalse);
    expect(pair.isActive, isTrue);
  });

  test('a sleeping body that is lifted out of a zone is reported as having left it', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 2000, 20, BodyOptions(isStatic: true, label: 'floor'));
    final zone = Bodies.rectangle(200, 250, 200, 100, BodyOptions(isStatic: true, isSensor: true, label: 'zone'));
    final box = Bodies.rectangle(200, 280, 40, 40, BodyOptions(label: 'box'));
    engine.world.add([floor, zone, box]);
    final List<String> ended = [];
    engine.onCollisionEnd((pairs) => ended.addAll(pairs.map((pair) => '${pair.bodyA.label}-${pair.bodyB.label}')));
    for (int i = 0; i < 200; i++) {
      engine.update();
    }
    expect(box.isSleeping, isTrue);

    box.setPosition(Vector(900, 280)); // wakes it, well outside the zone
    for (int i = 0; i < 5; i++) {
      engine.update();
    }

    expect(ended, contains('zone-box'));
  });

  test('a sleeping body that is removed from the world ends its contacts', () {
    for (final bool enableSleeping in [true, false]) {
      final engine = Engine.create(EngineOptions(enableSleeping: enableSleeping));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 280, 40, 40);
      engine.world.add([floor, box]);
      int ends = 0;
      engine.onCollisionEnd((pairs) => ends += pairs.length);
      for (int i = 0; i < 100; i++) {
        engine.update();
      }
      Sleeping.set(box, true);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(ends, 0, reason: 'sleeping enabled: $enableSleeping');

      engine.world.remove(box);
      for (int i = 0; i < 3; i++) {
        engine.update();
      }

      expect(ends, 1, reason: 'sleeping enabled: $enableSleeping');
    }
  });

  test('two boxes that fall asleep side by side and are then pulled apart report the end of their contact', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    final floor = Bodies.rectangle(200, 310, 2000, 20, BodyOptions(isStatic: true, label: 'floor'));
    final left = Bodies.rectangle(180, 280, 40, 40, BodyOptions(label: 'left'));
    final right = Bodies.rectangle(219.9, 280, 40, 40, BodyOptions(label: 'right'));
    engine.world.add([floor, left, right]);
    final List<String> ended = [];
    engine.onCollisionEnd((pairs) => ended.addAll(pairs.map((pair) => '${pair.bodyA.label}-${pair.bodyB.label}')));
    for (int i = 0; i < 300; i++) {
      engine.update();
    }
    expect(left.isSleeping && right.isSleeping, isTrue, reason: 'test setup');
    expect(ended, isEmpty);

    right.setPosition(Vector(600, 280));
    Sleeping.set(left, false);
    for (int i = 0; i < 5; i++) {
      engine.update();
    }

    expect(ended, contains('left-right'));
  });
}
