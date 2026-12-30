import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Tolerance for values compared with Matter.js.
const double _eps = 1e-9;

/// Expects the bodies of [composite] to be at the [expected] `[x, y]` positions.
void _expectPositions(Composite composite, List<List<num>> expected) {
  expect(composite.bodies.length, expected.length, reason: 'body count');

  for (int i = 0; i < expected.length; i++) {
    expect(composite.bodies[i].position.x, closeTo(expected[i][0], _eps), reason: 'body $i: x');
    expect(composite.bodies[i].position.y, closeTo(expected[i][1], _eps), reason: 'body $i: y');
  }
}

/// The index of [body] in [composite], or -1 for a constraint end that is fixed to the world.
int _indexOf(Composite composite, Body? body) => body == null ? -1 : composite.bodies.indexOf(body);

/// Expects the constraints of [composite] to match [expected], where each row is
/// `[bodyA index, bodyB index, pointA.x, pointA.y, pointB.x, pointB.y, length, stiffness, damping, angularStiffness]`.
void _expectConstraints(Composite composite, List<List<num>> expected) {
  expect(composite.constraints.length, expected.length, reason: 'constraint count');

  for (int i = 0; i < expected.length; i++) {
    final Constraint constraint = composite.constraints[i];
    final List<num> row = expected[i];
    final String where = 'constraint $i';

    expect(_indexOf(composite, constraint.bodyA), row[0], reason: '$where: bodyA');
    expect(_indexOf(composite, constraint.bodyB), row[1], reason: '$where: bodyB');
    expect(constraint.pointA.x, closeTo(row[2], _eps), reason: '$where: pointA.x');
    expect(constraint.pointA.y, closeTo(row[3], _eps), reason: '$where: pointA.y');
    expect(constraint.pointB.x, closeTo(row[4], _eps), reason: '$where: pointB.x');
    expect(constraint.pointB.y, closeTo(row[5], _eps), reason: '$where: pointB.y');
    expect(constraint.length, closeTo(row[6], _eps), reason: '$where: length');
    expect(constraint.stiffness, closeTo(row[7], _eps), reason: '$where: stiffness');
    expect(constraint.damping, closeTo(row[8], _eps), reason: '$where: damping');
    expect(constraint.angularStiffness, closeTo(row[9], _eps), reason: '$where: angularStiffness');
  }
}

/// The `[bodyA index, bodyB index]` of every constraint of [composite].
List<List<int>> _wiring(Composite composite) {
  return [
    for (final Constraint constraint in composite.constraints)
      [_indexOf(composite, constraint.bodyA), _indexOf(composite, constraint.bodyB)],
  ];
}

/// How every constraint of [composite] is drawn, as the set of distinct `type/anchors/visible` strings.
Set<String> _renders(Composite composite) {
  return {
    for (final Constraint constraint in composite.constraints)
      '${constraint.render.type.name}/${constraint.render.anchors}/${constraint.render.visible}',
  };
}

/// Steps [engine] [steps] times, calling [afterStep] with the step number (from 1) after each one.
void _run(Engine engine, int steps, [void Function(int step)? afterStep]) {
  for (int step = 1; step <= steps; step++) {
    engine.update();
    afterStep?.call(step);
  }
}

/// The largest relative change in length, against its rest length, among the constraints of [composite].
double _worstStrain(Composite composite) {
  double worst = 0;
  for (final Constraint constraint in composite.constraints) {
    worst = math.max(worst, (constraint.currentLength / constraint.length - 1).abs());
  }
  return worst;
}

Body _box40(double x, double y, int column, int row, Body? lastBody, int index) => Bodies.rectangle(x, y, 40, 40);

