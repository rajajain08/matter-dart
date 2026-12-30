import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Widget _host(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.topLeft, child: child));
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

/// An engine without gravity holding one 40 x 40 box at (100, 100).
({Engine engine, Body box}) _floatingBox() {
  final engine = Engine.create()..gravity.y = 0;
  final box = Bodies.rectangle(100, 100, 40, 40);
  engine.world.add(box);
  return (engine: engine, box: box);
}

/// A parent that rebuilds (`setState`) whenever a drag ends, as an app that shows "dragging" in its UI would.
class _Parent extends StatefulWidget {
  const _Parent({required this.engine});

  final Engine engine;

  @override
  State<_Parent> createState() => _ParentState();
}

class _ParentState extends State<_Parent> {
  bool showView = true;
  bool enableDrag = true;
  Engine? replacement;
  int dragEnds = 0;

  void change(VoidCallback update) => setState(update);

  @override
  Widget build(BuildContext context) {
    if (!showView) return const SizedBox(width: 800, height: 600);
    return SizedBox(
      width: 800,
      height: 600,
      child: PhysicsView(
        engine: replacement ?? widget.engine,
        worldWidth: 800,
        worldHeight: 600,
        enableDrag: enableDrag,
        dragStiffness: 1,
        onDragEnd: (_) => setState(() => dragEnds++),
      ),
    );
  }
}

class _CountingPainter extends CustomPainter {
  _CountingPainter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

void main() {
  group('PhysicsView: a drag that is cut short', () {
    Future<_ParentState> dragging(WidgetTester tester, Engine engine) async {
      await tester.pumpWidget(_host(_Parent(engine: engine)));
      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(150, 120));
      await gesture.moveTo(const Offset(200, 150));
      await tester.pump(_frame);
      return tester.state<_ParentState>(find.byType(_Parent));
    }

    testWidgets('removing the view mid-drag does not call back into a tree that is being torn down', (tester) async {
      final scene = _floatingBox();
      final _ParentState parent = await dragging(tester, scene.engine);

      parent.change(() => parent.showView = false);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(parent.dragEnds, 0, reason: 'the view is gone: there is nothing to report to');
      expect(scene.engine.world.allConstraints(), isEmpty, reason: 'the grip was still taken out of the world');
    });

    testWidgets('turning enableDrag off mid-drag reports the end of the drag after the frame', (tester) async {
      final scene = _floatingBox();
      final _ParentState parent = await dragging(tester, scene.engine);

      parent.change(() => parent.enableDrag = false);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(parent.dragEnds, 1);
      expect(scene.engine.world.allConstraints(), isEmpty);
    });

    testWidgets('swapping the engine mid-drag reports the end of the drag after the frame', (tester) async {
      final scene = _floatingBox();
      final _ParentState parent = await dragging(tester, scene.engine);

      parent.change(() => parent.replacement = Engine.create());
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(parent.dragEnds, 1);
      expect(scene.engine.world.allConstraints(), isEmpty);
    });

    testWidgets('removing the dragged body from the world ends the drag', (tester) async {
      final scene = _floatingBox();
      final _ParentState parent = await dragging(tester, scene.engine);

      scene.engine.world.remove(scene.box);
      await _frames(tester, 3);

      expect(tester.takeException(), isNull);
      expect(parent.dragEnds, 1);
      expect(scene.engine.world.allConstraints(), isEmpty);
    });

    testWidgets('a body that leaves through a child composite is let go at the next step', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      final group = Composite.create();
      final box = Bodies.rectangle(100, 100, 40, 40);
      group.add(box);
      engine.world.add(group);
      final _ParentState parent = await dragging(tester, engine);
      expect(engine.world.allConstraints(), hasLength(1), reason: 'test setup: the box is being dragged');

      group.remove(box);
      await _frames(tester, 3);

      expect(parent.dragEnds, 1);
      expect(engine.world.allConstraints(), isEmpty);
    });
  });

  group('PhysicsView and a replaced world', () {
    testWidgets('bodies of a world assigned to engine.world can be dragged', (tester) async {
      final scene = _floatingBox();
      await tester.pumpWidget(
        _host(PhysicsView(engine: scene.engine, worldWidth: 800, worldHeight: 600, dragStiffness: 1)),
      );
      await _frames(tester, 2);

      // A new level: a fresh world with its own box in the same place.
      final box2 = Bodies.rectangle(100, 100, 40, 40);
      scene.engine.world = World()..add(box2);
      scene.engine.clear();
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(200, 150));
      await gesture.moveTo(const Offset(300, 200));
      await _frames(tester, 60);

      expect(box2.position.x, closeTo(300, 5));
      expect(box2.position.y, closeTo(200, 5));
      await gesture.up();
    });

    testWidgets('a drag in progress is dropped when the world is replaced', (tester) async {
      final scene = _floatingBox();
      final List<Body> ended = [];
      await tester.pumpWidget(
        _host(PhysicsView(engine: scene.engine, worldWidth: 800, worldHeight: 600, onDragEnd: ended.add)),
      );
      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(150, 120));
      await tester.pump(_frame);
      final Composite oldWorld = scene.engine.world;

      scene.engine.world = World();
      scene.engine.clear();
      await _frames(tester, 2);

      expect(ended, [scene.box]);
      expect(oldWorld.allConstraints(), isEmpty);
      expect(scene.engine.world.allConstraints(), isEmpty);
      await gesture.up();
    });
  });

  group('PhysicsView painting', () {
    testWidgets('a foregroundPainter is used in a widgets-only view (renderBodies: false)', (tester) async {
      final scene = _floatingBox();
      int paints = 0;

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: scene.engine,
            worldWidth: 800,
            worldHeight: 600,
            renderBodies: false,
            foregroundPainter: _CountingPainter(() => paints++),
          ),
        ),
      );
      await _frames(tester, 2);

      expect(paints, greaterThan(0));
    });

    testWidgets('a paused view repaints after a tap, so a body spawned in onTapWorld shows up', (tester) async {
      final engine = Engine.create();
      int paints = 0;

      await tester.pumpWidget(
        _host(
          PhysicsView(
            engine: engine,
            worldWidth: 800,
            worldHeight: 600,
            running: false,
            onTapWorld: (point) => engine.world.add(Bodies.circle(point.x, point.y, 20)),
            painterBuilder: (engine, repaint) => _RepaintCounter(repaint, () => paints++),
          ),
        ),
      );
      await _frames(tester, 2);
      final int before = paints;

      await tester.tapAt(const Offset(300, 200));
      await _frames(tester, 2);

      expect(engine.world.allBodies(), hasLength(1));
      expect(paints, greaterThan(before));
    });
  });

  group('PhysicsView runner', () {
    testWidgets('a runner replaced on rebuild does not interrupt a drag', (tester) async {
      final scene = _floatingBox();
      Widget view(Runner runner) {
        return _host(
          PhysicsView(engine: scene.engine, worldWidth: 800, worldHeight: 600, runner: runner, dragStiffness: 1),
        );
      }

      await tester.pumpWidget(view(Runner()));
      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(150, 120));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), hasLength(1));

      await tester.pumpWidget(view(Runner()));
      await tester.pump(_frame);

      expect(scene.engine.world.allConstraints(), hasLength(1), reason: 'still holding the box');
      await gesture.moveTo(const Offset(300, 200));
      await _frames(tester, 60);
      expect(scene.box.position.x, closeTo(300, 5));
      await gesture.up();
    });
  });
}

/// A painter that repaints when the view says so, counting how often.
class _RepaintCounter extends CustomPainter {
  _RepaintCounter(Listenable repaint, this.onPaint) : super(repaint: repaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
