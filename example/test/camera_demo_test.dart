import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/camera_demo.dart';
import 'package:example/ui/demo_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The length of the track in `camera_demo.dart`.
const double _length = 3200;

Body _chassis(DemoSession session) => session.world.allComposites().lastWhere((c) => c.label == 'Car').bodies[0];

void main() {
  for (final WorldLayout layout in WorldLayout.values) {
    final String where = layout.isWide ? 'wide' : 'phone';

    test('the buggy drives to the far end and back, and the camera stays with it ($where layout)', () {
      final session = DemoSession(cameraDemo, layout: layout);
      addTearDown(session.dispose);

      double furthest = 0, furthestFromCamera = 0;
      bool cameBack = false;
      for (int i = 0; i < 1500; i++) {
        session.step(1000 / 60, true);
        final double x = _chassis(session).position.x;
        final Vector camera = session.camera.position!;
        if (x > furthest) furthest = x;
        if (furthest > _length - 400 && x < _length / 2) cameBack = true;
        if ((camera.x - x).abs() > furthestFromCamera) furthestFromCamera = (camera.x - x).abs();

        expect(camera.x, inInclusiveRange(0, _length), reason: 'step $i: the camera left the track');
      }

      expect(furthest, greaterThan(_length - 400), reason: 'the buggy never reached the far end');
      expect(cameBack, isTrue, reason: 'the buggy did not turn round at the far end');
      // Aimed 16 steps ahead of a buggy doing about 4 units a step, less what the easing is behind by.
      expect(furthestFromCamera, lessThan(layout.width / 2 - 55), reason: 'the buggy was not on show all the time');
    });
  }

  testWidgets(
    'on the stage the view moves with the buggy, stops at the ends of the track, and taps land in the world',
    (tester) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final session = DemoSession(cameraDemo, layout: WorldLayout.mobile);
      addTearDown(session.dispose);
      await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: DemoStage(session: session)));

      // The stage is exactly one view of 400 by 700: at the start the camera is hard against the left end.
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<PhysicsView>(find.byType(PhysicsView)).camera, same(session.camera));
      expect(session.visibleWorld.left, closeTo(0, 1e-9));
      expect(session.visibleWorld.width, closeTo(400, 1e-9));

      for (int i = 0; i < 400; i++) {
        await tester.pump(const Duration(microseconds: 16667));
        expect(session.visibleWorld.left, greaterThanOrEqualTo(-9.5), reason: 'only a shake shows past the end');
      }
      final Body chassis = _chassis(session);
      expect(chassis.position.x, greaterThan(1000), reason: 'the buggy is several views along by now');
      expect(session.visibleWorld.contains(Offset(chassis.position.x, chassis.position.y)), isTrue);

      // A tap in the middle of the screen drops a boulder in the middle of what is on show, not at (200, 350).
      final int before = session.world.allBodies().length;
      final Rect shown = session.visibleWorld;
      await tester.tapAt(const Offset(200, 350));
      await tester.pump(const Duration(microseconds: 16667));
      expect(session.world.allBodies().length, before + 1);
      final Body boulder = session.world.allBodies().last;
      expect(boulder.position.x, closeTo(shown.center.dx, 30));
      expect(boulder.position.x, greaterThan(900));
    },
  );
}