void main() {
  group('Composites.stack', () {
    test('lays out mixed, rotated and missing bodies exactly like Matter.js', () {
      final List<Body> created = [];
      final List<List<num>> calls = [];

      final Composite stack = Composites.stack(100, 50, 4, 3, 10, 5, (x, y, column, row, lastBody, index) {
        calls.add([x, y, column, row, lastBody == null ? -1 : created.indexOf(lastBody), index]);
        if (column == 2 && row == 1) return null;

        final Body body = Bodies.rectangle(
          x,
          y,
          30.0 + 5 * column,
          20.0 + 4 * row,
          column == 1 ? BodyOptions(angle: 0.3) : null,
        );
        created.add(body);
        return body;
      });

      expect(stack.label, 'Stack');
      expect(stack.bodies, created, reason: 'bodies are kept in creation order');
      expect(stack.constraints, isEmpty);
      expect(stack.composites, isEmpty);

      // The callback is called for every cell, with the same arguments as in Matter.js.
      expect(calls.length, _stackCalls.length);
      for (int i = 0; i < calls.length; i++) {
        for (int j = 0; j < 6; j++) {
          expect(calls[i][j], closeTo(_stackCalls[i][j], _eps), reason: 'call $i, argument $j');
        }
      }

      _expectPositions(stack, _stackPositions);

      for (int i = 0; i < stack.bodies.length; i++) {
        final Bounds bounds = stack.bodies[i].bounds;
        expect(bounds.min.x, closeTo(_stackBounds[i][0], _eps), reason: 'body $i: bounds.min.x');
        expect(bounds.min.y, closeTo(_stackBounds[i][1], _eps), reason: 'body $i: bounds.min.y');
        expect(bounds.max.x, closeTo(_stackBounds[i][2], _eps), reason: 'body $i: bounds.max.x');
        expect(bounds.max.y, closeTo(_stackBounds[i][3], _eps), reason: 'body $i: bounds.max.y');
      }
    });

    test('starts at its top-left corner and separates bodies by the gaps', () {
      final Composite stack = Composites.stack(10, 20, 3, 2, 5, 7, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 20, 10);
      });

      // Columns are 20 + 5 apart and rows 10 + 7 apart; the first body's corner is on (10, 20).
      expect(stack.bodies.first.bounds.min.x, 10);
      expect(stack.bodies.first.bounds.min.y, 20);
      expect([for (final Body body in stack.bodies) body.position.x], [20, 45, 70, 20, 45, 70]);
      expect([for (final Body body in stack.bodies) body.position.y], [25, 25, 25, 42, 42, 42]);
    });

    test('a true circle takes up exactly its diameter', () {
      final Composite stack = Composites.stack(0, 0, 3, 2, 0, 0, (x, y, column, row, lastBody, index) {
        return Bodies.circle(x, y, 10);
      });

      expect([for (final Body body in stack.bodies) body.position.x], [10, 30, 50, 10, 30, 50]);
      expect([for (final Body body in stack.bodies) body.position.y], [10, 10, 10, 30, 30, 30]);
    });

    test('an empty grid gives an empty composite and never calls the callback', () {
      int calls = 0;
      Body? callback(double x, double y, int column, int row, Body? lastBody, int index) {
        calls++;
        return Bodies.rectangle(x, y, 10, 10);
      }

      expect(Composites.stack(0, 0, 0, 3, 0, 0, callback).bodies, isEmpty);
      expect(Composites.stack(0, 0, 3, 0, 0, 0, callback).bodies, isEmpty);
      expect(calls, 0);
    });

    test('simulation: a wall of boxes stays standing on a floor', () {
      final Engine engine = Engine.create();
      final Composite wall = Composites.stack(280, 200, 6, 4, 0, 0, _box40);
      final Body floor = Bodies.rectangle(400, 380, 800, 40, BodyOptions(isStatic: true));
      engine.world.add([wall, floor]);

      final List<Vector> start = [for (final Body body in wall.bodies) body.position.clone()];
      final double floorTop = floor.bounds.min.y;
      expect(floorTop, 360);
      expect(wall.bounds().max.y, 360, reason: 'the wall starts resting on the floor');

      _run(engine, 300);

      for (int i = 0; i < wall.bodies.length; i++) {
        final Body body = wall.bodies[i];
        final String where = 'box $i';
        // The contact solver lets resting bodies sink a little: about 0.3 per layer, as in Matter.js.
        expect(body.bounds.max.y, lessThan(floorTop + 1), reason: '$where sank into the floor');
        expect(body.position.y - start[i].y, inInclusiveRange(-0.01, 2), reason: '$where moved vertically');
        expect(body.position.x, closeTo(start[i].x, 0.5), reason: '$where moved sideways');
        expect(body.angle, closeTo(0, 0.01), reason: '$where rotated');
        expect(body.speed, lessThan(0.01), reason: '$where is still moving');
      }

      // Control: the same wall with nothing under it falls away.
      final Engine emptyEngine = Engine.create();
      final Composite fallingWall = Composites.stack(280, 200, 6, 4, 0, 0, _box40);
      emptyEngine.world.add(fallingWall);
      _run(emptyEngine, 300);
      expect(fallingWall.bodies.first.position.y, greaterThan(1000));
    });
  });

  group('Composites.pyramid', () {
    test('a complete pyramid with an odd number of columns matches Matter.js', () {
      final List<List<num>> calls = [];
      final Composite pyramid = Composites.pyramid(100, 100, 9, 6, 2, 3, (x, y, column, row, lastBody, index) {
        calls.add([x, y, column, row, index]);
        return Bodies.rectangle(x, y, 40, 30);
      });

      expect(pyramid.label, 'Stack', reason: 'Matter.js builds a pyramid as a stack');

      // The user callback gets the row counted up from the base.
      expect(calls.length, _pyramidOddCalls.length);
      for (int i = 0; i < calls.length; i++) {
        for (int j = 0; j < 5; j++) {
          expect(calls[i][j], closeTo(_pyramidOddCalls[i][j], _eps), reason: 'call $i, argument $j');
        }
      }

      _expectPositions(pyramid, _pyramidOddPositions);

      // Rows of 1, 3, 5, 7 and 9 bodies, from the tip down.
      final List<double> rowHeights = [118, 151, 184, 217, 250];
      expect(
        [for (final double y in rowHeights) pyramid.bodies.where((body) => body.position.y == y).length],
        [1, 3, 5, 7, 9],
      );
    });

    test('a complete pyramid with an even number of columns matches Matter.js', () {
      final Composite pyramid = Composites.pyramid(20, 10, 6, 8, 0, 0, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 25, 15);
      });

      // Rows of 2, 4 and 6 bodies.
      _expectPositions(pyramid, _pyramidEvenPositions);
    });

    test('a cut-off pyramid matches Matter.js, including its misplaced first body', () {
      final Composite pyramid = Composites.pyramid(0, 0, 9, 3, 4, 1, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 20, 10);
      });

      // Rows of 3, 5 and 7 bodies.
      _expectPositions(pyramid, _pyramidTruncatedPositions);
    });

    test('the documented example has 64 boxes in a 600 x 320 triangle', () {
      final Composite pyramid = Composites.pyramid(100, 260, 15, 10, 0, 0, _box40);

      // Matter.js 0.17.1: 64 bodies, Composite.bounds = (100, 260) to (700, 580).
      expect(pyramid.bodies.length, 64);
      final Bounds bounds = pyramid.bounds();
      expect(bounds.min.x, closeTo(100, _eps));
      expect(bounds.min.y, closeTo(260, _eps));
      expect(bounds.max.x, closeTo(700, _eps));
      expect(bounds.max.y, closeTo(580, _eps));

      // The first body is the tip, centred over the base.
      expect(pyramid.bodies.first.position.x, closeTo(400, _eps));
      expect(pyramid.bodies.first.position.y, closeTo(280, _eps));
    });

    test('simulation: a pyramid of boxes stays standing on a floor', () {
      final Engine engine = Engine.create();
      final Composite pyramid = Composites.pyramid(100, 260, 15, 10, 0, 0, _box40);
      final Body floor = Bodies.rectangle(400, 600, 800, 40, BodyOptions(isStatic: true));
      engine.world.add([pyramid, floor]);

      final List<Vector> start = [for (final Body body in pyramid.bodies) body.position.clone()];
      final double floorTop = floor.bounds.min.y;
      expect(floorTop, 580);

      _run(engine, 300);

      for (int i = 0; i < pyramid.bodies.length; i++) {
        final Body body = pyramid.bodies[i];
        final String where = 'box $i';
        // Eight layers of resting contacts sink by about 6 in total, exactly as in Matter.js.
        expect(body.bounds.max.y, lessThan(floorTop + 1.5), reason: '$where sank into the floor');
        expect(body.position.y - start[i].y, inInclusiveRange(-0.01, 8), reason: '$where moved vertically');
        expect(body.position.x, closeTo(start[i].x, 0.5), reason: '$where moved sideways');
        expect(body.angle, closeTo(0, 0.01), reason: '$where rotated');
      }

      // The tip is still the single highest box, 8 layers above the floor.
      final Body tip = pyramid.bodies.first;
      expect(pyramid.bodies.skip(1).every((body) => body.position.y > tip.position.y + 30), isTrue);
      expect(tip.position.y, closeTo(floorTop - 7.5 * 40, 8));
    });
  });

  group('Composites.chain', () {
    Composite planks() {
      return Composites.stack(50, 80, 5, 1, 7, 0, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 40.0 + 3 * column, 12.0 + 2 * column);
      });
    }

    test('links consecutive bodies exactly like Matter.js', () {
      final Composite stack = planks();
      final Composite chain = Composites.chain(stack, 0.5, 0.25, -0.5, -0.1);

      expect(identical(chain, stack), isTrue, reason: 'chain adds to the composite it is given');
      expect(chain.label, 'Stack Chain');
      _expectPositions(chain, _chainDefaultPositions);
      _expectConstraints(chain, _chainDefaultConstraints);
      expect(_renders(chain), {'line/true/true'});
    });

    test('passes stiffness, length, damping, angularStiffness and render to every link, as Matter.js does', () {
      final Composite stack = Composites.stack(50, 80, 4, 1, 0, 0, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x - 20, y, 53, 20);
      });
      final ConstraintRenderOptions render = ConstraintRenderOptions(visible: false);

      Composites.chain(
        stack,
        0.3,
        0,
        -0.3,
        0,
        stiffness: 0.5,
        length: 3,
        damping: 0.1,
        angularStiffness: 0.25,
        render: render,
      );

      _expectConstraints(stack, _chainOptionsConstraints);
      // Matter.js: every link is an invisible spring (stiffness below 0.9) with anchors.
      expect(_renders(stack), {'spring/true/false'});
    });

    test('gives every link its own render options and leaves the caller\'s untouched', () {
      final ConstraintRenderOptions render = ConstraintRenderOptions(lineWidth: 3);

      final Composite soft = Composites.chain(planks(), 0.5, 0, -0.5, 0, stiffness: 0.5, render: render);
      expect(_renders(soft), {'spring/true/true'});
      expect(render.hasExplicitType, isFalse, reason: 'the options passed in were modified');
      expect(identical(soft.constraints[0].render, soft.constraints[1].render), isFalse);
      expect(identical(soft.constraints[0].render, render), isFalse);
      expect(soft.constraints.every((constraint) => constraint.render.lineWidth == 3), isTrue);

      // Reusing the same options for a rigid chain must not inherit the spring look.
      final Composite rigid = Composites.chain(planks(), 0.5, 0, -0.5, 0, render: render);
      expect(_renders(rigid), {'line/true/true'});
    });

    test('a composite with fewer than two bodies gets no links', () {
      final Composite single = Composites.stack(0, 0, 1, 1, 0, 0, _box40);
      Composites.chain(single, 0.5, 0, -0.5, 0);

      expect(single.constraints, isEmpty);
      expect(single.label, 'Stack Chain');
    });

    test('simulation: a hanging rope swings without stretching or coming apart', () {
      final Engine engine = Engine.create();
      // Eight 10 x 30 links in a column, 5 apart, joined bottom edge to top edge and pinned at the top.
      final Composite rope = Composites.stack(300, 50, 1, 8, 0, 5, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 10, 30);
      });
      Composites.chain(rope, 0, 0.5, 0, -0.5);
      final Vector anchor = Vector(305, 50);
      final Constraint pin = Constraint(pointA: anchor, bodyB: rope.bodies.first, pointB: Vector(0, -15), length: 0);
      engine.world.add([rope, pin]);

      expect(rope.constraints.length, 7);
      expect(rope.constraints.every((link) => link.length == 5), isTrue);
      const double restLength = 8 * 30 + 7 * 5.0;

      // Kick the free end sideways.
      final Body last = rope.bodies.last;
      last.setVelocity(Vector(8, 0));

      double farthestRight = 0;
      _run(engine, 400, (step) {
        expect(pin.currentLength, lessThan(1), reason: 'step $step: the rope left its anchor');
        for (final Constraint link in rope.constraints) {
          expect(link.currentLength, lessThan(5.75), reason: 'step $step: a joint opened up');
        }

        // From the anchor to the free end the rope is never more than 1% longer than at rest.
        final Vector tip = Vector(
          last.position.x - 15 * math.sin(last.angle),
          last.position.y + 15 * math.cos(last.angle),
        );
        expect(Vector.distance(anchor, tip), lessThan(restLength * 1.01), reason: 'step $step: the rope stretched');

        farthestRight = math.max(farthestRight, last.position.x - anchor.x);
      });

      expect(farthestRight, greaterThan(50), reason: 'the kick should have swung the rope out');

      // It ends up hanging below its anchor, links in order from top to bottom.
      for (int i = 1; i < rope.bodies.length; i++) {
        expect(rope.bodies[i].position.y, greaterThan(rope.bodies[i - 1].position.y + 25));
      }
      expect(last.position.y, greaterThan(anchor.y + restLength - 15 - 25));
    });

    test('simulation: the documented rope bridge carries a box', () {
      final Engine engine = Engine.create();
      final int group = Body.nextGroup(true);
      final Composite bridge = Composites.stack(160, 290, 15, 1, 0, 0, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(
          x - 20,
          y,
          53,
          20,
          BodyOptions(
            collisionFilter: CollisionFilter(group: group),
            chamfer: ChamferOptions(radius: [5]),
            density: 0.005,
            frictionAir: 0.05,
          ),
        );
      });
      Composites.chain(bridge, 0.3, 0, -0.3, 0, stiffness: 0.99, length: 0.0001);

      final Constraint left = Constraint(
        pointA: Vector(140, 300),
        bodyB: bridge.bodies.first,
        pointB: Vector(-25, 0),
        length: 2,
        stiffness: 0.9,
      );
      final Constraint right = Constraint(
        pointA: Vector(660, 300),
        bodyB: bridge.bodies.last,
        pointB: Vector(25, 0),
        length: 2,
        stiffness: 0.9,
      );
      final Body load = Bodies.rectangle(400, 200, 40, 40);
      engine.world.add([bridge, left, right, load]);

      expect(bridge.label, 'Stack Chain');
      expect(bridge.bodies.length, 15);
      expect(bridge.constraints.length, 14);

      Vector loadBefore = load.position.clone();
      _run(engine, 400, (step) {
        for (final Constraint link in bridge.constraints) {
          expect(link.currentLength, lessThan(3), reason: 'step $step: two planks came apart');
        }
        if (step == 380) loadBefore = load.position.clone();
      });

      // The ends are still tied to their anchors.
      expect(left.currentLength, lessThan(5));
      expect(right.currentLength, lessThan(5));

      // The bridge sags under its own weight and the box, lowest in the middle where the box is.
      final List<double> heights = [for (final Body plank in bridge.bodies) plank.position.y];
      final double lowest = heights.reduce(math.max);
      expect(heights[7], lowest);
      expect(lowest, inInclusiveRange(315, 340));
      expect(heights.first, inInclusiveRange(300, 310));
      expect(heights.last, inInclusiveRange(300, 310));

      // The box has come to rest on the middle plank instead of falling through.
      expect(load.position.x, closeTo(400, 5));
      expect(load.bounds.max.y, closeTo(bridge.bodies[7].bounds.min.y, 2));
      expect(Vector.distance(load.position, loadBefore), lessThan(0.1), reason: 'the box moved in the last 20 steps');
    });
  });

  group('Composites.mesh', () {
    Composite grid(int columns, int rows) {
      return Composites.stack(10, 20, columns, rows, 6, 9, (x, y, column, row, lastBody, index) {
        return Bodies.rectangle(x, y, 20, 14);
      });
    }

    test('a cross-braced mesh is wired exactly like Matter.js', () {
      final Composite stack = grid(4, 3);
      final Composite mesh = Composites.mesh(stack, 4, 3, true);

      expect(identical(mesh, stack), isTrue, reason: 'mesh adds to the composite it is given');
      expect(mesh.label, 'Stack Mesh');
      _expectPositions(mesh, _meshBracedPositions);
      // 3 x 3 horizontal + 4 x 2 vertical + 2 x 3 x 2 diagonal links.
      expect(mesh.constraints.length, 29);
      _expectConstraints(mesh, _meshBracedConstraints);
      expect(_renders(mesh), {'line/true/true'});
    });

    test('a plain mesh passes stiffness, length and damping to every link, as Matter.js does', () {
      final Composite mesh = Composites.mesh(grid(3, 3), 3, 3, false, stiffness: 0.4, length: 30, damping: 0.05);

      // 2 x 3 horizontal + 3 x 2 vertical links.
      expect(mesh.constraints.length, 12);
      _expectConstraints(mesh, _meshPlainConstraints);
      // Matter.js draws a constraint with a stiffness below 0.9 as a spring.
      expect(_renders(mesh), {'spring/true/true'});
    });

    test('copies the render options to every link', () {
      final ConstraintRenderOptions render = ConstraintRenderOptions(visible: false, anchors: false);
      final Composite mesh = Composites.mesh(grid(2, 2), 2, 2, true, stiffness: 0.5, render: render);

      expect(mesh.constraints.length, 6);
      expect(_renders(mesh), {'spring/false/false'});
      expect(render.hasExplicitType, isFalse, reason: 'the options passed in were modified');
      expect(mesh.constraints.every((constraint) => !identical(constraint.render, render)), isTrue);
    });

    test('throws when the composite has too few bodies for the grid, without adding anything', () {
      final Composite stack = grid(3, 2);

      expect(() => Composites.mesh(stack, 3, 3, true), throwsArgumentError);
      expect(stack.constraints, isEmpty);
      expect(stack.label, 'Stack');
    });

    test('simulation: a cross-braced block keeps its shape when dropped on a floor', () {
      // The boxes of a block share a non-colliding group, so only the mesh holds them apart.
      Composite boxes() {
        final int group = Body.nextGroup(true);
        return Composites.stack(300, 100, 4, 3, 10, 10, (x, y, column, row, lastBody, index) {
          return Bodies.rectangle(x, y, 20, 20, BodyOptions(collisionFilter: CollisionFilter(group: group)));
        });
      }

      final Engine engine = Engine.create();
      final Composite block = Composites.mesh(boxes(), 4, 3, true);
      final Composite loose = boxes()..translate(Vector(-200, 0));
      final Body floor = Bodies.rectangle(400, 380, 800, 40, BodyOptions(isStatic: true));
      engine.world.add([block, loose, floor]);

      expect(block.bounds().width, 110);
      expect(block.bounds().height, 80);

      _run(engine, 300, (step) {
        expect(_worstStrain(block), lessThan(0.05), reason: 'step $step: a link changed length by more than 5%');
      });

      // The block landed on the floor (top at y = 360) in one piece and at rest.
      final Bounds bounds = block.bounds();
      expect(bounds.max.y, closeTo(360, 1.5));
      expect(bounds.width, closeTo(110, 2));
      expect(bounds.height, closeTo(80, 2));
      expect(block.bodies.every((body) => body.speed < 0.01), isTrue);

      // Control: without a mesh the rows fall through each other and end up in a single layer.
      expect(loose.bounds().height, lessThan(25));
    });

    test('simulation: the documented net hangs from its static top row', () {
      final Engine engine = Engine.create();
      final int group = Body.nextGroup(true);
      final Composite net = Composites.stack(200, 100, 10, 6, 10, 10, (x, y, column, row, lastBody, index) {
        return Bodies.circle(x, y, 5, BodyOptions(isStatic: row == 0, collisionFilter: CollisionFilter(group: group)));
      });
      Composites.mesh(net, 10, 6, false, stiffness: 0.6);
      engine.world.add(net);

      // 9 x 6 horizontal + 10 x 5 vertical links, each 20 long (two radii and the gap).
      expect(net.constraints.length, 104);
      expect(net.constraints.every((link) => link.length == 20), isTrue);

      final List<Vector> start = [for (final Body body in net.bodies) body.position.clone()];

      _run(engine, 300, (step) {
        expect(_worstStrain(net), lessThan(0.03), reason: 'step $step: a link stretched by more than 3%');
      });

      for (int column = 0; column < 10; column++) {
        // The static row has not moved at all.
        expect(net.bodies[column].position.x, start[column].x);
        expect(net.bodies[column].position.y, start[column].y);

        // Each row below hangs a little lower than it started and sags more than the row above it.
        double sagAbove = 0;
        for (int row = 1; row < 6; row++) {
          final int index = column + row * 10;
          final double sag = net.bodies[index].position.y - start[index].y;
          expect(sag, greaterThan(sagAbove + 0.01), reason: 'column $column, row $row');
          expect(sag, lessThan(3), reason: 'column $column, row $row');
          expect(net.bodies[index].position.x, closeTo(start[index].x, 0.01));
          sagAbove = sag;
        }
      }
    });
  });

  group('Composites.newtonsCradle', () {
    test('matches Matter.js', () {
      final Composite cradle = Composites.newtonsCradle(280, 100, 5, 30, 200);

      expect(cradle.label, 'Newtons Cradle');
      // Balls are 1.9 radii apart and hang 200 below their fixed points.
      _expectPositions(cradle, _cradlePositions);
      // Each string runs from a fixed world point (no bodyA) to the centre of its ball.
      _expectConstraints(cradle, _cradleConstraints);
      expect(_renders(cradle), {'line/true/true'});

      for (final Body ball in cradle.bodies) {
        // Matter.js: { inertia: Infinity, restitution: 1, friction: 0, frictionAir: 0.0001, slop: 1 }.
        expect(ball.inertia, double.infinity);
        expect(ball.inverseInertia, 0);
        expect(ball.restitution, 1);
        expect(ball.friction, 0);
        expect(ball.frictionAir, 0.0001);
        expect(ball.slop, 1);
        expect(ball.circleRadius, 30);
        expect(ball.label, 'Circle Body');
      }
    });

    test('creates the requested number of balls', () {
      expect(Composites.newtonsCradle(0, 0, 0, 10, 50).bodies, isEmpty);

      final Composite cradle = Composites.newtonsCradle(0, 0, 3, 10, 50);
      expect(cradle.bodies.length, 3);
      expect(cradle.constraints.length, 3);
      expect([for (final Body ball in cradle.bodies) ball.position.x], [0, 19, 38]);
    });

    test('simulation: the swing of the first ball is passed on to the last one', () {
      final Engine engine = Engine.create();
      final Composite cradle = Composites.newtonsCradle(280, 100, 5, 30, 200);
      engine.world.add(cradle);

      final List<double> restX = [for (final Body ball in cradle.bodies) ball.position.x];
      final Body first = cradle.bodies.first;
      final Body last = cradle.bodies.last;

      // Swing the first ball out by 60 degrees on its taut string: 100 above its rest height.
      first.translate(Vector(-100 * math.sqrt(3), -100));
      expect(cradle.constraints.first.currentLength, closeTo(200, 1e-9));

      double highestLast = last.position.y;
      double firstWhenLastHighest = 0;

      _run(engine, 150, (step) {
        for (final Constraint string in cradle.constraints) {
          expect(string.currentLength, closeTo(200, 0.01), reason: 'step $step: a string changed length');
        }

        // The three balls in the middle hardly move.
        for (int i = 1; i <= 3; i++) {
          expect(cradle.bodies[i].position.x, closeTo(restX[i], 6), reason: 'step $step: ball $i swung away');
        }

        if (last.position.y < highestLast) {
          highestLast = last.position.y;
          firstWhenLastHighest = first.position.x;
        }
      });

      // The last ball swings up to at least three quarters of the height the first was dropped from (y = 200),
      // and no higher than that: energy is passed on, not created.
      expect(highestLast, lessThan(225));
      expect(highestLast, greaterThan(199));
      // Meanwhile the first ball has stopped where the others hang.
      expect(firstWhenLastHighest, closeTo(restX[0], 6));
    });
  });

  group('Composites.car', () {
    test('matches Matter.js', () {
      final Composite car = Composites.car(150, 100, 150, 30, 40);

      expect(car.label, 'Car');
      // Chassis, then the wheels 20 in from each end of it.
      _expectPositions(car, _carPositions);
      // Each axle is a zero-length constraint from a wheel's centre to a point on the chassis.
      _expectConstraints(car, _carConstraints);
      // Matter.js draws a zero-length constraint as a pin without anchors.
      expect(_renders(car), {'pin/false/true'});

      final Body chassis = car.bodies[0];
      expect(chassis.label, 'Rectangle Body');
      expect(chassis.density, closeTo(0.0002, 1e-15));
      // Matter.js 0.17.1: the chamfered chassis has 20 vertices, area 4287.441028177566,
      // mass 0.8574882056355133 and inertia 6135.735495126072.
      expect(chassis.vertices.length, 20);
      expect(chassis.area, closeTo(4287.441028177566, _eps));
      expect(chassis.mass, closeTo(0.8574882056355133, _eps));
      expect(chassis.inertia, closeTo(6135.735495126072, 1e-8));
      for (int i = 0; i < chassis.vertices.length; i++) {
        expect(chassis.vertices[i].x, closeTo(_carChassisVertices[i][0], _eps), reason: 'chassis vertex $i: x');
        expect(chassis.vertices[i].y, closeTo(_carChassisVertices[i][1], _eps), reason: 'chassis vertex $i: y');
      }

      for (final Body wheel in car.bodies.skip(1)) {
        expect(wheel.label, 'Circle Body');
        expect(wheel.circleRadius, 40);
        expect(wheel.friction, 0.8);
      }
    });

    test('the parts of a car do not collide with each other, but two cars do', () {
      final Composite carA = Composites.car(150, 100, 150, 30, 40);
      final Composite carB = Composites.car(150, 100, 150, 30, 40);

      final int groupA = carA.bodies[0].collisionFilter.group;
      final int groupB = carB.bodies[0].collisionFilter.group;
      expect(groupA, lessThan(0));
      expect(groupB, lessThan(0));
      expect(groupB, isNot(groupA));
      expect(carA.bodies.every((body) => body.collisionFilter.group == groupA), isTrue);
      expect(carB.bodies.every((body) => body.collisionFilter.group == groupB), isTrue);

      final CollisionFilter chassisA = carA.bodies[0].collisionFilter;
      expect(chassisA.canCollideWith(carA.bodies[1].collisionFilter), isFalse);
      expect(chassisA.canCollideWith(carA.bodies[2].collisionFilter), isFalse);
      expect(chassisA.canCollideWith(carB.bodies[1].collisionFilter), isTrue);
      expect(chassisA.canCollideWith(CollisionFilter()), isTrue);
    });

    test('simulation: a car rolls down a ramp with its wheels attached and on the surface', () {
      const double slope = 0.15;
      final Engine engine = Engine.create();
      final Composite car = Composites.car(150, 100, 150, 30, 30);
      final Body ramp = Bodies.rectangle(400, 300, 800, 20, BodyOptions(isStatic: true, angle: slope));
      engine.world.add([car, ramp]);

      final Body chassis = car.bodies[0];
      final List<Body> wheels = [car.bodies[1], car.bodies[2]];

      // Height of a point above the top surface of the ramp, measured at right angles to it.
      double heightAboveRamp(Vector point) {
        final double dx = point.x - ramp.position.x;
        final double dy = point.y - ramp.position.y;
        return dx * math.sin(slope) - dy * math.cos(slope) - 10;
      }

      _run(engine, 180, (step) {
        for (final Constraint axle in car.constraints) {
          expect(axle.currentLength, lessThan(1), reason: 'step $step: a wheel came off its axle');
        }

        for (final Body wheel in wheels) {
          final double height = heightAboveRamp(wheel.position);
          // A wheel centre is never much less than its radius (30) above the surface...
          expect(height, greaterThan(27), reason: 'step $step: a wheel sank into the ramp');
          // ...and once the car has landed (it is dropped from above) the wheels stay on the surface.
          if (step > 60) expect(height, lessThan(30.5), reason: 'step $step: a wheel left the ramp');
        }
      });

      // It has rolled at least 150 downhill (to the right and down) and is still going.
      expect(chassis.position.x, greaterThan(300));
      expect(chassis.position.y, greaterThan(230));
      expect(chassis.velocity.x, greaterThan(1));
      // The chassis lies parallel to the ramp and both wheels have turned clockwise.
      expect(chassis.angle, closeTo(slope, 0.01));
      for (final Body wheel in wheels) {
        expect(wheel.angle, greaterThan(1));
      }
    });

    test('simulation: torque on the rear wheel drives the car along a floor', () {
      // Returns the chassis after 200 steps with [torque] applied to the rear wheel before every step.
      Body drive(double torque) {
        final Engine engine = Engine.create();
        final Composite car = Composites.car(150, 330, 150, 30, 30);
        final Body floor = Bodies.rectangle(1000, 380, 4000, 40, BodyOptions(isStatic: true));
        engine.world.add([car, floor]);

        final Body chassis = car.bodies[0];
        final Body rearWheel = car.bodies[1];
        engine.onBeforeUpdate(() => rearWheel.torque += torque);

        _run(engine, 200, (step) {
          for (final Constraint axle in car.constraints) {
            expect(axle.currentLength, lessThan(0.5), reason: 'step $step: a wheel came off its axle');
          }
          // The wheels (radius 30) keep the chassis level, 30 above the floor whose top is at y = 360.
          expect(chassis.position.y, closeTo(330, 1), reason: 'step $step');
          expect(chassis.angle, closeTo(0, 0.01), reason: 'step $step');
        });

        if (torque > 0) {
          expect(car.bodies[1].angle, greaterThan(1), reason: 'the rear wheel should have turned clockwise');
          expect(car.bodies[2].angle, greaterThan(1), reason: 'the front wheel should have turned clockwise');
        }
        return chassis;
      }

      final Body parked = drive(0);
      expect(parked.position.x, closeTo(150, 0.5));
      expect(parked.speed, lessThan(0.01));

      final Body driven = drive(0.05);
      expect(driven.position.x, greaterThan(350));
      expect(driven.velocity.x, greaterThan(1));
    });
  });

  group('Composites.softBody', () {
    Composite jelly() {
      return Composites.softBody(
        250,
        100,
        4,
        3,
        3,
        2,
        true,
        18,
        particleOptions: BodyOptions(friction: 0.05),
        damping: 0.02,
      );
    }

    test('is wired exactly like the Matter.js soft body', () {
      final Composite soft = jelly();

      expect(soft.label, 'Soft Body');
      expect(soft.bodies.length, 12);
      expect(_wiring(soft), _softWiring);

      for (final Constraint spring in soft.constraints) {
        // Matter.js: stiffness 0.2 unless overridden, drawn as a line without anchors.
        expect(spring.stiffness, 0.2);
        expect(spring.damping, 0.02);
        expect(spring.angularStiffness, 0);
      }
      expect(_renders(soft), {'line/false/true'});

      for (final Body particle in soft.bodies) {
        // Matter.js: particles are circles that cannot rotate.
        expect(particle.circleRadius, 18);
        expect(particle.inertia, double.infinity);
        expect(particle.inverseInertia, 0);
        expect(particle.friction, 0.05);
      }

      // Without cross braces.
      final Composite cloth = Composites.softBody(0, 0, 3, 3, 1, 1, false, 5);
      expect(_wiring(cloth), _softPlainWiring);
      expect(cloth.constraints.every((spring) => spring.stiffness == 0.2), isTrue);
    });

    test('is laid out as Matter.js lays out bodies with the bounds of a true circle', () {
      final Composite soft = jelly();

      // Particle centres are 2 * 18 + 3 apart across and 2 * 18 + 2 apart down.
      _expectPositions(soft, _softPositions);
      _expectConstraints(soft, _softConstraints);
    });

    test('differs from the Matter.js layout only by the narrower bounds of its polygon circles', () {
      final Composite soft = jelly();

      // A Matter.js circle of radius 18 is an 18-sided polygon whose bounds are 35.454 wide instead of 36,
      // so each column of its soft body starts 0.546 further left than the last. Rows match exactly.
      const double narrower = 36 - 35.454;
      for (int i = 0; i < soft.bodies.length; i++) {
        final int column = i % 4;
        final Vector position = soft.bodies[i].position;
        expect(position.y, closeTo(_softMatterPolygonPositions[i][1], _eps), reason: 'particle $i: y');
        expect(
          position.x - _softMatterPolygonPositions[i][0],
          closeTo((column + 0.5) * narrower, _eps),
          reason: 'particle $i: x',
        );
      }
    });

    test('uses the particle options without modifying them', () {
      final BodyOptions options = BodyOptions(friction: 0.3, restitution: 0.4);
      final Composite soft = Composites.softBody(0, 0, 2, 2, 0, 0, false, 10, particleOptions: options);

      expect(options.inertia, isNull);
      expect(options.circleRadius, isNull);
      expect(options.position, isNull);
      for (final Body particle in soft.bodies) {
        expect(particle.friction, 0.3);
        expect(particle.restitution, 0.4);
        expect(particle.inertia, double.infinity);
      }

      // An inertia given by the caller wins over the default, as in Matter.js.
      final Composite spinning = Composites.softBody(
        0,
        0,
        2,
        2,
        0,
        0,
        false,
        10,
        particleOptions: BodyOptions(inertia: 500),
      );
      expect(spinning.bodies.every((particle) => particle.inertia == 500), isTrue);
    });

    test('passes stiffness, damping and render to every spring, keeping the line type', () {
      final ConstraintRenderOptions render = ConstraintRenderOptions(visible: false);
      final Composite soft = Composites.softBody(
        0,
        0,
        3,
        2,
        4,
        4,
        true,
        6,
        stiffness: 0.5,
        damping: 0.1,
        render: render,
      );

      // 2 x 2 horizontal + 3 vertical + 4 diagonal springs.
      expect(soft.constraints.length, 11);
      for (final Constraint spring in soft.constraints) {
        expect(spring.stiffness, 0.5);
        expect(spring.damping, 0.1);
        expect(spring.render.visible, isFalse);
        // A stiffness of 0.5 would be drawn as a spring by default; the soft body keeps Matter's plain line.
        expect(spring.render.type, ConstraintRenderType.line);
        expect(identical(spring.render, render), isFalse);
      }
      expect(render.hasExplicitType, isFalse, reason: 'the options passed in were modified');

      // An explicit type is respected.
      final Composite springy = Composites.softBody(
        0,
        0,
        2,
        2,
        0,
        0,
        false,
        6,
        render: ConstraintRenderOptions(type: ConstraintRenderType.spring),
      );
      expect(springy.constraints.every((spring) => spring.render.type == ConstraintRenderType.spring), isTrue);
    });

    test('simulation: a block of jelly lands on a floor and keeps its shape', () {
      final Engine engine = Engine.create();
      final Composite soft = Composites.softBody(
        250,
        100,
        5,
        5,
        0,
        0,
        true,
        18,
        particleOptions: BodyOptions(friction: 0.05, frictionStatic: 0.1),
      );
      final Body floor = Bodies.rectangle(400, 380, 800, 40, BodyOptions(isStatic: true));
      engine.world.add([soft, floor]);

      final double floorTop = floor.bounds.min.y;
      expect(soft.bounds().width, 180);
      expect(soft.bounds().height, 180);
      expect(soft.bounds().max.y, 280, reason: 'the jelly starts 80 above the floor');

      _run(engine, 400, (step) {
        for (final Body particle in soft.bodies) {
          // On impact the bottom row is squeezed up to about 2 into the floor, never through it.
          expect(
            particle.position.y + 18,
            lessThan(floorTop + 3),
            reason: 'step $step: a particle sank into the floor',
          );
        }
        expect(_worstStrain(soft), lessThan(0.1), reason: 'step $step: a spring changed length by more than 10%');
      });

      // At rest: sitting on the floor, back to its original size, springs close to their rest lengths.
      final Bounds bounds = soft.bounds();
      expect(bounds.max.y, closeTo(floorTop, 1));
      expect(bounds.width, closeTo(180, 2));
      expect(bounds.height, closeTo(180, 2));
      expect(_worstStrain(soft), lessThan(0.02));
      expect(soft.bodies.every((particle) => particle.speed < 0.01), isTrue);
    });

    test('simulation: the documented cloth hangs from its pinned top row', () {
      const int columns = 20;
      const int rows = 12;
      final Engine engine = Engine.create();
      final int group = Body.nextGroup(true);
      final Composite cloth = Composites.softBody(
        200,
        200,
        columns,
        rows,
        5,
        5,
        false,
        8,
        particleOptions: BodyOptions(friction: 0.00001, collisionFilter: CollisionFilter(group: group)),
        stiffness: 0.06,
      );
      for (int column = 0; column < columns; column++) {
        cloth.bodies[column].setStatic(true);
      }
      engine.world.add(cloth);

      // Particles are 2 * 8 + 5 apart: the cloth starts 415 wide and 247 tall.
      expect(cloth.bodies.length, columns * rows);
      expect(cloth.bounds().width, 415);
      expect(cloth.bounds().max.y, 447);

      _run(engine, 300);

      for (int column = 0; column < columns; column++) {
        // The pinned row has not moved.
        expect(cloth.bodies[column].position.x, 208.0 + 21 * column);
        expect(cloth.bodies[column].position.y, 208);

        // Every particle hangs below the one above it, pulled further apart than at rest but still attached.
        for (int row = 1; row < rows; row++) {
          final Body above = cloth.bodies[column + (row - 1) * columns];
          final Body particle = cloth.bodies[column + row * columns];
          final double gap = particle.position.y - above.position.y;
          expect(gap, inInclusiveRange(21, 40), reason: 'column $column, row $row');
          expect(particle.position.x, closeTo(above.position.x, 0.01), reason: 'column $column, row $row');
        }
      }

      // The soft springs let the bottom edge drop well below where it started.
      expect(cloth.bounds().max.y, inInclusiveRange(447 + 30, 447 + 120));
    });
  });
}

