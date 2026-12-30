import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

/// The candidate pairs of [grid] as a set of "lowId-highId" strings.
Set<String> _gridPairs(Grid grid) {
  return {
    for (final pair in grid.pairsList)
      pair.body1.id < pair.body2.id ? '${pair.body1.id}-${pair.body2.id}' : '${pair.body2.id}-${pair.body1.id}',
  };
}

/// The pairs of [bodies] whose bounds share at least one grid cell, worked
/// out independently of the grid.
Set<String> _bruteForcePairs(List<Body> bodies, {double cell = 48}) {
  int lo(double v) => (v / cell).floor();
  final result = <String>{};
  for (int i = 0; i < bodies.length; i++) {
    for (int j = i + 1; j < bodies.length; j++) {
      final Bounds a = bodies[i].bounds, b = bodies[j].bounds;
      final bool columns = lo(a.min.x) <= lo(b.max.x) && lo(b.min.x) <= lo(a.max.x);
      final bool rows = lo(a.min.y) <= lo(b.max.y) && lo(b.min.y) <= lo(a.max.y);
      if (columns && rows) {
        final Body first = bodies[i].id < bodies[j].id ? bodies[i] : bodies[j];
        final Body second = identical(first, bodies[i]) ? bodies[j] : bodies[i];
        result.add('${first.id}-${second.id}');
      }
    }
  }
  return result;
}

