import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(microseconds: 16667);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

void main() {
  // A finger that slides off the view onto the navigation bar, or a mouse that leaves a small view, used to take
  // the dragged body through the floor with it. See test/constraint/mouse_constraint_walls_test.dart for the grip.
  group('PhysicsView: dragging against the walls of the world', () {
    for (final double dragStiffness in [0.1, 1.0]) {
      for (final int subSteps in [1, 3]) {
        for (final bool circle in [false, true]) {
          final String what = '${circle ? 'a circle' : 'a box'}, dragStiffness $dragStiffness, $subSteps sub-step(s)';

          testWidgets('$what: the pointer held below the floor for five seconds', (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(400, 400);
            addTearDown(tester.view.reset);

            final engine = Engine.create(EngineOptions(subSteps: subSteps));
            final floor = Bodies.rectangle(200, 412.5, 600, 25, BodyOptions(isStatic: true)); // top face at y = 400
            final Body body = circle ? Bodies.circle(200, 380, 20) : Bodies.rectangle(200, 380, 40, 40);
            engine.world.add([floor, body]);
            await tester.pumpWidget(
              Directionality(
                textDirection: TextDirection.ltr,
                child: PhysicsView(
                  engine: engine,
                  worldWidth: 400, // one unit is one pixel
                  worldHeight: 400,
                  dragStiffness: dragStiffness,
                ),
              ),
            );
            await tester.pump(_frame);

            final gesture = await tester.startGesture(const Offset(200, 380));
            for (int i = 1; i <= 20; i++) {
              await gesture.moveTo(Offset(200, 380 + 6.0 * i)); // slowly down to y = 500, below the view
              await tester.pump(_frame);
            }
            await _frames(tester, 300);
            expect(body.position.y, lessThan(385), reason: 'held against the floor, not in it');
            await gesture.up();
            await _frames(tester, 120);

            expect(body.position.y, closeTo(380, 1), reason: 'back at rest on the floor');
          });

          testWidgets('$what: the pointer swept across the floor in one frame', (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(400, 400);
            addTearDown(tester.view.reset);

            final engine = Engine.create(EngineOptions(subSteps: subSteps));
            // A floor in the middle of the view this time, with room below it.
            final floor = Bodies.rectangle(200, 212.5, 600, 25, BodyOptions(isStatic: true)); // y = 200 to 225
            final Body body = circle ? Bodies.circle(200, 100, 20) : Bodies.rectangle(200, 100, 40, 40);
            engine.world.add([floor, body]);
            await tester.pumpWidget(
              Directionality(
                textDirection: TextDirection.ltr,
                child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 400, dragStiffness: dragStiffness),
              ),
            );
            await tester.pump(_frame);

            final gesture = await tester.startGesture(Offset(body.position.x, body.position.y));
            await tester.pump(_frame);
            await gesture.moveTo(const Offset(200, 60)); // up, so that it is a drag
            await _frames(tester, 20);
            await gesture.moveTo(const Offset(260, 390)); // and in one go to the far side of the floor
            await _frames(tester, 120);
            expect(body.position.y, lessThan(200), reason: 'stopped by the floor');
            expect(body.position.x, closeTo(260, 5), reason: 'but it has followed the pointer along it');

            await gesture.moveTo(const Offset(100, 395));
            await gesture.moveTo(const Offset(300, 380));
            await _frames(tester, 60);
            await gesture.up();
            await _frames(tester, 60);
            expect(body.position.y, lessThan(200));
          });
        }
      }
    }
  });
}
