import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

int _created = 0;

class _Stateful extends StatefulWidget {
  const _Stateful();

  @override
  State<_Stateful> createState() => _StatefulState();
}

class _StatefulState extends State<_Stateful> {
  @override
  void initState() {
    super.initState();
    _created++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 40, height: 40);
}

void main() {
  // The view builds the same widgets whatever is switched on. Were the gesture detector only there when needed,
  // switching it on or off would move everything below it in the tree and Flutter would build the children anew:
  // a text field would lose its text, an animation would start over.
  testWidgets('switching dragging and the callbacks on and off keeps the state of the widgets inside the view', (
    tester,
  ) async {
    final engine = Engine.create();
    final Body box = Bodies.rectangle(100, 100, 40, 40);
    engine.world.add(box);
    _created = 0;

    Widget view({
      bool enableDrag = true,
      bool taps = false,
      bool doubleTaps = false,
      bool pointer = false,
      bool renderBodies = true,
    }) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            enableDrag: enableDrag,
            renderBodies: renderBodies,
            onTapWorld: taps ? (position) {} : null,
            onDoubleTapBody: doubleTaps ? (body, position) {} : null,
            onPointerEvent: pointer ? (event, position) {} : null,
            children: [BodyWidget(body: box, child: const _Stateful())],
            child: const _Stateful(),
          ),
        ),
      );
    }

    await tester.pumpWidget(view());
    expect(_created, 2, reason: 'one State for the BodyWidget child, one for the overlay');

    for (final Widget next in [
      view(enableDrag: false),
      view(enableDrag: false, taps: true),
      view(taps: true, doubleTaps: true),
      view(pointer: true),
      view(enableDrag: false, pointer: true, renderBodies: false),
      view(),
    ]) {
      await tester.pumpWidget(next);
      expect(_created, 2);
    }
    expect(tester.takeException(), isNull);
  });
}
