// `Composite.clear(true)` keeps every static body, also those in child composites, and `Composite.remove` only
// looks in child composites when asked to.
//
// Matter.js 0.17.1 (checked with node): `Composite.clear(world, true, true)` leaves one static body out of two; the
// one in a child composite is dropped with the composite.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('clear with keepStatic', () {
    for (final bool deep in [false, true]) {
      test('clear(true, $deep) keeps the static bodies of a child composite', () {
        final world = Composite(label: 'World');
        final walls = Composite(label: 'walls');
        final wall = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true));
        final floor = Bodies.rectangle(0, 50, 10, 10, BodyOptions(isStatic: true));
        walls.add([wall, Bodies.rectangle(0, 80, 10, 10)]);
        world.add([walls, floor, Bodies.rectangle(0, 20, 10, 10)]);

        world.clear(true, deep);

        expect(world.allBodies(), unorderedEquals(<Body>[floor, wall]));
        expect(world.composites, [walls]);
        expect(walls.parent, same(world));
      });
    }

    test('child composites left without a body are removed, however deep', () {
      final world = Composite(label: 'World');
      final props = Composite(label: 'props');
      final crates = Composite(label: 'crates');
      final scenery = Composite(label: 'scenery');
      final rock = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true));
      crates.add(Bodies.rectangle(0, 0, 10, 10));
      scenery.add(rock);
      props.add([crates, scenery]);
      world.add(props);

      world.clear(true);

      expect(world.composites, [props]);
      expect(props.composites, [scenery]);
      expect(crates.parent, isNull);
      expect(world.allBodies(), [rock]);
    });

    test('constraints go, in the child composites as well', () {
      final world = Composite(label: 'World');
      final child = Composite();
      final anchor = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true));
      final bob = Bodies.circle(0, 50, 5);
      child.add([anchor, bob, Constraint(bodyA: anchor, bodyB: bob)]);
      world.add(child);

      world.clear(true);

      expect(world.allConstraints(), isEmpty);
      expect(world.allBodies(), [anchor]);
      expect(world.isModified, isTrue);
    });

    test('an engine goes on simulating what is left', () {
      final engine = Engine.create();
      final walls = Composite(label: 'walls');
      walls.add(Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true)));
      engine.world.add([walls, Bodies.rectangle(200, 100, 40, 40)]);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }

      engine.world.clear(true);
      final box = Bodies.rectangle(200, 100, 40, 40);
      engine.world.add(box);
      for (int i = 0; i < 200; i++) {
        engine.update();
      }

      expect(box.position.y, closeTo(280, 0.5), reason: 'the floor is still there');
    });
  });

  group('clear without keepStatic', () {
    test('detaches the child composites; with deep it empties them too', () {
      for (final bool deep in [false, true]) {
        final world = Composite(label: 'World');
        final child = Composite();
        child.add(Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true)));
        world.add(child);

        world.clear(false, deep);

        expect(world.composites, isEmpty);
        expect(world.allBodies(), isEmpty);
        expect(child.parent, isNull);
        expect(child.bodies, deep ? isEmpty : hasLength(1));
      }
    });
  });

  group('remove', () {
    test('a body that lives in a child composite is only removed with deep: true', () {
      // Matter.js: Composite.remove(world, body) and Composite.remove(world, body, true).
      final engine = Engine.create();
      final coins = Composite(label: 'coins');
      final coin = Bodies.circle(0, 0, 10);
      coins.add(coin);
      engine.world.add(coins);

      engine.world.remove(coin);
      expect(engine.world.allBodies(), contains(coin));

      engine.world.remove(coin, true);
      expect(engine.world.allBodies(), isNot(contains(coin)));
      expect(coins.bodies, isEmpty);
      expect(engine.world.isModified, isTrue);
    });

    test('deep removal finds constraints and composites as well, at any depth', () {
      final world = Composite(label: 'World');
      final outer = Composite();
      final inner = Composite();
      final a = Bodies.circle(0, 0, 5), b = Bodies.circle(20, 0, 5);
      final link = Constraint(bodyA: a, bodyB: b);
      inner.add([a, b, link]);
      outer.add(inner);
      world.add(outer);

      world.remove(link, true);
      expect(world.allConstraints(), isEmpty);
      world.remove([a, b], true);
      expect(world.allBodies(), isEmpty);
      world.remove(inner, true);
      expect(outer.composites, isEmpty);
    });
  });

  group('a removed constraint lets go of its bodies', () {
    // The correction the solver was warming up for them stayed behind, fading for seconds; while any other
    // constraint was in the world it kept them awake (448 updates to fall asleep instead of 73).
    test('constraintImpulse is cleared by remove, by deep removal and by clear', () {
      for (final void Function(Composite world, Composite child, Constraint rope) removeIt
          in <void Function(Composite, Composite, Constraint)>[
            (world, child, rope) => child.remove(rope),
            (world, child, rope) => world.remove(rope, true),
            (world, child, rope) => child.removeConstraint(rope),
            (world, child, rope) => child.clear(),
            (world, child, rope) => world.clear(true),
            (world, child, rope) => world.clear(false, true),
          ]) {
        final engine = Engine.create();
        final child = Composite();
        final bob = Bodies.circle(260, 100, 10);
        final rope = Constraint(pointA: Vector(200, 100), bodyB: bob, stiffness: 0.5);
        child.add([bob, rope]);
        engine.world.add(child);
        for (int i = 0; i < 20; i++) {
          engine.update();
        }
        expect(bob.constraintImpulse.x != 0 || bob.constraintImpulse.y != 0, isTrue, reason: 'test setup');

        removeIt(engine.world, child, rope);

        expect(bob.constraintImpulse.x, 0);
        expect(bob.constraintImpulse.y, 0);
        expect(bob.constraintImpulse.angle, 0);
      }
    });

    test('a box cut from its rope falls asleep as quickly as one that never hung', () {
      int updatesUntilAsleep({required bool wasOnRope}) {
        final engine = Engine.create(EngineOptions(enableSleeping: true));
        final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
        final box = Bodies.rectangle(200, 250, 40, 40);
        // Another constraint somewhere in the world: without one, constraints are not looked at at all.
        final other = Bodies.circle(600, 100, 10, BodyOptions(isStatic: true));
        engine.world.add([floor, box, other, Constraint(pointA: Vector(600, 50), bodyB: other)]);
        Constraint? rope;
        if (wasOnRope) {
          rope = Constraint(pointA: Vector(200, 100), bodyB: box, stiffness: 0.9);
          engine.world.add(rope);
        }
        for (int i = 0; i < 60; i++) {
          engine.update();
        }
        if (rope != null) engine.world.remove(rope);

        int updates = 0;
        while (!box.isSleeping && updates < 1000) {
          engine.update();
          updates++;
        }
        return updates;
      }

      final int free = updatesUntilAsleep(wasOnRope: false);
      final int cut = updatesUntilAsleep(wasOnRope: true);
      expect(free, lessThan(200), reason: 'test setup');
      // It has a short drop to the floor first; then one second of calm, like the other.
      expect(cut, lessThan(free + 120));
    });
  });
}
