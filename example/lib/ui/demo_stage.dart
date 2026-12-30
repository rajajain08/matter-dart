import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/demo.dart';
import '../core/demo_session.dart';
import '../core/scene_kit.dart';

/// The debug drawings `PhysicsView` offers.
enum DebugFlag {
  wireframes('Wireframes'),
  bounds('Bounds'),
  velocity('Velocity'),
  collisions('Collisions'),
  angle('Angle'),
  sleeping('Dim sleeping');

  const DebugFlag(this.label);

  /// Text of the toggle on the demo page.
  final String label;
}

/// Which of `PhysicsView`'s debug drawings are switched on.
@immutable
class DebugView {
  const DebugView({
    this.wireframes = false,
    this.showBounds = false,
    this.showVelocity = false,
    this.showCollisions = false,
    this.showAngleIndicator = false,
    this.showSleeping = false,
  });

  final bool wireframes;
  final bool showBounds;
  final bool showVelocity;
  final bool showCollisions;
  final bool showAngleIndicator;
  final bool showSleeping;

  /// Whether the drawing for [flag] is on.
  bool isOn(DebugFlag flag) => switch (flag) {
    DebugFlag.wireframes => wireframes,
    DebugFlag.bounds => showBounds,
    DebugFlag.velocity => showVelocity,
    DebugFlag.collisions => showCollisions,
    DebugFlag.angle => showAngleIndicator,
    DebugFlag.sleeping => showSleeping,
  };

  /// A copy with the drawing for [flag] switched over.
  DebugView toggled(DebugFlag flag) => switch (flag) {
    DebugFlag.wireframes => copyWith(wireframes: !wireframes),
    DebugFlag.bounds => copyWith(showBounds: !showBounds),
    DebugFlag.velocity => copyWith(showVelocity: !showVelocity),
    DebugFlag.collisions => copyWith(showCollisions: !showCollisions),
    DebugFlag.angle => copyWith(showAngleIndicator: !showAngleIndicator),
    DebugFlag.sleeping => copyWith(showSleeping: !showSleeping),
  };

  DebugView copyWith({
    bool? wireframes,
    bool? showBounds,
    bool? showVelocity,
    bool? showCollisions,
    bool? showAngleIndicator,
    bool? showSleeping,
  }) {
    return DebugView(
      wireframes: wireframes ?? this.wireframes,
      showBounds: showBounds ?? this.showBounds,
      showVelocity: showVelocity ?? this.showVelocity,
      showCollisions: showCollisions ?? this.showCollisions,
      showAngleIndicator: showAngleIndicator ?? this.showAngleIndicator,
      showSleeping: showSleeping ?? this.showSleeping,
    );
  }
}

/// Shows a running scene: a `PhysicsView` wired to a [DemoSession].
///
/// The view steps the session's engine, paints it and (when [interactive])
/// lets the user drag bodies and tap. This widget only connects the scene's
/// hooks to the view's callbacks. It is used full-size on the demo page and
/// as a small non-interactive preview on the home page cards.
///
/// To reset a scene, give the stage a new session: the view picks up the
/// new engine.
class DemoStage extends StatefulWidget {
  const DemoStage({
    super.key,
    required this.session,
    this.running = true,
    this.interactive = true,
    this.view = const DebugView(),
    this.runner,
    this.onTick,
  });

  final DemoSession session;

  /// Whether the simulation advances. False freezes it on the current frame.
  final bool running;

  /// Whether the user can drag bodies and tap the stage.
  final bool interactive;

  final DebugView view;

  /// The game loop to use; by default the view creates a fixed 60 Hz one.
  final Runner? runner;

  /// Called once per frame after the engine has been stepped.
  final VoidCallback? onTick;

  @override
  State<DemoStage> createState() => _DemoStageState();
}

class _DemoStageState extends State<DemoStage> {
  // One runner for the life of the stage: the view re-attaches it to the new engine when the scene is reset.
  late final Runner _runner = Runner();

  @override
  void initState() {
    super.initState();
    widget.session.rebuilds.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(covariant DemoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      // The old session may already be disposed; its notifier then has no listeners left to remove.
      oldWidget.session.rebuilds.removeListener(_rebuild);
      widget.session.rebuilds.addListener(_rebuild);
    }
  }

  @override
  void dispose() {
    widget.session.rebuilds.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Keeps the session's pointer where the mouse or finger is. The view reports it in world coordinates, so this
  /// stays right whatever the size of the stage and wherever the scene's camera is looking.
  void _trackPointer(PointerEvent event, Vector worldPosition) {
    final bool lifted = event is PointerUpEvent || event is PointerCancelEvent;
    // A mouse is still over the stage after its button is released; a finger, once lifted, is nowhere.
    widget.session.pointer = lifted && event.kind != PointerDeviceKind.mouse ? null : worldPosition;
  }

  @override
  Widget build(BuildContext context) {
    final DemoSession session = widget.session;
    final Demo demo = session.demo;
    final DebugView view = widget.view;

    final Widget physics = PhysicsView(
      engine: session.engine,
      worldWidth: session.layout.width,
      worldHeight: session.layout.height,
      running: widget.running,
      runner: widget.runner ?? _runner,
      camera: session.cameraIfUsed,
      enableDrag: widget.interactive && demo.enableDrag,
      onBeforeUpdate: session.beforeUpdate,
      onTick: widget.onTick,
      onTapWorld: widget.interactive ? session.tap : null,
      onPointerEvent: widget.interactive ? _trackPointer : null,
      onDragStart: (body) => session.draggedBody = body,
      onDragEnd: (body) => session.draggedBody = null,
      renderBodies: demo.renderBodies,
      background: kStageColor,
      constraintColor: demo.accent,
      highlightColor: shade(demo.accent, 0.45),
      wireframes: view.wireframes,
      showBounds: view.showBounds,
      showVelocity: view.showVelocity,
      showCollisions: view.showCollisions,
      showAngleIndicator: view.showAngleIndicator,
      showSleeping: view.showSleeping,
      // Both are handed a canvas that is already in world units, camera included.
      paintBackground: demo.backgroundPainter == null ? null : session.paintBackground,
      paintForeground: demo.overlayPainter == null ? null : session.paintOverlay,
      children: session.buildChildren(),
    );

    if (!widget.interactive) return physics;

    // The view reports pointer events only while the pointer is over it: leaving is seen here.
    return MouseRegion(onExit: (_) => session.pointer = null, child: physics);
  }
}
