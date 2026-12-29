import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('pairs of bodies removed while asleep', () {
    ({Engine engine, Body floor, List<Body> boxes}) restingBoxes() {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(400, 310, 900, 20, BodyOptions(isStatic: true));
      final boxes = [for (int i = 0; i < 10; i++) Bodies.rectangle(60.0 + i * 70, 280, 40, 40)];
      engine.world.add([floor, ...boxes]);
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      return (engine: engine, floor: floor, boxes: boxes);
    }

    test('are discarded instead of being kept for ever', () {
      final scene = restingBoxes();
      final engine = scene.engine;
      expect(scene.boxes.every((box) => box.isSleeping), isTrue, reason: 'test setup: everything is asleep');
      expect(engine.pairs.list, hasLength(10));

      engine.world.remove(scene.boxes);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }

      expect(engine.pairs.list, isEmpty);
      expect(engine.pairs.table, isEmpty);
    });

    test('do not pile up when bodies are spawned and removed again and again', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      engine.world.add(Bodies.rectangle(400, 310, 900, 20, BodyOptions(isStatic: true)));

      for (int round = 0; round < 5; round++) {
        final boxes = [for (int i = 0; i < 10; i++) Bodies.rectangle(60.0 + i * 70, 280, 40, 40)];
        engine.world.add(boxes);
        for (int i = 0; i < 300; i++) {
          engine.update();
        }
        engine.world.remove(boxes);
        for (int i = 0; i < 100; i++) {
          engine.update();
        }
      }

      expect(engine.pairs.list, isEmpty);
      expect(engine.pairs.table, isEmpty);
    });

    test('a sleeping body that is removed is awake when it comes back', () {
      final scene = restingBoxes();
      final engine = scene.engine;
      final Body box = scene.boxes.first;

      engine.world.remove(box);
      engine.update();
      expect(box.isSleeping, isFalse);

      // Put it back in mid-air: it must fall instead of hanging there asleep.
      box.setPosition(Vector(60, 100));
      engine.world.add(box);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      expect(box.position.y, greaterThan(120));
    });

    test('the pairs of a body put to sleep by hand expire too, in an engine without sleeping', () {
      // `Sleeping.set(body, true)` works whether or not the engine has sleeping enabled.
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 280, 40, 40);
      engine.world.add([floor, box]);
      for (int i = 0; i < 60; i++) {
        engine.update();
      }

      Sleeping.set(box, true);
      for (int i = 0; i < 10; i++) {
        engine.update();
      }
      expect(engine.pairs.list, hasLength(1), reason: 'test setup: the contact is kept while the body sleeps');

      engine.world.remove(box);
      for (int i = 0; i < 600; i++) {
        engine.update();
      }

      expect(engine.pairs.list, isEmpty);
      expect(engine.pairs.table, isEmpty);
    });

    test('a sleeping stack left behind by a removed neighbour keeps its own pairs', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(400, 310, 900, 20, BodyOptions(isStatic: true));
      final stay = Bodies.rectangle(200, 280, 40, 40);
      final go = Bodies.rectangle(500, 280, 40, 40);
      engine.world.add([floor, stay, go]);
      for (int i = 0; i < 300; i++) {
        engine.update();
      }

      engine.world.remove(go);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }

      expect(stay.isSleeping, isTrue, reason: 'nothing it touched was removed');
      expect(engine.pairs.list.single.involves(stay), isTrue);
      expect(stay.position.y, closeTo(280, 1));
    });
  });
}
