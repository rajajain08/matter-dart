import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/bullets_demo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  for (final WorldLayout layout in WorldLayout.values) {
    final String where = layout.isWide ? 'wide' : 'phone';

    test('ordinary shots fly through the thin wall and bullets never do, for a minute ($where layout)', () {
      final session = DemoSession(bulletsDemo, layout: layout);
      addTearDown(session.dispose);
      final List<Body> walls = [
        for (final body in session.world.allBodies())
          if (body.label == 'thin wall') body,
      ];
      expect(walls, hasLength(2));
      final double wallX = walls.first.position.x;
      // The lower lane: its crates start in a stack behind the wall.
      final double divide = layout.centerY;
      List<Body> cratesBelow() => [
        for (final body in session.world.allBodies())
          if (!body.isStatic && body.circleRadius == null && body.position.y > divide) body,
      ];
      final double stackX = cratesBelow().first.position.x;

      final Set<int> plainThrough = <int>{}, plainSeen = <int>{}, bulletsSeen = <int>{};
      for (int i = 0; i < 3600; i++) {
        session.step();
        for (final Body body in session.world.allBodies()) {
          if (body.circleRadius != 4) continue;
          if (body.isBullet) {
            bulletsSeen.add(body.id);
            // Inside the height of the wall there is no way past it.
            final Body wall = walls.firstWhere((wall) => wall.position.y > divide);
            final bool level = body.position.y > wall.bounds.min.y && body.position.y < wall.bounds.max.y;
            expect(level && body.position.x > wallX, isFalse, reason: 'step $i: a bullet is beyond its wall');
          } else {
            plainSeen.add(body.id);
            if (body.position.x > wallX + 10) plainThrough.add(body.id);
          }
        }
        // The crates behind the bullets' wall are never touched.
        if (i % 60 == 0) {
          for (final Body crate in cratesBelow()) {
            expect(crate.position.x, closeTo(stackX, 1), reason: 'step $i');
          }
        }
      }

      expect(plainSeen.length, greaterThan(40));
      expect(bulletsSeen.length, plainSeen.length, reason: 'the guns fire together');
      // Every ordinary shot got through, but for the last one or two still on their way.
      expect(plainThrough.length, greaterThanOrEqualTo(plainSeen.length - 2));
      final dynamic range = session.data['range'];
      expect(range.through as int, plainThrough.length, reason: 'the read-out counts what happened');
      expect(range.stopped as int, greaterThanOrEqualTo(bulletsSeen.length - 2));
    });
  }
}
