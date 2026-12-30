import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

bool _isFiniteBody(Body body) {
  return body.position.x.isFinite &&
      body.position.y.isFinite &&
      body.angle.isFinite &&
      body.velocity.x.isFinite &&
      body.velocity.y.isFinite;
}

void main() {
  group('Constraint construction', () {
    test('length defaults to the initial distance between the two bodies', () {
      final a = Bodies.rectangle(100, 100, 20, 20);
      final b = Bodies.rectangle(130, 140, 20, 20);

      final constraint = Constraint(bodyA: a, bodyB: b);

      expect(constraint.length, closeTo(50, 1e-12));
      expect(constraint.currentLength, closeTo(50, 1e-12));
    });

    test('length defaults to the distance between the anchors when offsets and a world point are used', () {
      final body = Bodies.rectangle(200, 200, 40, 40);

      // World point (100, 80) to the body's corner at (220, 180).
      final constraint = Constraint(pointA: Vector(100, 80), bodyB: body, pointB: Vector(20, -20));

      expect(constraint.length, closeTo(math.sqrt(120 * 120 + 100 * 100), 1e-12));
      expect(constraint.worldPointA.x, 100);
      expect(constraint.worldPointA.y, 80);
      expect(constraint.worldPointB.x, 220);
      expect(constraint.worldPointB.y, 180);
    });

    test('an explicit length is kept even when it differs from the current distance', () {
      final a = Bodies.rectangle(0, 0, 20, 20);
      final b = Bodies.rectangle(100, 0, 20, 20);

      final constraint = Constraint(bodyA: a, bodyB: b, length: 30);

      expect(constraint.length, 30);
      expect(constraint.currentLength, closeTo(100, 1e-12));
    });

    test('stiffness defaults to 1, or to 0.7 for a zero-length (pin) constraint, as in Matter.js', () {
      final a = Bodies.rectangle(0, 0, 20, 20);
      final b = Bodies.rectangle(100, 0, 20, 20);

      expect(Constraint(bodyA: a, bodyB: b).stiffness, 1);
      expect(Constraint(pointA: Vector(0, 0), bodyB: a).stiffness, 0.7, reason: 'anchors coincide');
      expect(Constraint(bodyA: a, bodyB: b, length: 0).stiffness, 0.7, reason: 'explicit zero length');
      expect(Constraint(bodyA: a, bodyB: b, stiffness: 0.25).stiffness, 0.25);
      expect(Constraint(pointA: Vector(0, 0), bodyB: a, stiffness: 1).stiffness, 1, reason: 'explicit value wins');
    });

    test('other defaults: no damping, no angular stiffness, anchors at the body centres, a unique id', () {
      final a = Bodies.rectangle(10, 20, 20, 20);
      final b = Bodies.rectangle(100, 20, 20, 20);

      final first = Constraint(bodyA: a, bodyB: b);
      final second = Constraint(bodyA: a, bodyB: b);

      expect(first.damping, 0);
      expect(first.angularStiffness, 0);
      expect(first.label, 'Constraint');
      expect(first.type, 'constraint');
      expect(first.id, isNot(second.id));
      expect(first.pointA.x, 0);
      expect(first.pointA.y, 0);
      expect(first.worldPointA.x, 10);
      expect(first.worldPointA.y, 20);
      expect(first.worldPointB.x, 100);
      expect(first.render.visible, isTrue);
    });

    test('the constructor copies pointA / pointB instead of keeping the caller\'s vectors', () {
      final body = Bodies.rectangle(100, 100, 40, 40);
      final anchor = Vector(50, 50);
      final offset = Vector(20, 0);

      final constraint = Constraint(pointA: anchor, bodyB: body, pointB: offset);
      anchor.x = 999;
      offset.x = 999;

      expect(constraint.pointA.x, 50);
      expect(constraint.pointB.x, 20);
    });

    group('render.type is chosen automatically, matching Matter.js 0.17.1', () {
      late Body a;
      late Body b;
      setUp(() {
        a = Bodies.rectangle(0, 0, 10, 10);
        b = Bodies.rectangle(50, 0, 10, 10);
      });

      test('a stiff constraint with length is a line with anchors', () {
        final constraint = Constraint(bodyA: a, bodyB: b);
        expect(constraint.render.type, ConstraintRenderType.line);
        expect(constraint.render.anchors, isTrue);
      });

      test('stiffness below 0.9 makes it a spring; exactly 0.9 is still a line', () {
        expect(Constraint(bodyA: a, bodyB: b, stiffness: 0.5).render.type, ConstraintRenderType.spring);
        expect(Constraint(bodyA: a, bodyB: b, stiffness: 0.89).render.type, ConstraintRenderType.spring);
        expect(Constraint(bodyA: a, bodyB: b, stiffness: 0.9).render.type, ConstraintRenderType.line);
      });

      test('zero length with stiffness above 0.1 is a pin without anchors', () {
        final pin = Constraint(pointA: Vector(0, 0), bodyB: a);
        expect(pin.render.type, ConstraintRenderType.pin);
        expect(pin.render.anchors, isFalse);

        final explicitLength = Constraint(bodyA: a, bodyB: b, length: 0);
        expect(explicitLength.render.type, ConstraintRenderType.pin);
      });

      test('zero length with stiffness of 0.1 or less is a spring', () {
        expect(Constraint(pointA: Vector(0, 0), bodyB: a, stiffness: 0.05).render.type, ConstraintRenderType.spring);
        expect(Constraint(pointA: Vector(0, 0), bodyB: a, stiffness: 0.1).render.type, ConstraintRenderType.spring);
      });

      test('an explicit type is never overridden', () {
        final softLine = Constraint(
          bodyA: a,
          bodyB: b,
          stiffness: 0.01,
          render: ConstraintRenderOptions(type: ConstraintRenderType.line),
        );
        expect(softLine.render.type, ConstraintRenderType.line);

        final pinAsSpring = Constraint(
          pointA: Vector(0, 0),
          bodyB: a,
          render: ConstraintRenderOptions(type: ConstraintRenderType.spring),
        );
        expect(pinAsSpring.render.type, ConstraintRenderType.spring);

        final hidden = Constraint(
          bodyA: a,
          bodyB: b,
          stiffness: 0.2,
          render: ConstraintRenderOptions(type: ConstraintRenderType.none),
        );
        expect(hidden.render.type, ConstraintRenderType.none);
      });

      test('other render options given by the caller survive the automatic type choice', () {
        final constraint = Constraint(
          bodyA: a,
          bodyB: b,
          stiffness: 0.3,
          render: ConstraintRenderOptions(lineWidth: 7, visible: false),
        );
        expect(constraint.render.type, ConstraintRenderType.spring);
        expect(constraint.render.lineWidth, 7);
        expect(constraint.render.visible, isFalse);
      });
    });
  });

  group('pendulum on a world point', () {
    // A 40 x 40 bob hangs from (200, 100) on a rigid 100-unit rope, starting horizontal.
    late Engine engine;
    late Body bob;
    late Constraint rope;

    setUp(() {
      engine = Engine.create();
      bob = Bodies.rectangle(300, 100, 40, 40, BodyOptions(frictionAir: 0));
      rope = Constraint(pointA: Vector(200, 100), bodyB: bob);
      engine.world.add([bob, rope]);
    });

    test('matches Matter.js 0.17.1 after 30 and 60 steps', () {
      _step(engine, 30);
      expect(bob.position.x, closeTo(237.01497065164696, 1e-6));
      expect(bob.position.y, closeTo(192.89721173241807, 1e-6));
      expect(bob.angle, closeTo(0, 1e-9));

      _step(engine, 30);
      expect(bob.position.x, closeTo(107.34025623316089, 1e-6));
      expect(bob.position.y, closeTo(137.60547679612267, 1e-6));
    });

    test('the bob stays exactly one rope length from the anchor through the whole swing', () {
      expect(rope.length, closeTo(100, 1e-12));

      for (int step = 1; step <= 900; step++) {
        engine.update();
        expect(Vector.distance(bob.position, Vector(200, 100)), closeTo(100, 1e-6), reason: 'step $step');
        expect(rope.currentLength, closeTo(100, 1e-6), reason: 'step $step');
      }
    });

    test('it keeps swinging from side to side and the swing never grows', () {
      // Angle of the rope from straight down; +/- pi/2 at the horizontal start.
      final angles = <double>[];
      for (int step = 0; step < 1200; step++) {
        engine.update();
        angles.add(math.atan2(bob.position.x - 200, bob.position.y - 100));
      }

      final apexes = <double>[];
      for (int i = 1; i < angles.length - 1; i++) {
        if (angles[i].abs() > angles[i - 1].abs() && angles[i].abs() >= angles[i + 1].abs()) apexes.add(angles[i]);
      }

      // Matter.js 0.17.1: 19 apexes, starting -1.2685, 1.0704, -0.9257 and ending at -0.195.
      expect(apexes, hasLength(19));
      expect(apexes[0], closeTo(-1.2685, 1e-3));
      expect(apexes[1], closeTo(1.0704, 1e-3));
      expect(apexes[2], closeTo(-0.9257, 1e-3));
      expect(apexes.last, closeTo(-0.195, 1e-3));
      for (int i = 0; i < apexes.length; i++) {
        expect(apexes[i].abs(), lessThan(math.pi / 2), reason: 'apex $i must not exceed the starting angle');
        if (i > 0) {
          expect(apexes[i].sign, -apexes[i - 1].sign, reason: 'apex $i must be on the opposite side');
          expect(apexes[i].abs(), lessThan(apexes[i - 1].abs()), reason: 'apex $i must not be higher than the last');
        }
      }
    });

    test('the solver does not move the world anchor or mutate the vector the caller passed in', () {
      final anchor = Vector(200, 100);
      final engine = Engine.create();
      final bob = Bodies.rectangle(300, 100, 40, 40);
      final rope = Constraint(pointA: anchor, bodyB: bob, pointB: Vector(-20, 0));
      engine.world.add([bob, rope]);

      _step(engine, 120);

      expect(anchor.x, 200);
      expect(anchor.y, 100);
      expect(rope.pointA.x, 200, reason: 'a world anchor must stay put');
      expect(rope.pointA.y, 100);
      expect(bob.angle, isNot(closeTo(0, 0.1)), reason: 'test setup: the bob has rotated');
    });

    test('removing the constraint from the world frees the bob', () {
      _step(engine, 20);
      expect(Vector.distance(bob.position, Vector(200, 100)), closeTo(100, 1e-6));

      engine.world.remove(rope);
      _step(engine, 60);

      expect(engine.world.allConstraints(), isEmpty);
      expect(Vector.distance(bob.position, Vector(200, 100)), greaterThan(300), reason: 'the bob flies off');
    });
  });

  group('rigid rod between two bodies', () {
    test('matches Matter.js 0.17.1 after 30 steps and keeps its length within 1% for 600 steps', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(100, 100, 40, 40);
      final b = Bodies.rectangle(200, 100, 40, 40);
      a.setVelocity(Vector(0, -3));
      b.setVelocity(Vector(0, 3));
      final rod = Constraint(bodyA: a, bodyB: b);
      engine.world.add([a, b, rod]);
      expect(rod.length, closeTo(100, 1e-12));

      for (int step = 1; step <= 600; step++) {
        engine.update();
        expect(Vector.distance(a.position, b.position), closeTo(100, 1), reason: 'step $step');

        if (step == 30) {
          expect(a.position.x, closeTo(145.80268386140045, 1e-6));
          expect(a.position.y, closeTo(167.6858462522169, 1e-6));
          expect(b.position.x, closeTo(154.1973161386015, 1e-6));
          expect(b.position.y, closeTo(267.33287404999203, 1e-6));
        }
      }
    });

    test('a rod pulls two separated bodies together to its length, sharing the correction by mass', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final heavy = Bodies.rectangle(0, 0, 40, 40, BodyOptions(mass: 9, frictionAir: 0.2));
      final light = Bodies.rectangle(200, 0, 40, 40, BodyOptions(mass: 1, frictionAir: 0.2));
      engine.world.add([heavy, light, Constraint(bodyA: heavy, bodyB: light, length: 100, stiffness: 0.02)]);

      _step(engine, 600);

      // Matter.js 0.17.1: heavy ends at x = 10, light at x = 110. The light body does 9/10 of the moving,
      // so the centre of mass (at x = 20) stays where it was.
      expect(heavy.position.x, closeTo(10, 1e-6));
      expect(light.position.x, closeTo(110, 1e-6));
      expect((heavy.position.x * 9 + light.position.x * 1) / 10, closeTo(20, 1e-6));
      expect(heavy.position.y, closeTo(0, 1e-9));
    });
  });

  group('soft spring', () {
    /// A box on a 100-unit spring from (200, 100), released 60 units too long, in zero gravity.
    ({Engine engine, Body box, Constraint spring}) build(double damping) {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 260, 40, 40, BodyOptions(frictionAir: 0));
      final spring = Constraint(pointA: Vector(200, 100), bodyB: box, length: 100, stiffness: 0.001, damping: damping);
      engine.world.add([box, spring]);
      return (engine: engine, box: box, spring: spring);
    }

    test('without damping it oscillates about its rest length (Matter.js 0.17.1 parity at step 30)', () {
      final scene = build(0);
      expect(scene.spring.render.type, ConstraintRenderType.spring);

      final ys = <double>[];
      for (int step = 0; step < 600; step++) {
        scene.engine.update();
        ys.add(scene.box.position.y);
      }

      expect(ys[29], closeTo(157.27742219065982, 1e-6));
      // It passes through the rest position (y = 200) again and again...
      int crossings = 0;
      for (int i = 1; i < ys.length; i++) {
        if ((ys[i] - 200) * (ys[i - 1] - 200) < 0) crossings++;
      }
      expect(crossings, 16, reason: 'Matter.js 0.17.1 crosses the rest length 16 times in 600 steps');
      // ...overshooting to the other side, and is still swinging widely after 5 seconds.
      expect(ys.reduce(math.min), lessThan(150));
      final double lateAmplitude = ys.sublist(300).map((y) => (y - 200).abs()).reduce(math.max);
      expect(lateAmplitude, closeTo(30.24, 0.05));
      expect(scene.box.position.x, closeTo(200, 1e-9), reason: 'the motion stays on the spring axis');
    });

    test('with damping it returns to its rest length without oscillating and stays there', () {
      final scene = build(0.1);

      final ys = <double>[];
      for (int step = 0; step < 600; step++) {
        scene.engine.update();
        ys.add(scene.box.position.y);
      }

      expect(ys[29], closeTo(231.50967001917584, 1e-6), reason: 'Matter.js 0.17.1 value at step 30');
      expect(ys.every((y) => y > 200 - 1e-3), isTrue, reason: 'heavily damped: no overshoot past the rest length');
      for (int i = 1; i < ys.length; i++) {
        expect(ys[i], lessThanOrEqualTo(ys[i - 1] + 1e-9), reason: 'step $i: monotonic approach');
      }
      expect(ys.last, closeTo(200, 1e-3));
      expect(scene.spring.currentLength, closeTo(100, 1e-3));
      expect(scene.box.speed, lessThan(1e-4));
    });

    test('a spring under gravity settles below its rest length, the softer the lower', () {
      double settle(double stiffness) {
        final engine = Engine.create();
        final box = Bodies.rectangle(200, 200, 40, 40);
        engine.world.add([box, Constraint(pointA: Vector(200, 100), bodyB: box, stiffness: stiffness, damping: 0.1)]);
        _step(engine, 899);
        final double before = box.position.y;
        engine.update();
        expect(box.position.y, closeTo(before, 1e-9), reason: 'stiffness $stiffness: should have settled');
        return box.position.y;
      }

      // Expected resting heights from Matter.js 0.17.1.
      expect(settle(0.05), closeTo(200.61408373167927, 1e-6));
      expect(settle(0.005), closeTo(207.12549919125874, 1e-6));
    });
  });

  group('anchors away from the body centre', () {
    test('a bar pinned by its end swings and turns about the pin (Matter.js 0.17.1 parity)', () {
      final engine = Engine.create();
      final bar = Bodies.rectangle(240, 100, 80, 20, BodyOptions(frictionAir: 0));
      final pin = Constraint(pointA: Vector(200, 100), bodyB: bar, pointB: Vector(-40, 0));
      engine.world.add([bar, pin]);
      expect(pin.length, 0);
      expect(pin.stiffness, 0.7);

      _step(engine, 30);

      expect(bar.position.x, closeTo(212.90620179759517, 1e-6));
      expect(bar.position.y, closeTo(137.8487938437177, 1e-6));
      expect(bar.angle, closeTo(1.242191647002907, 1e-6));
      expect(pin.pointB.x, closeTo(-12.911254063700648, 1e-6));
      expect(pin.pointB.y, closeTo(-37.85894238489201, 1e-6));
    });

    test('pointB rotates with the body, so worldPointB stays on the same spot of the bar and at the pin', () {
      final engine = Engine.create();
      final bar = Bodies.rectangle(240, 100, 80, 20, BodyOptions(frictionAir: 0));
      final pin = Constraint(pointA: Vector(200, 100), bodyB: bar, pointB: Vector(-40, 0));
      engine.world.add([bar, pin]);
      double maxAngle = 0;

      for (int step = 1; step <= 300; step++) {
        engine.update();
        maxAngle = math.max(maxAngle, bar.angle.abs());

        // The anchor was the middle of the bar's left end: the midpoint of vertices 0 and 3.
        final Vector leftEnd = Vector(
          (bar.vertices[0].x + bar.vertices[3].x) / 2,
          (bar.vertices[0].y + bar.vertices[3].y) / 2,
        );
        final Vector worldB = pin.worldPointB;
        expect(Vector.distance(worldB, leftEnd), lessThan(0.05), reason: 'step $step: anchor left the bar end');
        // Matter.js 0.17.1 keeps the anchor within 0.012 of the pin for this scene.
        expect(Vector.distance(worldB, Vector(200, 100)), lessThan(0.02), reason: 'step $step: pin gap');
        // The stored offset keeps its length; only its direction changes.
        expect(pin.pointB.magnitude(), closeTo(40, 1e-9), reason: 'step $step');
        // Its direction is the body's angle (it lags by at most the last solver correction).
        final Vector expected = Vector(-40, 0).rotate(bar.angle);
        expect(Vector.distance(pin.pointB, expected), lessThan(0.05), reason: 'step $step: offset vs body angle');
      }

      expect(maxAngle, greaterThan(2.5), reason: 'test setup: the bar must have swung through a large angle');
    });

    test('pointA on a body rotates with it too (two bars hinged end to end)', () {
      final engine = Engine.create();
      final upper = Bodies.rectangle(240, 100, 80, 20);
      final lower = Bodies.rectangle(320, 100, 80, 20);
      final shoulder = Constraint(pointA: Vector(200, 100), bodyB: upper, pointB: Vector(-40, 0));
      final elbow = Constraint(bodyA: upper, pointA: Vector(40, 0), bodyB: lower, pointB: Vector(-40, 0));
      engine.world.add([upper, lower, shoulder, elbow]);

      for (int step = 1; step <= 240; step++) {
        engine.update();
        final Vector upperRightEnd = Vector(
          (upper.vertices[1].x + upper.vertices[2].x) / 2,
          (upper.vertices[1].y + upper.vertices[2].y) / 2,
        );
        final Vector lowerLeftEnd = Vector(
          (lower.vertices[0].x + lower.vertices[3].x) / 2,
          (lower.vertices[0].y + lower.vertices[3].y) / 2,
        );
        expect(Vector.distance(elbow.worldPointA, upperRightEnd), lessThan(0.2), reason: 'step $step: pointA');
        expect(Vector.distance(elbow.worldPointB, lowerLeftEnd), lessThan(0.2), reason: 'step $step: pointB');
        expect(elbow.currentLength, lessThan(1.5), reason: 'step $step: the elbow joint must hold');
      }

      expect(upper.angle.abs(), greaterThan(1), reason: 'test setup: the arm has swung down');
    });

    test('angularStiffness 1 stops the constraint from turning the body; 0 lets it turn', () {
      double swing(double angularStiffness) {
        final engine = Engine.create();
        final bar = Bodies.rectangle(240, 100, 80, 20);
        engine.world.add([
          bar,
          Constraint(pointA: Vector(200, 100), bodyB: bar, pointB: Vector(-40, 0), angularStiffness: angularStiffness),
        ]);
        _step(engine, 60);
        return bar.angle;
      }

      expect(swing(1), 0);
      expect(swing(0).abs(), greaterThan(1));
    });
  });

  group('constraints and static bodies', () {
    test('a body tied to a static body swings around it (Matter.js 0.17.1 parity) and the static body never moves', () {
      final engine = Engine.create();
      final post = Bodies.rectangle(200, 100, 20, 20, BodyOptions(isStatic: true));
      final bob = Bodies.rectangle(300, 100, 40, 40);
      final rope = Constraint(bodyA: post, bodyB: bob);
      engine.world.add([post, bob, rope]);

      for (int step = 1; step <= 300; step++) {
        engine.update();
        expect(Vector.distance(bob.position, post.position), closeTo(100, 1e-6), reason: 'step $step');
        if (step == 30) {
          expect(bob.position.x, closeTo(245.98531622945092, 1e-6));
          expect(bob.position.y, closeTo(188.7994971341471, 1e-6));
        }
      }

      expect(bob.position.x, closeTo(185.20169405832306, 1e-4));
      expect(bob.position.y, closeTo(198.8989895866309, 1e-4));
      expect(post.position.x, 200);
      expect(post.position.y, 100);
      expect(post.angle, 0);
    });

    test('a constraint between two static bodies changes nothing and produces no NaN', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(100, 100, 20, 20, BodyOptions(isStatic: true));
      final b = Bodies.rectangle(200, 100, 20, 20, BodyOptions(isStatic: true));
      final watcher = Bodies.rectangle(400, 100, 20, 20);
      // Stretched and compressed variants, plus a zero-length one.
      engine.world.add([
        a,
        b,
        watcher,
        Constraint(bodyA: a, bodyB: b, length: 10),
        Constraint(bodyA: a, bodyB: b, length: 500, stiffness: 0.3, damping: 0.5),
        Constraint(bodyA: a, bodyB: a),
      ]);

      _step(engine, 60);

      expect(a.position.x, 100);
      expect(a.position.y, 100);
      expect(b.position.x, 200);
      expect(b.position.y, 100);
      expect(_isFiniteBody(a) && _isFiniteBody(b) && _isFiniteBody(watcher), isTrue);
    });

    test('a constraint with no bodies at all is ignored', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(100, 100, 20, 20, BodyOptions(frictionAir: 0));
      final dangling = Constraint(pointA: Vector(0, 0), pointB: Vector(50, 0), length: 10, damping: 0.1);
      engine.world.add([box, dangling]);

      _step(engine, 60);

      expect(dangling.pointA.x, 0);
      expect(dangling.pointB.x, 50);
      expect(_isFiniteBody(box), isTrue);
      // The box is simply in free fall: 0.5 * g * n * (n + 1) with g = 0.001 * (1000 / 60)^2 per step^2.
      expect(box.position.y, closeTo(100 + (1000 / 60) * (1000 / 60) * 0.001 * 60 * 61 / 2, 1e-9));
    });

    test('a constraint whose two anchors coincide on a moving body does not produce NaN', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(100, 100, 20, 20);
      final b = Bodies.rectangle(100, 100, 20, 20, BodyOptions(collisionFilter: CollisionFilter(mask: 0)));
      a.collisionFilter.mask = 0;
      engine.world.add([a, b, Constraint(bodyA: a, bodyB: b, damping: 0.2)]);

      _step(engine, 120);

      expect(_isFiniteBody(a) && _isFiniteBody(b), isTrue);
      expect(Vector.distance(a.position, b.position), lessThan(1e-6));
    });

    test('a zero-length pin through the centre holds a body in place against gravity', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 100, 40, 40);
      final pin = Constraint(pointA: Vector(200, 100), bodyB: box);
      engine.world.add([box, pin]);
      expect(pin.render.type, ConstraintRenderType.pin);

      for (int step = 1; step <= 300; step++) {
        engine.update();
        // Matter.js 0.17.1: the box never strays more than 0.00685 from the pin.
        expect(Vector.distance(box.position, Vector(200, 100)), lessThan(0.01), reason: 'step $step');
      }
      expect(box.position.y, closeTo(99.9931815172779, 1e-6), reason: 'Matter.js 0.17.1 value after 300 steps');
    });

    test('making the anchoring body static mid-swing turns it into a fixed pivot', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final hub = Bodies.rectangle(200, 100, 20, 20, BodyOptions(frictionAir: 0));
      final bob = Bodies.rectangle(300, 100, 20, 20, BodyOptions(frictionAir: 0));
      bob.setVelocity(Vector(0, 4));
      engine.world.add([hub, bob, Constraint(bodyA: hub, bodyB: bob)]);
      _step(engine, 20);
      expect(Vector.distance(hub.position, Vector(200, 100)), greaterThan(5), reason: 'the free hub is dragged along');

      hub.setStatic(true);
      final Vector pivot = hub.position.clone();
      _step(engine, 200);

      expect(hub.position.x, pivot.x);
      expect(hub.position.y, pivot.y);
      expect(Vector.distance(bob.position, pivot), closeTo(100, 1e-6));
    });
  });

  group('hanging chain of 8 links', () {
    // Eight 30 x 10 links laid out horizontally from (185, 100), pinned end to end, the first to the world.
    late Engine engine;
    late List<Body> links;
    late List<Constraint> joints;

    setUp(() {
      engine = Engine.create();
      final int group = Body.nextGroup(true);
      links = [
        for (int i = 0; i < 8; i++)
          Bodies.rectangle(200.0 + i * 30, 100, 30, 10, BodyOptions(collisionFilter: CollisionFilter(group: group))),
      ];
      joints = [
        Constraint(pointA: Vector(185, 100), bodyB: links[0], pointB: Vector(-15, 0)),
        for (int i = 0; i < 7; i++)
          Constraint(bodyA: links[i], pointA: Vector(15, 0), bodyB: links[i + 1], pointB: Vector(-15, 0)),
      ];
      engine.world.add([...links, ...joints]);
    });

    test('every joint is a zero-length pin with the default stiffness of 0.7', () {
      for (final joint in joints) {
        expect(joint.length, 0);
        expect(joint.stiffness, 0.7);
        expect(joint.render.type, ConstraintRenderType.pin);
      }
    });

    test('moves step for step like Matter.js 0.17.1 for the first 30 steps', () {
      // sum over links of (i + 1) * (x + 2 y + 50 angle) after each step, from Matter.js 0.17.1.
      const digests = <double>[
        19460.137634652754, 19500.175205547224, 19559.81774100537, 19638.638860408144, 19736.021239752154, //
        19851.10522910676, 19982.773016130897, 20129.69303767008, 20290.438909741697, 20463.666430781617,
        20648.293973913365, 20843.615704106713, 21049.30123778666, 21265.282963247457, 21491.572278600932,
        21728.06321331067, 21974.378863729347, 22229.79970656006, 22493.287893125682, 22763.592645747933,
        23039.39642312953, 23319.449688454533, 23602.651105794466, 23888.056775215387, 24174.83242092342,
        24462.180181406547, 24749.270417463173, 25035.194744644337, 25318.941234234575, 25599.385504554717,
      ];
      // x, y, angle of each link after step 30, from Matter.js 0.17.1.
      const frame30 = <List<double>>[
        [192.47839843088647, 113.55579444476382, 1.0669595373830496],
        [208.25418897924854, 139.74476611695272, 0.9912356577340542],
        [225.63974003971467, 164.81996009380504, 0.9387729769961407],
        [245.67810059075, 187.5469929319966, 0.7593741741171021],
        [270.44922524516505, 204.32620994864592, 0.4334839851347641],
        [299.0710185758367, 213.2185025570211, 0.1701561078177715],
        [328.9798104584349, 216.47478788891098, 0.047084753931684466],
        [359.0082814160073, 217.30529604420397, 0.008269680614653987],
      ];

      for (int step = 1; step <= 30; step++) {
        engine.update();
        double digest = 0;
        for (int i = 0; i < links.length; i++) {
          digest += (i + 1) * (links[i].position.x + 2 * links[i].position.y + 50 * links[i].angle);
        }
        expect(digest, closeTo(digests[step - 1], 1e-6), reason: 'step $step');
      }

      for (int i = 0; i < links.length; i++) {
        expect(links[i].position.x, closeTo(frame30[i][0], 1e-6), reason: 'link $i x');
        expect(links[i].position.y, closeTo(frame30[i][1], 1e-6), reason: 'link $i y');
        expect(links[i].angle, closeTo(frame30[i][2], 1e-6), reason: 'link $i angle');
      }
    });

    test('never stretches more than 15% while it swings down and settles', () {
      // Unstretched, the far link's centre is 7.5 links (225 units) from the anchor.
      const double nominal = 225;
      double longest = 0;

      for (int step = 1; step <= 600; step++) {
        engine.update();
        longest = math.max(longest, Vector.distance(links.last.position, Vector(185, 100)));
        for (final joint in joints) {
          expect(joint.currentLength, lessThan(30 * 0.15), reason: 'step $step: joint ${joint.id} opened up');
        }
      }

      expect(longest, lessThan(nominal * 1.15));
      expect(longest, closeTo(229.68, 0.5), reason: 'Matter.js 0.17.1 peaks at 229.68');
      // After 10 seconds it hangs almost straight down from the anchor.
      expect(links.last.position.y, closeTo(327.2, 1));
      expect(links.last.position.x, closeTo(185, 5));
      for (final link in links) {
        expect(_isFiniteBody(link), isTrue);
      }
    });
  });
}
