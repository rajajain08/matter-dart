import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A ball above a thin shelf (top at y = 294) above a floor (top at y = 480).
({Engine engine, Body ball, Body shelf, Body floor}) _scene() {
  final engine = Engine.create();
  final ball = Bodies.circle(200, 200, 15);
  final shelf = Bodies.rectangle(200, 300, 200, 12, BodyOptions(isStatic: true));
  final floor = Bodies.rectangle(200, 500, 1200, 40, BodyOptions(isStatic: true));
  engine.world.add([ball, shelf, floor]);
  return (engine: engine, ball: ball, shelf: shelf, floor: floor);
}

void _run(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update(1000 / 60);
  }
}

void main() {
  group('switching a contact off', () {
    test('without a listener the ball lands on the shelf', () {
      final scene = _scene();
      _run(scene.engine, 240);
      expect(scene.ball.position.y, closeTo(279, 1.5));
    });

    test('onBeforeSolve is given the colliding pairs before they are solved, in every step', () {
      final scene = _scene();
      int calls = 0;
      scene.engine.onBeforeSolve((pairs) {
        calls++;
        for (final pair in pairs) {
          expect(pair.isActive, isTrue);
          if (pair.involves(scene.shelf)) pair.isEnabled = false;
        }
      });
      _run(scene.engine, 240);
      expect(calls, greaterThan(100));
      expect(scene.ball.position.y, closeTo(465, 1.5), reason: 'through the shelf, onto the floor');
    });

    test('isEnabled lasts for one step', () {
      final scene = _scene();
      int switchedOff = 0;
      scene.engine.onCollisionStart((pairs) {
        for (final pair in pairs.where((Pair p) => p.involves(scene.shelf))) {
          pair.isEnabled = false;
          switchedOff++;
        }
      });
      _run(scene.engine, 240);
      expect(switchedOff, 1);
      expect(scene.ball.position.y, closeTo(279, 1.5), reason: 'caught in the next step');
    });

    test('disableUntilSeparated lets the bodies pass, and they collide again the next time they meet', () {
      final scene = _scene();
      bool first = true;
      scene.engine.onCollisionStart((pairs) {
        for (final pair in pairs.where((Pair p) => p.involves(scene.shelf))) {
          if (first) pair.disableUntilSeparated();
          first = false;
        }
      });
      _run(scene.engine, 240);
      expect(scene.ball.position.y, closeTo(465, 1.5), reason: 'through the shelf');

      scene.ball
        ..setPosition(Vector(200, 200))
        ..setVelocity(Vector(0, 0));
      _run(scene.engine, 240);
      expect(scene.ball.position.y, closeTo(279, 1.5), reason: 'held the second time');
    });

    test('a pair that is switched off is reported from start to end, and nothing changes the motion', () {
      final engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0)));
      final ball = Bodies.circle(0, 3, 10, BodyOptions(frictionAir: 0));
      final block = Bodies.rectangle(200, 0, 100, 100, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(0, 200, 20, 20, BodyOptions(frictionAir: 0));
      final crate = Bodies.rectangle(200, 200, 60, 60, BodyOptions(frictionAir: 0));
      engine.world.add([ball, block, box, crate]);
      int started = 0, active = 0, ended = 0;
      engine.onCollisionStart((pairs) => started += pairs.length);
      engine.onCollisionActive((pairs) => active += pairs.length);
      engine.onCollisionEnd((pairs) => ended += pairs.length);
      engine.on('beforeSolve', (event) {
        for (final Pair pair in event['pairs'] as List<Pair>) {
          pair.isEnabled = false;
        }
      });
      ball.setVelocity(Vector(4, 0));
      box.setVelocity(Vector(4, 0));
      _run(engine, 120);

      expect(ball.position.x, closeTo(480, 1e-6));
      expect(ball.position.y, closeTo(3, 1e-9));
      expect(box.position.x, closeTo(480, 1e-6));
      expect(crate.position.x, closeTo(200, 1e-9), reason: 'the crate was not pushed');
      expect(started, 2);
      expect(ended, 2);
      expect(active, greaterThan(20));
    });

    test('the function onBeforeSolve returns removes the listener', () {
      final scene = _scene();
      int calls = 0;
      final void Function() cancel = scene.engine.onBeforeSolve((pairs) => calls++);
      _run(scene.engine, 120);
      final int before = calls;
      expect(before, greaterThan(0));
      cancel();
      _run(scene.engine, 60);
      expect(calls, before);
    });
  });
}
