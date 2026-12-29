import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const double _eps = 1e-9;

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

/// An engine without gravity, so bodies only move by their own velocity.
Engine _zeroGravityEngine({int subSteps = 1}) {
  return Engine(subSteps: subSteps, gravity: EngineGravityOptions(x: 0, y: 0));
}

/// The Matter.js default palette that dynamic bodies pick their fill from.
const List<Color> _palette = [
  Color(0xFFf19648),
  Color(0xFFf5d259),
  Color(0xFFf55a3c),
  Color(0xFF063e7b),
  Color(0xFFececd1),
];

/// Options with the fields users most often set, including every mutable one.
BodyOptions _richOptions() {
  return BodyOptions(
    userData: <String, int>{'score': 10},
    angle: 0.25,
    velocity: Vector(3, -2),
    angularVelocity: 0.05,
    position: Vector(11, 22),
    force: Vector(0.001, 0.002),
    restitution: 0.8,
    friction: 0.3,
    frictionAir: 0,
    collisionFilter: CollisionFilter(group: -3, category: 0x0004, mask: 0x0003),
    render: BodyRenderOptions(opacity: 0.5),
    chamfer: ChamferOptions(radius: [4]),
  );
}

void main() {
  group('reusing one BodyOptions instance', () {
    test('a circle followed by a rectangle does not make the rectangle a circle', () {
      final options = BodyOptions(restitution: 0.8);

      final circle = Bodies.circle(0, 0, 20, options);
      final rectangle = Bodies.rectangle(0, 0, 40, 40, options);

      expect(circle.isCircle, isTrue);
      expect(circle.circleRadius, 20);
      expect(rectangle.isCircle, isFalse);
      expect(rectangle.circleRadius, isNull);
      expect(rectangle.vertices, hasLength(4));
      expect(rectangle.area, closeTo(1600, _eps));
      expect(rectangle.inertia, closeTo(4 * 1.6 * (1600 + 1600) / 12, _eps));
      expect(rectangle.bounds.min.x, closeTo(-20, _eps));
      expect(rectangle.bounds.max.x, closeTo(20, _eps));
      expect(options.circleRadius, isNull);
    });

    test('a circle followed by a polygon and a trapezoid leaves those as polygons', () {
      final options = BodyOptions(friction: 0.4);

      Bodies.circle(0, 0, 20, options);
      final polygon = Bodies.polygon(0, 0, 5, 20, options);
      final trapezoid = Bodies.trapezoid(0, 0, 60, 30, 0.5, options);

      expect(polygon.isCircle, isFalse);
      expect(polygon.vertices, hasLength(5));
      expect(trapezoid.isCircle, isFalse);
      expect(trapezoid.vertices, hasLength(4));
    });

    test('every factory still applies its own default label', () {
      final options = BodyOptions(restitution: 0.8);

      expect(Bodies.circle(0, 0, 20, options).label, 'Circle Body');
      expect(Bodies.rectangle(0, 0, 40, 40, options).label, 'Rectangle Body');
      expect(Bodies.polygon(0, 0, 5, 20, options).label, 'Polygon Body');
      expect(Bodies.trapezoid(0, 0, 60, 30, 0.5, options).label, 'Trapezoid Body');
      expect(options.label, isNull);
    });

    test('every body is placed at the coordinates given to its factory', () {
      final options = BodyOptions(restitution: 0.8);

      final first = Bodies.rectangle(10, 20, 40, 40, options);
      final second = Bodies.rectangle(300, 400, 40, 40, options);
      final third = Bodies.circle(-50, -60, 10, options);

      _expectVector(first.position, 10, 20);
      _expectVector(second.position, 300, 400);
      _expectVector(third.position, -50, -60);
      expect(options.position, isNull);
    });

    test('the factories leave the options object exactly as it was', () {
      final options = _richOptions();
      final userData = options.userData;
      final velocity = options.velocity;
      final position = options.position;
      final force = options.force;
      final filter = options.collisionFilter;
      final render = options.render;
      final chamfer = options.chamfer;

      Bodies.rectangle(100, 200, 80, 40, options);
      Bodies.circle(100, 200, 30, options);
      Bodies.polygon(100, 200, 6, 30, options);
      Bodies.trapezoid(100, 200, 80, 40, 0.5, options);
      Body.create(options);

      expect(options.label, isNull);
      expect(options.vertices, isNull);
      expect(options.circleRadius, isNull);
      expect(options.parts, isNull);
      expect(options.positionPrev, isNull);
      expect(options.anglePrev, isNull);
      expect(options.bounds, isNull);
      expect(options.axes, isNull);
      expect(options.area, isNull);
      expect(options.mass, isNull);
      expect(options.inertia, isNull);
      expect(options.isStatic, isNull);

      expect(options.angle, 0.25);
      expect(options.angularVelocity, 0.05);
      expect(options.restitution, 0.8);
      expect(options.friction, 0.3);
      expect(options.frictionAir, 0);

      expect(identical(options.userData, userData), isTrue);
      expect(identical(options.velocity, velocity), isTrue);
      expect(identical(options.position, position), isTrue);
      expect(identical(options.force, force), isTrue);
      expect(identical(options.collisionFilter, filter), isTrue);
      expect(identical(options.render, render), isTrue);
      expect(identical(options.chamfer, chamfer), isTrue);

      _expectVector(options.velocity!, 3, -2, tolerance: 0);
      _expectVector(options.position!, 11, 22, tolerance: 0);
      _expectVector(options.force!, 0.001, 0.002, tolerance: 0);
      expect(options.collisionFilter!.group, -3);
      expect(options.collisionFilter!.category, 0x0004);
      expect(options.collisionFilter!.mask, 0x0003);
      expect(options.render!.opacity, 0.5);
      expect(options.render!.visible, isTrue);
      expect(options.render!.fillStyle, isNull, reason: 'the default fill colour must go to the body, not the options');
      expect(options.render!.strokeStyle, isNull);
      expect(options.render!.lineWidth, isNull);
      expect(options.render!.sprite.xOffset, 0, reason: 'the sprite anchor must not accumulate in the options');
      expect(options.render!.sprite.yOffset, 0);
      expect(options.chamfer!.radius, [4]);
    });

    test('simulating a body does not change the options it was created from', () {
      final options = _richOptions();
      final engine = Engine();
      final body = Bodies.rectangle(100, 200, 80, 40, options);
      engine.world.add(body);

      for (var i = 0; i < 5; i++) {
        engine.update();
      }

      expect(body.position.x, isNot(closeTo(100, 1)));
      _expectVector(options.velocity!, 3, -2, tolerance: 0);
      _expectVector(options.position!, 11, 22, tolerance: 0);
      _expectVector(options.force!, 0.001, 0.002, tolerance: 0);
      expect(options.angle, 0.25);
    });
  });

  group('two bodies created from the same options', () {
    test('do not share their velocity vector with each other or with the options', () {
      final options = _richOptions();
      final a = Bodies.rectangle(0, 0, 40, 40, options);
      final b = Bodies.rectangle(100, 0, 40, 40, options);

      expect(identical(a.velocity, b.velocity), isFalse);
      expect(identical(a.velocity, options.velocity), isFalse);

      a.setVelocity(Vector(9, 9));
      a.velocity.x = 123;

      _expectVector(b.velocity, 3, -2);
      _expectVector(options.velocity!, 3, -2, tolerance: 0);
    });

    test('do not share their position (Body.create with a position option)', () {
      final options = BodyOptions(position: Vector(50, 60), velocity: Vector(1, 0));
      final a = Body.create(options);
      final b = Body.create(options);

      expect(identical(a.position, b.position), isFalse);
      expect(identical(a.position, options.position), isFalse);
      expect(identical(a.positionPrev, b.positionPrev), isFalse);

      a.setPosition(Vector(500, 600));

      _expectVector(a.position, 500, 600);
      _expectVector(b.position, 50, 60);
      _expectVector(b.vertices[0], 30, 40);
      _expectVector(options.position!, 50, 60, tolerance: 0);
    });

    test('do not share render options: recolouring one leaves the other and the options alone', () {
      final options = BodyOptions(render: BodyRenderOptions(fillStyle: const Color(0xFF112233), opacity: 0.5));
      final a = Bodies.rectangle(0, 0, 40, 40, options);
      final b = Bodies.rectangle(100, 0, 40, 40, options);

      expect(identical(a.render, b.render), isFalse);
      expect(identical(a.render, options.render), isFalse);
      expect(identical(a.render.sprite, b.render.sprite), isFalse);
      expect(identical(a.render.sprite, options.render!.sprite), isFalse);

      a.render.fillStyle = const Color(0xFFFF0000);
      a.render.opacity = 1;
      a.render.visible = false;
      a.render.sprite.xScale = 7;

      expect(b.render.fillStyle, const Color(0xFF112233));
      expect(b.render.opacity, 0.5);
      expect(b.render.visible, isTrue);
      expect(b.render.sprite.xScale, 1);
      expect(options.render!.fillStyle, const Color(0xFF112233));
      expect(options.render!.opacity, 0.5);
      expect(options.render!.visible, isTrue);
      expect(options.render!.sprite.xScale, 1);
    });

    test('both get the centred sprite anchor instead of accumulating it', () {
      final options = BodyOptions(render: BodyRenderOptions());
      final a = Bodies.rectangle(0, 0, 40, 40, options);
      final b = Bodies.rectangle(100, 0, 40, 40, options);

      // Matter.js: Bodies.rectangle(...).render.sprite.xOffset == 0.5 (the centre of mass, as a fraction of the size).
      expect(a.render.sprite.xOffset, closeTo(0.5, _eps));
      expect(a.render.sprite.yOffset, closeTo(0.5, _eps));
      expect(b.render.sprite.xOffset, closeTo(0.5, _eps));
      expect(b.render.sprite.yOffset, closeTo(0.5, _eps));
    });

    test('do not share their collision filter', () {
      final options = BodyOptions(collisionFilter: CollisionFilter(group: -3, category: 0x0004, mask: 0x0003));
      final a = Bodies.circle(0, 0, 10, options);
      final b = Bodies.circle(100, 0, 10, options);

      expect(identical(a.collisionFilter, b.collisionFilter), isFalse);
      expect(identical(a.collisionFilter, options.collisionFilter), isFalse);

      a.collisionFilter.group = 9;
      a.collisionFilter.category = 0x0010;
      a.collisionFilter.mask = 0;

      expect(b.collisionFilter.group, -3);
      expect(b.collisionFilter.category, 0x0004);
      expect(b.collisionFilter.mask, 0x0003);
      expect(options.collisionFilter!.group, -3);
      expect(options.collisionFilter!.category, 0x0004);
      expect(options.collisionFilter!.mask, 0x0003);
    });

    test('do not share force, positionPrev or bounds given in the options', () {
      final options = BodyOptions(
        force: Vector(0.001, 0.002),
        positionPrev: Vector(-1, -1),
        bounds: Bounds.fromLTRB(-20, -20, 20, 20),
      );
      final a = Body.create(options);
      final b = Body.create(options);

      expect(identical(a.force, b.force), isFalse);
      expect(identical(a.force, options.force), isFalse);
      expect(identical(a.positionPrev, options.positionPrev), isFalse);
      expect(identical(a.bounds, b.bounds), isFalse);
      expect(identical(a.bounds, options.bounds), isFalse);

      a.applyForce(a.position, Vector(1, 1));
      a.setPosition(Vector(500, 500));

      _expectVector(b.force, 0.001, 0.002);
      _expectVector(options.force!, 0.001, 0.002, tolerance: 0);
      _expectVector(options.positionPrev!, -1, -1, tolerance: 0);
      expect(options.bounds!.min.x, -20);
      expect(options.bounds!.max.y, 20);
      expect(b.bounds.min.x, closeTo(-20, _eps));
    });

    test('do not share vertices given in the options', () {
      final options = BodyOptions(vertices: Vertices.fromPath('L 0 0 L 30 0 L 0 30'));
      final a = Body.create(options);
      final b = Body.create(options);

      expect(identical(a.vertices, b.vertices), isFalse);
      expect(identical(a.vertices[0], b.vertices[0]), isFalse);

      a.setPosition(Vector(500, 500));
      a.setAngle(1);

      _expectVector(b.vertices[0], -10, -10);
      _expectVector(b.vertices[1], 20, -10);
      _expectVector(b.vertices[2], -10, 20);
      _expectVector(options.vertices![1], 30, 0, tolerance: 0);
    });

    test('do not share axes given in the options', () {
      final options = BodyOptions(axes: [Vector(0, 1), Vector(1, 0)]);
      final a = Body.create(options);
      final b = Body.create(options);

      expect(identical(a.axes, b.axes), isFalse);
      expect(identical(a.axes, options.axes), isFalse);

      a.setAngle(math.pi / 2);

      _expectVector(b.axes[0], 0, 1);
      _expectVector(b.axes[1], 1, 0);
      _expectVector(options.axes![0], 0, 1, tolerance: 0);
      _expectVector(options.axes![1], 1, 0, tolerance: 0);
    });

    test('move independently once simulated', () {
      final options = BodyOptions(velocity: Vector(3, -2), frictionAir: 0);
      final engine = _zeroGravityEngine();
      final a = Bodies.rectangle(0, 0, 40, 40, options);
      final b = Bodies.rectangle(500, 0, 40, 40, options);
      engine.world.add(a);

      engine.update();
      engine.update();

      _expectVector(a.position, 6, -4);
      _expectVector(b.position, 500, 0, tolerance: 0);
      _expectVector(b.velocity, 3, -2);
      _expectVector(options.velocity!, 3, -2, tolerance: 0);
    });

    test('get the same userData object, which is the caller\'s to share', () {
      final data = <String, int>{'score': 10};
      final options = BodyOptions(userData: data);

      expect(identical(Bodies.circle(0, 0, 10, options).userData, data), isTrue);
      expect(identical(Bodies.rectangle(0, 0, 10, 10, options).userData, data), isTrue);
    });
  });

  group('BodyOptions.copy', () {
    test('returns a distinct object carrying every field', () {
      final parent = Body.create();
      final part = Body.create();
      final options = BodyOptions(
        label: 'label',
        userData: 'data',
        parts: [part],
        angle: 0.1,
        vertices: Vertices.fromPath('L 0 0 L 30 0 L 0 30'),
        position: Vector(1, 2),
        force: Vector(3, 4),
        torque: 0.2,
        positionImpulse: Vector(5, 6),
        constraintImpulse: BodyConstraintImpulse(x: 7, y: 8, angle: 9),
        totalContacts: 3,
        speed: 0.3,
        angularSpeed: 0.4,
        velocity: Vector(10, 11),
        angularVelocity: 0.5,
        isSensor: true,
        isStatic: true,
        isSleeping: true,
        motion: 0.6,
        sleepThreshold: 42,
        density: 0.7,
        restitution: 0.8,
        friction: 0.9,
        frictionStatic: 1.1,
        frictionAir: 1.2,
        collisionFilter: CollisionFilter(group: 2),
        slop: 1.3,
        timeScale: 1.4,
        render: BodyRenderOptions(opacity: 0.5),
        bounds: Bounds.fromLTRB(1, 2, 3, 4),
        chamfer: ChamferOptions(radius: [3]),
        circleRadius: 1.5,
        positionPrev: Vector(12, 13),
        anglePrev: 1.6,
        parent: parent,
        axes: [Vector(0, 1)],
        area: 1.7,
        mass: 1.8,
        inverseMass: 1.9,
        inertia: 2.1,
        inverseInertia: 2.2,
        sleepCounter: 7,
        region: Region(startCol: 1, endCol: 2, startRow: 3, endRow: 4),
        centre: Vector(14, 15),
      );

      final copy = options.copy();

      expect(identical(copy, options), isFalse);
      expect(copy.label, 'label');
      expect(copy.userData, 'data');
      expect(identical(copy.parts, options.parts), isTrue);
      expect(copy.angle, 0.1);
      expect(identical(copy.vertices, options.vertices), isTrue);
      expect(identical(copy.position, options.position), isTrue);
      expect(identical(copy.force, options.force), isTrue);
      expect(copy.torque, 0.2);
      expect(identical(copy.positionImpulse, options.positionImpulse), isTrue);
      expect(identical(copy.constraintImpulse, options.constraintImpulse), isTrue);
      expect(copy.totalContacts, 3);
      expect(copy.speed, 0.3);
      expect(copy.angularSpeed, 0.4);
      expect(identical(copy.velocity, options.velocity), isTrue);
      expect(copy.angularVelocity, 0.5);
      expect(copy.isSensor, isTrue);
      expect(copy.isStatic, isTrue);
      expect(copy.isSleeping, isTrue);
      expect(copy.motion, 0.6);
      expect(copy.sleepThreshold, 42);
      expect(copy.density, 0.7);
      expect(copy.restitution, 0.8);
      expect(copy.friction, 0.9);
      expect(copy.frictionStatic, 1.1);
      expect(copy.frictionAir, 1.2);
      expect(identical(copy.collisionFilter, options.collisionFilter), isTrue);
      expect(copy.slop, 1.3);
      expect(copy.timeScale, 1.4);
      expect(identical(copy.render, options.render), isTrue);
      expect(identical(copy.bounds, options.bounds), isTrue);
      expect(identical(copy.chamfer, options.chamfer), isTrue);
      expect(copy.circleRadius, 1.5);
      expect(identical(copy.positionPrev, options.positionPrev), isTrue);
      expect(copy.anglePrev, 1.6);
      expect(identical(copy.parent, parent), isTrue);
      expect(identical(copy.axes, options.axes), isTrue);
      expect(copy.area, 1.7);
      expect(copy.mass, 1.8);
      expect(copy.inverseMass, 1.9);
      expect(copy.inertia, 2.1);
      expect(copy.inverseInertia, 2.2);
      expect(copy.sleepCounter, 7);
      expect(identical(copy.region, options.region), isTrue);
      expect(identical(copy.centre, options.centre), isTrue);
    });

    test('of empty options has every field null', () {
      final copy = BodyOptions().copy();

      expect(copy.label, isNull);
      expect(copy.position, isNull);
      expect(copy.velocity, isNull);
      expect(copy.isStatic, isNull);
      expect(copy.circleRadius, isNull);
      expect(copy.render, isNull);
      expect(copy.collisionFilter, isNull);
    });

    test('reassigning a field on the copy does not change the original', () {
      final options = BodyOptions(label: 'original', restitution: 0.5, velocity: Vector(1, 2));
      final copy =
          options.copy()
            ..label = 'copy'
            ..restitution = 0.9
            ..velocity = Vector(7, 8)
            ..circleRadius = 12
            ..isStatic = true;

      expect(copy.label, 'copy');
      expect(options.label, 'original');
      expect(options.restitution, 0.5);
      _expectVector(options.velocity!, 1, 2, tolerance: 0);
      expect(options.circleRadius, isNull);
      expect(options.isStatic, isNull);
    });

    test('a body made from a copy equals one made from the original', () {
      final options = BodyOptions(angle: 0.3, density: 0.002, restitution: 0.4, velocity: Vector(1, 2));
      final a = Bodies.rectangle(10, 20, 30, 40, options);
      final b = Bodies.rectangle(10, 20, 30, 40, options.copy());

      expect(b.angle, a.angle);
      expect(b.mass, a.mass);
      expect(b.inertia, a.inertia);
      expect(b.restitution, a.restitution);
      _expectVector(b.velocity, a.velocity.x, a.velocity.y, tolerance: 0);
      for (var i = 0; i < a.vertices.length; i++) {
        _expectVector(b.vertices[i], a.vertices[i].x, a.vertices[i].y, tolerance: 0);
      }
    });
  });

  group('velocity option', () {
    test('is readable straight away, with the matching speed and previous position', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(velocity: Vector(3, -4)));

      _expectVector(body.velocity, 3, -4, tolerance: 0);
      _expectVector(body.position, 100, 200, tolerance: 0);
      _expectVector(body.positionPrev, 97, 204);
      expect(body.speed, closeTo(5, _eps));
    });

    test('moves the body by exactly that amount on the first engine.update()', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(velocity: Vector(3, -2), frictionAir: 0));
      engine.world.add(body);

      engine.update();

      _expectVector(body.position, 103, 198);
      _expectVector(body.velocity, 3, -2);
      _expectVector(body.vertices[0], 63, 178);
    });

    test('keeps moving the body by that amount on every later update', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.circle(100, 200, 10, BodyOptions(velocity: Vector(3, -2), frictionAir: 0));
      engine.world.add(body);

      for (var step = 1; step <= 5; step++) {
        engine.update();
        _expectVector(body.position, 100 + 3.0 * step, 200 - 2.0 * step);
      }
      _expectVector(body.velocity, 3, -2);
    });

    test('means units per 1/60 s even when the engine sub-steps', () {
      final engine = _zeroGravityEngine(subSteps: 3);
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(velocity: Vector(3, -2), frictionAir: 0));
      engine.world.add(body);

      engine.update();
      _expectVector(body.position, 103, 198);
      _expectVector(body.velocity, 3, -2);

      engine.update();
      _expectVector(body.position, 106, 196);
      _expectVector(body.velocity, 3, -2);
    });

    test('extends the initial bounds along the velocity, as Matter.js does', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(velocity: Vector(3, -2)));

      // Matter.js: Bodies.rectangle(100, 200, 80, 40, {velocity: {x: 3, y: -2}}).bounds
      expect(body.bounds.min.x, closeTo(60, _eps));
      expect(body.bounds.min.y, closeTo(178, _eps));
      expect(body.bounds.max.x, closeTo(143, _eps));
      expect(body.bounds.max.y, closeTo(220, _eps));
    });

    test('is damped by frictionAir on the first update like any other velocity', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(velocity: Vector(4, 0), frictionAir: 0.05));
      engine.world.add(body);

      engine.update();

      _expectVector(body.position, 100 + 4 * 0.95, 200);
      _expectVector(body.velocity, 4 * 0.95, 0);
    });

    test('an explicit positionPrev takes precedence over velocity', () {
      final engine = _zeroGravityEngine();
      final body = Body.create(
        BodyOptions(
          position: Vector(100, 200),
          positionPrev: Vector(99, 200),
          velocity: Vector(50, 50),
          frictionAir: 0,
        ),
      );
      engine.world.add(body);

      engine.update();

      _expectVector(body.position, 101, 200);
      _expectVector(body.velocity, 1, 0);
    });
  });

  group('angularVelocity option', () {
    test('is readable straight away, with the matching angular speed and previous angle', () {
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angularVelocity: -0.05, angle: 1));

      expect(body.angularVelocity, -0.05);
      expect(body.angularSpeed, 0.05);
      expect(body.angle, 1);
      expect(body.anglePrev, closeTo(1.05, 1e-12));
    });

    test('rotates the body by exactly that amount on the first engine.update()', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angularVelocity: 0.05, frictionAir: 0));
      engine.world.add(body);

      engine.update();

      expect(body.angle, closeTo(0.05, 1e-12));
      expect(body.angularVelocity, closeTo(0.05, 1e-12));
      _expectVector(body.position, 100, 200);
      // The top-left corner (-40, -20) rotated by 0.05 rad about the centre.
      final corner = Vector(-40, -20).rotate(0.05);
      _expectVector(body.vertices[0], 100 + corner.x, 200 + corner.y);
    });

    test('keeps rotating the body by that amount on every later update, with sub-steps too', () {
      for (final subSteps in [1, 4]) {
        final engine = _zeroGravityEngine(subSteps: subSteps);
        final body = Bodies.rectangle(100, 200, 80, 40, BodyOptions(angularVelocity: 0.05, frictionAir: 0));
        engine.world.add(body);

        for (var step = 1; step <= 4; step++) {
          engine.update();
          expect(body.angle, closeTo(0.05 * step, 1e-10), reason: 'subSteps $subSteps, step $step');
        }
        expect(body.angularVelocity, closeTo(0.05, 1e-10), reason: 'subSteps $subSteps');
      }
    });

    test('combines with velocity', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.rectangle(
        100,
        200,
        80,
        40,
        BodyOptions(velocity: Vector(3, 0), angularVelocity: 0.1, frictionAir: 0),
      );
      engine.world.add(body);

      engine.update();

      _expectVector(body.position, 103, 200);
      expect(body.angle, closeTo(0.1, 1e-12));
    });
  });

  group('default render colours', () {
    test('a dynamic body picks its fill from the palette by id, so it is deterministic', () {
      for (var i = 0; i < 7; i++) {
        final body = Bodies.rectangle(0, 0, 10, 10);
        expect(body.render.fillStyle, _palette[body.id % _palette.length], reason: 'body id ${body.id}');
      }
    });

    test('circles, polygons and trapezoids follow the same rule', () {
      for (final body in [Bodies.circle(0, 0, 10), Bodies.polygon(0, 0, 5, 10), Bodies.trapezoid(0, 0, 20, 10, 0.5)]) {
        expect(body.render.fillStyle, _palette[body.id % _palette.length], reason: body.label);
      }
    });

    test('a dynamic body has a light outline colour and no outline width', () {
      final body = Bodies.rectangle(0, 0, 10, 10);

      expect(body.render.strokeStyle, const Color(0xFFCCCCCC));
      expect(body.render.lineWidth, 0);
    });

    test('a static body is dark with a 1px grey outline', () {
      final body = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isStatic: true));

      expect(body.render.fillStyle, const Color(0xFF14151F));
      expect(body.render.strokeStyle, const Color(0xFF555555));
      expect(body.render.lineWidth, 1);
    });

    test('explicit colours and widths win over the defaults', () {
      final body = Bodies.rectangle(
        0,
        0,
        10,
        10,
        BodyOptions(
          render: BodyRenderOptions(
            fillStyle: const Color(0xFF010203),
            strokeStyle: const Color(0xFF040506),
            lineWidth: 3,
            visible: false,
            opacity: 0.25,
          ),
        ),
      );

      expect(body.render.fillStyle, const Color(0xFF010203));
      expect(body.render.strokeStyle, const Color(0xFF040506));
      expect(body.render.lineWidth, 3);
      expect(body.render.visible, isFalse);
      expect(body.render.opacity, 0.25);
    });

    test('a static body with an explicit fill gets no default outline width', () {
      final body = Bodies.rectangle(
        0,
        0,
        10,
        10,
        BodyOptions(isStatic: true, render: BodyRenderOptions(fillStyle: const Color(0xFF010203))),
      );

      // Matter.js: defaultLineWidth = body.isStatic && body.render.fillStyle === null ? 1 : 0
      expect(body.render.fillStyle, const Color(0xFF010203));
      expect(body.render.lineWidth, 0);
    });

    test('BodyRenderOptions.copy() is independent of the original', () {
      final original = BodyRenderOptions(fillStyle: const Color(0xFF010203), lineWidth: 2, opacity: 0.5);
      original.sprite.texture = 'ball.png';
      original.sprite.xOffset = 0.25;

      final copy = original.copy();
      copy.fillStyle = const Color(0xFFFFFFFF);
      copy.sprite.xOffset = 0.75;
      copy.sprite.texture = 'other.png';

      expect(copy.lineWidth, 2);
      expect(copy.opacity, 0.5);
      expect(original.fillStyle, const Color(0xFF010203));
      expect(original.sprite.xOffset, 0.25);
      expect(original.sprite.texture, 'ball.png');
    });
  });

  group('userData and label', () {
    test('userData round-trips the very same object', () {
      final data = <String, Object>{'kind': 'coin', 'value': 5};
      final body = Bodies.circle(0, 0, 10, BodyOptions(userData: data));

      expect(identical(body.userData, data), isTrue);
    });

    test('userData defaults to null and can be assigned later', () {
      final body = Bodies.rectangle(0, 0, 10, 10);
      expect(body.userData, isNull);

      body.userData = 42;
      expect(body.userData, 42);
    });

    test('userData works with every factory and with Body.create', () {
      const tag = 'tag';
      final options = BodyOptions(userData: tag);

      expect(Bodies.rectangle(0, 0, 10, 10, options).userData, tag);
      expect(Bodies.circle(0, 0, 10, options).userData, tag);
      expect(Bodies.polygon(0, 0, 5, 10, options).userData, tag);
      expect(Bodies.trapezoid(0, 0, 20, 10, 0.5, options).userData, tag);
      expect(Body.create(options).userData, tag);
    });

    test('a supplied label wins over the factory default for every shape', () {
      final options = BodyOptions(label: 'mine');

      expect(Bodies.rectangle(0, 0, 10, 10, options).label, 'mine');
      expect(Bodies.circle(0, 0, 10, options).label, 'mine');
      expect(Bodies.polygon(0, 0, 5, 10, options).label, 'mine');
      expect(Bodies.polygon(0, 0, 2, 10, options).label, 'mine');
      expect(Bodies.trapezoid(0, 0, 20, 10, 0.5, options).label, 'mine');
      expect(Body.create(options).label, 'mine');
    });
  });

  group('material and flag options', () {
    test('are copied onto the body', () {
      final body = Bodies.rectangle(
        0,
        0,
        10,
        10,
        BodyOptions(
          isSensor: true,
          restitution: 0.9,
          friction: 0.01,
          frictionStatic: 2,
          frictionAir: 0.2,
          slop: 0.5,
          timeScale: 0.5,
          sleepThreshold: 10,
          torque: 0.3,
        ),
      );

      expect(body.isSensor, isTrue);
      expect(body.restitution, 0.9);
      expect(body.friction, 0.01);
      expect(body.frictionStatic, 2);
      expect(body.frictionAir, 0.2);
      expect(body.slop, 0.5);
      expect(body.timeScale, 0.5);
      expect(body.sleepThreshold, 10);
      expect(body.torque, 0.3);
      expect(body.isStatic, isFalse);
    });

    test('isSleeping: true creates the body asleep and at rest', () {
      final body = Bodies.rectangle(0, 0, 10, 10, BodyOptions(isSleeping: true, sleepThreshold: 30));

      expect(body.isSleeping, isTrue);
      expect(body.sleepCounter, 30);
      expect(body.speed, 0);
    });

    test('the collisionFilter values are copied onto the body', () {
      final body = Bodies.rectangle(
        0,
        0,
        10,
        10,
        BodyOptions(collisionFilter: CollisionFilter(group: -3, category: 0x0004, mask: 0x0003)),
      );

      expect(body.collisionFilter.group, -3);
      expect(body.collisionFilter.category, 0x0004);
      expect(body.collisionFilter.mask, 0x0003);
    });

    test('a per-body timescale of 0.5 halves the distance moved per update', () {
      final engine = _zeroGravityEngine();
      final body = Bodies.rectangle(0, 0, 10, 10, BodyOptions(velocity: Vector(4, 0), frictionAir: 0, timeScale: 0.5));
      engine.world.add(body);

      engine.update();
      engine.update();

      _expectVector(body.position, 4, 0);
      _expectVector(body.velocity, 4, 0);
    });
  });
}