// ---------------------------------------------------------------------------------------------------------------------
// Reference values recorded from Matter.js 0.17.1 by building the same composites in Node and printing them.
// Rectangles are used wherever numbers are compared, because Matter.js treats circles as polygons.
// ---------------------------------------------------------------------------------------------------------------------

// Composites.stack(100, 50, 4, 3, 10, 5, callback): the arguments of every callback call, as
// [x, y, column, row, index of lastBody in the stack (-1 for none), index]. The callback returns nothing for
// column 2 of row 1 and otherwise Bodies.rectangle(x, y, 30 + 5 * column, 20 + 4 * row), rotated by 0.3 rad in
// column 1.
const List<List<num>> _stackCalls = [
  [100, 50, 0, 0, -1, 0],
  [140, 50, 1, 0, 0, 1],
  [189.347181252623, 50, 2, 0, 1, 2],
  [239.347181252623, 50, 3, 0, 2, 3],
  [100, 84.449937015659, 0, 1, 3, 4],
  [140, 84.449937015659, 1, 1, 4, 5],
  [190.5292620792684, 84.449937015659, 2, 1, 5, 6],
  [200.5292620792684, 84.449937015659, 3, 1, 5, 6],
  [100, 122.72121998782043, 0, 2, 6, 7],
  [140, 122.72121998782043, 1, 2, 7, 8],
  [191.71134290591374, 122.72121998782043, 2, 2, 8, 9],
  [241.71134290591374, 122.72121998782043, 3, 2, 9, 10],
];

