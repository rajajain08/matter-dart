import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/one_way_demo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  for (final WorldLayout layout in WorldLayout.values) {
    final String where = layout.isWide ? 'wide' : 'phone';

    test('the hopper climbs every ledge through its underside, then drops through all of them ($where layout)', () {
      final session = DemoSession(oneWayDemo, layout: layout);
      addTearDown(session.dispose);
      final Body hopper = session.body('hopper')!;
      final List<Body> ledges = [
        for (final body in session.world.allBodies())
          if (body.label == 'ledge') body,
      ]..sort((a, b) => b.position.y.compareTo(a.position.y));
      expect(ledges, hasLength(4));
      expect(ledges.every((ledge) => ledge.isOneWay && ledge.isStatic), isTrue);

      // The ledges the hopper has stood on, in order: a rest is twenty steps running with its feet on one.
      final List<int> stoodOn = <int>[];
      int? standing;
      int steps = 0;
      double height() => layout.innerBottom - hopper.bounds.max.y;

      for (int i = 0; i < 1500 && !(stoodOn.length > 4 && stoodOn.last == 0); i++) {
        session.step();
        int? on;
        if (height().abs() < 1.5) on = 0;
        for (int k = 0; k < ledges.length; k++) {
          if ((hopper.bounds.max.y - ledges[k].bounds.min.y).abs() < 1.5) on = k + 1;
        }
        steps = on != null && on == standing ? steps + 1 : 0;
        standing = on;
        if (steps == 20 && (stoodOn.isEmpty || stoodOn.last != on)) stoodOn.add(on!);
      }

      // Up one ledge at a time (the nearest ball may get in the way of a rest on the floor at the start), and from
      // the top straight back to the floor without stopping on a ledge on the way.
      expect(stoodOn.sublist(stoodOn.length - 5), [1, 2, 3, 4, 0]);
    });

    test('a ball thrown up from the floor passes the ledges on the way up and is held by one on the way down '
        '($where layout)', () {
      final session = DemoSession(oneWayDemo, layout: layout);
      addTearDown(session.dispose);
      // The top ledge, which the hopper does not reach for the first four seconds.
      final Body ledge = session.world.allBodies().where((body) => body.label == 'ledge').reduce((a, b) {
        return a.position.y < b.position.y ? a : b;
      });
      final Set<Body> before = session.world.allBodies().toSet();

      // Aimed well above the ledge, under the far end of it.
      final double end = ledge.position.x + (ledge.position.x - layout.centerX).sign * 40;
      session.tap(Vector(end, ledge.bounds.min.y - 60));
      final Body ball = session.world.allBodies().firstWhere((body) => !before.contains(body));
      expect(ball.position.y, greaterThan(ledge.bounds.max.y), reason: 'it starts on the floor, below the ledge');

      double highest = ball.position.y;
      for (int i = 0; i < 180; i++) {
        session.step();
        if (ball.position.y < highest) highest = ball.position.y;
      }
      expect(highest, lessThan(ledge.bounds.min.y - 40), reason: 'it went up through the ledge');
      expect(ball.bounds.max.y, closeTo(ledge.bounds.min.y, 1.5), reason: 'and came to rest on top of it');
      expect(ball.speed, lessThan(0.5));
    });
  }
}
