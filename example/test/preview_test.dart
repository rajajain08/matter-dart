import 'package:example/core/demo.dart';
import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/demo_registry.dart';
import 'package:example/main.dart';
import 'package:example/ui/demo_page.dart';
import 'package:example/ui/demo_preview.dart';
import 'package:example/ui/demo_stage.dart';
import 'package:example/ui/home_physics_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Duration _frame = Duration(microseconds: 16667);

Future<void> _run(WidgetTester tester, [int frames = 10]) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(_frame);
  }
}

/// A scene with nothing but a falling ball, for exercising the preview machinery.
Demo _ballDemo(String slug, {double previewSeconds = 8, bool livePreview = true}) {
  return Demo(
    slug: slug,
    name: slug,
    description: 'A falling ball',
    category: DemoCategory.basics,
    icon: Icons.circle,
    accent: const Color(0xFF60A5FA),
    sourceFile: '$slug.dart',
    previewSeconds: previewSeconds,
    livePreview: livePreview,
    build: (world, rng) => world.add(Bodies.circle(WorldDimensions.centerX, 100, 20, BodyOptions(label: 'ball'))),
  );
}

/// The stage (and through it the engine) of every preview, in tree order.
List<DemoStage> _stages(WidgetTester tester) {
  return tester
      .widgetList<DemoStage>(find.descendant(of: find.byType(DemoPreview), matching: find.byType(DemoStage)))
      .toList();
}

/// A column of [count] previews, each 300 x 210, inside a 400 x 600 scrollable area.
Future<void> _pumpPreviews(WidgetTester tester, List<Demo> demos, {required int maxActive, bool reduceMotion = false}) {
  tester.view.physicalSize = const Size(400, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(400, 600), disableAnimations: reduceMotion),
        child: LivePreviewArea(
          maxActive: maxActive,
          child: ListView(children: [for (final demo in demos) SizedBox(height: 210, child: DemoPreview(demo: demo))]),
        ),
      ),
    ),
  );
}