// The body positions of that stack, as [x, y].
const List<List<num>> _stackPositions = [
  [115, 60],
  [159.6735906263115, 64.7249685078295],
  [209.347181252623, 60],
  [261.847181252623, 60],
  [115, 96.449937015659],
  [160.2646310396342, 101.08557850173972],
  [223.0292620792684, 96.449937015659],
  [115, 136.72121998782043],
  [160.85567145295687, 141.26753445215235],
  [211.71134290591374, 136.72121998782043],
  [264.21134290591374, 136.72121998782043],
];

// The body bounds of that stack, as [min.x, min.y, max.x, max.y].
const List<List<num>> _stackBounds = [
  [100, 50, 130, 70],
  [140, 50, 179.347181252623, 79.449937015659],
  [189.347181252623, 50, 229.347181252623, 70],
  [239.347181252623, 50, 284.347181252623, 70],
  [100, 84.449937015659, 130, 108.449937015659],
  [140, 84.449937015659, 180.5292620792684, 117.72121998782043],
  [200.5292620792684, 84.449937015659, 245.5292620792684, 108.449937015659],
  [100, 122.72121998782043, 130, 150.72121998782043],
  [140, 122.72121998782042, 181.71134290591374, 159.81384891648426],
  [191.71134290591374, 122.72121998782043, 231.71134290591374, 150.72121998782043],
  [241.71134290591374, 122.72121998782043, 286.71134290591374, 150.72121998782043],
];

