// A pair in which neither body can be moved is not solved. The case that matters: a body made static inside a
// collisionStart listener while it touches another static body. Solving that pair divides by a total inverse mass
// of zero.
//
// Matter.js 0.17.1 (checked with node, same scene) stores NaN in the contact impulses; when the body is made dynamic
// again within a second, it and the body resting on it end at NaN.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  for (final bool circle in [false, true]) {
    test('a ${circle ? 'ball' : 'box'} frozen when it lands and released half a second later stays finite', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
      final Body faller = circle ? Bodies.circle(200, 200, 20) : Bodies.rectangle(200, 200, 40, 40);
      final above = Bodies.rectangle(200, 100, 40, 40);
      engine.world.add([floor, faller, above]);

      bool frozen = false;
      engine.onCollisionStart((pairs) {
        for (final Pair pair in pairs) {
          if (!frozen && pair.involves(faller) && pair.involves(floor)) {
            frozen = true;
            faller.setStatic(true); // "stick where you land"
          }
        }
      });

      int? frozenAt;
      for (int i = 0; i < 300; i++) {
        engine.update();
        if (frozen && frozenAt == null) {
          frozenAt = i;
          for (final Pair pair in engine.pairs.list) {
            for (final Contact contact in pair.contacts.values) {
              expect(contact.normalImpulse.isNaN, isFalse);
              expect(contact.tangentImpulse.isNaN, isFalse);
            }
          }
        }
        if (frozenAt != null && i == frozenAt + 30) faller.setStatic(false);
      }

      expect(frozenAt, isNotNull, reason: 'test setup: the body landed');
      expect(faller.position.y.isNaN, isFalse);
      expect(above.position.y.isNaN, isFalse);
    });
  }

  test('the released box and the box on top of it end up resting where they should', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 200, 40, 40);
    final above = Bodies.rectangle(200, 100, 40, 40);
    engine.world.add([floor, box, above]);

    int? frozenAt;
    int update = 0;
    engine.onCollisionStart((pairs) {
      if (frozenAt == null && pairs.any((pair) => pair.involves(box) && pair.involves(floor))) {
        frozenAt = update;
        box.setStatic(true);
      }
    });
    for (; update < 300; update++) {
      if (frozenAt != null && update == frozenAt! + 30) box.setStatic(false);
      engine.update();
    }

    expect(box.position.y, closeTo(280, 1));
    expect(above.position.y, closeTo(240, 1));
  });

  test('two bodies of infinite mass and inertia that meet do not turn into NaN', () {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final a = Bodies.rectangle(100, 100, 40, 40, BodyOptions(frictionAir: 0));
    final b = Bodies.rectangle(200, 100, 40, 40, BodyOptions(frictionAir: 0));
    for (final Body body in [a, b]) {
      body
        ..setMass(double.infinity)
        ..setInertia(double.infinity);
    }
    a.setVelocity(Vector(2, 0));
    engine.world.add([a, b]);
    for (int i = 0; i < 120; i++) {
      engine.update();
    }

    expect(a.position.x.isFinite && b.position.x.isFinite, isTrue);
  });
}
