import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

int _builds = 0;

class _Counted extends StatelessWidget {
  const _Counted();

  @override
  Widget build(BuildContext context) {
    _builds++;
    return const SizedBox(width: 40, height: 40);
  }
}

/// A 400 x 300 view in the top left corner, showing 400 x 300 of the world at a zoom of 1: one unit per pixel.
Widget _view(
  Engine engine,
  PhysicsCamera? camera, {
  void Function(Vector position)? onTapWorld,
  void Function(Body body, Vector position)? onTapBody,
  void Function(PointerEvent event, Vector position)? onPointerEvent,
  List<BodyWidget> children = const <BodyWidget>[],
  Widget? child,
}) {
  return Directionality(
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
          camera: camera,
          onTapWorld: onTapWorld,
          onTapBody: onTapBody,
          onPointerEvent: onPointerEvent,
          children: children,
          child: child,
        ),
      ),
    ),
  );
}

Engine _weightless() => Engine.create()..gravity.y = 0;

void main() {
  group('PhysicsCamera', () {
    testWidgets('starts on the rectangle of its view, and moves and zooms about the centre', (tester) async {
      final engine = _weightless();
      final camera = PhysicsCamera();
      addTearDown(camera.dispose);
      await tester.pumpWidget(_view(engine, camera));

      expect(camera.position, isNull);
      expect(camera.visibleWorld, const Rect.fromLTWH(0, 0, 400, 300));

      camera.lookAt(Vector(1000, 500));
      expect(camera.visibleWorld, const Rect.fromLTWH(800, 350, 400, 300));
      expect(camera.position!.x, 1000);

      camera.zoom = 2;
      expect(camera.visibleWorld, const Rect.fromLTWH(900, 425, 200, 150));
      camera.zoom = 0.5;
      expect(camera.visibleWorld, const Rect.fromLTWH(600, 200, 800, 600));
      camera.zoom = 0; // ignored
      expect(camera.zoom, 0.5);

      camera.position = null;
      camera.zoom = 1;
      expect(camera.visibleWorld, const Rect.fromLTWH(0, 0, 400, 300));
    });

    testWidgets('screenToWorld and worldToScreen are each other\'s inverse, while panned and zoomed', (tester) async {
      final engine = _weightless();
      final camera = PhysicsCamera(position: Vector(1000, 500), zoom: 2);
      addTearDown(camera.dispose);
      await tester.pumpWidget(_view(engine, camera));

      // The middle of the view is the camera's position; a pixel is half a unit.
      expect(camera.screenToWorld(const Offset(200, 150)).x, closeTo(1000, 1e-9));
      expect(camera.screenToWorld(const Offset(200, 150)).y, closeTo(500, 1e-9));
      expect(camera.screenToWorld(Offset.zero).x, closeTo(900, 1e-9));
      expect(camera.screenToWorld(const Offset(400, 300)).y, closeTo(575, 1e-9));
      final Offset there = camera.worldToScreen(Vector(950, 440));
      expect(there.dx, closeTo(100, 1e-9));
      expect(there.dy, closeTo(30, 1e-9));
      final Vector back = camera.screenToWorld(there);
      expect(back.x, closeTo(950, 1e-9));
      expect(back.y, closeTo(440, 1e-9));
      expect(camera.transform.scaleX, closeTo(2, 1e-12));
    });

    testWidgets('following a moving body keeps it inside the dead zone', (tester) async {
      final engine = _weightless();
      final Body runner = Bodies.rectangle(200, 150, 20, 20, BodyOptions(frictionAir: 0));
      runner.setVelocity(Vector(7, -3));
      engine.world.add(runner);
      final camera = PhysicsCamera()..follow(runner, deadZone: const Size(120, 80));
      addTearDown(camera.dispose);

      await tester.pumpWidget(_view(engine, camera));
      await tester.pump(_frame);
      for (int i = 0; i < 200; i++) {
        await tester.pump(_frame);
        final Vector centre = camera.position ?? Vector(200, 150);
        expect((runner.position.x - centre.x).abs(), lessThanOrEqualTo(60 + 1e-9), reason: 'step $i');
        expect((runner.position.y - centre.y).abs(), lessThanOrEqualTo(40 + 1e-9), reason: 'step $i');
      }

      expect(runner.position.x, closeTo(200 + 7 * 200, 1e-6), reason: 'it has run far out of the first view');
      // It leads the camera by the half width of the dead zone, and is still on screen.
      expect(runner.position.x - camera.position!.x, closeTo(60, 1e-9));
      expect(camera.visibleWorld.contains(Offset(runner.position.x, runner.position.y)), isTrue);
    });

    testWidgets('inside the dead zone the camera does not move at all', (tester) async {
      final engine = _weightless();
      final Body body = Bodies.rectangle(200, 150, 20, 20, BodyOptions(frictionAir: 0));
      body.setVelocity(Vector(0.2, 0));
      engine.world.add(body);
      final camera = PhysicsCamera()..follow(body, deadZone: const Size(120, 80));
      addTearDown(camera.dispose);
      int notified = 0;
      camera.addListener(() => notified++);

      await tester.pumpWidget(_view(engine, camera));
      await _frames(tester, 100);

      expect(body.position.x, greaterThan(215));
      expect(camera.visibleWorld, const Rect.fromLTWH(0, 0, 400, 300));
      expect(notified, lessThanOrEqualTo(1), reason: 'at most the once on which it took up its position');
    });

    testWidgets('smoothing: the camera eases after the body and arrives', (tester) async {
      final engine = _weightless();
      final Body body = Bodies.rectangle(900, 600, 20, 20);
      engine.world.add(body);
      final camera = PhysicsCamera()..follow(body, smoothing: 0.9);
      addTearDown(camera.dispose);

      await tester.pumpWidget(_view(engine, camera));
      await tester.pump(_frame);
      final List<double> distances = <double>[];
      for (int i = 0; i < 120; i++) {
        await tester.pump(_frame);
        distances.add(Vector.distance(camera.position!, body.position));
      }

      // A tenth of what is left at every step: 0.9^n of the 860 it started with.
      expect(distances.first, closeTo(math.sqrt(700 * 700 + 450 * 450) * 0.9, 1e-6));
      for (int i = 1; i < distances.length; i++) {
        expect(distances[i], lessThan(distances[i - 1]));
      }
      expect(distances[9], closeTo(distances.first * math.pow(0.9, 9), 1e-6));
      expect(distances.last, lessThan(0.01));

      // Without smoothing it is there at once.
      final snap = PhysicsCamera()..follow(body);
      addTearDown(snap.dispose);
      await tester.pumpWidget(_view(engine, snap));
      await _frames(tester, 2);
      expect(Vector.distance(snap.position!, body.position), lessThan(1e-9));
    });

    testWidgets('lookAhead aims ahead of the body along its velocity', (tester) async {
      final engine = _weightless();
      final Body body = Bodies.rectangle(200, 150, 20, 20, BodyOptions(frictionAir: 0));
      body.setVelocity(Vector(4, 0));
      engine.world.add(body);
      final camera = PhysicsCamera()..follow(body, lookAhead: 10);
      addTearDown(camera.dispose);

      await tester.pumpWidget(_view(engine, camera));
      await _frames(tester, 20);

      expect(camera.position!.x - body.position.x, closeTo(40, 1e-6));
      expect(camera.position!.y, closeTo(150, 1e-6));
    });

    testWidgets('bounds: the view never shows beyond them, when following, when moved, and when zoomed', (
      tester,
    ) async {
      final engine = _weightless();
      final Body body = Bodies.rectangle(200, 150, 20, 20, BodyOptions(frictionAir: 0));
      body.setVelocity(Vector(-9, 6));
      engine.world.add(body);
      final Bounds level = Bounds.fromLTRB(0, 0, 1000, 500);
      final camera = PhysicsCamera()..follow(body, bounds: level);
      addTearDown(camera.dispose);

      await tester.pumpWidget(_view(engine, camera));
      await _frames(tester, 120);
      // The body has left the level to the lower left; the camera stops at the corner.
      expect(body.position.x, lessThan(-500));
      expect(camera.visibleWorld.left, closeTo(0, 1e-9));
      expect(camera.visibleWorld.bottom, closeTo(500, 1e-9));

      camera.stopFollowing();
      camera.lookAt(Vector(5000, -5000));
      expect(camera.visibleWorld.right, closeTo(1000, 1e-9));
      expect(camera.visibleWorld.top, closeTo(0, 1e-9));

      camera.zoom = 2; // 200 x 150 on show: room to go further right
      camera.lookAt(Vector(5000, 250));
      expect(camera.visibleWorld, const Rect.fromLTWH(800, 175, 200, 150));

      // Zoomed out until the view is taller than the level: the level is centred in it, top to bottom.
      camera.zoom = 0.5;
      expect(camera.visibleWorld.width, 800);
      expect(camera.visibleWorld.center.dy, closeTo(250, 1e-9));
      expect(camera.visibleWorld.right, closeTo(1000, 1e-9));

      camera.bounds = null;
      camera.lookAt(Vector(5000, -5000));
      expect(camera.position!.x, 5000);
    });

    testWidgets('taps land on the world point under the finger, mid-pan and at a zoom of 2', (tester) async {
      final engine = _weightless();
      final Body box = Bodies.rectangle(1040, 520, 40, 40);
      engine.world.add(box);
      final camera = PhysicsCamera(position: Vector(1000, 500));
      addTearDown(camera.dispose);
      Vector? world;
      Body? tapped;
      final List<Vector> pointer = <Vector>[];

      await tester.pumpWidget(
        _view(
          engine,
          camera,
          onTapWorld: (position) => world = position,
          onTapBody: (body, position) => tapped = body,
          onPointerEvent: (event, position) => pointer.add(position),
        ),
      );
      await tester.pump(_frame);

      // Panned: the view shows x 800..1200, y 350..650. The box is drawn at (240, 170).
      await tester.tapAt(const Offset(240, 170));
      expect(tapped, same(box));
      expect(pointer.last.x, closeTo(1040, 1e-9));
      expect(pointer.last.y, closeTo(520, 1e-9));
      tapped = null;
      await tester.tapAt(const Offset(100, 50));
      expect(tapped, isNull);
      expect(world!.x, closeTo(900, 1e-9));
      expect(world!.y, closeTo(400, 1e-9));

      // Zoomed in on the same spot: x 900..1100, y 425..575, two pixels to the unit. The box is at (280, 190).
      camera.zoom = 2;
      await tester.pump(_frame);
      await tester.tapAt(const Offset(280, 190));
      expect(tapped, same(box));
      tapped = null;
      await tester.tapAt(const Offset(100, 50));
      expect(tapped, isNull);
      expect(world!.x, closeTo(950, 1e-9));
      expect(world!.y, closeTo(450, 1e-9));

      // While the camera is being moved, frame by frame.
      for (int i = 1; i <= 5; i++) {
        camera.lookAt(Vector(1000 + 10.0 * i, 500));
        await tester.pump(_frame);
        await tester.tapAt(const Offset(200, 50)); // above the box
        expect(world!.x, closeTo(1000 + 10.0 * i, 1e-9), reason: 'the middle of the view is where the camera looks');
        expect(world!.y, closeTo(450, 1e-9));
      }
    });

    testWidgets('a drag takes the body to the finger, mid-pan and at a zoom of 2', (tester) async {
      final engine = _weightless();
      final Body box = Bodies.rectangle(1000, 500, 40, 40);
      engine.world.add(box);
      final camera = PhysicsCamera(position: Vector(1000, 500), zoom: 2);
      addTearDown(camera.dispose);

      await tester.pumpWidget(_view(engine, camera));
      await tester.pump(_frame);

      // The box is in the middle of the view. Drag it 100 pixels right: 50 units.
      final gesture = await tester.startGesture(const Offset(200, 150));
      await tester.pump(_frame);
      await gesture.moveTo(const Offset(300, 150));
      await _frames(tester, 90);
      expect(box.position.x, closeTo(1050, 0.5));
      expect(box.position.y, closeTo(500, 0.5));

      // The camera moves on under the finger, which stays put: at its next move the finger is over another
      // part of the world, and the body goes there.
      camera.lookAt(Vector(1100, 520));
      await tester.pump(_frame);
      await gesture.moveTo(const Offset(301, 150));
      await _frames(tester, 90);
      final Vector under = camera.screenToWorld(const Offset(301, 150));
      expect(under.x, closeTo(1150.5, 1e-9));
      expect(box.position.x, closeTo(under.x, 0.5));
      expect(box.position.y, closeTo(under.y, 0.5));

      await gesture.up();
      await tester.pump(_frame);
      expect(engine.world.allConstraints(), isEmpty);
    });

    testWidgets('widgets on bodies follow the camera, and nothing is rebuilt as it moves', (tester) async {
      final engine = _weightless();
      final Body runner = Bodies.rectangle(200, 150, 40, 40, BodyOptions(frictionAir: 0));
      runner.setVelocity(Vector(5, 0));
      engine.world.add(runner);
      final camera = PhysicsCamera()..follow(runner, smoothing: 0.5);
      addTearDown(camera.dispose);
      _builds = 0;

      await tester.pumpWidget(
        _view(engine, camera, children: [BodyWidget(body: runner, child: const _Counted())], child: const _Counted()),
      );
      expect(_builds, 2);
      await _frames(tester, 120);

      expect(_builds, 2, reason: 'the camera moved for two seconds without a rebuild');
      expect(camera.position!.x, greaterThan(700));
      // The widget is drawn where the camera shows its body.
      final Offset drawn = tester.getCenter(find.byType(_Counted).first);
      final Offset expected = camera.worldToScreen(runner.position);
      expect(drawn.dx, closeTo(expected.dx, 1e-6));
      expect(drawn.dy, closeTo(expected.dy, 1e-6));
      expect(drawn.dx, inInclusiveRange(200, 215), reason: 'near the middle of the view, a little ahead of the camera');
    });

    testWidgets('shake moves the picture for a moment and then lets it settle where it was', (tester) async {
      final engine = _weightless();
      final camera = PhysicsCamera(random: math.Random(1));
      addTearDown(camera.dispose);
      await tester.pumpWidget(_view(engine, camera));
      await tester.pump(_frame);

      camera.shake(12);
      double largest = 0;
      for (int i = 0; i < 20; i++) {
        await tester.pump(_frame);
        final Rect shown = camera.visibleWorld;
        expect(shown.left.abs(), lessThanOrEqualTo(12));
        expect(shown.top.abs(), lessThanOrEqualTo(12));
        expect(shown.size, const Size(400, 300));
        largest = math.max(largest, math.max(shown.left.abs(), shown.top.abs()));
      }
      expect(largest, greaterThan(1), reason: 'it did shake');
      expect(camera.position, isNull, reason: 'a shake does not move the camera itself');

      await _frames(tester, 60);
      expect(camera.visibleWorld, const Rect.fromLTWH(0, 0, 400, 300));
    });

    testWidgets('a view can be given a camera, another one, and none, without being rebuilt from scratch', (
      tester,
    ) async {
      final engine = _weightless();
      final Body box = Bodies.rectangle(200, 150, 40, 40);
      engine.world.add(box);
      final one = PhysicsCamera(position: Vector(1000, 500)), two = PhysicsCamera(zoom: 2);
      addTearDown(one.dispose);
      addTearDown(two.dispose);
      Vector? world;

      await tester.pumpWidget(_view(engine, null, onTapWorld: (position) => world = position));
      await tester.tapAt(const Offset(10, 10));
      expect(world!.x, closeTo(10, 1e-9));

      await tester.pumpWidget(_view(engine, one, onTapWorld: (position) => world = position));
      await tester.tapAt(const Offset(10, 10));
      expect(world!.x, closeTo(810, 1e-9));

      await tester.pumpWidget(_view(engine, two, onTapWorld: (position) => world = position));
      await tester.tapAt(const Offset(10, 10));
      expect(world!.x, closeTo(105, 1e-9));
      expect(one.visibleWorld.width, 0, reason: 'the first camera has no view any more');

      await tester.pumpWidget(_view(engine, null, onTapWorld: (position) => world = position));
      await tester.tapAt(const Offset(10, 10));
      expect(world!.x, closeTo(10, 1e-9));
      expect(tester.takeException(), isNull);
    });

    test('without a view, update() advances the following and the shake by a step', () {
      final Body body = Bodies.rectangle(500, 400, 20, 20);
      final camera = PhysicsCamera(position: Vector(0, 0))..follow(body, smoothing: 0.5);
      int notified = 0;
      camera.addListener(() => notified++);

      camera.update();
      expect(camera.position!.x, closeTo(250, 1e-9));
      expect(camera.position!.y, closeTo(200, 1e-9));
      camera.update();
      expect(camera.position!.x, closeTo(375, 1e-9));
      expect(notified, 2);
      expect(camera.target, same(body));

      camera.stopFollowing();
      camera.update();
      expect(camera.position!.x, closeTo(375, 1e-9));
      expect(notified, 2);
      camera.dispose();
    });
  });
}