// Composites.pyramid(100, 100, 9, 6, 2, 3, callback) with 40 x 30 rectangles: the arguments of every call of
// the user callback, as [x, y, column, row, index].
const List<List<num>> _pyramidOddCalls = [
  [108, 103, 4, 4, 0],
  [226, 136, 3, 3, 1],
  [268, 136, 4, 3, 2],
  [310, 136, 5, 3, 3],
  [184, 169, 2, 2, 4],
  [226, 169, 3, 2, 5],
  [268, 169, 4, 2, 6],
  [310, 169, 5, 2, 7],
  [352, 169, 6, 2, 8],
  [142, 202, 1, 1, 9],
  [184, 202, 2, 1, 10],
  [226, 202, 3, 1, 11],
  [268, 202, 4, 1, 12],
  [310, 202, 5, 1, 13],
  [352, 202, 6, 1, 14],
  [394, 202, 7, 1, 15],
  [100, 235, 0, 0, 16],
  [142, 235, 1, 0, 17],
  [184, 235, 2, 0, 18],
  [226, 235, 3, 0, 19],
  [268, 235, 4, 0, 20],
  [310, 235, 5, 0, 21],
  [352, 235, 6, 0, 22],
  [394, 235, 7, 0, 23],
  [436, 235, 8, 0, 24],
];

