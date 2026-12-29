import 'dart:math' as math;

import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/pyramid_demo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  tearDown(WorldDimensions.resetBinding);

  test('pyramid stays 10 rows on the wide web playfield', () {
    WorldDimensions.bind(WorldLayout.web);
    final world = Composite.create(CompositeOptions(bodies: <Body>[]));

    pyramidDemo.build(world, math.Random(42));

    final bodies = world.allBodies();
    final bottomY = bodies.map((b) => b.position.y).reduce(math.max);
    final bottomRow = bodies.where((b) => (b.position.y - bottomY).abs() < 0.001);

    expect(bodies.length, 55);
    expect(bottomRow.length, 10);
    expect(bottomRow.map((b) => b.position.x).reduce(math.min), 365);
    expect(bottomRow.map((b) => b.position.x).reduce(math.max), 635);
  });

  for (final layout in WorldLayout.values) {
    test('pyramid stands until the cannonball knocks it over (${layout.isWide ? 'wide' : 'phone'})', () {
      final session = DemoSession(pyramidDemo, layout: layout);
      addTearDown(session.dispose);

      final boxes = session.world.allBodies().where((body) => !body.isStatic).toList();
      expect(boxes.length, 55);
      final Body apex = boxes.reduce((a, b) => a.position.y < b.position.y ? a : b);
      final double apexY = apex.position.y;

      // For the first second and a half the stack just stands there.
      for (int i = 0; i < 90; i++) {
        session.step();
      }
      expect(session.body('cannonball'), isNull);
      expect(apex.position.y, closeTo(apexY, 2.5), reason: 'the pyramid should hold itself up');
      expect(apex.position.x, closeTo(layout.centerX, 1.5));

      // Then the cannonball arrives.
      for (int i = 0; i < 210; i++) {
        session.step();
      }
      expect(session.body('cannonball'), isNotNull);
      expect(apex.position.y - apexY, greaterThan(15), reason: 'the top of the pyramid should have come down');
    });
  }
}
