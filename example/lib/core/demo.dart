import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import 'world_dimensions.dart';

/// The sections of the gallery home page, in the order they are shown.
enum DemoCategory {
  basics('Basics', 'Bodies, gravity, friction and bounce'),
  constraints('Constraints', 'Ropes, rods, springs and hinges'),
  composites('Composites', 'Stacks, bridges, cars, cloth and soft bodies'),
  shapes('Shapes', 'Polygons, compound and concave bodies'),
  collision('Collision', 'Events, sensors, filters and queries'),
  forces('Forces & Motion', 'Applied forces, kinematic bodies and time'),
  rendering('Rendering & Widgets', 'Custom painters and Flutter widgets on bodies'),
  performance('Performance', 'Many bodies, sleeping and sub-stepping'),
  games('Games', 'Small playable mechanics');

  const DemoCategory(this.label, this.blurb);

  /// Heading shown on the home page.
  final String label;

  /// One line describing what the section covers.
  final String blurb;
}

/// Populates [world] with the scene's bodies, constraints and composites.
///
/// Read the playfield size from [WorldDimensions]; draw random numbers from
/// [rng] only, so that a reset replays the scene exactly.
typedef WorldBuilder = void Function(Composite world, math.Random rng);

/// Runs once, right after the world has been built.
typedef DemoSetup = void Function(DemoContext ctx);

/// Runs before every engine step; [delta] is the step length in milliseconds.
typedef DemoStep = void Function(DemoContext ctx, double delta);

/// Draws on top of the bodies. [canvas] is already in world coordinates.
typedef DemoOverlayPainter = void Function(DemoContext ctx, Canvas canvas);

/// Draws behind the bodies. [canvas] is already in world coordinates and
/// [visibleWorld] is the part of the world on show, which a scene with a
/// camera needs for a backdrop that fills the view or scrolls at its own pace.
typedef DemoBackgroundPainter = void Function(DemoContext ctx, Canvas canvas, Rect visibleWorld);

/// Handles a tap on the stage at [worldPosition].
typedef DemoTap = void Function(DemoContext ctx, Vector worldPosition);

/// Returns the Flutter widgets that ride on bodies.
typedef DemoChildrenBuilder = List<BodyWidget> Function(DemoContext ctx);

/// A gallery scene, described as data.
///
/// A `Demo` never touches widgets, engines or game loops itself: the gallery
/// turns it into a running simulation (a `DemoSession`) for the demo page,
/// for the live card previews on the home page, and headlessly in tests.
/// Because several sessions of one demo can be alive at once, keep per-run
/// state in [DemoContext.data] or in closures created in [onSetup], never in
/// top-level variables.
///
/// The smallest possible scene:
///
/// ```dart
/// final Demo helloDemo = Demo(
///   slug: 'hello',
///   name: 'Hello',
///   description: 'One ball falls onto the floor',
///   category: DemoCategory.basics,
///   icon: Icons.circle,
///   accent: const Color(0xFF60A5FA),
///   sourceFile: 'hello_demo.dart',
///   build: (world, rng) => world.add(Bodies.circle(WorldDimensions.centerX, 100, 24)),
/// );
/// ```
class Demo {
  const Demo({
    required this.slug,
    required this.name,
    required this.description,
    required this.category,
    required this.icon,
    required this.accent,
    required this.sourceFile,
    required this.build,
    this.hint,
    this.uses = const <String>[],
    this.gravity,
    this.positionIterations,
    this.velocityIterations,
    this.constraintIterations,
    this.subSteps,
    this.enableSleeping = false,
    this.walls = true,
    this.openWorld = false,
    this.enableDrag = true,
    this.onSetup,
    this.onBeforeUpdate,
    this.backgroundPainter,
    this.overlayPainter,
    this.onTap,
    this.children,
    this.renderBodies = true,
    this.livePreview = true,
    this.previewSeconds = 8,
  });

  /// URL-safe unique id: lower case letters, digits and dashes. The scene
  /// lives at `/demo/<slug>`.
  final String slug;

  /// Short title, e.g. `'Wrecking Ball'`.
  final String name;

  /// One line saying what the scene shows.
  final String description;

  /// The home page section the scene is listed under.
  final DemoCategory category;

  final IconData icon;

  /// The scene's signature colour: used by the card, the page chrome, the
  /// drag highlight and constraints without their own colour.
  final Color accent;

  /// File name of the scene under `example/lib/demos/`, e.g.
  /// `'chain_demo.dart'`. The "View source" button links to it.
  final String sourceFile;

  /// Creates the bodies. See [WorldBuilder].
  final WorldBuilder build;

  /// What the user should try, e.g. `'Drag the ball back and let go'`.
  /// A generic drag-and-tap hint is shown when null.
  final String? hint;

  /// Names of the engine APIs the scene demonstrates, e.g.
  /// `['Constraint', 'Body.nextGroup']`. Shown on the page and searchable.
  final List<String> uses;

  /// Engine gravity. Null means the default: straight down, scale 0.001.
  /// Use `EngineGravityOptions(x: 0, y: 0)` for a top-down scene.
  final EngineGravityOptions? gravity;