// The body positions of that pyramid.
const List<List<num>> _pyramidOddPositions = [
  [288, 118],
  [246, 151],
  [288, 151],
  [330, 151],
  [204, 184],
  [246, 184],
  [288, 184],
  [330, 184],
  [372, 184],
  [162, 217],
  [204, 217],
  [246, 217],
  [288, 217],
  [330, 217],
  [372, 217],
  [414, 217],
  [120, 250],
  [162, 250],
  [204, 250],
  [246, 250],
  [288, 250],
  [330, 250],
  [372, 250],
  [414, 250],
  [456, 250],
];

// Composites.pyramid(20, 10, 6, 8, 0, 0, callback) with 25 x 15 rectangles: body positions.
const List<List<num>> _pyramidEvenPositions = [
  [82.5, 17.5],
  [107.5, 17.5],
  [57.5, 32.5],
  [82.5, 32.5],
  [107.5, 32.5],
  [132.5, 32.5],
  [32.5, 47.5],
  [57.5, 47.5],
  [82.5, 47.5],
  [107.5, 47.5],
  [132.5, 47.5],
  [157.5, 47.5],
];

// Composites.pyramid(0, 0, 9, 3, 4, 1, callback) with 20 x 10 rectangles: body positions. The first body is
// out of place (x = 122 instead of 82): a Matter.js quirk for a cut-off pyramid with an odd number of columns.
const List<List<num>> _pyramidTruncatedPositions = [
  [122, 5],
  [106, 5],
  [130, 5],
  [58, 16],
  [82, 16],
  [106, 16],
  [130, 16],
  [154, 16],
  [34, 27],
  [58, 27],
  [82, 27],
  [106, 27],
  [130, 27],
  [154, 27],
  [178, 27],
];

