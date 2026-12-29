import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

void main() {
  late Engine engine;
  late Body box;
  late MouseConstraint mouse;

  setUp(() {
    engine = Engine.create();
    engine.gravity.y = 0;
    box = Bodies.rectangle(100, 100, 40, 40);
    engine.world.add(box);
    mouse = MouseConstraint(engine.world);
  });

  group('MouseConstraint.startDrag', () {
    test('on empty space returns false and leaves the world untouched', () {
      expect(mouse.startDrag(Vector(300, 300)), isFalse);

      expect(mouse.isDragging, isFalse);
      expect(mouse.body, isNull);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('on a dynamic body returns true and adds exactly one constraint to the world', () {
      expect(mouse.startDrag(Vector(105, 95)), isTrue);

      expect(mouse.isDragging, isTrue);
      expect(mouse.body, same(box));
      expect(engine.world.allConstraints(), [mouse.constraint]);
      expect(mouse.constraint.bodyB, same(box));
      expect(mouse.constraint.bodyA, isNull);
      // The grip starts exactly where the pointer went down, so nothing jumps.
      expect(mouse.constraint.worldPointA.x, 105);
      expect(mouse.constraint.worldPointA.y, 95);
      expect(mouse.constraint.worldPointB.x, closeTo(105, 1e-12));
      expect(mouse.constraint.worldPointB.y, closeTo(95, 1e-12));
    });

    test('just outside the body\'s outline returns false', () {
      expect(mouse.startDrag(Vector(120.5, 100)), isFalse);
      expect(mouse.startDrag(Vector(119.5, 100)), isTrue);
    });

    test('uses the exact shape: the corner of a circle\'s bounding box cannot be grabbed', () {
      final ball = Bodies.circle(300, 300, 20);
      engine.world.add(ball);

      expect(mouse.startDrag(Vector(317, 317)), isFalse);
      expect(mouse.startDrag(Vector(312, 312)), isTrue);
      expect(mouse.body, same(ball));
    });

    test('static bodies cannot be grabbed', () {
      final wall = Bodies.rectangle(300, 100, 40, 40, BodyOptions(isStatic: true));
      engine.world.add(wall);

      expect(mouse.startDrag(Vector(300, 100)), isFalse);
      expect(mouse.isDragging, isFalse);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('a dynamic body lying over a static one can still be grabbed through the overlap', () {
      final wall = Bodies.rectangle(100, 100, 200, 200, BodyOptions(isStatic: true));
      engine.world.add(wall); // added after the box, so it is "on top"

      expect(mouse.startDrag(Vector(100, 100)), isTrue);
      expect(mouse.body, same(box));
    });

    test('wakes a sleeping body', () {
      Sleeping.set(box, true);
      expect(box.isSleeping, isTrue);

      expect(mouse.startDrag(Vector(100, 100)), isTrue);

      expect(box.isSleeping, isFalse);
    });

    test('the topmost (last added) body wins when two overlap', () {
      final upper = Bodies.rectangle(110, 100, 40, 40);
      engine.world.add(upper);

      expect(mouse.startDrag(Vector(105, 100)), isTrue); // inside both
      expect(mouse.body, same(upper));
      mouse.endDrag();

      expect(mouse.startDrag(Vector(85, 100)), isTrue); // only inside the first box
      expect(mouse.body, same(box));
    });

    test('grabs a compound body as a whole when one of its parts is under the pointer', () {
      final compound = Body.create(
        BodyOptions(parts: [Bodies.rectangle(400, 400, 120, 20), Bodies.rectangle(400, 400, 20, 120)]),
      );
      engine.world.add(compound);

      expect(mouse.startDrag(Vector(450, 400)), isTrue);
      expect(mouse.body, same(compound));
      mouse.endDrag();

      expect(mouse.startDrag(Vector(435, 430)), isFalse, reason: 'in the notch between the two bars');
    });

    test('starting a new drag while one is in progress releases the first body', () {
      final other = Bodies.rectangle(300, 100, 40, 40);
      engine.world.add(other);
      final released = <Body>[];
      mouse.onEndDrag = released.add;

      mouse.startDrag(Vector(100, 100));
      mouse.startDrag(Vector(300, 100));

      expect(mouse.body, same(other));
      expect(released, [box]);
      expect(engine.world.allConstraints(), hasLength(1));
    });

    test('a failed grab while dragging releases the current body', () {
      mouse.startDrag(Vector(100, 100));

      expect(mouse.startDrag(Vector(900, 900)), isFalse);

      expect(mouse.isDragging, isFalse);
      expect(engine.world.allConstraints(), isEmpty);
    });
  });

  group('MouseConstraint.collisionFilter', () {
    test('a mask that leaves out the body\'s category prevents grabbing it', () {
      const int draggable = 0x0002, fixed = 0x0004;
      final toy = Bodies.rectangle(
        300,
        100,
        40,
        40,
        BodyOptions(collisionFilter: CollisionFilter(category: draggable)),
      );
      final furniture = Bodies.rectangle(
        500,
        100,
        40,
        40,
        BodyOptions(collisionFilter: CollisionFilter(category: fixed)),
      );
      engine.world.add([toy, furniture]);
      final picky = MouseConstraint(engine.world, collisionFilter: CollisionFilter(mask: draggable));

      expect(picky.startDrag(Vector(500, 100)), isFalse);
      expect(picky.startDrag(Vector(100, 100)), isFalse, reason: 'the default category 0x0001 is not in the mask');
      expect(picky.startDrag(Vector(300, 100)), isTrue);
      expect(picky.body, same(toy));
    });

    test('a body whose own mask excludes the mouse category cannot be grabbed', () {
      final shy = Bodies.rectangle(300, 100, 40, 40, BodyOptions(collisionFilter: CollisionFilter(mask: 0x0002)));
      engine.world.add(shy);

      expect(mouse.startDrag(Vector(300, 100)), isFalse);
    });

    test('with overlapping bodies the filter skips the top one and grabs the one beneath', () {
      final cover = Bodies.rectangle(100, 100, 60, 60, BodyOptions(collisionFilter: CollisionFilter(category: 0x0008)));
      engine.world.add(cover);
      final picky = MouseConstraint(engine.world, collisionFilter: CollisionFilter(mask: 0x0001));

      expect(picky.startDrag(Vector(100, 100)), isTrue);
      expect(picky.body, same(box));
    });

    test('the filter can be changed between drags', () {
      mouse.collisionFilter = CollisionFilter(mask: 0);
      expect(mouse.startDrag(Vector(100, 100)), isFalse);

      mouse.collisionFilter = CollisionFilter();
      expect(mouse.startDrag(Vector(100, 100)), isTrue);
    });
  });

  group('MouseConstraint.updateDrag', () {
    test('pulls the body to the pointer: the distance shrinks and ends within a unit', () {
      final target = Vector(300, 150);
      mouse.startDrag(Vector(100, 100));
      mouse.updateDrag(target);

      final distances = <double>[Vector.distance(box.position, target)];
      for (int step = 0; step < 120; step++) {
        engine.update();
        distances.add(Vector.distance(box.position, target));
      }

      expect(distances.first, closeTo(206.16, 0.01));
      // It closes most of the gap almost at once, may overshoot a little, and then settles.
      expect(distances[5], lessThan(distances.first * 0.15));
      for (int i = 10; i < distances.length; i += 10) {
        // Once it has arrived (the grip is 0.01 long) only rounding noise is left.
        if (distances[i - 10] < 0.02) break;
        expect(distances[i], lessThan(distances[i - 10]), reason: 'distance after $i steps vs ${i - 10} steps');
      }
      expect(distances.reduce(math.max), distances.first, reason: 'it never ends up further away than it started');
      expect(distances.last, lessThan(1));
      expect(box.speed, lessThan(0.01));
    });

    test('holds the body at the pointer against gravity', () {
      engine.gravity.y = 1;
      mouse.startDrag(Vector(100, 100));

      for (int step = 0; step < 300; step++) {
        mouse.updateDrag(Vector(100, 100));
        engine.update();
      }

      expect(box.position.x, closeTo(100, 1e-6));
      expect(box.position.y, closeTo(100, 1), reason: 'it sags a little under its weight but does not fall');
    });

    test('follows a moving pointer', () {
      mouse.startDrag(Vector(100, 100));

      for (int step = 1; step <= 200; step++) {
        // A circle of radius 80 around (300, 300), one turn per 200 steps.
        final double angle = step / 200 * 2 * math.pi;
        final pointer = Vector(300 + 80 * math.cos(angle), 300 + 80 * math.sin(angle));
        mouse.updateDrag(pointer);
        engine.update();
        if (step > 60) {
          expect(Vector.distance(box.position, pointer), lessThan(25), reason: 'step $step: the body trails behind');
        }
      }
    });

    test('grabbing off-centre keeps the grabbed point, not the centre, under the pointer', () {
      final grab = Vector(115, 90); // 15 right and 10 above the centre
      final target = Vector(300, 200);
      mouse.startDrag(grab);
      mouse.updateDrag(target);

      _step(engine, 240);

      expect(Vector.distance(mouse.constraint.worldPointB, target), lessThan(0.5));
      expect(box.position.x, closeTo(300 - 15, 0.5));
      expect(box.position.y, closeTo(200 + 10, 0.5));
      expect(box.angle, 0, reason: 'the default grip (angularStiffness 1) does not twist the body');
    });

    test('works for a rotated body: the grabbed spot on the body ends up under the pointer', () {
      const double angle = 0.7;
      final plank = Bodies.rectangle(400, 100, 80, 40, BodyOptions(angle: angle));
      engine.world.add(plank);
      // A point 30 units along the plank's own long axis.
      final grab = Vector(400 + 30 * math.cos(angle), 100 + 30 * math.sin(angle));
      final target = Vector(600, 300);

      expect(mouse.startDrag(grab), isTrue);
      expect(mouse.body, same(plank));
      mouse.updateDrag(target);
      _step(engine, 240);

      // The same material point of the plank, 30 units along its (current) long axis.
      final Vector spot = Vector(
        plank.position.x + 30 * math.cos(plank.angle),
        plank.position.y + 30 * math.sin(plank.angle),
      );
      expect(Vector.distance(spot, target), lessThan(0.5));
      expect(Vector.distance(plank.position, target), closeTo(30, 0.5), reason: 'the centre stays 30 units away');
    });

    test('with angularStiffness 0 a body grabbed by its edge swings round to hang below the pointer', () {
      engine.gravity.y = 1;
      final loose = MouseConstraint(engine.world, angularStiffness: 0);
      final plank = Bodies.rectangle(400, 100, 80, 20);
      engine.world.add(plank);

      expect(loose.startDrag(Vector(435, 100)), isTrue); // near the right end
      for (int step = 0; step < 600; step++) {
        loose.updateDrag(Vector(435, 100));
        engine.update();
      }

      expect(Vector.distance(loose.constraint.worldPointB, Vector(435, 100)), lessThan(1.5));
      expect(plank.position.y, greaterThan(100 + 25), reason: 'the plank\'s centre hangs below the grip');
      expect(plank.position.x, closeTo(435, 8));
    });

    test('does nothing when no drag is in progress', () {
      mouse.updateDrag(Vector(500, 500));
      _step(engine, 30);

      expect(box.position.x, 100);
      expect(box.position.y, 100);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('keeps a body awake while it is being dragged', () {
      final sleepy = Engine.create(EngineOptions(enableSleeping: true));
      final floor = Bodies.rectangle(100, 310, 600, 20, BodyOptions(isStatic: true));
      final crate = Bodies.rectangle(100, 279, 40, 40);
      sleepy.world.add([floor, crate]);
      _step(sleepy, 200);
      expect(crate.isSleeping, isTrue, reason: 'test setup: the crate has gone to sleep');

      final grip = MouseConstraint(sleepy.world);
      expect(grip.startDrag(crate.position.clone()), isTrue);
      for (int step = 0; step < 200; step++) {
        grip.updateDrag(Vector(300, 150));
        sleepy.update();
      }

      expect(crate.isSleeping, isFalse);
      expect(Vector.distance(crate.position, Vector(300, 150)), lessThan(2));
    });
  });

  group('MouseConstraint.endDrag', () {
    test('removes the constraint from the world and forgets the body', () {
      mouse.startDrag(Vector(100, 100));
      mouse.updateDrag(Vector(200, 100));
      _step(engine, 5);

      mouse.endDrag();

      expect(mouse.isDragging, isFalse);
      expect(mouse.body, isNull);
      expect(mouse.constraint.bodyB, isNull);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('the released body keeps the velocity it had: it is thrown', () {
      final puck = Bodies.rectangle(100, 300, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(puck);
      mouse.startDrag(Vector(100, 300));
      for (int step = 1; step <= 10; step++) {
        mouse.updateDrag(Vector(100 + step * 10, 300));
        engine.update();
      }
      final Vector velocity = puck.velocity.clone();
      final Vector position = puck.position.clone();
      expect(velocity.x, greaterThan(5), reason: 'test setup: the puck is being swept to the right');

      mouse.endDrag();
      _step(engine, 20);

      // No gravity and no air friction: it coasts at exactly the release velocity.
      expect(puck.velocity.x, closeTo(velocity.x, 1e-9));
      expect(puck.velocity.y, closeTo(0, 1e-9));
      expect(puck.position.x, closeTo(position.x + 20 * velocity.x, 1e-6));
    });

    test('a released body falls under gravity again', () {
      engine.gravity.y = 1;
      mouse.startDrag(Vector(100, 100));
      for (int step = 0; step < 60; step++) {
        mouse.updateDrag(Vector(100, 100));
        engine.update();
      }
      expect(box.position.y, closeTo(100, 1));

      mouse.endDrag();
      _step(engine, 60);

      expect(box.position.y, greaterThan(400));
    });

    test('does nothing when no drag is in progress', () {
      int ended = 0;
      mouse.onEndDrag = (_) => ended++;

      mouse.endDrag();
      mouse.endDrag();

      expect(ended, 0);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('leaves other constraints in the world alone', () {
      final rope = Constraint(pointA: Vector(100, 0), bodyB: box);
      engine.world.add(rope);

      mouse.startDrag(Vector(100, 100));
      expect(engine.world.allConstraints(), [rope, mouse.constraint]);
      mouse.endDrag();

      expect(engine.world.allConstraints(), [rope]);
    });

    test('the same MouseConstraint can drag again after a release', () {
      mouse.startDrag(Vector(100, 100));
      mouse.updateDrag(Vector(200, 100));
      _step(engine, 60);
      mouse.endDrag();
      _step(engine, 60);

      final Vector where = box.position.clone();
      expect(mouse.startDrag(where), isTrue);
      mouse.updateDrag(Vector(where.x, where.y + 100));
      _step(engine, 120);

      expect(box.position.y, closeTo(where.y + 100, 1));
      expect(engine.world.allConstraints(), hasLength(1));
    });
  });

  group('MouseConstraint callbacks and options', () {
    test('onStartDrag and onEndDrag fire once per drag with the dragged body', () {
      final started = <Body>[], ended = <Body>[];
      mouse.onStartDrag = started.add;
      mouse.onEndDrag = ended.add;

      mouse.startDrag(Vector(900, 900)); // miss: no callback
      expect(started, isEmpty);

      mouse.startDrag(Vector(100, 100));
      mouse.updateDrag(Vector(150, 100));
      mouse.updateDrag(Vector(200, 100));
      _step(engine, 10);
      expect(started, [box]);
      expect(ended, isEmpty);

      mouse.endDrag();
      mouse.endDrag();
      expect(started, [box]);
      expect(ended, [box]);
    });

    test('body and isDragging are already updated when the callbacks run', () {
      Body? duringStart;
      bool? draggingDuringEnd;
      mouse.onStartDrag = (_) => duringStart = mouse.body;
      mouse.onEndDrag = (_) => draggingDuringEnd = mouse.isDragging;

      mouse.startDrag(Vector(100, 100));
      mouse.endDrag();

      expect(duringStart, same(box));
      expect(draggingDuringEnd, isFalse);
    });

    test('the constraint is soft and labelled, and honours the stiffness / damping arguments', () {
      expect(mouse.constraint.label, 'Mouse Constraint');
      expect(mouse.constraint.stiffness, 0.1);
      expect(mouse.constraint.damping, 0.1);
      expect(mouse.constraint.angularStiffness, 1);
      expect(mouse.constraint.length, closeTo(0.01, 1e-12));

      final custom = MouseConstraint(engine.world, stiffness: 0.6, damping: 0.3, angularStiffness: 0.2);
      expect(custom.constraint.stiffness, 0.6);
      expect(custom.constraint.damping, 0.3);
      expect(custom.constraint.angularStiffness, 0.2);
    });

    test('a stiffer grip closes the gap faster', () {
      double gapAfter(double stiffness, int steps) {
        final engine = Engine.create();
        engine.gravity.y = 0;
        final body = Bodies.rectangle(100, 100, 40, 40);
        engine.world.add(body);
        final grip = MouseConstraint(engine.world, stiffness: stiffness);
        grip.startDrag(Vector(100, 100));
        grip.updateDrag(Vector(300, 100));
        _step(engine, steps);
        return (300 - body.position.x).abs();
      }

      expect(gapAfter(0.5, 1), lessThan(gapAfter(0.1, 1)));
      expect(gapAfter(0.1, 1), lessThan(gapAfter(0.01, 1)));
      expect(gapAfter(0.01, 1), lessThan(200));
    });

    test('finds bodies inside nested composites', () {
      final inner = Composite(label: 'inner');
      final nested = Bodies.rectangle(600, 100, 40, 40);
      inner.add(nested);
      engine.world.add(inner);

      expect(mouse.startDrag(Vector(600, 100)), isTrue);
      expect(mouse.body, same(nested));
      expect(engine.world.constraints, [mouse.constraint], reason: 'the grip is added to the root world');
    });

    test('bodyAt reports what would be grabbed without starting a drag', () {
      expect(mouse.bodyAt(Vector(100, 100)), same(box));
      expect(mouse.bodyAt(Vector(900, 900)), isNull);
      expect(mouse.isDragging, isFalse);
      expect(engine.world.allConstraints(), isEmpty);
    });
  });
}
