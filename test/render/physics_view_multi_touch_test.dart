import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

void main() {
  // A pan recognizer follows whichever finger went down last. The view's drag belongs to the finger that grabbed
  // the body: a second one must not pull the body across the world.
  testWidgets('a second finger does not move the body the first finger is holding', (tester) async {
    final engine = Engine.create();
    engine.gravity.y = 0;
    final Body held = Bodies.rectangle(100, 100, 40, 40);
    final Body other = Bodies.rectangle(300, 100, 40, 40);
    engine.world.add([held, other]);
    final started = <Body>[], ended = <Body>[];

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              onDragStart: started.add,
              onDragEnd: ended.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump(_frame);

    final first = await tester.startGesture(const Offset(100, 100), pointer: 1);
    await tester.pump(_frame);
    await first.moveBy(const Offset(0, 50));
    await _frames(tester, 40);
    expect(held.position.x, closeTo(100, 1));
    expect(held.position.y, closeTo(150, 1));

    // The second finger touches the other box and moves about; the first has not moved.
    final second = await tester.startGesture(const Offset(300, 100), pointer: 2);
    await tester.pump(_frame);
    await second.moveBy(const Offset(0, 50));
    await second.moveBy(const Offset(-40, 20));
    await _frames(tester, 60);

    expect(held.position.x, closeTo(100, 1), reason: 'the body stays under the finger that holds it');
    expect(held.position.y, closeTo(150, 1));
    expect(other.position.x, closeTo(300, 1e-9), reason: 'one drag at a time: the second finger grabs nothing');
    expect(started, [held]);

    // Lifting the second finger changes nothing; lifting the first ends the drag.
    await second.up();
    await _frames(tester, 2);
    expect(ended, isEmpty);
    expect(engine.world.allConstraints(), hasLength(1));

    await first.moveBy(const Offset(40, 0));
    await _frames(tester, 40);
    expect(held.position.x, closeTo(140, 1), reason: 'the first finger still moves it');

    await first.up();
    await _frames(tester, 2);
    expect(ended, [held]);
    expect(engine.world.allConstraints(), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
