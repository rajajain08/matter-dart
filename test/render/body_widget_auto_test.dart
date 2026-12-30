import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(milliseconds: 16);

Future<void> _frames(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

/// A 400 x 300 view in the top left corner, one world unit to the pixel.
Widget _view(Engine engine, List<BodyWidget> children, {bool running = true, double worldWidth = 400}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: PhysicsView(
          engine: engine,
          worldWidth: worldWidth,
          worldHeight: worldWidth * 0.75,
          running: running,
          renderBodies: false,
          children: children,
        ),
      ),
    ),
  );
}

void main() {
  group('BodyWidget.auto', () {
    testWidgets('each widget gets a body of its own size, at its position, in the world', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      final Map<String, Body> made = <String, Body>{};
      final Map<String, int> calls = <String, int>{};
      BodyWidget auto(String name, Vector position, Size size, [BodyWidgetShape shape = BodyWidgetShape.rectangle]) {
        return BodyWidget.auto(
          key: ValueKey(name),
          position: position,
          shape: shape,
          options: BodyOptions(label: name, restitution: 0.4),
          onBodyCreated: (body) {
            made[name] = body;
            calls[name] = (calls[name] ?? 0) + 1;
          },
          child: SizedBox(width: size.width, height: size.height),
        );
      }

      await tester.pumpWidget(
        _view(engine, [
          auto('wide', Vector(100, 60), const Size(120, 30)),
          auto('tall', Vector(300, 100), const Size(24, 90)),
          auto('round', Vector(100, 200), const Size(50, 50), BodyWidgetShape.circle),
          auto('pill', Vector(300, 230), const Size(100, 36), BodyWidgetShape.stadium),
        ]),
      );
      await tester.pump(_frame);

      expect(made.keys, unorderedEquals(['wide', 'tall', 'round', 'pill']));
      expect(engine.world.allBodies(), unorderedEquals(made.values));
      for (final MapEntry<String, Size> expected
          in const {
            'wide': Size(120, 30),
            'tall': Size(24, 90),
            'round': Size(50, 50),
            'pill': Size(100, 36),
          }.entries) {
        final Body body = made[expected.key]!;
        expect(body.bounds.width, closeTo(expected.value.width, 1e-6), reason: expected.key);
        expect(body.bounds.height, closeTo(expected.value.height, 1e-6), reason: expected.key);
        expect(body.label, expected.key);
        expect(body.restitution, 0.4);
      }
      expect(made['wide']!.position.x, closeTo(100, 1e-9));
      expect(made['wide']!.position.y, closeTo(60, 1e-9));
      expect(made['round']!.circleRadius, 25);
      expect(made['round']!.isCircle, isTrue);
      expect(made['pill']!.vertices.length, greaterThan(8), reason: 'rounded ends');
      expect(made['pill']!.area, lessThan(100 * 36));
      expect(made['wide']!.vertices, hasLength(4));

      // Each widget is drawn on its body.
      expect(tester.getCenter(find.byKey(const ValueKey('tall'))), const Offset(300, 100));
      expect(tester.getCenter(find.byKey(const ValueKey('round'))), const Offset(100, 200));

      // Many frames and rebuilds later, each still has the one body it was given.
      await _frames(tester, 30);
      expect(calls.values, everyElement(1));
      expect(engine.world.allBodies(), hasLength(4));
    });

    testWidgets('the size of the body is the widget\'s own, whatever scale the view shows the world at', (
      tester,
    ) async {
      final engine = Engine.create()..gravity.y = 0;
      Body? body;

      await tester.pumpWidget(
        _view(
          engine,
          [
            BodyWidget.auto(
              position: Vector(400, 300),
              onBodyCreated: (made) => body = made,
              child: const SizedBox(key: ValueKey('card'), width: 120, height: 40),
            ),
          ],
          worldWidth: 800, // the world is shown at half size
        ),
      );
      await tester.pump(_frame);

      expect(body!.bounds.width, closeTo(120, 1e-6), reason: 'in world units, as for a BodyWidget with a body');
      expect(tester.getCenter(find.byKey(const ValueKey('card'))), const Offset(200, 150));
      expect(tester.getSize(find.byKey(const ValueKey('card'))), const Size(120, 40));
    });

    testWidgets('a widget is not shown before it has its body: never at the origin', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      int taps = 0;

      await tester.pumpWidget(
        _view(engine, [
          BodyWidget.auto(
            position: Vector(200, 150),
            child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(color: Color(0xFFFF0000), child: SizedBox(width: 60, height: 60)),
            ),
          ),
        ]),
      );
      // The first frame is over: the widget has been laid out but not painted anywhere.
      await tester.tapAt(const Offset(10, 10));
      expect(taps, 0, reason: 'nothing of it is at the origin');

      await tester.pump(_frame);
      await tester.tapAt(const Offset(10, 10));
      expect(taps, 0);
      await tester.tapAt(const Offset(200, 150));
      expect(taps, 1, reason: 'it is where its body is');
    });

    testWidgets('the widget moves with its body: it falls and lands', (tester) async {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(200, 290, 400, 20, BodyOptions(isStatic: true))); // top at y = 280
      Body? body;

      await tester.pumpWidget(
        _view(engine, [
          BodyWidget.auto(
            position: Vector(200, 40),
            onBodyCreated: (made) => body = made,
            child: const SizedBox(key: ValueKey('box'), width: 80, height: 40),
          ),
        ]),
      );
      await _frames(tester, 180);

      expect(body!.position.y, closeTo(260, 1));
      final Offset centre = tester.getCenter(find.byKey(const ValueKey('box')));
      expect(centre.dx, closeTo(body!.position.x, 1e-6));
      expect(centre.dy, closeTo(body!.position.y, 1e-6));
    });

    testWidgets('when the widget changes size, its body is resized: the same body, in the same place', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      final List<Body> made = <Body>[];
      Widget build(Size size, [BodyWidgetShape shape = BodyWidgetShape.rectangle]) {
        return _view(engine, [
          BodyWidget.auto(
            key: const ValueKey('it'),
            position: Vector(200, 150),
            shape: shape,
            options: BodyOptions(frictionAir: 0, velocity: Vector(1, 0), angle: 0.5),
            onBodyCreated: made.add,
            child: SizedBox(width: size.width, height: size.height),
          ),
        ]);
      }

      await tester.pumpWidget(build(const Size(60, 20)));
      await _frames(tester, 10);
      final Body body = made.single;
      final double area = body.area;
      expect(area, closeTo(1200, 1e-6));

      await tester.pumpWidget(build(const Size(120, 30)));
      await _frames(tester, 2);

      expect(made, [body], reason: 'no second body');
      expect(engine.world.allBodies(), [body]);
      expect(body.area, closeTo(3600, 1e-6));
      expect(body.angle, closeTo(0.5, 1e-9), reason: 'it lies as it lay');
      expect(body.velocity.x, closeTo(1, 1e-9), reason: 'and moves as it moved');
      // Its sides are 120 and 30 long.
      final List<double> sides = [
        for (int i = 0; i < 4; i++) Vector.distance(body.vertices[i], body.vertices[(i + 1) % 4]),
      ]..sort();
      expect(sides[0], closeTo(30, 1e-6));
      expect(sides[3], closeTo(120, 1e-6));

      // Smaller again.
      await tester.pumpWidget(build(const Size(40, 40)));
      await _frames(tester, 2);
      expect(body.area, closeTo(1600, 1e-6));
      expect(made, [body]);
    });

    testWidgets('a circle stays a circle when its widget changes size', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      Body? body;
      Widget build(double size) {
        return _view(engine, [
          BodyWidget.auto(
            key: const ValueKey('ball'),
            position: Vector(200, 150),
            shape: BodyWidgetShape.circle,
            onBodyCreated: (made) => body = made,
            child: SizedBox(width: size, height: size + 10),
          ),
        ]);
      }

      await tester.pumpWidget(build(40));
      await tester.pump(_frame);
      expect(body!.circleRadius, closeTo(20, 1e-9));

      await tester.pumpWidget(build(70));
      await _frames(tester, 2);
      expect(body!.circleRadius, closeTo(35, 1e-9));
      expect(body!.position.x, closeTo(200, 1e-9));
    });

    testWidgets('when the widget goes away its body is removed from the world', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      final Body own = Bodies.rectangle(50, 50, 20, 20);
      engine.world.add(own);
      final Map<String, Body> made = <String, Body>{};
      BodyWidget auto(String name, double x) {
        return BodyWidget.auto(
          key: ValueKey(name),
          position: Vector(x, 150),
          onBodyCreated: (body) => made[name] = body,
          child: const SizedBox(width: 40, height: 40),
        );
      }

      await tester.pumpWidget(_view(engine, [auto('a', 100), auto('b', 200), auto('c', 300)]));
      await tester.pump(_frame);
      expect(engine.world.allBodies(), unorderedEquals([own, made['a'], made['b'], made['c']]));

      // The middle one is taken out of the list.
      await tester.pumpWidget(_view(engine, [auto('a', 100), auto('c', 300)]));
      await tester.pump(_frame);
      expect(engine.world.allBodies(), unorderedEquals([own, made['a'], made['c']]));
      expect(
        tester.getCenter(find.byKey(const ValueKey('c'))).dx,
        closeTo(300, 1e-6),
        reason: 'the others keep theirs',
      );

      // The view itself goes.
      await tester.pumpWidget(const SizedBox());
      expect(engine.world.allBodies(), [own], reason: 'bodies the app made itself are not touched');
    });

    testWidgets('options are honoured, and the body can be read from the widget once it exists', (tester) async {
      final engine = Engine.create();
      final BodyWidget widget = BodyWidget.auto(
        position: Vector(200, 150),
        options: BodyOptions(isStatic: true, label: 'sign', angle: 0.3),
        child: const SizedBox(width: 100, height: 20),
      );
      expect(() => widget.body, throwsStateError, reason: 'not laid out yet');

      await tester.pumpWidget(_view(engine, [widget]));
      await _frames(tester, 30);

      final Body body = widget.body;
      expect(body.isStatic, isTrue);
      expect(body.label, 'sign');
      expect(body.angle, 0.3);
      expect(body.position.y, 150, reason: 'static: it has not fallen');
    });

    testWidgets('widgets with bodies of their own and widgets that are given one can be mixed', (tester) async {
      final engine = Engine.create()..gravity.y = 0;
      final Body own = Bodies.rectangle(100, 100, 60, 30);
      engine.world.add(own);

      await tester.pumpWidget(
        _view(engine, [
          BodyWidget(body: own, child: const SizedBox(key: ValueKey('own'), width: 60, height: 30)),
          BodyWidget.auto(
            position: Vector(300, 200),
            child: const Padding(key: ValueKey('chip'), padding: EdgeInsets.all(8), child: Text('Dart')),
          ),
        ]),
      );
      await tester.pump(_frame);

      expect(engine.world.allBodies(), hasLength(2));
      final Body chip = engine.world.allBodies().last;
      final Size size = tester.getSize(find.byKey(const ValueKey('chip')));
      expect(chip.bounds.width, closeTo(size.width, 1e-6), reason: 'whatever the text measures');
      expect(chip.bounds.height, closeTo(size.height, 1e-6));
      expect(tester.getCenter(find.byKey(const ValueKey('own'))), const Offset(100, 100));
      expect(tester.getCenter(find.byKey(const ValueKey('chip'))).dx, closeTo(300, 1e-6));
    });
  });
}