  /// Solver iteration counts; null keeps the engine defaults (6 / 4 / 2).
  final int? positionIterations;
  final int? velocityIterations;
  final int? constraintIterations;

  /// Engine sub-steps per update. 2-4 firms up dense piles and stops fast
  /// bodies tunnelling, at proportional cost.
  final int? subSteps;

  /// Lets resting bodies fall asleep: use it for scenes with many bodies.
  final bool enableSleeping;

  /// Whether the default enclosure (floor, ceiling and side walls inside the
  /// world rectangle) is added before [build] runs.
  final bool walls;

  /// Set for scenes whose bodies may legitimately leave the world rectangle
  /// (no walls, things fall off the edge). Tests then skip the bounds check.
  final bool openWorld;

  /// Whether the user can grab and throw bodies.
  final bool enableDrag;

  /// One-off wiring after [build]: collision listeners, timers
  /// ([DemoContext.after] / [DemoContext.every]), state in [DemoContext.data].
  final DemoSetup? onSetup;

  /// Per-step logic: forces, moving platforms, spawning.
  final DemoStep? onBeforeUpdate;

  /// Drawing beneath the bodies, in world coordinates: scenery, grids,
  /// distance markers. Called on every repaint.
  final DemoBackgroundPainter? backgroundPainter;

  /// Extra drawing above the bodies, in world coordinates: lasers, trails,
  /// labels. Called on every repaint.
  final DemoOverlayPainter? overlayPainter;

  /// Called when the stage is tapped. When null a small random body is
  /// spawned at the tap ([DemoContext.spawn]); use [ignoreTap] for no action.
  final DemoTap? onTap;

  /// Flutter widgets that follow bodies. Rebuilt whenever
  /// [DemoContext.markNeedsBuild] is called.
  final DemoChildrenBuilder? children;

  /// Whether bodies and constraints are painted. Turn off for scenes that
  /// show only their [children] widgets.
  final bool renderBodies;

  /// Whether the home page card may animate the scene. When false the card
  /// shows the scene's first frame.
  final bool livePreview;

  /// How many simulated seconds a card preview plays before it restarts.
  final double previewSeconds;

  /// An [onTap] that does nothing.
  static void ignoreTap(DemoContext ctx, Vector worldPosition) {}

  /// The app route of the scene.
  String get route => '/demo/$slug';

  /// Where the scene's source can be read.
  String get sourceUrl => 'https://github.com/rajajain08/matter-dart/blob/main/example/lib/demos/$sourceFile';

  @override
  String toString() => 'Demo($slug)';
}

/// What a running scene can see and do. Passed to every [Demo] hook.
abstract class DemoContext {
  /// The scene being run.
  Demo get demo;

  /// The engine simulating the scene. A reset creates a new one.
  Engine get engine;

  /// The engine's world: add and remove bodies here.
  Composite get world;

  /// The seeded random source of this run.
  math.Random get rng;

  /// The playfield the scene was built for.
  WorldLayout get layout;

  /// Width of the world, in world units.
  double get width;

  /// Height of the world, in world units.
  double get height;

  /// The world size.
  Size get size;

  /// Simulated time since the scene started, in seconds. Runs slower in slow
  /// motion and stops while paused.
  double get elapsed;

  /// How many engine updates have run so far.
  int get stepCount;

  /// True when the scene is running as a small, non-interactive card preview.
  /// Heavy scenes can use it to spawn fewer bodies.
  bool get isPreview;

  /// The last known pointer position in world coordinates, or null if the
  /// pointer has not been over the stage.
  Vector? get pointer;

  /// The body the user is dragging, if any.
  Body? get draggedBody;

  /// The camera of this run. A scene that never asks for it is shown whole,
  /// as it always was; one that does (to follow a body, zoom or shake) is
  /// shown through it. Set it up in [Demo.onSetup].
  PhysicsCamera get camera;

  /// The part of the world that was on show when the scene was last painted:
  /// the whole world, or what the [camera] is looking at. For drawing that
  /// has to stay put on the screen while the camera moves.
  Rect get visibleWorld;

  /// Scratch storage for this run: body references, counters, trails.
  Map<String, Object?> get data;

  /// Registers [dispose] to run when the scene is reset or closed. Engine
  /// listeners need no disposer: the engine is thrown away with the scene.
  void addDisposer(VoidCallback dispose);

  /// Calls [callback] once, [seconds] of simulated time from now.
  void after(double seconds, VoidCallback callback);

  /// Calls [callback] every [seconds] of simulated time. The first call is
  /// after [delay] seconds (default: one interval).
  void every(double seconds, VoidCallback callback, {double? delay});

  /// The first body labelled [label], or null.
  Body? body(String label);

  /// Adds a small random body at [position]: the default tap behaviour.
  /// Only the most recent few dozen are kept.
  Body spawn(Vector position);

  /// Asks the stage to rebuild, so that [Demo.children] is called again.
  /// Call it after adding or removing a body that has a widget.
  void markNeedsBuild();
}
