import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Lets [upper] settle on a ball that lies on a floor, then watches 200 steps. Returns on how many of them the two
/// were not in contact, how many contacts started and ended, and how far the upper body moved up and down.
({int stepsApart, int started, int ended, double bob}) _watch(
  Body upper, {
  bool oneWayFloor = false,
  int subSteps = 1,
}) {
  final engine = Engine.create(EngineOptions(subSteps: subSteps));
  final floor = Bodies.rectangle(200, 305, 300, 10, BodyOptions(isStatic: true, isOneWay: oneWayFloor));
  final lower = Bodies.circle(200, 289, 11);
  engine.world.add([floor, lower, upper]);
  for (int i = 0; i < 200; i++) {
    engine.update(1000 / 60);
  }

  int started = 0, ended = 0, stepsApart = 0;
  engine.onCollisionStart((pairs) => started += pairs.length);
  engine.onCollisionEnd((pairs) => ended += pairs.length);
  double highest = upper.position.y, lowest = upper.position.y;
  for (int i = 0; i < 200; i++) {
    engine.update(1000 / 60);
    if (!engine.areTouching(lower, upper)) stepsApart++;
    if (upper.position.y < highest) highest = upper.position.y;
    if (upper.position.y > lowest) lowest = upper.position.y;
  }
  return (stepsApart: stepsApart, started: started, ended: ended, bob: lowest - highest);
}

void main() {
  group('a body that rests on a ball', () {
    // Before, the contact was lost on 50 of the 200 steps: the position solver left a hair of daylight between
    // the two every fourth step, the contact ended, the upper body dropped a step of gravity (0.26 units) and the
    // contact started again.
    final Map<String, Body Function()> uppers = <String, Body Function()>{
      'a box': () => Bodies.rectangle(200, 263, 26, 26),
      'a ball': () => Bodies.circle(200, 263, 13),
      'a box that cannot turn': () => Bodies.rectangle(200, 263, 26, 26, BodyOptions(inertia: double.infinity)),
    };
    uppers.forEach((String name, Body Function() create) {
      test('$name keeps its contact and lies still', () {
        final run = _watch(create());
        expect(run.stepsApart, 0, reason: 'in contact on every step');
        expect(run.started, 0);
        expect(run.ended, 0);
        expect(run.bob, lessThan(0.02));
      });
    });

    test('the same on a one-way floor and with sub-steps', () {
      final onLedge = _watch(Bodies.rectangle(200, 263, 26, 26), oneWayFloor: true);
      expect(onLedge.stepsApart, 0);
      expect(onLedge.started + onLedge.ended, 0);
      expect(onLedge.bob, lessThan(0.02));

      final fine = _watch(Bodies.circle(200, 263, 13), subSteps: 3);
      expect(fine.stepsApart, 0);
      expect(fine.started + fine.ended, 0);
      expect(fine.bob, lessThan(0.02));
    });

    test('still comes off when it is lifted or knocked away', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 305, 300, 10, BodyOptions(isStatic: true));
      final lower = Bodies.circle(200, 289, 11);
      final upper = Bodies.circle(200, 263, 13);
      engine.world.add([floor, lower, upper]);
      for (int i = 0; i < 200; i++) {
        engine.update(1000 / 60);
      }
      expect(engine.areTouching(lower, upper), isTrue);

      int ended = 0;
      engine.onCollisionEnd((pairs) => ended += pairs.where((Pair p) => p.involves(upper)).length);
      upper.setVelocity(Vector(0, -3));
      engine.update(1000 / 60);
      engine.update(1000 / 60);
      expect(engine.areTouching(lower, upper), isFalse, reason: 'off within two steps of jumping');
      expect(ended, 1);
      // Nothing held it back: it left at the speed it was given, less two steps of gravity and air.
      expect(upper.velocity.y, lessThan(-2.3));
    });
  });
}
