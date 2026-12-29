import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A closed box, 1000 x 700 inside, with walls 50 units thick: nothing in it has any way out except through a wall.
const double _width = 1000, _height = 700;

List<Body> _box() => [
  Bodies.rectangle(_width / 2, _height + 25, _width + 100, 50, BodyOptions(isStatic: true)),
  Bodies.rectangle(_width / 2, -25, _width + 100, 50, BodyOptions(isStatic: true)),
  Bodies.rectangle(-25, _height / 2, 50, _height, BodyOptions(isStatic: true)),
  Bodies.rectangle(_width + 25, _height / 2, 50, _height, BodyOptions(isStatic: true)),
];

/// Drops [count] circles (radius 6 to 14) into the box and runs [steps] steps. Returns how many ended with their
/// centre inside a wall or beyond it, and how many are awake at the end.
({int lost, int awake}) _pile(int count, {required bool sleeping, required int steps, int subSteps = 1}) {
  final rng = math.Random(6);
  final List<Body> circles = List<Body>.generate(count, (int i) {
    final double x = 40 + rng.nextDouble() * (_width - 80), y = 40 + rng.nextDouble() * (_height - 200);
    return Bodies.circle(x, y, 6 + rng.nextDouble() * 8, BodyOptions(restitution: 0.4, friction: 0.05));
  });
  final engine = Engine.create(EngineOptions(enableSleeping: sleeping, subSteps: subSteps));
  engine.world.add([..._box(), ...circles]);
  for (int i = 0; i < steps; i++) {
    engine.update(1000 / 60);
  }
  bool outside(Body b) => b.position.x < 0 || b.position.x > _width || b.position.y < 0 || b.position.y > _height;
  return (lost: circles.where(outside).length, awake: circles.where((Body b) => !b.isSleeping).length);
}

void main() {
  group('a large pile of circles stays in its box', () {
    test('with sleeping off, at any size up to an overfull box', () {
      expect(_pile(1200, sleeping: false, steps: 600).lost, 0);
      // 2000 of these circles have 94% of the area of the box: more than circles can pack. They are squeezed for
      // good, and still none is pushed out.
      expect(_pile(2000, sleeping: false, steps: 400).lost, 0);
    });

    test('with sleeping on, a pile of 800 stays in and all of it falls asleep within twenty seconds', () {
      // After ten seconds 228 are still awake, after fifteen 72, after twenty none.
      final run = _pile(800, sleeping: true, steps: 1200);
      expect(run.lost, 0);
      expect(run.awake, 0);
    });

    test('with sleeping on, a pile of 1200 and a pile of 1750 stay in too', () {
      // Before, 2 of the 1200 and 6 of the 1750 ended inside or beyond a wall. A sleeping circle cannot be moved, so
      // the circles of a deep pile fall asleep pressed into each other; when one wakes among sleepers it alone is
      // pushed out of all of them at once, often straight into a wall. Now the solver never moves a circle further
      // in one step than its radius less a unit, and one that lies on a face of a static body ends every step with
      // its centre in front of that face.
      expect(_pile(1200, sleeping: true, steps: 900).lost, 0, reason: '1200 circles, the box 56% full');
      expect(_pile(1750, sleeping: true, steps: 600).lost, 0, reason: '1750 circles, the box 82% full');
    });

    test('with sleeping on, the overfull box of 2000 keeps them all as well', () {
      expect(_pile(2000, sleeping: true, steps: 600).lost, 0);
    });

    test('with sleeping on and two sub-steps, even the overfull box of 2000 keeps them all', () {
      expect(_pile(2000, sleeping: true, steps: 400, subSteps: 2).lost, 0);
    });
  });
}
