import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

/// Puts [child] in the top-left corner of the 800 x 600 test surface, so the
/// view's local coordinates are also global ones.
Widget _host(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.topLeft, child: child));
}

/// Pumps [count] 16 ms frames.
Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

/// An engine without gravity holding one 40 x 40 box at (100, 100).
({Engine engine, Body box}) _floatingBox() {
  final engine = Engine.create();
  engine.gravity.y = 0;
  final box = Bodies.rectangle(100, 100, 40, 40);
  engine.world.add(box);
  return (engine: engine, box: box);
}

int _steps(Engine engine) => (engine.timing.timestamp / (1000 / 60)).round();

void main() {
  group('PhysicsView layout', () {
    testWidgets('fills a SizedBox and builds without error', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: scene.engine, worldWidth: 800, worldHeight: 600),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)), const Size(400, 300));
      expect(find.descendant(of: find.byType(PhysicsView), matching: find.byType(CustomPaint)), findsOneWidget);
    });

    testWidgets('in a Column (unbounded height) it takes the offered width and the world height', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(Column(children: [PhysicsView(engine: scene.engine, worldWidth: 300, worldHeight: 200)])),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)), const Size(800, 200));
    });

    testWidgets('in a Row (unbounded width) it takes the world width and the offered height', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(Row(children: [PhysicsView(engine: scene.engine, worldWidth: 300, worldHeight: 200)])),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)), const Size(300, 600));
    });

    testWidgets('unbounded in both directions it is exactly the world size', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(UnconstrainedBox(child: PhysicsView(engine: scene.engine, worldWidth: 300, worldHeight: 200))),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PhysicsView)), const Size(300, 200));
    });

    testWidgets('shows the optional child above the world', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: scene.engine, worldWidth: 400, worldHeight: 300, child: const Text('score: 3')),
          ),
        ),
      );

      expect(find.text('score: 3'), findsOneWidget);
    });

    testWidgets('with nothing to draw (renderBodies off, no children) it still builds', (tester) async {
      final scene = _floatingBox();

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: scene.engine, worldWidth: 400, worldHeight: 300, renderBodies: false),
          ),
        ),
      );
      await _frames(tester, 5);

      expect(tester.takeException(), isNull);
      expect(find.descendant(of: find.byType(PhysicsView), matching: find.byType(CustomPaint)), findsNothing);
      expect(_steps(scene.engine), 4, reason: 'the engine still runs');
    });
  });

  group('PhysicsView running the engine', () {
    Widget view(Engine engine, {bool running = true, void Function(double)? onBeforeUpdate, VoidCallback? onTick}) {
      return _host(
        SizedBox(
          width: 400,
          height: 300,
          child: PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            running: running,
            onBeforeUpdate: onBeforeUpdate,
            onTick: onTick,
          ),
        ),
      );
    }

    testWidgets('advances the engine by one 60 Hz step per pumped frame while running', (tester) async {
      final engine = Engine.create();
      final box = Bodies.rectangle(100, 0, 40, 40);
      engine.world.add(box);

      await tester.pumpWidget(view(engine));
      await tester.pump(_frame); // the first frame only starts the clock
      expect(engine.timing.timestamp, 0);

      await _frames(tester, 30);

      expect(engine.timing.timestamp, closeTo(30 * 1000 / 60, 1e-6));
      expect(box.position.y, greaterThan(50));
      expect(tester.takeException(), isNull);
    });

    testWidgets('does not advance the engine with running: false', (tester) async {
      final engine = Engine.create();
      final box = Bodies.rectangle(100, 0, 40, 40);
      engine.world.add(box);

      await tester.pumpWidget(view(engine, running: false));
      await _frames(tester, 30);

      expect(engine.timing.timestamp, 0);
      expect(box.position.y, 0);
    });

    testWidgets('toggling running pauses and resumes without simulating the time spent paused', (tester) async {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(100, 0, 40, 40));

      await tester.pumpWidget(view(engine));
      await _frames(tester, 11);
      expect(_steps(engine), 10);

      await tester.pumpWidget(view(engine, running: false));
      await _frames(tester, 40);
      expect(_steps(engine), 10);

      await tester.pumpWidget(view(engine));
      await _frames(tester, 1);
      expect(_steps(engine), 10, reason: 'the first frame after resuming only restarts the clock');
      await _frames(tester, 5);
      expect(_steps(engine), 15);
      expect(tester.takeException(), isNull);
    });

    testWidgets('calls onBeforeUpdate before each step with the delta, and onTick once per frame', (tester) async {
      final engine = Engine.create();
      final log = <String>[];
      final deltas = <double>[];
      engine.onBeforeUpdate(() => log.add('step'));

      await tester.pumpWidget(
        view(
          engine,
          onBeforeUpdate: (delta) {
            deltas.add(delta);
            log.add('before');
          },
          onTick: () => log.add('tick'),
        ),
      );
      await _frames(tester, 4);

      expect(log, ['before', 'step', 'tick', 'before', 'step', 'tick', 'before', 'step', 'tick']);
      expect(deltas.every((delta) => (delta - 1000 / 60).abs() < 1e-12), isTrue);
    });

    testWidgets('callbacks given on a later rebuild replace the earlier ones', (tester) async {
      final engine = Engine.create();
      int first = 0, second = 0;

      await tester.pumpWidget(view(engine, onTick: () => first++));
      await _frames(tester, 3);
      await tester.pumpWidget(view(engine, onTick: () => second++));
      await _frames(tester, 3);

      expect(first, 2);
      expect(second, 3);
    });

    testWidgets('uses the supplied runner (a variable-step one follows the frame time)', (tester) async {
      final engine = Engine.create();
      final deltas = <double>[];
      engine.on('beforeUpdate', (event) => deltas.add(event['delta'] as double));

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, runner: Runner(isFixed: false)),
          ),
        ),
      );
      await tester.pump(_frame);
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(deltas, hasLength(40));
      expect(deltas.last, closeTo(25, 0.05));
    });

    testWidgets('swapping the engine for a new one runs the new engine and leaves the old one alone', (tester) async {
      final first = Engine.create(), second = Engine.create();
      final firstBox = Bodies.rectangle(100, 0, 40, 40), secondBox = Bodies.rectangle(100, 0, 40, 40);
      first.world.add(firstBox);
      second.world.add(secondBox);

      await tester.pumpWidget(view(first));
      await _frames(tester, 6);
      expect(_steps(first), 5);

      await tester.pumpWidget(view(second));
      await _frames(tester, 6);

      expect(_steps(first), 5, reason: 'the old engine is no longer stepped');
      expect(_steps(second), 5);
      expect(secondBox.position.y, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('swapping the runner for a new one hands the stepping over to it', (tester) async {
      final engine = Engine.create();
      final deltas = <double>[];
      engine.on('beforeUpdate', (event) => deltas.add(event['delta'] as double));
      Widget withRunner(Runner runner) {
        return _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, runner: runner),
          ),
        );
      }

      await tester.pumpWidget(withRunner(Runner()));
      await _frames(tester, 6);
      expect(deltas, hasLength(5));

      // A runner with a 120 Hz step: two steps of 8.33 ms per 16 ms frame.
      await tester.pumpWidget(withRunner(Runner(delta: 1000 / 120)));
      await _frames(tester, 6);

      expect(deltas.sublist(5), hasLength(10));
      expect(deltas.sublist(5).every((delta) => (delta - 1000 / 120).abs() < 1e-9), isTrue);
    });

    testWidgets('stops stepping when it is removed from the tree', (tester) async {
      final engine = Engine.create();

      await tester.pumpWidget(view(engine));
      await _frames(tester, 6);
      await tester.pumpWidget(_host(const SizedBox()));
      await _frames(tester, 10);

      expect(_steps(engine), 5);
      expect(tester.takeException(), isNull);
    });
  });

  group('PhysicsView dragging', () {
    Widget view(
      Engine engine, {
      bool enableDrag = true,
      double dragStiffness = 0.1,
      void Function(Body)? onDragStart,
      void Function(Body)? onDragEnd,
    }) {
      return _host(
        SizedBox(
          width: 400,
          height: 300,
          child: PhysicsView(
            engine: engine,
            worldWidth: 400,
            worldHeight: 300,
            enableDrag: enableDrag,
            dragStiffness: dragStiffness,
            onDragStart: onDragStart,
            onDragEnd: onDragEnd,
          ),
        ),
      );
    }

    testWidgets('dragging a body pulls it to the pointer; releasing leaves no constraint behind', (tester) async {
      final scene = _floatingBox();
      final started = <Body>[], ended = <Body>[];
      await tester.pumpWidget(view(scene.engine, onDragStart: started.add, onDragEnd: ended.add));
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), hasLength(1), reason: 'pointer down grabs the body');
      expect(started, isEmpty, reason: 'a press is not a drag until the pointer moves');

      await gesture.moveTo(const Offset(200, 150));
      await gesture.moveTo(const Offset(300, 200));
      expect(started, [scene.box]);
      await _frames(tester, 90);
      expect(Vector.distance(scene.box.position, Vector(300, 200)), lessThan(2));
      expect(ended, isEmpty);

      await gesture.up();
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), isEmpty);
      expect(ended, [scene.box]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plain tap on a body is not reported as a drag', (tester) async {
      final scene = _floatingBox();
      final started = <Body>[], ended = <Body>[];
      await tester.pumpWidget(view(scene.engine, onDragStart: started.add, onDragEnd: ended.add));
      await _frames(tester, 2);

      await tester.tapAt(const Offset(100, 100));
      await _frames(tester, 2);

      expect(started, isEmpty);
      expect(ended, isEmpty);
      expect(scene.engine.world.allConstraints(), isEmpty, reason: 'the grip is released again');
    });

    testWidgets('a body released while moving keeps going: it is thrown', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final puck = Bodies.rectangle(100, 150, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(puck);
      await tester.pumpWidget(view(engine));
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(100, 150));
      for (int i = 1; i <= 12; i++) {
        await gesture.moveTo(Offset(100 + i * 12, 150));
        await tester.pump(_frame);
      }
      await gesture.up();
      await tester.pump(_frame);
      final double x = puck.position.x, speed = puck.velocity.x;
      expect(speed, greaterThan(3));

      await _frames(tester, 10);
      expect(puck.position.x, closeTo(x + 10 * speed, 1e-6), reason: 'free flight at the release velocity');
      expect(engine.world.allConstraints(), isEmpty);
    });

    testWidgets('pressing empty space grabs nothing', (tester) async {
      final scene = _floatingBox();
      await tester.pumpWidget(view(scene.engine));
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(300, 250));
      await gesture.moveTo(const Offset(100, 100));
      await _frames(tester, 20);

      expect(scene.engine.world.allConstraints(), isEmpty);
      expect(scene.box.position.x, 100);
      expect(scene.box.position.y, 100);
      await gesture.up();
    });

    testWidgets('with enableDrag: false bodies are left alone', (tester) async {
      final scene = _floatingBox();
      await tester.pumpWidget(view(scene.engine, enableDrag: false));
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      await gesture.moveTo(const Offset(300, 200));
      await _frames(tester, 30);
      await gesture.up();
      await tester.pump(_frame);

      expect(scene.engine.world.allConstraints(), isEmpty);
      expect(scene.box.position.x, 100);
      expect(scene.box.position.y, 100);
    });

    testWidgets('turning enableDrag off in the middle of a drag releases the body', (tester) async {
      final scene = _floatingBox();
      await tester.pumpWidget(view(scene.engine));
      await _frames(tester, 2);
      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), hasLength(1));

      await tester.pumpWidget(view(scene.engine, enableDrag: false));
      await tester.pump(_frame);

      expect(scene.engine.world.allConstraints(), isEmpty);
      await gesture.up();
      expect(tester.takeException(), isNull);
    });

    testWidgets('disposing the view while dragging removes the constraint and throws nothing', (tester) async {
      final scene = _floatingBox();
      await tester.pumpWidget(view(scene.engine));
      await _frames(tester, 2);
      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(200, 150));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), hasLength(1));

      await tester.pumpWidget(_host(const SizedBox()));

      expect(scene.engine.world.allConstraints(), isEmpty);
      await gesture.up();
      await tester.pump(_frame);
      expect(tester.takeException(), isNull);
    });

    testWidgets('swapping the engine in the middle of a drag releases the body in the old world', (tester) async {
      final scene = _floatingBox();
      final other = _floatingBox();
      await tester.pumpWidget(view(scene.engine));
      await _frames(tester, 2);
      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), hasLength(1));

      await tester.pumpWidget(view(other.engine));
      await tester.pump(_frame);
      expect(scene.engine.world.allConstraints(), isEmpty);
      expect(other.engine.world.allConstraints(), isEmpty);
      await gesture.up();
      await tester.pump(_frame);

      // The new engine's bodies can be dragged with a fresh gesture.
      final second = await tester.startGesture(const Offset(100, 100));
      await tester.pump(_frame);
      expect(other.engine.world.allConstraints(), hasLength(1));
      await second.up();
      await tester.pump(_frame);
      expect(other.engine.world.allConstraints(), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('drag positions go through the world transform (800 x 600 world shown at half size)', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(200, 200, 80, 80);
      engine.world.add(box);
      await tester.pumpWidget(
        _host(SizedBox(width: 400, height: 400, child: PhysicsView(engine: engine, worldWidth: 800, worldHeight: 600))),
      );
      await _frames(tester, 2);

      // BoxFit.contain: scale 0.5, 50 px letterbox on top. World (200, 200) is at local (100, 150).
      final gesture = await tester.startGesture(const Offset(100, 150));
      await tester.pump(_frame);
      expect(engine.world.allConstraints(), hasLength(1));

      await gesture.moveTo(const Offset(200, 200));
      await gesture.moveTo(const Offset(300, 250)); // world (600, 400)
      await _frames(tester, 90);

      expect(Vector.distance(box.position, Vector(600, 400)), lessThan(3));
      await gesture.up();
    });

    testWidgets('a static body cannot be dragged', (tester) async {
      final engine = Engine.create();
      final wall = Bodies.rectangle(100, 100, 40, 40, BodyOptions(isStatic: true));
      engine.world.add(wall);
      await tester.pumpWidget(view(engine));
      await _frames(tester, 2);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveTo(const Offset(300, 200));
      await _frames(tester, 20);

      expect(engine.world.allConstraints(), isEmpty);
      expect(wall.position.x, 100);
      await gesture.up();
    });
  });

  group('PhysicsView taps', () {
    testWidgets('onTapWorld reports world coordinates through BoxFit.contain and its letterbox', (tester) async {
      final engine = Engine.create();
      final taps = <Vector>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(engine: engine, worldWidth: 800, worldHeight: 600, onTapWorld: taps.add),
          ),
        ),
      );

      await tester.tapAt(const Offset(200, 200)); // centre of the box
      await tester.tapAt(const Offset(0, 50)); // top-left of the letterboxed world
      await tester.tapAt(const Offset(399, 349)); // almost bottom-right of the world
      await tester.tapAt(const Offset(200, 25)); // inside the top letterbox band
      await tester.pump();

      expect(taps, hasLength(4));
      expect(taps[0].x, closeTo(400, 1e-9));
      expect(taps[0].y, closeTo(300, 1e-9));
      expect(taps[1].x, closeTo(0, 1e-9));
      expect(taps[1].y, closeTo(0, 1e-9));
      expect(taps[2].x, closeTo(798, 1e-9));
      expect(taps[2].y, closeTo(598, 1e-9));
      expect(taps[3].x, closeTo(400, 1e-9));
      expect(taps[3].y, closeTo(-50, 1e-9), reason: 'above the world');
    });

    testWidgets('onTapWorld accounts for BoxFit.fill, cover, and a scrolled world', (tester) async {
      final engine = Engine.create();
      Vector? tap;

      Future<Vector> tapCentre(BoxFit fit, {double left = 0, double top = 0}) async {
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 400,
              height: 400,
              child: PhysicsView(
                engine: engine,
                worldWidth: 800,
                worldHeight: 600,
                worldLeft: left,
                worldTop: top,
                fit: fit,
                onTapWorld: (position) => tap = position,
              ),
            ),
          ),
        );
        await tester.tapAt(const Offset(100, 100));
        await tester.pump();
        return tap!;
      }

      final Vector fill = await tapCentre(BoxFit.fill);
      expect(fill.x, closeTo(200, 1e-9));
      expect(fill.y, closeTo(150, 1e-9));

      // cover: scale 2/3, 66.7 px cropped on the left.
      final Vector cover = await tapCentre(BoxFit.cover);
      expect(cover.x, closeTo((100 + 200 / 3) * 1.5, 1e-9));
      expect(cover.y, closeTo(150, 1e-9));

      final Vector scrolled = await tapCentre(BoxFit.fill, left: 1000, top: -500);
      expect(scrolled.x, closeTo(1200, 1e-9));
      expect(scrolled.y, closeTo(-350, 1e-9));
    });

    testWidgets('onTapBody wins over onTapWorld when a body is under the tap', (tester) async {
      final scene = _floatingBox();
      final bodyTaps = <(Body, Vector)>[];
      final worldTaps = <Vector>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: scene.engine,
              worldWidth: 400,
              worldHeight: 300,
              onTapBody: (body, position) => bodyTaps.add((body, position)),
              onTapWorld: worldTaps.add,
            ),
          ),
        ),
      );

      await tester.tapAt(const Offset(110, 95));
      await tester.pump();
      expect(bodyTaps, hasLength(1));
      expect(bodyTaps.single.$1, same(scene.box));
      expect(bodyTaps.single.$2.x, closeTo(110, 1e-9));
      expect(bodyTaps.single.$2.y, closeTo(95, 1e-9));
      expect(worldTaps, isEmpty);

      await tester.tapAt(const Offset(300, 250));
      await tester.pump();
      expect(bodyTaps, hasLength(1));
      expect(worldTaps, hasLength(1));
      expect(worldTaps.single.x, closeTo(300, 1e-9));
    });

    testWidgets('onTapBody reports the topmost (last added) of overlapping bodies, static ones included', (
      tester,
    ) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final lower = Bodies.rectangle(100, 100, 80, 80, BodyOptions(isStatic: true));
      final upper = Bodies.circle(100, 100, 20, BodyOptions(isStatic: true));
      engine.world.add([lower, upper]);
      final tapped = <Body>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              onTapBody: (body, _) => tapped.add(body),
            ),
          ),
        ),
      );

      await tester.tapAt(const Offset(100, 100)); // inside both
      await tester.tapAt(const Offset(117, 117)); // inside the square, in the corner of the circle's bounding box
      await tester.pump();

      expect(tapped, [upper, lower]);
    });

    testWidgets('a tap neither moves the tapped body nor leaves a constraint in the world', (tester) async {
      final scene = _floatingBox();
      int taps = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: scene.engine,
              worldWidth: 400,
              worldHeight: 300,
              onTapBody: (body, position) => taps++,
            ),
          ),
        ),
      );
      await _frames(tester, 2);

      await tester.tapAt(const Offset(100, 100));
      await _frames(tester, 10);

      expect(taps, 1);
      expect(scene.engine.world.allConstraints(), isEmpty);
      expect(scene.box.position.x, closeTo(100, 1e-9));
      expect(scene.box.position.y, closeTo(100, 1e-9));
    });

    testWidgets('after the view is resized or its world size changes, taps use the new transform', (tester) async {
      final engine = Engine.create();
      Vector? tap;
      Widget build(double side, double worldWidth) {
        return _host(
          SizedBox(
            width: side,
            height: side,
            child: PhysicsView(
              engine: engine,
              worldWidth: worldWidth,
              worldHeight: 600,
              onTapWorld: (position) => tap = position,
            ),
          ),
        );
      }

      await tester.pumpWidget(build(400, 800));
      await tester.tapAt(const Offset(200, 200));
      expect(tap!.x, closeTo(400, 1e-9));
      expect(tap!.y, closeTo(300, 1e-9));

      await tester.pumpWidget(build(200, 800)); // half the size: centre is now at (100, 100)
      await tester.tapAt(const Offset(100, 100));
      expect(tap!.x, closeTo(400, 1e-9));
      expect(tap!.y, closeTo(300, 1e-9));
      await tester.tapAt(const Offset(50, 100));
      expect(tap!.x, closeTo(200, 1e-9));

      await tester.pumpWidget(build(200, 600)); // square world in a square view: scale 1/3, no letterbox
      await tester.tapAt(const Offset(50, 150));
      expect(tap!.x, closeTo(150, 1e-9));
      expect(tap!.y, closeTo(450, 1e-9));
    });

    testWidgets('taps still work with enableDrag: false', (tester) async {
      final scene = _floatingBox();
      final taps = <Vector>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: scene.engine,
              worldWidth: 400,
              worldHeight: 300,
              enableDrag: false,
              onTapWorld: taps.add,
            ),
          ),
        ),
      );

      await tester.tapAt(const Offset(250, 40));
      await tester.pump();

      expect(taps, hasLength(1));
      expect(taps.single.x, closeTo(250, 1e-9));
      expect(taps.single.y, closeTo(40, 1e-9));
    });
  });

  group('PhysicsView children (BodyWidget)', () {
    const Key chipKey = Key('chip');

    testWidgets('renders the child centred on its body, through the world transform', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final body = Bodies.rectangle(400, 100, 80, 40);
      engine.world.add(body);

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(
              engine: engine,
              worldWidth: 800,
              worldHeight: 600,
              children: [BodyWidget(body: body, child: const SizedBox(key: chipKey, width: 80, height: 40))],
            ),
          ),
        ),
      );

      expect(find.byKey(chipKey), findsOneWidget);
      // contain: scale 0.5 and 50 px of letterbox above, so world (400, 100) is at (200, 100).
      final Offset centre = tester.getCenter(find.byKey(chipKey));
      expect(centre.dx, closeTo(200, 1e-6));
      expect(centre.dy, closeTo(100, 1e-6));
      // The child is laid out at its natural size and drawn at world scale: 80 x 40 becomes 40 x 20 px.
      final Offset topLeft = tester.getTopLeft(find.byKey(chipKey));
      expect(topLeft.dx, closeTo(180, 1e-6));
      expect(topLeft.dy, closeTo(90, 1e-6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the child follows the body frame by frame as the simulation runs', (tester) async {
      final engine = Engine.create();
      final body = Bodies.rectangle(400, 100, 80, 40, BodyOptions(velocity: Vector(2, 0)));
      engine.world.add(body);
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.contain,
      );

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(
              engine: engine,
              worldWidth: 800,
              worldHeight: 600,
              children: [BodyWidget(body: body, child: const SizedBox(key: chipKey, width: 80, height: 40))],
            ),
          ),
        ),
      );
      final Offset initial = tester.getCenter(find.byKey(chipKey));

      for (int i = 0; i < 40; i++) {
        await tester.pump(_frame);
        final Offset centre = tester.getCenter(find.byKey(chipKey));
        final Offset expected = transform.toLocal(body.position);
        expect(centre.dx, closeTo(expected.dx, 1e-6), reason: 'frame $i');
        expect(centre.dy, closeTo(expected.dy, 1e-6), reason: 'frame $i');
      }

      expect(body.position.y, greaterThan(250), reason: 'test setup: the body has fallen a long way');
      expect(tester.getCenter(find.byKey(chipKey)).dy, greaterThan(initial.dy + 75));
    });

    testWidgets('the child rotates with the body: its corners sit on the body\'s vertices', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final body = Bodies.rectangle(400, 300, 80, 40, BodyOptions(frictionAir: 0, angularVelocity: 0.05));
      engine.world.add(body);
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.contain,
      );

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(
              engine: engine,
              worldWidth: 800,
              worldHeight: 600,
              children: [BodyWidget(body: body, child: const SizedBox(key: chipKey, width: 80, height: 40))],
            ),
          ),
        ),
      );
      await _frames(tester, 21);

      expect(body.angle, closeTo(1.0, 1e-6), reason: 'test setup: 20 steps at 0.05 rad');
      final Offset topLeft = tester.getTopLeft(find.byKey(chipKey));
      final Offset bottomRight = tester.getBottomRight(find.byKey(chipKey));
      final Offset expectedTopLeft = transform.toLocal(body.vertices[0]);
      final Offset expectedBottomRight = transform.toLocal(body.vertices[2]);
      expect(topLeft.dx, closeTo(expectedTopLeft.dx, 1e-6));
      expect(topLeft.dy, closeTo(expectedTopLeft.dy, 1e-6));
      expect(bottomRight.dx, closeTo(expectedBottomRight.dx, 1e-6));
      expect(bottomRight.dy, closeTo(expectedBottomRight.dy, 1e-6));
      // Really rotated: an unrotated 40 x 20 px box would have its top-left at (180, 190).
      expect((topLeft - const Offset(180, 190)).distance, greaterThan(10));
    });

    testWidgets('a button inside a BodyWidget can be tapped, wherever the body has moved to', (tester) async {
      final engine = Engine.create();
      final body = Bodies.rectangle(200, 50, 100, 40, BodyOptions(angle: 0.3));
      engine.world.add([body, Bodies.rectangle(200, 290, 400, 20, BodyOptions(isStatic: true))]);
      int presses = 0;

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              children: [
                BodyWidget(
                  body: body,
                  child: GestureDetector(
                    key: chipKey,
                    behavior: HitTestBehavior.opaque,
                    onTap: () => presses++,
                    child: const SizedBox(width: 100, height: 40),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(chipKey));
      await tester.pump(_frame);
      expect(presses, 1);

      await _frames(tester, 120); // let it fall and settle on the floor
      expect(body.position.y, greaterThan(200));
      await tester.tapAt(Offset(body.position.x, body.position.y));
      await tester.pump(_frame);
      expect(presses, 2);

      await tester.tapAt(const Offset(200, 50)); // where it used to be
      await tester.pump(_frame);
      expect(presses, 2);
      expect(engine.world.allConstraints(), isEmpty, reason: 'tapping the widget must not leave a drag behind');
      expect(tester.takeException(), isNull);
    });

    testWidgets('children can be added and removed between builds', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final first = Bodies.rectangle(100, 100, 60, 30);
      final second = Bodies.rectangle(300, 200, 60, 30);
      engine.world.add([first, second]);
      Widget build(List<BodyWidget> children) {
        return _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, children: children),
          ),
        );
      }

      BodyWidget widgetFor(Body body, String name) {
        return BodyWidget(body: body, child: SizedBox(key: Key(name), width: 60, height: 30));
      }

      await tester.pumpWidget(build([widgetFor(first, 'first')]));
      await _frames(tester, 2);
      expect(tester.getCenter(find.byKey(const Key('first'))), const Offset(100, 100));

      await tester.pumpWidget(build([widgetFor(second, 'second'), widgetFor(first, 'first')]));
      await _frames(tester, 2);
      expect(tester.getCenter(find.byKey(const Key('first'))), const Offset(100, 100));
      expect(tester.getCenter(find.byKey(const Key('second'))), const Offset(300, 200));

      await tester.pumpWidget(build([widgetFor(second, 'second')]));
      await _frames(tester, 2);
      expect(find.byKey(const Key('first')), findsNothing);
      expect(tester.getCenter(find.byKey(const Key('second'))), const Offset(300, 200));

      await tester.pumpWidget(build(const []));
      await _frames(tester, 2);
      expect(find.byKey(const Key('second')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('several children each follow their own body', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final left = Bodies.rectangle(100, 100, 60, 30);
      final right = Bodies.circle(300, 200, 25);
      engine.world.add([left, right]);

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              renderBodies: false,
              children: [
                BodyWidget(body: left, child: const SizedBox(key: Key('left'), width: 60, height: 30)),
                BodyWidget(body: right, child: const SizedBox(key: Key('right'), width: 50, height: 50)),
              ],
            ),
          ),
        ),
      );

      expect(tester.getCenter(find.byKey(const Key('left'))), const Offset(100, 100));
      expect(tester.getCenter(find.byKey(const Key('right'))), const Offset(300, 200));
    });
  });

  group('PhysicsView painting', () {
    /// Reads the rendered pixels of the view's own repaint boundary.
    Future<({ByteData bytes, int width})> capture(WidgetTester tester) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(PhysicsView), matching: find.byType(RepaintBoundary)).first,
      );
      final result = await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final int width = image.width;
        image.dispose();
        return (bytes: bytes!, width: width);
      });
      return result!;
    }

    List<int> pixel(({ByteData bytes, int width}) image, int x, int y) {
      final int offset = (y * image.width + x) * 4;
      return [for (int i = 0; i < 4; i++) image.bytes.getUint8(offset + i)];
    }

    testWidgets('draws each body where the transform puts it and repaints as the body moves', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final ball = Bodies.circle(
        200,
        100,
        40,
        BodyOptions(
          frictionAir: 0,
          velocity: Vector(0, 5),
          render: BodyRenderOptions(fillStyle: const Color(0xFFFF0000), lineWidth: 0),
        ),
      );
      engine.world.add(ball);

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 400,
            child: PhysicsView(engine: engine, worldWidth: 800, worldHeight: 600, background: const Color(0xFF0000FF)),
          ),
        ),
      );

      // World (200, 100) is at pixel (100, 100): scale 0.5 plus 50 px of letterbox.
      var image = await capture(tester);
      expect(pixel(image, 100, 100), [255, 0, 0, 255], reason: 'the ball');
      expect(pixel(image, 300, 300), [0, 0, 255, 255], reason: 'the background inside the world');
      expect(pixel(image, 200, 20)[3], 0, reason: 'the letterbox band is left unpainted');

      await _frames(tester, 41); // 40 steps of 5 units: the ball is now at world y = 300, pixel y = 200
      expect(ball.position.y, closeTo(300, 1e-6));
      image = await capture(tester);
      expect(pixel(image, 100, 200), [255, 0, 0, 255], reason: 'the ball has moved down');
      expect(pixel(image, 100, 100), [0, 0, 255, 255], reason: 'and is no longer drawn at its old place');
    });

    testWidgets('with highlightColor the body being dragged is filled with it', (tester) async {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(
        100,
        100,
        60,
        60,
        BodyOptions(render: BodyRenderOptions(fillStyle: const Color(0xFFFF0000), lineWidth: 0)),
      );
      engine.world.add(box);
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(
              engine: engine,
              worldWidth: 400,
              worldHeight: 300,
              highlightColor: const Color(0xFF00FF00),
              constraintColor: const Color(0x00000000),
            ),
          ),
        ),
      );
      await _frames(tester, 2);
      expect(pixel(await capture(tester), 85, 85), [255, 0, 0, 255]);

      final gesture = await tester.startGesture(const Offset(100, 100));
      await _frames(tester, 2);
      expect(pixel(await capture(tester), 85, 85), [0, 255, 0, 255]);

      await gesture.up();
      await _frames(tester, 2);
      expect(pixel(await capture(tester), 85, 85), [255, 0, 0, 255]);
    });

    testWidgets('painterBuilder replaces the built-in painter and is repainted every frame', (tester) async {
      final engine = Engine.create();
      final painter = _CountingPainterFactory();

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 300, painterBuilder: painter.build),
          ),
        ),
      );
      final int afterBuild = painter.paints;
      await _frames(tester, 10);

      expect(painter.engines.toSet(), {engine});
      expect(painter.paints - afterBuild, greaterThanOrEqualTo(9), reason: 'one repaint per simulated frame');
      expect(tester.takeException(), isNull);
    });
  });
}

class _CountingPainterFactory {
  int paints = 0;
  final List<Engine> engines = [];

  CustomPainter build(Engine engine, Listenable repaint) {
    engines.add(engine);
    return _CountingPainter(this, repaint);
  }
}

class _CountingPainter extends CustomPainter {
  _CountingPainter(this.owner, Listenable repaint) : super(repaint: repaint);

  final _CountingPainterFactory owner;

  @override
  void paint(Canvas canvas, Size size) => owner.paints++;

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
