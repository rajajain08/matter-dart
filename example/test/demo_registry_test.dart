import 'dart:io';

import 'package:example/core/demo.dart';
import 'package:example/core/demo_session.dart';
import 'package:example/core/world_dimensions.dart';
import 'package:example/demos/basics_demos.dart';
import 'package:example/demos/collision_demos.dart';
import 'package:example/demos/composites_demos.dart';
import 'package:example/demos/constraints_demos.dart';
import 'package:example/demos/demo_registry.dart';
import 'package:example/demos/forces_demos.dart';
import 'package:example/demos/games_demos.dart';
import 'package:example/demos/performance_demos.dart';
import 'package:example/demos/rendering_demos.dart';
import 'package:example/demos/shapes_demos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// How far outside the world rectangle a dynamic body may stray before the
/// scene is considered broken (unless it is flagged `openWorld`).
const double _margin = 150;

/// How many engine updates each scene is run for: five seconds.
const int _steps = 300;

void main() {
  group('registry', () {
    test('is not empty', () {
      expect(demoRegistry, isNotEmpty);
    });

    test('slugs are unique and URL-safe', () {
      final slugs = demoRegistry.map((demo) => demo.slug).toList();
      expect(slugs.toSet().length, slugs.length, reason: 'duplicate slug in $slugs');
      for (final slug in slugs) {
        expect(slug, matches(RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')), reason: 'slug "$slug" is not URL-safe');
        expect(demoBySlug(slug)?.slug, slug);
      }
      expect(demoBySlug('no-such-demo'), isNull);
    });

    test('every demo has a name, a description and a source file that exists', () {
      for (final demo in demoRegistry) {
        expect(demo.name.trim(), isNotEmpty, reason: '${demo.slug}: name');
        expect(demo.description.trim(), isNotEmpty, reason: '${demo.slug}: description');
        expect(demo.sourceFile, endsWith('.dart'), reason: '${demo.slug}: sourceFile');
        expect(
          File('lib/demos/${demo.sourceFile}').existsSync(),
          isTrue,
          reason: '${demo.slug}: lib/demos/${demo.sourceFile} does not exist',
        );
        expect(
          demo.sourceUrl,
          'https://github.com/rajajain08/matter-dart/blob/main/example/lib/demos/${demo.sourceFile}',
        );
        expect(demo.route, '/demo/${demo.slug}');
        expect(demo.previewSeconds, greaterThan(0), reason: '${demo.slug}: previewSeconds');
      }
    });

    test('every category list only holds demos of its own category', () {
      final lists = <DemoCategory, List<Demo>>{
        DemoCategory.basics: basicsDemos,
        DemoCategory.constraints: constraintsDemos,
        DemoCategory.composites: compositesDemos,
        DemoCategory.shapes: shapesDemos,
        DemoCategory.collision: collisionDemos,
        DemoCategory.forces: forcesDemos,
        DemoCategory.rendering: renderingDemos,
        DemoCategory.performance: performanceDemos,
        DemoCategory.games: gamesDemos,
      };
      expect(lists.keys.toSet(), DemoCategory.values.toSet());
      int listed = 0;
      for (final MapEntry(key: category, value: demos) in lists.entries) {
        listed += demos.length;
        for (final demo in demos) {
          expect(demo.category, category, reason: '${demo.slug} is listed under ${category.name}');
        }
        expect(demosIn(category), demos);
      }
      expect(demoRegistry.length, listed, reason: 'a list file is missing from demo_registry.dart');
      expect(demoCategories, [
        for (final category in DemoCategory.values)
          if (lists[category]!.isNotEmpty) category,
      ]);
    });
  });

  group('every scene, headless', () {
    for (final demo in demoRegistry) {
      for (final layout in WorldLayout.values) {
        final String where = layout.isWide ? 'wide' : 'phone';

        test('${demo.slug} ($where layout) builds and runs $_steps steps', () {
          final session = DemoSession(demo, layout: layout);
          addTearDown(session.dispose);

          expect(session.layout, layout);
          expect(session.world.allBodies(), isNotEmpty, reason: 'the scene built nothing');
          _expectSane(session, 'after build');

          for (int i = 0; i < _steps; i++) {
            session.step();
          }

          expect(session.stepCount, _steps);
          expect(session.elapsed, closeTo(_steps / 60, 1e-6));
          _expectSane(session, 'after $_steps steps');

          // Hooks must also survive being called from the stage.
          session.tap(Vector(layout.centerX, layout.centerY));
          session.step();
          _expectSane(session, 'after a tap');
          expect(session.buildChildren, returnsNormally);
        });
      }

      test('${demo.slug} replays identically after a reset', () {
        List<double> run() {
          final session = DemoSession(demo, layout: WorldLayout.mobile);
          for (int i = 0; i < 120; i++) {
            session.step();
          }
          final state = <double>[
            for (final body in session.world.allBodies()) ...[body.position.x, body.position.y, body.angle],
          ];
          session.dispose();
          return state;
        }

        expect(run(), run(), reason: 'use the rng passed to the scene (never Random() or the clock)');
      });

      test('${demo.slug} keeps its layout binding to itself', () {
        final before = WorldDimensions.layout;
        final session = DemoSession(demo, layout: WorldLayout.web);
        session.step();
        session.dispose();
        expect(WorldDimensions.layout, same(before));
      });
    }
  });

  group('DemoSession', () {
    Demo probe({DemoSetup? onSetup, DemoStep? onBeforeUpdate, bool walls = true, EngineGravityOptions? gravity}) {
      return Demo(
        slug: 'probe',
        name: 'Probe',
        description: 'A test scene',
        category: DemoCategory.basics,
        icon: Icons.science_rounded,
        accent: const Color(0xFF60A5FA),
        sourceFile: 'probe.dart',
        walls: walls,
        gravity: gravity,
        build: (world, rng) => world.add(Bodies.circle(WorldDimensions.centerX, 100, 10, BodyOptions(label: 'probe'))),
        onSetup: onSetup,
        onBeforeUpdate: onBeforeUpdate,
      );
    }

    test('adds the enclosure only when the demo asks for it', () {
      final withWalls = DemoSession(probe(), layout: WorldLayout.mobile);
      final without = DemoSession(probe(walls: false), layout: WorldLayout.mobile);
      expect(withWalls.world.allBodies().where((body) => body.isStatic).length, 4);
      expect(without.world.allBodies().where((body) => body.isStatic), isEmpty);
      expect(withWalls.body('probe'), isNotNull);
      expect(withWalls.body('nothing'), isNull);
    });

    test('binds the layout while build and hooks run', () {
      final seen = <WorldLayout>[];
      final session = DemoSession(
        probe(
          onSetup: (ctx) => seen.add(WorldDimensions.layout),
          onBeforeUpdate: (ctx, delta) => seen.add(WorldDimensions.layout),
        ),
        layout: WorldLayout.web,
      );
      session.step();
      expect(seen, [WorldLayout.web, WorldLayout.web]);
      expect(session.body('probe')!.position.x, 500);
      expect(WorldDimensions.layout, WorldLayout.mobile);
    });

    test('after() fires once and every() repeats, on simulated time', () {
      final fired = <String>[];
      final session = DemoSession(
        probe(
          onSetup: (ctx) {
            ctx.after(0.5, () => fired.add('after@${ctx.stepCount}'));
            ctx.every(1, () => fired.add('every@${ctx.stepCount}'));
          },
        ),
        layout: WorldLayout.mobile,
      );
      for (int i = 0; i < 200; i++) {
        session.step();
      }
      // The hook of step n runs when n steps (n / 60 s) have been simulated.
      expect(fired, ['after@30', 'every@60', 'every@120', 'every@180']);
    });

    test('timers follow the time scale', () {
      int calls = 0;
      final session = DemoSession(probe(onSetup: (ctx) => ctx.every(1, () => calls++)), layout: WorldLayout.mobile);
      session.engine.timing.timeScale = 0.5;
      for (int i = 0; i < 125; i++) {
        session.step();
      }
      expect(calls, 1, reason: '125 half-speed steps are just over one simulated second');
      expect(session.elapsed, closeTo(125 / 120, 1e-9));
    });

    test('does not share the demo gravity object with the engine', () {
      final gravity = EngineGravityOptions(x: 0, y: 0);
      final demo = probe(gravity: gravity);
      final session = DemoSession(demo, layout: WorldLayout.mobile);
      session.engine.gravity.y = 1;
      expect(gravity.y, 0);
      expect(session.sceneGravity.y, 0);
      expect(DemoSession(demo, layout: WorldLayout.mobile).engine.gravity.y, 0);
    });

    test('default tap spawns a body and keeps only the most recent ones', () {
      final session = DemoSession(probe(), layout: WorldLayout.mobile);
      final int before = session.world.allBodies().length;
      for (int i = 0; i < DemoSession.maxSpawned + 5; i++) {
        session.tap(Vector(200, 300));
      }
      expect(session.world.allBodies().length, before + DemoSession.maxSpawned);
    });

    test('runs disposers once and ignores calls afterwards', () {
      int disposed = 0;
      final session = DemoSession(
        probe(onSetup: (ctx) => ctx.addDisposer(() => disposed++)),
        layout: WorldLayout.mobile,
      );
      session.dispose();
      session.dispose();
      expect(disposed, 1);
      expect(() => session.beforeUpdate(16), returnsNormally);
      expect(() => session.tap(Vector(0, 0)), returnsNormally);
      expect(session.markNeedsBuild, returnsNormally);
    });
  });
}

/// Asserts that the scene has not blown up: a sane number of bodies, finite
/// state everywhere, and nothing dynamic far outside the world.
void _expectSane(DemoSession session, String when) {
  final Demo demo = session.demo;
  final WorldLayout layout = session.layout;
  final List<Body> bodies = session.world.allBodies();

  expect(bodies.length, inInclusiveRange(1, 1500), reason: '${demo.slug} $when: body count');

  for (final body in bodies) {
    final String what = '${demo.slug} $when: body ${body.id} "${body.label}"';
    expect(body.position.x.isFinite && body.position.y.isFinite, isTrue, reason: '$what has position ${body.position}');
    expect(body.angle.isFinite, isTrue, reason: '$what has angle ${body.angle}');
    expect(body.velocity.x.isFinite && body.velocity.y.isFinite, isTrue, reason: '$what has velocity ${body.velocity}');
    expect(body.angularVelocity.isFinite, isTrue, reason: '$what has angular velocity ${body.angularVelocity}');

    if (body.isStatic || demo.openWorld) continue;
    expect(
      body.position.x,
      inInclusiveRange(-_margin, layout.width + _margin),
      reason: '$what left the world sideways (set openWorld: true if that is intended)',
    );
    expect(
      body.position.y,
      inInclusiveRange(-_margin, layout.height + _margin),
      reason: '$what left the world vertically (set openWorld: true if that is intended)',
    );
  }
}
