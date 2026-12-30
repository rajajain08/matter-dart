import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  test('engine advances dynamic bodies under gravity', () {
    final engine = Engine.create(null);
    final ball = Bodies.circle(100, 100, 20, null);
    final startY = ball.position.y;

    engine.world.add([ball]);
    engine.update(1000 / 60, 1);

    expect(ball.position.y, greaterThan(startY));
  });

  group('code written for 1.x keeps compiling', () {
    test('explicit null options and the old update(delta, correction) call', () {
      final engine = Engine.create(null);
      final bodies = <Body>[
        Bodies.rectangle(0, 0, 10, 10, null),
        Bodies.circle(0, 0, 10, null),
        Bodies.polygon(0, 0, 5, 10, null),
        Bodies.trapezoid(0, 0, 10, 10, 0.5, null),
      ];
      // ignore: unnecessary_non_null_assertion
      engine.world!.add(bodies);
      engine.update(1000 / 60, 1);

      expect(engine.world.allBodies(), hasLength(4));
    });

    test('deprecated names still work', () {
      final body = Bodies.rectangle(10, 20, 40, 40);
      final constraint = Constraint(pointA: Vector(0, 0), bodyB: body, pointB: Vector(5, 0));

      // ignore: deprecated_member_use_from_same_package
      expect(Vector(1, 0).rotateVactor(0).x, 1);
      // ignore: deprecated_member_use_from_same_package
      expect(body.bounds.min.dx, body.bounds.min.x);
      // ignore: deprecated_member_use_from_same_package
      expect(body.bounds.max.dy, body.bounds.max.y);
      // ignore: deprecated_member_use_from_same_package
      expect(constraint.pointBWorld(constraint).x, constraint.worldPointB.x);
      // ignore: deprecated_member_use_from_same_package
      body.timescale = 0.5;
      expect(body.timeScale, 0.5);
      // ignore: deprecated_member_use_from_same_package
      expect(BodyOptions(timescale: 0.25).timeScale, 0.25);
    });
  });

  test('Events.on / off / trigger work like the Matter.js module', () {
    final engine = Engine.create();
    final seen = <String>[];
    void listener(Map<String, dynamic> event) => seen.add(event['name'] as String);

    Events.on(engine, 'beforeUpdate afterUpdate', listener);
    engine.update();
    expect(seen, ['beforeUpdate', 'afterUpdate']);

    Events.off(engine, 'beforeUpdate', listener);
    engine.update();
    expect(seen, ['beforeUpdate', 'afterUpdate', 'afterUpdate']);

    Events.trigger(engine, 'afterUpdate', {'custom': true});
    expect(seen.last, 'afterUpdate');
    expect(seen, hasLength(4));
  });

  test('the public entry points named in the README exist', () {
    // A compile-time checklist: if one of these is renamed, the docs are wrong.
    final engine = Engine.create(EngineOptions(enableSleeping: true, subSteps: 2));
    final world = engine.world;
    final ball = Bodies.circle(0, 0, 10, BodyOptions(label: 'ball', restitution: 0.5));
    final shape = Bodies.fromVertices(100, 0, [
      Vector(0, 0),
      Vector(40, 0),
      Vector(40, 40),
      Vector(20, 20),
      Vector(0, 40),
    ]);
    final stack = Composites.stack(
      200,
      0,
      2,
      2,
      0,
      0,
      (x, y, column, row, lastBody, i) => Bodies.rectangle(x, y, 20, 20),
    );
    final rope = Constraint(pointA: Vector(0, -100), bodyB: ball);
    world.add([ball, shape, stack, rope]);

    final cancel = engine.onCollisionStart((pairs) {});
    cancel();
    engine.update();

    expect(Query.point(world.allBodies(), ball.position), contains(ball));
    expect(Query.raycast(world.allBodies(), Vector(-500, ball.position.y), Vector(500, ball.position.y)), isNotNull);
    expect(MouseConstraint(world).isDragging, isFalse);
    expect(Runner().isRunning, isFalse);
    expect(const WorldTransform(scaleX: 2, scaleY: 2, offsetX: 0, offsetY: 0).toWorld(const Offset(10, 10)).x, 5);
    expect(Sleeping.set, isNotNull);
    expect(world.allBodies(), hasLength(6));
  });
}