void main() {
  group('Grid candidate pairs', () {
    test('bodies sharing a cell become a candidate pair, which disappears when they move apart', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      // Both inside the cell [0, 48) x [0, 48) but not touching.
      final a = Bodies.rectangle(10, 10, 10, 10);
      final b = Bodies.rectangle(35, 35, 10, 10);
      engine.world.add([a, b]);

      engine.update();
      expect(engine.grid.pairsList, hasLength(1));
      final GridPair candidate = engine.grid.pairsList.single;
      expect({candidate.body1, candidate.body2}, {a, b});
      expect(candidate.pairCount, 1, reason: 'they share exactly one cell');
      expect(engine.pairs.list, isEmpty, reason: 'sharing a cell is not a collision');

      b.setPosition(Vector(500, 500));
      engine.update();
      expect(engine.grid.pairsList, isEmpty);

      b.setPosition(Vector(35, 35));
      engine.update();
      expect(engine.grid.pairsList, hasLength(1), reason: 'the pair comes back when they share a cell again');
    });

    test('bodies in neighbouring cells that share no cell are not paired', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final a = Bodies.rectangle(20, 20, 10, 10); // cell (0, 0)
      final b = Bodies.rectangle(70, 20, 10, 10); // cell (1, 0)
      engine.world.add([a, b]);

      engine.update();

      expect(engine.grid.pairsList, isEmpty);
    });

    test('a body records the cell range it covers and is listed in each of those buckets', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final floor = Bodies.rectangle(300, 100, 600, 20, BodyOptions(isStatic: true)); // x 0..600, y 90..110
      engine.world.add(floor);

      engine.update();

      final Region region = floor.region!;
      expect(region.startCol, 0);
      expect(region.endCol, 12, reason: '600 / 48 = 12.5');
      expect(region.startRow, 1, reason: '90 / 48 = 1.9');
      expect(region.endRow, 2, reason: '110 / 48 = 2.3');
      final occupied = engine.grid.buckets.values.where((bucket) => bucket.contains(floor));
      expect(occupied, hasLength(13 * 2));
    });

    test('a body spanning many cells is paired with small bodies anywhere along it, once each', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final floor = Bodies.rectangle(300, 100, 600, 20, BodyOptions(isStatic: true));
      final smalls = [
        for (final double x in [5, 150, 301, 470, 595]) Bodies.rectangle(x, 80, 8, 8),
      ];
      final farAway = Bodies.rectangle(300, 400, 8, 8);
      engine.world.add([floor, ...smalls, farAway]);

      engine.update();

      final pairs = engine.grid.pairsList;
      for (final small in smalls) {
        final matching = pairs.where((p) => {p.body1, p.body2}.containsAll([floor, small]));
        expect(matching, hasLength(1), reason: 'small body at x = ${small.position.x}');
      }
      expect(pairs.any((p) => identical(p.body1, farAway) || identical(p.body2, farAway)), isFalse);
    });

    test('two static bodies are still tracked as a candidate pair (the detector skips them)', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(10, 10, 10, 10, BodyOptions(isStatic: true));
      final b = Bodies.rectangle(15, 15, 10, 10, BodyOptions(isStatic: true));
      engine.world.add([a, b]);

      engine.update();

      expect(engine.grid.pairsList, hasLength(1));
      expect(engine.pairs.list, isEmpty);
    });

    test('incremental updates match a brute-force cell overlap test while 60 bodies move around', () {
      final random = math.Random(4);
      final engine = Engine.create();
      final grid = Grid();
      final bodies = <Body>[
        for (int i = 0; i < 60; i++)
          i.isEven
              ? Bodies.rectangle(
                random.nextDouble() * 600 - 300,
                random.nextDouble() * 600 - 300,
                5 + random.nextDouble() * 120,
                5 + random.nextDouble() * 60,
              )
              : Bodies.circle(
                random.nextDouble() * 600 - 300,
                random.nextDouble() * 600 - 300,
                3 + random.nextDouble() * 40,
              ),
      ];

      grid.update(bodies, engine, false);
      expect(_gridPairs(grid), _bruteForcePairs(bodies), reason: 'initial insert');

      for (int round = 0; round < 150; round++) {
        for (final body in bodies) {
          final double roll = random.nextDouble();
          if (roll < 0.6) {
            // A small move, often staying in the same cells.
            body.translate(Vector(random.nextDouble() * 30 - 15, random.nextDouble() * 30 - 15));
          } else if (roll < 0.7) {
            // A teleport to a completely different region.
            body.setPosition(Vector(random.nextDouble() * 600 - 300, random.nextDouble() * 600 - 300));
          }
        }
        grid.update(bodies, engine, false);
        expect(_gridPairs(grid), _bruteForcePairs(bodies), reason: 'round $round');
      }

      // Each pair's count equals the number of cells the two bodies share.
      for (final pair in grid.pairsList) {
        final Region a = pair.body1.region!, b = pair.body2.region!;
        final int columns = math.min<int>(a.endCol, b.endCol) - math.max<int>(a.startCol, b.startCol) + 1;
        final int rows = math.min<int>(a.endRow, b.endRow) - math.max<int>(a.startRow, b.startRow) + 1;
        expect(pair.pairCount, columns * rows, reason: 'pair ${pair.body1.id}-${pair.body2.id}');
      }

      // A forced rebuild gives the same answer as the incremental path.
      final Set<String> incremental = _gridPairs(grid);
      grid.update(bodies, engine, true);
      expect(_gridPairs(grid), incremental);
    });

    test('a custom bucket size changes the cells but not the outcome of the simulation', () {
      Body run(Grid? grid) {
        final engine = Engine.create(EngineOptions(grid: grid));
        final box = Bodies.rectangle(200, 250, 40, 40);
        engine.world.add([Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true)), box]);
        _step(engine, 200);
        return box;
      }

      final Body reference = run(null);
      final Body fine = run(Grid(bucketWidth: 7, bucketHeight: 5));
      final Body coarse = run(Grid(bucketWidth: 1000, bucketHeight: 1000));

      expect(reference.position.y, closeTo(280.05, 0.01));
      expect(fine.position.y, reference.position.y);
      expect(coarse.position.y, reference.position.y);
    });
  });

  group('Grid at unusual coordinates', () {
    /// Two 40 x 40 boxes overlapping by 10 around ([x], [y]) in zero gravity.
    void expectOverlapResolved(double x, double y, {double tolerance = 0.2}) {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final a = Bodies.rectangle(x - 15, y, 40, 40);
      final b = Bodies.rectangle(x + 15, y, 40, 40);
      engine.world.add([a, b]);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      _step(engine, 120);

      expect(starts, 1, reason: 'at ($x, $y): the overlapping boxes must be detected');
      final double gap = (b.position.x - a.position.x) - 40;
      expect(gap, greaterThan(-tolerance), reason: 'at ($x, $y): the overlap must be pushed out');
      expect(a.position.x.isFinite && b.position.x.isFinite, isTrue);
    }

    test('bodies at negative coordinates collide', () {
      expectOverlapResolved(-1000, -1000);
      expectOverlapResolved(-23.5, -47.9);
    });

    test('bodies straddling the origin collide', () {
      expectOverlapResolved(0, 0);
    });

    test('bodies at very large coordinates (1e7) collide', () {
      expectOverlapResolved(1e7, 1e7);
      expectOverlapResolved(-1e7, 1e7);
    });

    test('bodies beyond the grid\'s cell limit (1e9) still collide and nothing throws', () {
      // Looser tolerance: at 1e9 a double only resolves ~1e-7 and the solver's velocities are noisy.
      expectOverlapResolved(1e9, -1e9, tolerance: 1);
    });

    test('a box lands on a floor placed at negative coordinates', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(-5000, -4990, 600, 20, BodyOptions(isStatic: true)); // top at y = -5000
      final box = Bodies.rectangle(-5000, -5050, 40, 40);
      engine.world.add([floor, box]);

      _step(engine, 200);

      expect(box.position.y, closeTo(-5020 + 0.05, 0.01));
    });

    test('a body with a non-finite position does not break collisions between the others', () {
      final engine = Engine.create();
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 250, 40, 40);
      final broken = Bodies.rectangle(100, 100, 20, 20);
      engine.world.add([floor, box, broken]);
      broken.setPosition(Vector(double.nan, double.infinity));

      _step(engine, 200);

      expect(box.position.y, closeTo(280.05, 0.01));
    });
  });

  group('changing the world while the engine runs', () {
    Body floor() => Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));

    test('a body added mid-simulation collides from its first step', () {
      final engine = Engine.create();
      engine.world.add(floor());
      _step(engine, 50);

      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add(box);
      _step(engine, 200);

      expect(box.position.y, closeTo(280.05, 0.01));
    });

    test('a body added overlapping an existing one is detected on the very next update', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final first = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(first);
      _step(engine, 5);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      engine.world.add(Bodies.rectangle(120, 100, 40, 40));
      engine.update();

      expect(starts, 1);
    });

    test('removing the platform under a resting box lets the box fall; re-adding it catches the next box', () {
      final engine = Engine.create();
      final platform = Bodies.rectangle(200, 150, 100, 20, BodyOptions(isStatic: true)); // top at y = 140
      final box = Bodies.rectangle(200, 110, 40, 40);
      engine.world.add([floor(), platform, box]);
      _step(engine, 100);
      expect(box.position.y, closeTo(120.05, 0.01));

      engine.world.remove(platform);
      _step(engine, 200);
      expect(box.position.y, closeTo(280.05, 0.01), reason: 'with the platform gone the box lands on the floor');

      engine.world.add(platform);
      final second = Bodies.rectangle(200, 60, 40, 40);
      engine.world.add(second);
      _step(engine, 200);
      expect(second.position.y, closeTo(120.05, 0.01), reason: 'the re-added platform is solid again');
    });

    test('removing a body that is touching another fires collisionEnd exactly once', () {
      final engine = Engine.create();
      final ground = floor();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([ground, box]);
      final ended = <Pair>[];
      engine.onCollisionEnd(ended.addAll);
      _step(engine, 200);
      expect(ended, isEmpty, reason: 'the box is resting on the floor');

      engine.world.remove(box);
      _step(engine, 200);

      expect(ended, hasLength(1));
      expect(ended.single.involves(box), isTrue);
      expect(ended.single.involves(ground), isTrue);
      expect(engine.pairs.list.where((pair) => pair.isActive), isEmpty);
    });

    test('a removed body is no longer simulated', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add(box);
      _step(engine, 10);

      engine.world.remove(box);
      final double y = box.position.y;
      _step(engine, 30);

      expect(box.position.y, y);
    });

    test('a body can be removed inside a collisionStart callback (collecting a coin)', () {
      final engine = Engine.create();
      final ground = floor();
      final player = Bodies.rectangle(200, 250, 40, 40, BodyOptions(label: 'player'));
      // A sensor coin hovering in the player's path.
      final coin = Bodies.circle(200, 285, 8, BodyOptions(label: 'coin', isSensor: true, isStatic: true));
      engine.world.add([ground, player, coin]);

      int collected = 0;
      final endedLabels = <String>[];
      engine.onCollisionStart((pairs) {
        for (final pair in pairs) {
          if (pair.involves(coin)) {
            collected++;
            engine.world.remove(coin);
          }
        }
      });
      engine.onCollisionEnd((pairs) {
        for (final pair in pairs) {
          endedLabels.add('${pair.bodyA.label}/${pair.bodyB.label}');
        }
      });

      _step(engine, 300);

      expect(collected, 1, reason: 'the coin is collected exactly once');
      expect(engine.world.allBodies(), isNot(contains(coin)));
      expect(endedLabels.where((label) => label.contains('coin')), hasLength(1));
      expect(player.position.y, closeTo(280.05, 0.01), reason: 'the player still lands on the floor');
    });

    test('a body can be added inside a collisionStart callback and collides afterwards', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor(), box]);

      Body? spawned;
      engine.onCollisionStart((pairs) {
        if (spawned == null) {
          spawned = Bodies.rectangle(400, 250, 40, 40);
          engine.world.add(spawned!);
        }
      });

      _step(engine, 300);

      expect(spawned, isNotNull);
      expect(spawned!.position.y, closeTo(280.05, 0.01), reason: 'the spawned box lands on the floor too');
      expect(box.position.y, closeTo(280.05, 0.01));
    });

    test('a body can be removed inside a collisionActive callback without breaking the step', () {
      final engine = Engine.create();
      final a = Bodies.rectangle(200, 250, 40, 40);
      final b = Bodies.rectangle(400, 250, 40, 40);
      engine.world.add([floor(), a, b]);

      bool removed = false;
      engine.onCollisionActive((pairs) {
        if (!removed && pairs.any((pair) => pair.involves(a))) {
          removed = true;
          engine.world.remove(a);
        }
      });

      _step(engine, 300);

      expect(removed, isTrue);
      expect(engine.world.allBodies(), isNot(contains(a)));
      expect(b.position.y, closeTo(280.05, 0.01));
    });

    test('bodies inside nested composites take part in collisions', () {
      final engine = Engine.create();
      final inner = Composite(label: 'inner');
      final outer = Composite(label: 'outer');
      final box = Bodies.rectangle(200, 250, 40, 40);
      inner.add(box);
      outer.add(inner);
      engine.world.add([floor(), outer]);

      _step(engine, 200);

      expect(box.position.y, closeTo(280.05, 0.01));
    });

    test('a body added to a nested composite after the engine started is picked up', () {
      final engine = Engine.create();
      final inner = Composite(label: 'inner');
      engine.world.add([floor(), inner]);
      _step(engine, 20);

      final box = Bodies.rectangle(200, 250, 40, 40);
      inner.add(box);
      _step(engine, 200);

      expect(box.position.y, closeTo(280.05, 0.01));
    });

    test('world.clear() mid-simulation ends every contact and the engine keeps running', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor(), box]);
      int ends = 0;
      engine.onCollisionEnd((pairs) => ends += pairs.length);
      _step(engine, 200);

      engine.world.clear();
      _step(engine, 100);

      expect(engine.world.allBodies(), isEmpty);
      expect(ends, 1);
      expect(engine.pairs.list.where((pair) => pair.isActive), isEmpty);

      // The world is still usable.
      final next = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor(), next]);
      _step(engine, 200);
      expect(next.position.y, closeTo(280.05, 0.01));
    });

    test('a teleported body collides with what it lands in', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final target = Bodies.rectangle(1000, 1000, 40, 40);
      final traveller = Bodies.rectangle(0, 0, 40, 40);
      engine.world.add([target, traveller]);
      _step(engine, 5);
      int starts = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);

      traveller.setPosition(Vector(1030, 1000));
      engine.update();

      expect(starts, 1);
    });

    test('a box sliding across many grid cells stays on the floor the whole way', () {
      final engine = Engine.create();
      final ground = Bodies.rectangle(2000, 310, 6000, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(-500, 279.9, 40, 40, BodyOptions(friction: 0, frictionAir: 0));
      box.setVelocity(Vector(7, 0));
      engine.world.add([ground, box]);

      for (int step = 0; step < 500; step++) {
        engine.update();
        expect(box.position.y, closeTo(280.05, 0.2), reason: 'step $step at x = ${box.position.x}');
      }

      expect(box.position.x, closeTo(-500 + 7 * 500, 1), reason: 'frictionless: the speed is unchanged');
    });
  });
}
