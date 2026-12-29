// What an engine can be asked about the state of its world: whether everything has come to rest, and what is
// touching what.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  group('Engine.isAtRest', () {
    test('is true for an empty world and for a world of static bodies', () {
      final engine = Engine.create();
      expect(engine.isAtRest, isTrue);
      engine.world.add(Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true)));
      run(engine, 3);
      expect(engine.isAtRest, isTrue);
    });

    test('is false while a box falls and true once it lies on the floor', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(angle: 0.4));
      engine.world.add([floor, box]);

      run(engine, 20);
      expect(engine.isAtRest, isFalse);

      int settledAfter = 20;
      while (!engine.isAtRest && settledAfter < 600) {
        engine.update();
        settledAfter++;
      }
      expect(settledAfter, lessThan(400));
      expect(box.speed, lessThan(engine.restSpeed));
      expect(box.bounds.max.y, closeTo(300, 0.5));
    });

    test('a slow spin counts as movement', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      box.setAngularVelocity(0.02);
      run(engine, 2);
      expect(engine.isAtRest, isFalse);
    });

    test('sleeping bodies, kinematic bodies and frozen bodies do not count', () {
      final engine = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 280, 40, 40);
      final lift = Bodies.rectangle(600, 200, 100, 20, BodyOptions(isKinematic: true, velocity: Vector(0, -1)));
      final frozen = Bodies.rectangle(400, 100, 40, 40, BodyOptions(timeScale: 0));
      engine.world.add([floor, box, lift, frozen]);
      run(engine, 200);

      expect(box.isSleeping, isTrue);
      expect(engine.isAtRest, isTrue);
    });

    test('the thresholds can be set', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      box.setVelocity(Vector(0.5, 0));
      run(engine, 2);
      expect(engine.isAtRest, isFalse);

      engine.restSpeed = 1;
      expect(engine.isAtRest, isTrue);
    });
  });

  group('Engine.areTouching and Engine.bodiesTouching', () {
    ({Engine engine, Body floor, Body box, Body ball, Body far}) scene({bool enableSleeping = false}) {
      final engine = Engine.create(EngineOptions(enableSleeping: enableSleeping));
      final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true, label: 'floor'));
      final box = Bodies.rectangle(200, 280, 40, 40, BodyOptions(label: 'box'));
      final ball = Bodies.circle(200, 245, 15, BodyOptions(label: 'ball'));
      final far = Bodies.rectangle(600, 280, 40, 40, BodyOptions(label: 'far'));
      engine.world.add([floor, box, ball, far]);
      run(engine, 60);
      return (engine: engine, floor: floor, box: box, ball: ball, far: far);
    }

    test('a box on the floor touches the floor, in either order', () {
      final s = scene();
      expect(s.engine.areTouching(s.box, s.floor), isTrue);
      expect(s.engine.areTouching(s.floor, s.box), isTrue);
      expect(s.engine.areTouching(s.ball, s.box), isTrue);
      expect(s.engine.areTouching(s.ball, s.floor), isFalse);
      expect(s.engine.areTouching(s.box, s.far), isFalse);
      expect(s.engine.areTouching(s.box, s.box), isFalse);
    });

    test('bodiesTouching lists each neighbour once', () {
      final s = scene();
      expect(s.engine.bodiesTouching(s.box), unorderedEquals(<Body>[s.floor, s.ball]));
      expect(s.engine.bodiesTouching(s.ball), [s.box]);
      expect(s.engine.bodiesTouching(s.floor), unorderedEquals(<Body>[s.box, s.far]));
      expect(s.engine.bodiesTouching(Bodies.circle(0, 0, 5)), isEmpty);
    });

    test('a body that jumps off is no longer touching on the next step', () {
      final s = scene();
      s.ball.setVelocity(Vector(0, -8));
      s.engine.update();
      expect(s.engine.areTouching(s.ball, s.box), isFalse);
      expect(s.engine.bodiesTouching(s.ball), isEmpty);
    });

    test('sensors count', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final zone = Bodies.rectangle(200, 200, 200, 200, BodyOptions(isStatic: true, isSensor: true));
      final inside = Bodies.circle(220, 210, 10);
      final outside = Bodies.circle(500, 210, 10);
      engine.world.add([zone, inside, outside]);
      run(engine, 2);

      expect(engine.areTouching(inside, zone), isTrue);
      expect(engine.areTouching(outside, zone), isFalse);
      expect(engine.bodiesTouching(zone), [inside]);
    });

    test('bodies that have fallen asleep on each other are still touching', () {
      final s = scene(enableSleeping: true);
      run(s.engine, 300);
      expect(s.box.isSleeping && s.ball.isSleeping, isTrue, reason: 'test setup');

      expect(s.engine.areTouching(s.box, s.floor), isTrue);
      expect(s.engine.areTouching(s.ball, s.box), isTrue);
      expect(s.engine.bodiesTouching(s.box), unorderedEquals(<Body>[s.floor, s.ball]));
    });

    test('a compound body is asked about as a whole or part by part', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(400, 310, 1600, 20, BodyOptions(isStatic: true));
      final foot = Bodies.rectangle(200, 280, 40, 40);
      final head = Bodies.rectangle(200, 240, 40, 40);
      final player = Body.create(BodyOptions(parts: [foot, head]));
      final hat = Bodies.rectangle(200, 205, 30, 10);
      engine.world.add([floor, player, hat]);
      run(engine, 60);

      expect(engine.areTouching(player, floor), isTrue);
      expect(engine.areTouching(foot, floor), isTrue);
      expect(engine.areTouching(head, floor), isFalse);
      expect(engine.areTouching(hat, player), isTrue);
      expect(engine.areTouching(hat, foot), isFalse);
      expect(engine.bodiesTouching(player), unorderedEquals(<Body>[floor, hat]));
      expect(engine.bodiesTouching(head), [hat]);
      expect(engine.bodiesTouching(hat), [player], reason: 'the compound body, not its part');
    });

    test('a removed body touches nothing once the engine has stepped', () {
      final s = scene();
      s.engine.world.remove(s.box);
      s.engine.update();
      expect(s.engine.areTouching(s.box, s.floor), isFalse);
      expect(s.engine.bodiesTouching(s.floor), [s.far]);
    });
  });
}
