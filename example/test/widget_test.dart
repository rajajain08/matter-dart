import 'package:example/core/demo.dart';
import 'package:example/demos/demo_registry.dart';
import 'package:example/main.dart';
import 'package:example/ui/app_routes.dart';
import 'package:example/ui/demo_controls.dart';
import 'package:example/ui/demo_page.dart';
import 'package:example/ui/demo_preview.dart';
import 'package:example/ui/demo_preview_card.dart';
import 'package:example/ui/demo_stage.dart';
import 'package:example/ui/home_page.dart';
import 'package:example/ui/home_sections.dart';
import 'package:example/ui/web_home_page.dart';
import 'package:example/games/suika/suika_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const Size _phone = Size(360, 640);
const Size _desktop = Size(1440, 900);
const Duration _frame = Duration(microseconds: 16667);

/// Runs the app for [frames] frames of 1/60 s. The stage never stops
/// animating, so `pumpAndSettle` cannot be used.
Future<void> _run(WidgetTester tester, [int frames = 10]) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(_frame);
  }
}

Future<void> _pumpApp(WidgetTester tester, {Size size = _phone, String? route}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MatterDartDemoApp(initialRoute: route));
  await _run(tester, 5);
}

Engine _engineOf(WidgetTester tester) => tester.widget<PhysicsView>(_stageView).engine;

/// The `PhysicsView` of the demo page's stage.
final Finder _stageView = find.descendant(of: find.byType(DemoPage), matching: find.byType(PhysicsView));

List<Vector> _positions(Engine engine) => [
  for (final body in engine.world.allBodies())
    if (!body.isStatic) body.position.clone(),
];

double _totalMovement(List<Vector> before, List<Vector> after) {
  double sum = 0;
  for (int i = 0; i < before.length && i < after.length; i++) {
    sum += Vector.distance(before[i], after[i]);
  }
  return sum;
}

String? _titleOf(WidgetTester tester) => tester.widgetList<Title>(find.byType(Title)).last.title;