// Composites.stack(50, 80, 5, 1, 7, 0, callback) with rectangles of 40 + 3 * column by 12 + 2 * column: body
// positions.
const List<List<num>> _chainDefaultPositions = [
  [70, 86],
  [118.5, 87],
  [170, 88],
  [224.5, 89],
  [282, 90],
];

// Composites.chain(thatStack, 0.5, 0.25, -0.5, -0.1) without options. Each row is [index of bodyA, index of
// bodyB, pointA.x, pointA.y, pointB.x, pointB.y, length, stiffness, damping, angularStiffness]; a body index
// of -1 means the constraint end is fixed to the world.
const List<List<num>> _chainDefaultConstraints = [
  [0, 1, 20, 3, -21.5, -1.4000000000000001, 7.78203058333749, 1, 0, 0],
  [1, 2, 21.5, 3.5, -23, -1.6, 8.112336284942824, 1, 0, 0],
  [2, 3, 23, 4, -24.5, -1.8, 8.487638069569176, 1, 0, 0],
  [3, 4, 24.5, 4.5, -26, -2, 8.902246907382429, 1, 0, 0],
];

// Composites.chain(stack, 0.3, 0, -0.3, 0, { stiffness: 0.5, length: 3, damping: 0.1, angularStiffness: 0.25,
// render: { visible: false } }) on Composites.stack(50, 80, 4, 1, 0, 0, callback) with
// Bodies.rectangle(x - 20, y, 53, 20).
const List<List<num>> _chainOptionsConstraints = [
  [0, 1, 15.899999999999999, 0, -15.899999999999999, 0, 3, 0.5, 0.1, 0.25],
  [1, 2, 15.899999999999999, 0, -15.899999999999999, 0, 3, 0.5, 0.1, 0.25],
  [2, 3, 15.899999999999999, 0, -15.899999999999999, 0, 3, 0.5, 0.1, 0.25],
];

// Composites.stack(10, 20, 4, 3, 6, 9, callback) with 20 x 14 rectangles: body positions.
const List<List<num>> _meshBracedPositions = [
  [20, 27],
  [46, 27],
  [72, 27],
  [98, 27],
  [20, 50],
  [46, 50],
  [72, 50],
  [98, 50],
  [20, 73],
  [46, 73],
  [72, 73],
  [98, 73],
];

