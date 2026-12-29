// The key under which a pair is stored is fixed when the pair is created. After `Composite.rebase()` has given the
// bodies new ids, the old pair can still be found and removed under its own key.
//
// Matter.js 0.17.1 (checked with node, same scene): after the rebase one collisionEnd and one collisionStart (the
// new ids make a new pair), then nothing more, and one entry in the pair table.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  test('a resting contact does not start and end again every second after Composite.rebase()', () {
    final engine = Engine.create();
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true));
    final box = Bodies.rectangle(200, 280, 40, 40);
    engine.world.add([floor, box]);

    int starts = 0, ends = 0;
    engine.onCollisionStart((pairs) => starts += pairs.length);
    engine.onCollisionEnd((pairs) => ends += pairs.length);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }
    expect((starts, ends), (1, 0), reason: 'test setup: the box landed once');

    engine.world.rebase();
    for (int i = 0; i < 600; i++) {
      engine.update();
    }

    expect(box.position.y, closeTo(280, 0.2), reason: 'the box never left the floor');
    expect(ends, 1);
    expect(starts, 2);
  });

  test('every pair is in the table under its own key after Composite.rebase()', () {
    final engine = Engine.create();
    engine.world.add([
      Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true)),
      Bodies.rectangle(200, 280, 40, 40),
    ]);
    for (int i = 0; i < 60; i++) {
      engine.update();
    }

    engine.world.rebase();
    for (int i = 0; i < 600; i++) {
      engine.update();
    }

    expect(engine.pairs.list, hasLength(1));
    expect(engine.pairs.table, hasLength(1));
    for (final Pair pair in engine.pairs.list) {
      expect(identical(engine.pairs.table[pair.key], pair), isTrue);
    }
  });

  test('the key of a pair does not change with the ids of its bodies', () {
    final a = Bodies.rectangle(100, 100, 40, 40);
    final b = Bodies.rectangle(130, 100, 40, 40);
    final pair = Pair(Detector.collides(a, b), 0);
    final int key = pair.key;
    expect(key, Pair.keyOf(a, b));

    a.id += 1000;

    expect(pair.key, key);
  });
}