void main() {
  group('routing', () {
    testWidgets('the app boots to the home page', (tester) async {
      await _pumpApp(tester);

      expect(find.byType(HomePage), findsOneWidget);
      expect(find.text('matter_dart'), findsOneWidget);
      expect(find.text('v2.0.0'), findsOneWidget);
      expect(find.text('flutter pub add matter_dart'), findsOneWidget);
      expect(_titleOf(tester), AppRoutes.homeTitle);
    });

    testWidgets('wide screens get the web landing page', (tester) async {
      await _pumpApp(tester, size: _desktop);

      expect(find.byType(WebDemoHomePage), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);
      expect(find.text('2D rigid-body physics for Flutter'), findsOneWidget);
      expect(find.text('flutter pub add matter_dart'), findsOneWidget);
    });

    for (final demo in demoRegistry) {
      testWidgets('deep link ${demo.route} opens "${demo.name}"', (tester) async {
        await _pumpApp(tester, route: demo.route);

        expect(find.byType(DemoPage), findsOneWidget);
        expect(tester.widget<DemoPage>(find.byType(DemoPage)).demo, same(demo));
        expect(find.descendant(of: find.byType(DemoTopBar), matching: find.text(demo.name)), findsOneWidget);
        expect(_titleOf(tester), '${demo.name} — matter_dart demo');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Back from a deep-linked demo leads to the home page', (tester) async {
      await _pumpApp(tester, route: '/demo/chain');
      expect(find.byType(DemoPage), findsOneWidget);

      await tester.tap(find.byKey(DemoKeys.back));
      await _run(tester, 40);

      expect(find.byType(DemoPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('the system back button (browser Back) pops the demo', (tester) async {
      await _pumpApp(tester, route: '/demo/pyramid');
      expect(find.byType(DemoPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await _run(tester, 40);

      expect(find.byType(DemoPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('an unknown slug falls back to the home page', (tester) async {
      await _pumpApp(tester, route: '/demo/does-not-exist');

      expect(find.byType(DemoPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unknown path falls back to the home page', (tester) async {
      await _pumpApp(tester, route: '/somewhere/else?x=1');

      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('/suika opens the game with the home page underneath', (tester) async {
      await _pumpApp(tester, route: AppRoutes.suika);

      expect(find.byType(SuikaPage), findsOneWidget);
      expect(_titleOf(tester), AppRoutes.suikaTitle);

      await tester.binding.handlePopRoute();
      await _run(tester, 40);
      expect(find.byType(SuikaPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('a URL typed while the app is running navigates to that demo', (tester) async {
      await _pumpApp(tester);

      // What the browser sends when the hash changes to #/demo/plinko.
      await tester.binding.handlePushRoute('/demo/plinko');
      await _run(tester, 40);

      expect(tester.widget<DemoPage>(find.byType(DemoPage)).demo.slug, 'plinko');
    });

    testWidgets('the tab title follows the page, also when going back', (tester) async {
      final titles = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
          titles.add((call.arguments as Map)['label'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await _pumpApp(tester, route: '/demo/chain');
      expect(titles.last, 'Chain — matter_dart demo');

      await tester.binding.handlePopRoute();
      await _run(tester, 40);
      expect(titles.last, AppRoutes.homeTitle, reason: 'the home page title is restored when the demo is popped');

      await tester.binding.handlePushRoute('/suika');
      await _run(tester, 40);
      expect(titles.last, AppRoutes.suikaTitle);
    });

    test('route names resolve to page titles', () {
      expect(AppRoutes.titleFor('/'), AppRoutes.homeTitle);
      expect(AppRoutes.titleFor(null), AppRoutes.homeTitle);
      expect(AppRoutes.titleFor('/demo/chain'), 'Chain — matter_dart demo');
      expect(AppRoutes.titleFor('/demo/chain/'), 'Chain — matter_dart demo');
      expect(AppRoutes.titleFor('/demo/nope'), AppRoutes.homeTitle);
      expect(AppRoutes.titleFor('/suika'), AppRoutes.suikaTitle);
      expect(AppRoutes.onGenerateRoute(const RouteSettings(name: '/demo/nope')).settings.name, '/');
      expect(AppRoutes.onGenerateInitialRoutes('/demo/chain').map((route) => route.settings.name), [
        '/',
        '/demo/chain',
      ]);
      expect(AppRoutes.onGenerateInitialRoutes('/').map((route) => route.settings.name), ['/']);
    });
  });

  group('home page', () {
    testWidgets('groups the demos by category and opens one on tap', (tester) async {
      await _pumpApp(tester);

      final firstCategory = demoCategories.first;
      // The games row comes first; the gallery starts below it.
      await tester.scrollUntilVisible(find.text(firstCategory.label), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(firstCategory.label), findsOneWidget);
      expect(find.byType(CategoryHeader), findsWidgets);

      final Demo first = demosIn(firstCategory).first;
      final card = find.widgetWithText(DemoPreviewCard, first.name);
      await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
      await _run(tester, 5);
      await tester.tap(card);
      await _run(tester, 40);

      expect(tester.widget<DemoPage>(find.byType(DemoPage)).demo, same(first));
    });

    testWidgets('every category with demos gets a heading on the wide page', (tester) async {
      await _pumpApp(tester, size: _desktop);

      final scrollable = find.byType(Scrollable).first;
      for (final category in demoCategories) {
        final heading = find.widgetWithText(CategoryHeader, category.label);
        await tester.scrollUntilVisible(heading, 300, scrollable: scrollable);
        expect(heading, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('only a few previews simulate at once, and only on screen', (tester) async {
      await _pumpApp(tester, size: _desktop);
      await _run(tester, 20);

      Iterable<DemoStage> previews() =>
          tester.widgetList<DemoStage>(find.descendant(of: find.byType(DemoPreview), matching: find.byType(DemoStage)));
      expect(previews(), isNotEmpty);
      expect(previews().every((stage) => !stage.interactive), isTrue);
      final int running = previews().where((stage) => stage.running).length;
      expect(running, inInclusiveRange(1, 5), reason: 'the page budget is five live previews');

      // Scroll to the very end: whatever is running now must be on screen.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
      await _run(tester, 30);
      for (final element in find.byType(DemoPreview).evaluate()) {
        final stage = tester.widget<DemoStage>(
          find.descendant(of: find.byWidget(element.widget), matching: find.byType(DemoStage)),
        );
        if (!stage.running) continue;
        final Rect rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.overlaps(Offset.zero & _desktop), isTrue, reason: 'a preview at $rect is simulating off screen');
      }
      expect(previews().where((stage) => stage.running).length, lessThanOrEqualTo(5));
    });

    testWidgets('search filters the gallery', (tester) async {
      await _pumpApp(tester, size: _desktop);
      final Demo target = demoBySlug('chain')!;

      await tester.scrollUntilVisible(
        find.byKey(WebDemoHomePage.searchKey),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byKey(WebDemoHomePage.searchKey), 'zzzz-no-such-demo');
      await _run(tester, 5);
      expect(find.byType(DemoPreviewCard, skipOffstage: false), findsNothing);
      expect(find.byType(NoDemosFound, skipOffstage: false), findsOneWidget);

      await tester.enterText(find.byKey(WebDemoHomePage.searchKey), target.name);
      await _run(tester, 5);
      expect(find.byType(NoDemosFound, skipOffstage: false), findsNothing);
      expect(find.widgetWithText(DemoPreviewCard, target.name, skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('filterDemos matches name, category and API names', () {
      expect(filterDemos(), demoRegistry);
      expect(filterDemos(query: 'chain').map((demo) => demo.slug), contains('chain'));
      expect(filterDemos(query: 'CHAIN constraint').map((demo) => demo.slug), contains('chain'));
      expect(filterDemos(query: 'zzzz'), isEmpty);
      expect(filterDemos(category: DemoCategory.constraints), demosIn(DemoCategory.constraints));
      final List<Demo> sleepers = filterDemos(query: 'enableSleeping');
      expect(sleepers, isNotEmpty);
      expect(sleepers.every((demo) => demo.uses.any((api) => api.contains('enableSleeping'))), isTrue);
    });

    testWidgets('the copy button puts the install command on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await _pumpApp(tester);
      await tester.tap(find.byKey(InstallLine.copyKey));
      await _run(tester, 5);

      expect(copied, 'flutter pub add matter_dart');
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byIcon(Icons.check_rounded), findsNothing);
    });
  });

  group('demo page', () {
    testWidgets('the simulation runs by itself', (tester) async {
      await _pumpApp(tester, route: '/demo/restitution');
      final engine = _engineOf(tester);

      final before = _positions(engine);
      await _run(tester, 30);

      expect(_totalMovement(before, _positions(engine)), greaterThan(20), reason: 'the balls should be falling');
    });

    testWidgets('pause stops the simulation and resume continues it', (tester) async {
      await _pumpApp(tester, route: '/demo/restitution');
      final engine = _engineOf(tester);
      await _run(tester, 10);

      await tester.tap(find.byKey(DemoKeys.pause));
      await tester.pump();
      final paused = _positions(engine);
      final double pausedAt = engine.timing.timestamp;
      await _run(tester, 30);

      expect(_totalMovement(paused, _positions(engine)), 0, reason: 'nothing may move while paused');
      expect(engine.timing.timestamp, pausedAt);
      expect(find.textContaining('PAUSED', findRichText: true), findsOneWidget);

      await tester.tap(find.byKey(DemoKeys.pause));
      await _run(tester, 30);
      expect(_totalMovement(paused, _positions(engine)), greaterThan(5));
      expect(find.textContaining('PAUSED', findRichText: true), findsNothing);
    });

    testWidgets('step advances exactly one update, and only while paused', (tester) async {
      await _pumpApp(tester, route: '/demo/restitution');
      final engine = _engineOf(tester);

      await tester.tap(find.byKey(DemoKeys.pause));
      await tester.pump();
      final double t0 = engine.timing.timestamp;

      await tester.tap(find.byKey(DemoKeys.step));
      await tester.pump();
      expect(engine.timing.timestamp, closeTo(t0 + 1000 / 60, 1e-9));

      await tester.tap(find.byKey(DemoKeys.step));
      await tester.tap(find.byKey(DemoKeys.step));
      await tester.pump();
      expect(engine.timing.timestamp, closeTo(t0 + 3000 / 60, 1e-9));
    });

    testWidgets('reset rebuilds the scene with its initial bodies', (tester) async {
      await _pumpApp(tester, route: '/demo/pyramid');
      final Engine first = _engineOf(tester);
      final int initialCount = first.world.allBodies().length;
      final Offset stage = tester.getCenter(_stageView);

      // Tapping the stage spawns bodies.
      for (int i = 0; i < 3; i++) {
        await tester.tapAt(stage + Offset(i * 8.0, -60));
        await _run(tester, 3);
      }
      expect(first.world.allBodies().length, initialCount + 3);

      await tester.tap(find.byKey(DemoKeys.reset));
      await _run(tester, 3);

      final Engine second = _engineOf(tester);
      expect(second, isNot(same(first)), reason: 'a reset starts a fresh engine');
      expect(second.world.allBodies().length, initialCount);
      expect(second.timing.timestamp, lessThan(200));

      // And the new scene is running.
      final before = second.timing.timestamp;
      await _run(tester, 10);
      expect(second.timing.timestamp, greaterThan(before));
    });

    testWidgets('slow motion and the speed slider set the engine time scale', (tester) async {
      await _pumpApp(tester, route: '/demo/chain');
      expect(_engineOf(tester).timing.timeScale, 1);

      await tester.tap(find.byKey(DemoKeys.speed));
      await tester.pump();
      expect(_engineOf(tester).timing.timeScale, 0.5);
      expect(find.text('0.5×'), findsOneWidget);

      await tester.tap(find.byKey(DemoKeys.speed));
      await tester.pump();
      expect(_engineOf(tester).timing.timeScale, 0.25);

      // The time scale survives a reset.
      await tester.tap(find.byKey(DemoKeys.reset));
      await _run(tester, 3);
      expect(_engineOf(tester).timing.timeScale, 0.25);

      await tester.tap(find.byKey(DemoKeys.speed));
      await tester.pump();
      expect(_engineOf(tester).timing.timeScale, 1);
    });

    testWidgets('the gravity controls change the engine gravity', (tester) async {
      await _pumpApp(tester, route: '/demo/ball-pit');
      final gravity = _engineOf(tester).gravity;
      expect((gravity.x, gravity.y), (0, 1));

      await tester.tap(find.byKey(DemoKeys.gravity));
      await tester.pump();
      expect((gravity.x, gravity.y), (0, 0));

      await tester.tap(find.byKey(DemoKeys.gravity));
      await tester.pump();
      expect((gravity.x, gravity.y), (0, 1));

      await tester.tap(find.byKey(DemoKeys.panelToggle));
      await _run(tester, 20);
      await tester.tap(find.byKey(DemoKeys.gravityPad(GravityChoice.up)));
      await tester.pump();
      expect((gravity.x, gravity.y), (0, -1));
      await tester.tap(find.byKey(DemoKeys.gravityPad(GravityChoice.left)));
      await tester.pump();
      expect((gravity.x, gravity.y), (-1, 0));

      // Balls now fall to the left.
      final engine = _engineOf(tester);
      await _run(tester, 120);
      final double meanX = _positions(engine).map((p) => p.x).reduce((a, b) => a + b) / _positions(engine).length;
      expect(meanX, lessThan(160), reason: 'with gravity to the left the balls pile up on the left wall');

      // A reset restores the scene's own gravity.
      await tester.tap(find.byKey(DemoKeys.reset));
      await _run(tester, 3);
      expect((_engineOf(tester).gravity.x, _engineOf(tester).gravity.y), (0, 1));
    });

    testWidgets('the controls follow a scene that changes speed and gravity itself', (tester) async {
      // A scene that starts in slow motion with gravity to the right, flips gravity upwards when it
      // is tapped, and returns to normal speed after half a simulated second.
      final demo = Demo(
        slug: 'self-driven',
        name: 'Self driven',
        description: 'Changes the engine by itself',
        category: DemoCategory.forces,
        icon: Icons.auto_awesome,
        accent: const Color(0xFF60A5FA),
        sourceFile: 'self_driven.dart',
        build: (world, rng) => world.add(Bodies.circle(200, 200, 20)),
        onSetup: (ctx) {
          ctx.engine.timing.timeScale = 0.5;
          ctx.engine.gravity
            ..x = 1
            ..y = 0;
          ctx.after(0.5, () => ctx.engine.timing.timeScale = 1);
        },
        onTap:
            (ctx, position) =>
                ctx.engine.gravity
                  ..x = 0
                  ..y = -1,
      );
      tester.view.physicalSize = _phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: DemoPage(demo: demo)));
      await _run(tester, 3);

      DemoControlBar bar() => tester.widget<DemoControlBar>(find.byType(DemoControlBar));
      DemoControlPanel panel() => tester.widget<DemoControlPanel>(find.byType(DemoControlPanel));
      await tester.tap(find.byKey(DemoKeys.panelToggle));
      await _run(tester, 20);

      // The scene's own starting values are shown, not the defaults.
      expect(_engineOf(tester).timing.timeScale, 0.5);
      expect(bar().timeScale, 0.5);
      expect(panel().gravity, GravityChoice.right);
      expect(bar().gravityOn, isTrue);

      // The scene speeds itself up: the read-out follows within a sampling interval.
      await _run(tester, 90);
      expect(_engineOf(tester).timing.timeScale, 1);
      expect(bar().timeScale, 1);
      expect(find.text('1×'), findsWidgets);

      // The scene flips gravity on a tap, even while paused.
      await tester.tap(find.byKey(DemoKeys.pause));
      await tester.pump();
      await tester.tapAt(tester.getCenter(_stageView));
      await tester.pump();
      expect((_engineOf(tester).gravity.x, _engineOf(tester).gravity.y), (0, -1));
      expect(panel().gravity, GravityChoice.up);

      // The user's own choices still work on top, and "gravity on" goes back to the scene's start.
      await tester.tap(find.byKey(DemoKeys.gravity));
      await tester.pump();
      expect(panel().gravity, GravityChoice.off);
      await tester.tap(find.byKey(DemoKeys.gravity));
      await tester.pump();
      expect((_engineOf(tester).gravity.x, _engineOf(tester).gravity.y), (1, 0));
      expect(panel().gravity, GravityChoice.right);

      // A reset shows the scene's starting speed again, because the user never picked one.
      await tester.tap(find.byKey(DemoKeys.reset));
      await _run(tester, 2);
      expect(_engineOf(tester).timing.timeScale, 0.5);
      expect(bar().timeScale, 0.5);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every debug toggle maps to its PhysicsView flag', (tester) async {
      await _pumpApp(tester, route: '/demo/stress');
      PhysicsView view() => tester.widget<PhysicsView>(_stageView);

      await tester.tap(find.byKey(DemoKeys.panelToggle));
      await _run(tester, 20);
      expect(find.byKey(DemoKeys.panel), findsOneWidget);

      final flags = <DebugFlag, bool Function()>{
        DebugFlag.wireframes: () => view().wireframes,
        DebugFlag.bounds: () => view().showBounds,
        DebugFlag.velocity: () => view().showVelocity,
        DebugFlag.collisions: () => view().showCollisions,
        DebugFlag.angle: () => view().showAngleIndicator,
        DebugFlag.sleeping: () => view().showSleeping,
      };
      expect(flags.keys, DebugFlag.values, reason: 'every debug flag is covered');

      for (final MapEntry(key: flag, value: isOn) in flags.entries) {
        final chip = find.byKey(DemoKeys.debug(flag.name));
        await tester.ensureVisible(chip);
        expect(isOn(), isFalse, reason: '${flag.name} starts off');

        await tester.tap(chip);
        await _run(tester, 5);
        expect(isOn(), isTrue, reason: '${flag.name} should be on');
        expect(tester.takeException(), isNull, reason: 'painting with ${flag.name} on');
      }

      // All on at once, while the scene keeps running.
      await _run(tester, 30);
      expect(tester.takeException(), isNull);

      // Switch them all off again, without waiting for a frame in between.
      for (final flag in flags.keys) {
        await tester.ensureVisible(find.byKey(DemoKeys.debug(flag.name)));
        await tester.tap(find.byKey(DemoKeys.debug(flag.name)));
      }
      await _run(tester, 2);
      expect(flags.values.every((isOn) => !isOn()), isTrue);
    });

    testWidgets('the sleeping toggle is only offered when the engine sleeps', (tester) async {
      await _pumpApp(tester, route: '/demo/chain');
      await tester.tap(find.byKey(DemoKeys.panelToggle));
      await _run(tester, 20);

      expect(find.byKey(DemoKeys.debug('wireframes')), findsOneWidget);
      expect(find.byKey(DemoKeys.debug('sleeping')), findsNothing);
      expect(find.textContaining('asleep', findRichText: true), findsNothing);
    });

    testWidgets('the stats read-out shows the live body count', (tester) async {
      await _pumpApp(tester, route: '/demo/stress');
      await _run(tester, 60);

      final int bodies = _engineOf(tester).world.allBodies().length;
      final String text = tester.widget<Text>(find.byKey(DemoKeys.stats)).textSpan!.toPlainText();
      final int shown = int.parse(RegExp(r'(\d+) bodies').firstMatch(text)!.group(1)!);
      // Sampled four times a second while two boxes are added every few frames.
      expect(shown, inInclusiveRange(bodies - 12, bodies));
      expect(text, contains('fps'));
      expect(text, contains('ms'));
      expect(text, contains('asleep'));
      final double fps = double.parse(RegExp(r'(\d+) fps').firstMatch(text)!.group(1)!);
      expect(fps, closeTo(60, 2));
    });

    testWidgets('"Copy link" copies the public URL of the scene', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await _pumpApp(tester, route: '/demo/chain', size: _desktop);
      await tester.tap(find.byKey(DemoKeys.copyLink));
      await _run(tester, 5);

      expect(copied, 'https://matter-dart.vercel.app/#/demo/chain');
      expect(find.textContaining('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4)); // let the snack bar go away
      await _run(tester, 60);
    });

    testWidgets('the hint is shown until the stage is touched', (tester) async {
      await _pumpApp(tester, route: '/demo/wrecking-ball');
      final Demo demo = demoBySlug('wrecking-ball')!;

      expect(find.text(demo.hint!), findsOneWidget);
      expect(tester.widget<StageHint>(find.byType(StageHint)).visible, isTrue);

      await tester.tapAt(tester.getCenter(_stageView));
      await _run(tester, 3);
      expect(tester.widget<StageHint>(find.byType(StageHint)).visible, isFalse);
    });

    testWidgets('bodies can be dragged', (tester) async {
      await _pumpApp(tester, route: '/demo/restitution', size: _desktop);
      await _run(tester, 240); // let the balls land

      final engine = _engineOf(tester);
      final Body ball = engine.world.allBodies().firstWhere((body) => body.label == 'ball');
      final Rect stage = tester.getRect(_stageView);
      final double scale = stage.width / 1000;
      final Offset onBall = stage.topLeft + Offset(ball.position.x * scale, ball.position.y * scale);
      final double startY = ball.position.y;

      final gesture = await tester.startGesture(onBall);
      for (int i = 1; i <= 20; i++) {
        await gesture.moveTo(onBall + Offset(0, -10.0 * i));
        await tester.pump(_frame);
      }
      await _run(tester, 20);
      expect(ball.position.y, lessThan(startY - 120), reason: 'the ball should follow the pointer up');
      await gesture.up();
      await _run(tester, 2);
    });

    testWidgets('keyboard shortcuts pause, step and reset', (tester) async {
      await _pumpApp(tester, route: '/demo/chain', size: _desktop);
      final Engine first = _engineOf(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      final double t0 = first.timing.timestamp;
      await _run(tester, 10);
      expect(first.timing.timestamp, t0);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pump();
      expect(first.timing.timestamp, closeTo(t0 + 1000 / 60, 1e-9));

      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await _run(tester, 3);
      expect(_engineOf(tester), isNot(same(first)));
    });
  });

  group('layout', () {
    for (final size in const [_phone, Size(320, 568), Size(844, 390), Size(768, 1024), _desktop]) {
      final String name = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('the home page fits a $name screen, top to bottom', (tester) async {
        await _pumpApp(tester, size: size);
        expect(tester.takeException(), isNull);

        // Scroll through the whole page: every section gets laid out.
        final scrollable = find.byType(Scrollable).first;
        for (int i = 0; i < 30; i++) {
          await tester.drag(scrollable, Offset(0, -size.height * 0.7));
          await _run(tester, 4);
          expect(tester.takeException(), isNull, reason: 'after scrolling ${i + 1} times');
        }
      });

      testWidgets('a demo page with its controls open fits a $name screen', (tester) async {
        await _pumpApp(tester, size: size, route: '/demo/stress');
        expect(tester.takeException(), isNull);

        // Wide screens open the panel by themselves; make sure it is open either way.
        if (find.byKey(DemoKeys.panel).evaluate().isEmpty) {
          await tester.tap(find.byKey(DemoKeys.panelToggle));
        }
        await _run(tester, 30);
        expect(find.byKey(DemoKeys.panel), findsOneWidget);
        expect(tester.takeException(), isNull);

        // The stage keeps a usable size and stays inside the screen.
        final Rect stage = tester.getRect(_stageView);
        expect(stage.width, greaterThan(100));
        expect(stage.height, greaterThan(100));
        expect(
          (Offset.zero & size).contains(stage.topLeft) && (Offset.zero & size).contains(stage.bottomRight),
          isTrue,
        );

        // Closing it again gives the stage its space back.
        await tester.tap(find.byKey(DemoKeys.panelToggle));
        await _run(tester, 30);
        expect(find.byKey(DemoKeys.panel), findsNothing);
        expect(tester.getRect(_stageView).height, greaterThanOrEqualTo(stage.height));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the game page fits a $name screen', (tester) async {
        await _pumpApp(tester, size: size, route: AppRoutes.suika);
        await _run(tester, 20);
        expect(tester.takeException(), isNull);
      });
    }

    // Phone browsers get the web landing page too (the app only switches to the compact page natively).
    for (final size in const [Size(320, 568), _phone, Size(430, 932), Size(600, 900)]) {
      testWidgets('the web landing page fits a ${size.width.toInt()} px wide browser', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(onGenerateRoute: AppRoutes.onGenerateRoute, home: const WebDemoHomePage()));
        await _run(tester, 5);
        expect(tester.takeException(), isNull);

        final scrollable = find.byType(Scrollable).first;
        for (int i = 0; i < 30; i++) {
          await tester.drag(scrollable, Offset(0, -size.height * 0.7));
          await _run(tester, 4);
          expect(tester.takeException(), isNull, reason: 'after scrolling ${i + 1} times');
        }
        // The whole gallery was reachable: the footer is on screen now.
        expect(find.byType(HomeFooter), findsOneWidget);
      });
    }

    testWidgets('resizing across the layout threshold rebuilds the scene for the new world', (tester) async {
      await _pumpApp(tester, size: _phone, route: '/demo/pyramid');
      expect(tester.widget<PhysicsView>(_stageView).worldWidth, 400);

      tester.view.physicalSize = _desktop;
      await _run(tester, 5);
      expect(tester.widget<PhysicsView>(_stageView).worldWidth, 1000);
      expect(tester.takeException(), isNull);
    });
  });
}
