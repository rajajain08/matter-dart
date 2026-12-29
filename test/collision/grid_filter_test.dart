import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

Engine _space({bool sleeping = false}) =>
    Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0), enableSleeping: sleeping));

/// Two boxes that overlap by half. Sensors, so that touching does not push them apart.
(Body, Body) _overlapping(CollisionFilter first, CollisionFilter second) => (
  Bodies.rectangle(100, 100, 40, 40, BodyOptions(isSensor: true, collisionFilter: first)),
  Bodies.rectangle(120, 100, 40, 40, BodyOptions(isSensor: true, collisionFilter: second)),
);

/// Checks that [a] and [b] do not touch, that they do on the very next update after [change], and that they stop
/// on the very next update after [changeBack].
void _expectSwitch(Engine engine, Body a, Body b, void Function() change, void Function() changeBack) {
  for (int i = 0; i < 3; i++) {
    engine.update(1000 / 60);
  }
  expect(engine.areTouching(a, b), isFalse);
  expect(engine.grid.pairsList, isEmpty, reason: 'a pair that cannot collide is not kept');

  for (int round = 0; round < 2; round++) {
    change();
    engine.update(1000 / 60);
    expect(engine.areTouching(a, b), isTrue, reason: 'round $round: colliding on the update after the change');
    expect(engine.grid.pairsList, hasLength(1));
    engine.update(1000 / 60);
    expect(engine.areTouching(a, b), isTrue);

    changeBack();
    engine.update(1000 / 60);
    expect(engine.areTouching(a, b), isFalse, reason: 'round $round: no longer on the update after changing back');
    expect(engine.grid.pairsList, isEmpty);
    engine.update(1000 / 60);
    expect(engine.areTouching(a, b), isFalse);
  }
}

void main() {
  group('the broadphase follows collision filters that change while the simulation runs', () {
    test('when the group changes', () {
      final engine = _space();
      final (Body a, Body b) = _overlapping(CollisionFilter(group: -1), CollisionFilter(group: -1));
      engine.world.add([a, b]);
      _expectSwitch(engine, a, b, () => a.collisionFilter.group = 0, () => a.collisionFilter.group = -1);
    });

    test('when the mask changes', () {
      final engine = _space();
      final (Body a, Body b) = _overlapping(CollisionFilter(mask: 0x0002), CollisionFilter());
      engine.world.add([a, b]);
      _expectSwitch(engine, a, b, () => a.collisionFilter.mask = 0xFFFFFFFF, () => a.collisionFilter.mask = 0x0002);
    });

    test('when the category changes', () {
      final engine = _space();
      final (Body a, Body b) = _overlapping(CollisionFilter(mask: 0x0001), CollisionFilter(category: 0x0002));
      engine.world.add([a, b]);
      _expectSwitch(engine, a, b, () => b.collisionFilter.category = 0x0001, () => b.collisionFilter.category = 0x0002);
    });

    test('when the filter object is replaced', () {
      final engine = _space();
      final (Body a, Body b) = _overlapping(CollisionFilter(group: -1), CollisionFilter(group: -1));
      engine.world.add([a, b]);
      _expectSwitch(
        engine,
        a,
        b,
        () => a.collisionFilter = CollisionFilter(),
        () => a.collisionFilter = CollisionFilter(group: -1),
      );
    });

    test('for a compound body', () {
      final engine = _space();
      final Body a = Body.create(
        BodyOptions(
          isSensor: true,
          collisionFilter: CollisionFilter(group: -1),
          parts: [Bodies.rectangle(90, 100, 20, 40), Bodies.rectangle(110, 100, 20, 40)],
        ),
      );
      final Body b = Bodies.rectangle(
        120,
        100,
        40,
        40,
        BodyOptions(isSensor: true, collisionFilter: CollisionFilter(group: -1)),
      );
      engine.world.add([a, b]);
      _expectSwitch(engine, a, b, () => a.collisionFilter.group = 0, () => a.collisionFilter.group = -1);
    });

    test('for a body that is asleep', () {
      final engine = _space(sleeping: true);
      final (Body a, Body b) = _overlapping(CollisionFilter(group: -1), CollisionFilter(group: -1));
      engine.world.add([a, b]);
      engine.update(1000 / 60);
      Sleeping.set(a, true);
      _expectSwitch(
        engine,
        a,
        b,
        () {
          expect(a.isSleeping, isTrue);
          // (Keeps the other one awake: two sleepers are not tested against each other.)
          b.setVelocity(Vector(0, 0));
          a.collisionFilter.group = 0;
        },
        () {
          b.setVelocity(Vector(0, 0));
          Sleeping.set(a, true);
          a.collisionFilter.group = -1;
        },
      );
    });

    test('and two bodies that move through each other without colliding never become a pair', () {
      final engine = _space();
      final a = Bodies.circle(0, 100, 10, BodyOptions(frictionAir: 0, collisionFilter: CollisionFilter(group: -2)));
      final b = Bodies.circle(200, 100, 10, BodyOptions(frictionAir: 0, collisionFilter: CollisionFilter(group: -2)));
      final c = Bodies.circle(100, 160, 10, BodyOptions(isStatic: true));
      engine.world.add([a, b, c]);
      a.setVelocity(Vector(4, 0));
      b.setVelocity(Vector(-4, 0));
      int most = 0;
      for (int i = 0; i < 50; i++) {
        engine.update(1000 / 60);
        if (engine.grid.pairsList.length > most) most = engine.grid.pairsList.length;
        expect(
          engine.grid.pairsList.any((GridPair pair) => !identical(pair.body1, c) && !identical(pair.body2, c)),
          isFalse,
        );
      }
      expect(a.position.x, closeTo(200, 1e-6));
      expect(b.position.x, closeTo(0, 1e-6));
    });
  });
}