// Composites.mesh(thatStack, 4, 3, true) without options.
const List<List<num>> _meshBracedConstraints = [
  [0, 1, 0, 0, 0, 0, 26, 1, 0, 0],
  [1, 2, 0, 0, 0, 0, 26, 1, 0, 0],
  [2, 3, 0, 0, 0, 0, 26, 1, 0, 0],
  [4, 5, 0, 0, 0, 0, 26, 1, 0, 0],
  [5, 6, 0, 0, 0, 0, 26, 1, 0, 0],
  [6, 7, 0, 0, 0, 0, 26, 1, 0, 0],
  [0, 4, 0, 0, 0, 0, 23, 1, 0, 0],
  [1, 4, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [1, 5, 0, 0, 0, 0, 23, 1, 0, 0],
  [0, 5, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [2, 5, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [2, 6, 0, 0, 0, 0, 23, 1, 0, 0],
  [1, 6, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [3, 6, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [3, 7, 0, 0, 0, 0, 23, 1, 0, 0],
  [2, 7, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [8, 9, 0, 0, 0, 0, 26, 1, 0, 0],
  [9, 10, 0, 0, 0, 0, 26, 1, 0, 0],
  [10, 11, 0, 0, 0, 0, 26, 1, 0, 0],
  [4, 8, 0, 0, 0, 0, 23, 1, 0, 0],
  [5, 8, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [5, 9, 0, 0, 0, 0, 23, 1, 0, 0],
  [4, 9, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [6, 9, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [6, 10, 0, 0, 0, 0, 23, 1, 0, 0],
  [5, 10, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [7, 10, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
  [7, 11, 0, 0, 0, 0, 23, 1, 0, 0],
  [6, 11, 0, 0, 0, 0, 34.713109915419565, 1, 0, 0],
];

// Composites.mesh(stack, 3, 3, false, { stiffness: 0.4, length: 30, damping: 0.05 }) on
// Composites.stack(10, 20, 3, 3, 6, 9, callback) with 20 x 14 rectangles.
const List<List<num>> _meshPlainConstraints = [
  [0, 1, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [1, 2, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [3, 4, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [4, 5, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [0, 3, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [1, 4, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [2, 5, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [6, 7, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [7, 8, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [3, 6, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [4, 7, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
  [5, 8, 0, 0, 0, 0, 30, 0.4, 0.05, 0],
];

// Composites.newtonsCradle(280, 100, 5, 30, 200): body positions.
const List<List<num>> _cradlePositions = [
  [280, 300],
  [337, 300],
  [394, 300],
  [451, 300],
  [508, 300],
];

// The constraints of that cradle.
const List<List<num>> _cradleConstraints = [
  [-1, 0, 280, 100, 0, 0, 200, 1, 0, 0],
  [-1, 1, 337, 100, 0, 0, 200, 1, 0, 0],
  [-1, 2, 394, 100, 0, 0, 200, 1, 0, 0],
  [-1, 3, 451, 100, 0, 0, 200, 1, 0, 0],
  [-1, 4, 508, 100, 0, 0, 200, 1, 0, 0],
];

// Composites.car(150, 100, 150, 30, 40): body positions (chassis, wheel A, wheel B).
const List<List<num>> _carPositions = [
  [150, 100],
  [95, 100],
  [205, 100],
];

// The two axles of that car.
const List<List<num>> _carConstraints = [
  [1, 0, 0, 0, -55, 0, 0, 1, 0, 0],
  [2, 0, 0, 0, 55, 0, 0, 1, 0, 0],
];

// The vertices of the chassis of that car (a 150 x 30 rectangle chamfered by 15).
const List<List<num>> _carChassisVertices = [
  [74.99999999999997, 100],
  [76.05527898366873, 94.4732689791623],
  [79.0726341035586, 89.72417037094863],
  [83.62751183376491, 86.42092070237476],
  [89.07902327537198, 85.02829996718162],
  [209.99999999999997, 85],
  [215.52673102083767, 86.05527898366876],
  [220.27582962905134, 89.07263410355863],
  [223.5790792976252, 93.62751183376494],
  [224.97170003281835, 99.07902327537201],
  [224.99999999999997, 100],
  [223.94472101633121, 105.5267310208377],
  [220.92736589644133, 110.27582962905137],
  [216.37248816623503, 113.57907929762523],
  [210.92097672462796, 114.97170003281836],
  [89.99999999999997, 115],
  [84.47326897916227, 113.94472101633124],
  [79.7241703709486, 110.92736589644136],
  [76.42092070237474, 106.37248816623506],
  [75.02829996718161, 100.92097672462798],
];

// Composites.softBody(250, 100, 4, 3, 3, 2, true, 18, { friction: 0.05 }, { damping: 0.02 }): the
// [index of bodyA, index of bodyB] of every constraint.
const List<List<num>> _softWiring = [
  [0, 1],
  [1, 2],
  [2, 3],
  [4, 5],
  [5, 6],
  [6, 7],
  [0, 4],
  [1, 4],
  [1, 5],
  [0, 5],
  [2, 5],
  [2, 6],
  [1, 6],
  [3, 6],
  [3, 7],
  [2, 7],
  [8, 9],
  [9, 10],
  [10, 11],
  [4, 8],
  [5, 8],
  [5, 9],
  [4, 9],
  [6, 9],
  [6, 10],
  [5, 10],
  [7, 10],
  [7, 11],
  [6, 11],
];

// The particle positions of that Matter.js soft body. Its particles are 18-sided polygons whose bounds are
// 35.454 wide and 36 tall.
const List<List<num>> _softMatterPolygonPositions = [
  [267.727, 118],
  [306.1809999999999, 118],
  [344.6349999999999, 118],
  [383.0889999999998, 118],
  [267.727, 156],
  [306.1809999999999, 156],
  [344.6349999999999, 156],
  [383.0889999999998, 156],
  [267.727, 194],
  [306.1809999999999, 194],
  [344.6349999999999, 194],
  [383.0889999999998, 194],
];

// Composites.stack(250, 100, 4, 3, 3, 2, callback) with Bodies.rectangle(x, y, 36, 36): what the Matter.js
// layout gives for bodies with the 36 x 36 bounds of a true circle of radius 18.
const List<List<num>> _softPositions = [
  [268, 118],
  [307, 118],
  [346, 118],
  [385, 118],
  [268, 156],
  [307, 156],
  [346, 156],
  [385, 156],
  [268, 194],
  [307, 194],
  [346, 194],
  [385, 194],
];

// Composites.mesh(thatStack, 4, 3, true, { stiffness: 0.2, damping: 0.02 }).
const List<List<num>> _softConstraints = [
  [0, 1, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [1, 2, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [2, 3, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [4, 5, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [5, 6, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [6, 7, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [0, 4, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [1, 4, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [1, 5, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [0, 5, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [2, 5, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [2, 6, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [1, 6, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [3, 6, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [3, 7, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [2, 7, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [8, 9, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [9, 10, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [10, 11, 0, 0, 0, 0, 39, 0.2, 0.02, 0],
  [4, 8, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [5, 8, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [5, 9, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [4, 9, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [6, 9, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [6, 10, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [5, 10, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [7, 10, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
  [7, 11, 0, 0, 0, 0, 38, 0.2, 0.02, 0],
  [6, 11, 0, 0, 0, 0, 54.45181356024793, 0.2, 0.02, 0],
];

// Composites.softBody(0, 0, 3, 3, 1, 1, false, 5): the [index of bodyA, index of bodyB] of every constraint.
const List<List<num>> _softPlainWiring = [
  [0, 1],
  [1, 2],
  [3, 4],
  [4, 5],
  [0, 3],
  [1, 4],
  [2, 5],
  [6, 7],
  [7, 8],
  [3, 6],
  [4, 7],
  [5, 8],
];