void main() {
  group('DemoPreview', () {
    testWidgets('runs the real scene in the wide layout, without interaction', (tester) async {
      final Demo demo = demoBySlug('pyramid')!;
      await tester.pumpWidget(
        MaterialApp(home: Center(child: SizedBox(width: 300, height: 210, child: DemoPreview(demo: demo)))),
      );
      await _run(tester, 30);

      final DemoStage stage = _stages(tester).single;
      expect(stage.session.demo, same(demo));
      expect(stage.session.layout, WorldLayout.web);
      expect(stage.session.isPreview, isTrue);
      expect(stage.interactive, isFalse);
      expect(stage.running, isTrue, reason: 'a preview outside a LivePreviewArea always plays');
      expect(stage.session.engine.timing.timestamp, greaterThan(300));

      // Tapping it does not reach the scene.
      final int bodies = stage.session.world.allBodies().length;
      await tester.tap(find.byType(DemoPreview), warnIfMissed: false);
      await _run(tester, 2);
      expect(stage.session.world.allBodies().length, bodies);
    });

    testWidgets('restarts the scene when its loop is over', (tester) async {
      final demo = _ballDemo('loop', previewSeconds: 0.5);
      await tester.pumpWidget(MaterialApp(home: DemoPreview(demo: demo)));
      await _run(tester, 20);
      final first = _stages(tester).single.session;
      expect(first.elapsed, inExclusiveRange(0.2, 0.5));

      await _run(tester, 20);
      final second = _stages(tester).single.session;
      expect(second, isNot(same(first)), reason: 'half a second has passed: the preview starts over');
      expect(second.elapsed, lessThan(0.3));
      expect(second.body('ball')!.position.y, lessThan(first.body('ball')!.position.y));
    });

    testWidgets('a demo with livePreview off shows its first frame only', (tester) async {
      await tester.pumpWidget(MaterialApp(home: DemoPreview(demo: _ballDemo('still', livePreview: false))));
      await _run(tester, 30);

      final stage = _stages(tester).single;
      expect(stage.running, isFalse);
      expect(stage.session.engine.timing.timestamp, 0);
      expect(stage.session.body('ball')!.position.y, 100);
    });
  });

  group('LivePreviewArea', () {
    testWidgets('lets at most maxActive previews simulate, and only visible ones', (tester) async {
      final demos = [for (int i = 0; i < 8; i++) _ballDemo('p$i')];
      await _pumpPreviews(tester, demos, maxActive: 2);
      await _run(tester, 10);

      // 600 px of viewport show the first three previews (210 px each); two may run.
      List<String> running() => [
        for (final stage in _stages(tester))
          if (stage.running) stage.session.demo.slug,
      ];
      expect(running(), ['p0', 'p1']);

      // Scroll three previews further: the ones now on screen take over.
      await tester.drag(find.byType(ListView), const Offset(0, -630));
      await _run(tester, 10);
      expect(running(), hasLength(2));
      expect(running().toSet().intersection({'p0', 'p1', 'p2'}), isEmpty, reason: 'those have left the screen');
      for (final slug in running()) {
        final rect = tester.getRect(find.byWidgetPredicate((w) => w is DemoPreview && w.demo.slug == slug));
        expect(rect.overlaps(const Rect.fromLTWH(0, 0, 400, 600)), isTrue);
      }
    });

    testWidgets('previews that are not running stay frozen on their frame', (tester) async {
      final demos = [for (int i = 0; i < 3; i++) _ballDemo('p$i')];
      await _pumpPreviews(tester, demos, maxActive: 1);
      await _run(tester, 30);

      final stages = _stages(tester);
      expect(stages[0].session.engine.timing.timestamp, greaterThan(300));
      expect(stages[1].session.engine.timing.timestamp, 0);
      expect(stages[2].session.engine.timing.timestamp, 0);
    });

    testWidgets('passes the slot on when a preview has played its loop', (tester) async {
      final demos = [for (int i = 0; i < 2; i++) _ballDemo('p$i', previewSeconds: 0.5)];
      await _pumpPreviews(tester, demos, maxActive: 1);
      await _run(tester, 10);
      String running() => _stages(tester).singleWhere((stage) => stage.running).session.demo.slug;
      expect(running(), 'p0');

      await _run(tester, 30); // p0 finishes its half second
      expect(running(), 'p1');

      await _run(tester, 34); // and so does p1
      expect(running(), 'p0');
    });

    testWidgets('shows still frames when the platform asks for reduced motion', (tester) async {
      final demos = [for (int i = 0; i < 2; i++) _ballDemo('p$i')];
      await _pumpPreviews(tester, demos, maxActive: 2, reduceMotion: true);
      await _run(tester, 20);

      expect(_stages(tester).where((stage) => stage.running), isEmpty);
      expect(_stages(tester).every((stage) => stage.session.engine.timing.timestamp == 0), isTrue);
    });

    testWidgets('gives up slots when frames get slow', (tester) async {
      final demos = [for (int i = 0; i < 3; i++) _ballDemo('p$i', previewSeconds: 60)];
      await _pumpPreviews(tester, demos, maxActive: 3);
      await _run(tester, 10);
      int running() => _stages(tester).where((stage) => stage.running).length;
      expect(running(), 3);

      // Three seconds at 20 frames per second.
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(running(), 1, reason: 'a struggling device ends up with a single live preview');
    });
  });

  group('home page in the app', () {
    testWidgets('previews and the background stop simulating while a demo covers the home page', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MatterDartDemoApp());
      await _run(tester, 30);

      final previewEngines = [for (final stage in _stages(tester)) stage.session.engine];
      final Engine background =
          tester
              .widget<PhysicsView>(
                find.descendant(of: find.byType(HomePhysicsBackground), matching: find.byType(PhysicsView)),
              )
              .engine;
      expect(previewEngines.where((engine) => engine.timing.timestamp > 0), isNotEmpty);
      expect(background.timing.timestamp, greaterThan(0));

      Navigator.of(tester.element(find.byType(DemoPreview).first)).pushNamed('/demo/chain');
      await _run(tester, 60); // the page transition
      expect(find.byType(DemoPage), findsOneWidget);

      final frozen = [for (final engine in previewEngines) engine.timing.timestamp];
      final double backgroundAt = background.timing.timestamp;
      await _run(tester, 60);
      expect([for (final engine in previewEngines) engine.timing.timestamp], frozen);
      expect(background.timing.timestamp, backgroundAt);

      // Back on the home page they pick up again.
      await tester.binding.handlePopRoute();
      await _run(tester, 90);
      expect(background.timing.timestamp, greaterThan(backgroundAt));
    });
  });

  group('HomePhysicsBackground', () {
    testWidgets('keeps raining shapes without ever exceeding its cap', (tester) async {
      final controller = HomePhysicsController();
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(width: 400, height: 600, child: HomePhysicsBackground(controller: controller, maxBodies: 10)),
        ),
      );
      Engine engine() => tester.widget<PhysicsView>(find.byType(PhysicsView)).engine;
      int shapes() => engine().world.allBodies().where((body) => !body.isStatic).length;

      await _run(tester, 5);
      expect(shapes(), inInclusiveRange(8, 10));

      controller.spawnBurst(count: 20);
      await _run(tester, 2);
      expect(shapes(), 10, reason: 'the oldest shapes make room');

      // Twenty seconds later it is still at the cap, and still moving.
      final Engine before = engine();
      await _run(tester, 1200);
      expect(engine(), same(before));
      expect(shapes(), 10);
      expect(engine().world.allBodies().any((body) => !body.isStatic && body.speed > 0.5), isTrue);
      for (final body in engine().world.allBodies()) {
        expect(body.position.x.isFinite && body.position.y.isFinite, isTrue);
      }
    });

    testWidgets('follows a resize without restarting', (tester) async {
      Widget at(Size size) => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(size: size, child: const HomePhysicsBackground()),
        ),
      );
      await tester.pumpWidget(at(const Size(600, 500)));
      await _run(tester, 120);
      final Engine engine = tester.widget<PhysicsView>(find.byType(PhysicsView)).engine;

      await tester.pumpWidget(at(const Size(300, 400)));
      await _run(tester, 120);

      final view = tester.widget<PhysicsView>(find.byType(PhysicsView));
      expect(view.engine, same(engine));
      expect((view.worldWidth, view.worldHeight), (300, 400));
      for (final body in engine.world.allBodies().where((body) => !body.isStatic)) {
        expect(body.position.x, inInclusiveRange(-20, 320), reason: 'shapes are pulled back inside the narrower area');
        expect(body.position.y, lessThan(420));
      }
    });
  });

  group('a scene built for a card', () {
    test('knows it is a preview while it is being built, and only then', () {
      final Demo widgets = demoBySlug('physics-widgets')!;
      expect(WorldDimensions.isPreview, isFalse);

      final card = DemoSession(widgets, layout: WorldLayout.web, isPreview: true);
      final page = DemoSession(widgets, layout: WorldLayout.web);
      addTearDown(card.dispose);
      addTearDown(page.dispose);

      expect(WorldDimensions.isPreview, isFalse, reason: 'restored after the build');
      int movable(DemoSession session) => session.world.bodies.where((body) => !body.isStatic).length;
      expect(movable(card), lessThan(movable(page)), reason: 'the card carries fewer live widgets than the page');
      expect(movable(card), greaterThanOrEqualTo(8), reason: 'but still enough to look like the scene');
    });
  });
}
