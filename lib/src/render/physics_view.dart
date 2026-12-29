import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../body/body.dart';
import '../body/composite.dart';
import '../body/support/models.dart';
import '../collision/query.dart';
import '../constraint/mouse_constraint.dart';
import '../core/engine.dart';
import '../core/runner.dart';
import '../factory/bodies.dart';
import '../geometry/bounds.dart';
import '../geometry/vector.dart';
import 'world_box.dart';
import 'world_painter.dart';

/// A drop-in widget that runs and draws a physics [Engine].
///
/// It steps the engine every frame, paints the world, and (by default) lets
/// the user drag and throw bodies. This is the quickest way to get physics
/// on screen:
///
/// ```dart
/// class Demo extends StatefulWidget {
///   const Demo({super.key});
///   @override
///   State<Demo> createState() => _DemoState();
/// }
///
/// class _DemoState extends State<Demo> {
///   final engine = Engine.create();
///
///   @override
///   void initState() {
///     super.initState();
///     engine.world.add([
///       Bodies.rectangle(200, 590, 400, 20, BodyOptions(isStatic: true)), // floor
///       Bodies.circle(200, 100, 30, BodyOptions(restitution: 0.8)),
///       Bodies.rectangle(220, 20, 50, 50),
///     ]);
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600);
///   }
/// }
/// ```
///
/// The world rectangle `worldWidth × worldHeight` (in engine units, starting
/// at [worldLeft], [worldTop]) is scaled into the widget according to [fit].
/// The widget fills the space its parent gives it; in an unbounded direction
/// it uses the world size.
///
/// ## Physics-driven widgets
///
/// Pass [children] to move real Flutter widgets with bodies: each
/// [BodyWidget] is centred on its body and rotated with it, and stays
/// interactive.
///
/// ```dart
/// PhysicsView(
///   engine: engine,
///   worldWidth: 400,
///   worldHeight: 600,
///   renderBodies: false, // draw only the widgets
///   children: [
///     BodyWidget(body: chipBody, child: const Chip(label: Text('Flutter'))),
///   ],
/// )
/// ```
///
/// Size each body to match its widget (a 120×40 widget on a
/// `Bodies.rectangle(x, y, 120, 40)`): the child is laid out at its natural
/// size and then scaled like the rest of the world.
///
/// ## Dragging
///
/// With [enableDrag] a press grabs the body under the pointer and a drag
/// moves it; [canDrag] chooses which bodies may be grabbed. A drag cannot
/// pull a body through a static body (see `MouseConstraint`). Only the
/// pointer that grabbed the body moves it: a second finger on the view does
/// nothing. Inside a scroll view, a drag that starts on a body moves the
/// body and one that starts anywhere else scrolls the page. Scrolling with
/// two fingers on a trackpad never grabs a body.
///
/// For anything else a game does with the pointer (a paddle that follows it,
/// aiming, painting) use [onPointerEvent], which reports every pointer event
/// over the view in world coordinates.
///
/// ## Several views of one engine
///
/// An engine may be shown by more than one view at a time: a main view and a
/// minimap, or two halves of a split screen. One of them steps the engine
/// (of those that are [running], the one that has shown it longest) and the
/// others repaint with it, so the simulation runs at the same speed however
/// many views show it. When that view is paused or removed, another takes
/// over.
/// Every running view gets its own [onBeforeUpdate] and [onTick] calls. If
/// the views are given a [runner] it should be the same one for all of them.
/// A view also repaints whenever its engine is stepped by something else (a
/// `Runner` of your own, or `engine.update()`), even with [running] false.
///
/// ## A camera
///
/// To show a moving part of a larger world (a level that scrolls with the
/// player, a map to zoom into) give the view a [PhysicsCamera]. It follows a
/// body, zooms and shakes, and the view repaints from it without being
/// rebuilt. See [camera].
///
/// ## In widget tests
///
/// The view runs on the test's clock, as it does on a device's. The first
/// frame after it appears only starts its clock; from then on each
/// `tester.pump(const Duration(milliseconds: 16))` advances the engine by
/// exactly one step of 1/60 s (a frame time within 4.5% of 1/60 s counts as
/// one step), and a longer pump by the steps that fit into it, at most four
/// (`Runner.maxUpdates`).
///
/// ```dart
/// await tester.pumpWidget(MaterialApp(home: PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600)));
/// await tester.pump(const Duration(milliseconds: 16)); // starts the clock
/// for (int i = 0; i < 60; i++) {
///   await tester.pump(const Duration(milliseconds: 16)); // one step each: a second of simulation
/// }
/// ```
///
/// Do not use `pumpAndSettle`: a running view schedules a frame after every
/// frame, so it never settles. To test without the clock, pass
/// `running: false` and call `engine.update()` yourself.
class PhysicsView extends StatefulWidget {
  /// Creates a view of [engine].
  const PhysicsView({
    super.key,
    required this.engine,
    required this.worldWidth,
    required this.worldHeight,
    this.worldLeft = 0,
    this.worldTop = 0,
    this.camera,
    this.fit = BoxFit.contain,
    this.running = true,
    this.enableDrag = true,
    this.canDrag,
    this.dragStiffness = 0.1,
    this.runner,
    this.onBeforeUpdate,
    this.onTick,
    this.onTapWorld,
    this.onTapBody,
    this.onDoubleTapBody,
    this.onPointerEvent,
    this.onDragStart,
    this.onDragEnd,
    this.renderBodies = true,
    this.background,
    this.wireframes = false,
    this.showAngleIndicator = false,
    this.showVelocity = false,
    this.showBounds = false,
    this.showSleeping = true,
    this.showCollisions = false,
    this.defaultFillStyle,
    this.defaultStrokeStyle,
    this.constraintColor = const Color(0xFFFF5A3C),
    this.highlightColor,
    this.painterBuilder,
    this.foregroundPainter,
    this.paintBackground,
    this.paintForeground,
    this.children = const <BodyWidget>[],
    this.child,
  });

  /// The engine to run and draw. The view does not dispose of it.
  final Engine engine;

  /// Width of the visible world, in world units.
  final double worldWidth;

  /// Height of the visible world, in world units.
  final double worldHeight;

  /// World x coordinate shown at the left edge. Change it to scroll the view.
  final double worldLeft;

  /// World y coordinate shown at the top edge. Change it to scroll the view.
  final double worldTop;

  /// Moves and zooms the window onto the world while the view stays as it is.
  ///
  /// Without a camera the view shows the rectangle given by [worldLeft],
  /// [worldTop], [worldWidth] and [worldHeight], and scrolling means
  /// rebuilding the view with other values. With a camera, that rectangle is
  /// only where the camera starts and how much it shows at a zoom of 1: the
  /// camera then decides what is seen, and the view repaints whenever the
  /// camera changes, without a rebuild. Taps, drags and [onPointerEvent]
  /// follow the camera.
  ///
  /// ```dart
  /// final camera = PhysicsCamera()..follow(player, smoothing: 0.9, deadZone: const Size(80, 60));
  ///
  /// PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600, camera: camera)
  /// ```
  ///
  /// Create the camera once (in a `State` field) and `dispose` it with the
  /// state.
  final PhysicsCamera? camera;

  /// How the world is scaled into the widget. Defaults to [BoxFit.contain],
  /// which never distorts the world.
  final BoxFit fit;

  /// Whether the simulation is advancing. Set to false to pause.
  final bool running;

  /// Whether bodies can be grabbed and thrown with the pointer.
  final bool enableDrag;

  /// Decides which bodies the pointer may grab when [enableDrag] is on. Return false to leave a body alone (a
  /// body underneath it can then be grabbed instead). Null allows every body that is not static, which can never
  /// be dragged.
  ///
  /// ```dart
  /// PhysicsView(
  ///   engine: engine,
  ///   worldWidth: 400,
  ///   worldHeight: 600,
  ///   canDrag: (body) => body.label == 'piece', // the board and the pegs stay where they are
  /// )
  /// ```
  final bool Function(Body body)? canDrag;

  /// How tightly a dragged body follows the pointer, from near 0 (rubber
  /// band) to 1 (rigid).
  final double dragStiffness;

  /// The game loop to use. Supply one to change the step size or to use a
  /// variable time step; by default a fixed 60 Hz [Runner] is created.
  ///
  /// Keep the runner in a field of your `State`. A runner created inline in
  /// `build` is a new one on every rebuild, and each new runner starts its
  /// clock again, which makes the simulation stutter or run slow.
  ///
  /// Several views of one engine may share a runner: it is advanced once per
  /// frame, and every view gets its callbacks and repaints.
  final Runner? runner;

  /// Called before every engine step with the step length in milliseconds.
  /// Apply forces and run game logic here. Not called while [running] is
  /// false.
  final void Function(double delta)? onBeforeUpdate;

  /// Called once per frame after the engine has been stepped. Not called
  /// while [running] is false.
  final VoidCallback? onTick;

  /// Called when the view is tapped, with the tap position in world units.
  /// A good place to spawn bodies.
  final void Function(Vector position)? onTapWorld;

  /// Called when a body is tapped, with the tap position in world units.
  final void Function(Body body, Vector position)? onTapBody;

  /// Called when a body is tapped twice in quick succession, with the position in world units.
  ///
  /// While this is set, single taps ([onTapWorld], [onTapBody]) are reported a moment later than otherwise: the
  /// view has to wait to see whether a second tap follows. Leave it null if you do not need double taps.
  final void Function(Body body, Vector position)? onDoubleTapBody;

  /// Called for every pointer event over the view (down, move, hover, up and cancel) with the pointer's position
  /// in world units, whatever [fit], [worldLeft] / [worldTop] and the size of the widget are.
  ///
  /// It only listens: dragging bodies, taps and scrolling go on as they would without it. Use it for whatever
  /// else the pointer does in a game.
  ///
  /// ```dart
  /// // A paddle that follows the finger or the mouse. Moving it with `true` makes the move its velocity, so
  /// // that it knocks the ball away instead of passing through it.
  /// PhysicsView(
  ///   engine: engine,
  ///   worldWidth: 400,
  ///   worldHeight: 600,
  ///   enableDrag: false,
  ///   onPointerEvent: (event, position) => pointerX = position.x,
  ///   onBeforeUpdate: (delta) => paddle.setPosition(Vector(pointerX, paddle.position.y), true),
  /// )
  /// ```
  final void Function(PointerEvent event, Vector position)? onPointerEvent;

  /// Called when the user starts dragging a body (a press that then moves;
  /// a plain tap is not a drag).
  final void Function(Body body)? onDragStart;

  /// Called when the user releases a body they were dragging.
  ///
  /// It is also called when the drag is cut short: the body was removed from
  /// the world, [enableDrag] was turned off, or the engine or its world was
  /// replaced. It is not called when the view itself is removed mid-drag.
  final void Function(Body body)? onDragEnd;

  /// Whether bodies and constraints are painted. Turn off to show only the
  /// [children] widgets.
  final bool renderBodies;

  /// Colour painted behind the world, if any.
  final Color? background;

  /// Draw outlines only. See [WorldPainter.wireframes].
  final bool wireframes;

  /// See [WorldPainter.showAngleIndicator].
  final bool showAngleIndicator;

  /// See [WorldPainter.showVelocity].
  final bool showVelocity;

  /// See [WorldPainter.showBounds].
  final bool showBounds;

  /// See [WorldPainter.showSleeping].
  final bool showSleeping;

  /// See [WorldPainter.showCollisions].
  final bool showCollisions;

  /// Fill colour for the bodies that were not given one. Null (the default) draws each in the colour it got from
  /// the palette when it was made. See [WorldPainter.defaultFillStyle].
  final Color? defaultFillStyle;

  /// Outline colour for the bodies that were not given one. See [WorldPainter.defaultStrokeStyle].
  final Color? defaultStrokeStyle;

  /// Colour of constraints without their own `render.strokeStyle`.
  final Color constraintColor;

  /// If set, the body being dragged is filled with this colour.
  final Color? highlightColor;

  /// Replaces the built-in painter. Return a [CustomPainter] that draws the
  /// given engine; pass the given listenable to its `super(repaint: ...)` so
  /// it repaints every frame, and use [WorldTransform.fit] to map world
  /// units to the canvas.
  final CustomPainter Function(Engine engine, Listenable repaint)? painterBuilder;

  /// An optional painter drawn above the world. It paints in the view's own
  /// pixels; to draw in world units use [paintForeground].
  final CustomPainter? foregroundPainter;

  /// Draws behind the bodies, in world units.
  ///
  /// The canvas it is given is already moved and scaled as the bodies are:
  /// a point drawn at `(x, y)` lands where a body at `(x, y)` would, whatever
  /// the [fit], the size of the widget and the [camera] are. `visibleWorld`
  /// is the part of the world the widget shows at the moment (letterbox
  /// margins included), for backgrounds that fill the view or that only draw
  /// what can be seen. It is called on every repaint, so it moves with the
  /// simulation and the camera. The [background] colour, if any, lies
  /// beneath it.
  ///
  /// ```dart
  /// PhysicsView(
  ///   engine: engine,
  ///   worldWidth: 400,
  ///   worldHeight: 600,
  ///   camera: camera,
  ///   // Sky, and a grid that scrolls with the world.
  ///   paintBackground: (canvas, visibleWorld) {
  ///     canvas.drawRect(visibleWorld, Paint()..color = const Color(0xFF0B1020));
  ///     final line = Paint()..color = const Color(0x22FFFFFF);
  ///     for (double x = (visibleWorld.left / 50).floor() * 50; x < visibleWorld.right; x += 50) {
  ///       canvas.drawLine(Offset(x, visibleWorld.top), Offset(x, visibleWorld.bottom), line);
  ///     }
  ///   },
  ///   // A ring around the player, drawn over everything.
  ///   paintForeground: (canvas, visibleWorld) {
  ///     canvas.drawCircle(
  ///       Offset(player.position.x, player.position.y),
  ///       30,
  ///       Paint()
  ///         ..style = PaintingStyle.stroke
  ///         ..color = const Color(0xFFFFD166),
  ///     );
  ///   },
  /// )
  /// ```
  ///
  /// Used together with a [painterBuilder], it is drawn before the custom
  /// painter.
  final void Function(Canvas canvas, Rect visibleWorld)? paintBackground;

  /// Draws over the bodies, in world units: aim lines, health bars, effects.
  /// See [paintBackground] for what it is given. It is drawn beneath the
  /// [children] and the [foregroundPainter].
  final void Function(Canvas canvas, Rect visibleWorld)? paintForeground;

  /// Widgets that follow bodies. See the class documentation.
  final List<BodyWidget> children;

  /// An optional widget stacked above everything else, e.g. a score display.
  final Widget? child;

  @override
  State<PhysicsView> createState() => _PhysicsViewState();
}

class _PhysicsViewState extends State<PhysicsView> with SingleTickerProviderStateMixin {
  /// The views that show an engine, in the order they were put in the tree.
  static final Expando<List<_PhysicsViewState>> _viewsOf = Expando<List<_PhysicsViewState>>('PhysicsViews');

  late final Ticker _ticker;
  late Runner _runner;
  late MouseConstraint _mouse;
  final _FrameNotifier _frame = _FrameNotifier();
  bool _dragAnnounced = false;

  /// Whether this view stepped the engine on the last frame.
  bool _drives = false;

  /// Where the first tap of a double tap went down, in local coordinates.
  Offset _doubleTapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _runner = widget.runner ?? Runner();
    _register(widget.engine);
    _attach();
    _mouse = _createMouse();
    _ticker = createTicker(_onFrame);
    if (widget.running) _ticker.start();
    widget.camera?._attach(this);
  }

  void _register(Engine engine) {
    (_viewsOf[engine] ??= <_PhysicsViewState>[]).add(this);
    engine.on('afterUpdate', _onEngineStepped);
  }

  void _unregister(Engine engine) {
    _viewsOf[engine]?.remove(this);
    engine.off('afterUpdate', _onEngineStepped);
  }

  /// Repaints whenever the engine has moved on, whoever moved it, after letting the camera catch up with it.
  void _onEngineStepped(Map<String, dynamic> event) {
    widget.camera?._afterStep(event['timestamp']);
    _frame.notify();
  }

  /// Repaints when the camera has been moved by hand.
  void _onCameraChanged() => _frame.notify();

  /// The world rectangle the view shows at the moment: its own, or the one its camera is looking at.
  Rect get _visible {
    final PhysicsView view = widget;
    final PhysicsCamera? camera = view.camera;
    if (camera == null) return Rect.fromLTWH(view.worldLeft, view.worldTop, view.worldWidth, view.worldHeight);
    return camera._window(view.worldLeft, view.worldTop, view.worldWidth, view.worldHeight);
  }

  /// The transform that puts [_visible] into a widget of [size].
  WorldTransform _transformFor(Size size) {
    final Rect visible = _visible;
    return WorldTransform.fit(
      size: size,
      worldWidth: visible.width,
      worldHeight: visible.height,
      worldLeft: visible.left,
      worldTop: visible.top,
      fit: widget.fit,
    );
  }

  /// Whether this view is the one that steps the engine: the first of its views that is ticking.
  bool get _isDriver {
    final List<_PhysicsViewState>? views = _viewsOf[widget.engine];
    if (views == null) return false;
    for (int i = 0; i < views.length; i++) {
      if (views[i]._ticker.isTicking) return identical(views[i], this);
    }
    return false;
  }

  void _onFrame(Duration elapsed) {
    if (!_isDriver) {
      _drives = false;
      return;
    }
    if (!_drives) {
      // Taking over from another view, whose ticker counts from another moment.
      _drives = true;
      _runner.reset();
    }
    _runner.tick(elapsed);
  }

  void _attach() {
    // The callbacks go to every view of the engine, not to this one: whichever view ticks the runner, and
    // whichever attached to it last if they share it, each view hears of every step and every frame.
    final Engine engine = widget.engine;
    _runner.attach(engine, onBeforeUpdate: (delta) => _beforeStep(engine, delta), onTick: () => _afterFrame(engine));
  }

  static void _beforeStep(Engine engine, double delta) {
    final List<_PhysicsViewState>? views = _viewsOf[engine];
    if (views == null) return;
    for (int i = 0; i < views.length; i++) {
      final _PhysicsViewState view = views[i];
      view._syncMouse();
      if (view.widget.running) view.widget.onBeforeUpdate?.call(delta);
    }
  }

  static void _afterFrame(Engine engine) {
    final List<_PhysicsViewState>? views = _viewsOf[engine];
    if (views == null) return;
    for (int i = 0; i < views.length; i++) {
      final _PhysicsViewState view = views[i];
      view._frame.notify();
      if (view.widget.running) view.widget.onTick?.call();
    }
  }

  MouseConstraint _createMouse() {
    // A press grabs the body at once (so it stops under the finger), but the
    // drag callbacks only fire once the pointer actually moves: a plain tap
    // is not a drag.
    return MouseConstraint(
        widget.engine.world,
        stiffness: widget.dragStiffness,
        canDrag: (body) => widget.canDrag?.call(body) ?? true,
      )
      ..onEndDrag = (body) {
        if (_dragAnnounced) widget.onDragEnd?.call(body);
        _dragAnnounced = false;
      };
  }

  /// Keeps the pointer constraint on the engine's current world (`engine.world` can be replaced, for a new level)
  /// and lets go of a body that has been removed from it. Not for use while the tree is being built: it may call
  /// the app's `onDragEnd`.
  void _syncMouse() {
    if (!identical(_mouse.world, widget.engine.world)) {
      _mouse.endDrag();
      _mouse = _createMouse();
    } else {
      _mouse.releaseIfBodyRemoved();
    }
  }

  /// Ends the drag from a place where calling out to the app is not allowed (`didUpdateWidget`: the tree is being
  /// built, and an `onDragEnd` that calls `setState` would throw). The app hears of it once the frame is done.
  void _endDragDuringBuild() {
    final Body? body = _mouse.body;
    if (body == null) return;
    final bool announced = _dragAnnounced;
    _dragAnnounced = false;
    _mouse.endDrag();
    if (!announced) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onDragEnd?.call(body);
    });
  }

  @override
  void didUpdateWidget(covariant PhysicsView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final bool engineChanged = !identical(oldWidget.engine, widget.engine);
    if (engineChanged) {
      _unregister(oldWidget.engine);
      _register(widget.engine);
    }
    if (!identical(oldWidget.camera, widget.camera)) {
      oldWidget.camera?._detach(this);
      widget.camera?._attach(this);
    }
    if (engineChanged || !identical(oldWidget.runner, widget.runner)) {
      // Without a runner of the caller's, use our own (a fresh one if the old
      // one was theirs or belonged to the previous engine).
      _runner = widget.runner ?? ((engineChanged || oldWidget.runner != null) ? Runner() : _runner);
      _attach();
      if (_ticker.isActive) {
        _ticker.stop();
        _ticker.start();
      }
    }
    if (engineChanged ||
        oldWidget.dragStiffness != widget.dragStiffness ||
        !identical(_mouse.world, widget.engine.world)) {
      _endDragDuringBuild();
      _mouse = _createMouse();
    }
    if (!widget.enableDrag) _endDragDuringBuild();

    if (widget.running && !_ticker.isActive) {
      _runner.reset();
      _ticker.start();
    } else if (!widget.running && _ticker.isActive) {
      _ticker.stop();
    }

    // Repaint for changes that do not come from a simulation step.
    _frame.notify();
  }

  @override
  void dispose() {
    widget.camera?._detach(this);
    _unregister(widget.engine);
    // Let go without telling the app: its `onDragEnd` may well call `setState`, which is an error while the tree
    // is being taken apart.
    _mouse.onEndDrag = null;
    _mouse.endDrag();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// The transform for the size the view really has (which is not always the one its parent first offered).
  WorldTransform get _transform {
    final RenderObject? box = context.findRenderObject();
    return _transformFor(box is RenderBox && box.hasSize ? box.size : Size.zero);
  }

  void _handlePanDown(DragDownDetails details) {
    _syncMouse();
    _mouse.startDrag(_transform.toWorld(details.localPosition));
    _frame.notify();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    _syncMouse();
    final Body? body = _mouse.body;
    if (body == null) return;
    if (!_dragAnnounced) {
      _dragAnnounced = true;
      widget.onDragStart?.call(body);
    }
    _mouse.updateDrag(_transform.toWorld(details.localPosition));
    _frame.notify();
  }

  void _handlePanEnd() {
    _mouse.endDrag();
    _frame.notify();
  }

  void _handleTapUp(TapUpDetails details) {
    final Vector point = _transform.toWorld(details.localPosition);
    final onTapBody = widget.onTapBody;
    if (onTapBody != null) {
      final List<Body> hits = Query.point(widget.engine.world.allBodies(), point);
      if (hits.isNotEmpty) {
        onTapBody(hits.last, point);
        _frame.notify();
        return;
      }
    }
    widget.onTapWorld?.call(point);
    // Whatever the app did (spawned a body, removed one) should show even while the simulation is paused.
    _frame.notify();
  }

  void _handleDoubleTap() {
    final Vector point = _transform.toWorld(_doubleTapAt);
    final List<Body> hits = Query.point(widget.engine.world.allBodies(), point);
    if (hits.isNotEmpty) widget.onDoubleTapBody?.call(hits.last, point);
    _frame.notify();
  }

  void _handlePointer(PointerEvent event) {
    widget.onPointerEvent?.call(event, _transform.toWorld(event.localPosition));
  }

  CustomPainter _buildPainter() {
    final builder = widget.painterBuilder;
    final CustomPainter? custom = builder == null ? null : builder(widget.engine, _frame);
    if (widget.paintBackground == null && widget.paintForeground == null) {
      return custom ?? _EnginePainter(this, _frame);
    }
    return _LayeredPainter(this, custom, _frame);
  }

  Map<Type, GestureRecognizerFactory> _gestures(bool wantsTap) {
    return <Type, GestureRecognizerFactory>{
      if (widget.enableDrag)
        _GripRecognizer: GestureRecognizerFactoryWithHandlers<_GripRecognizer>(
          () => _GripRecognizer(debugOwner: this),
          (_GripRecognizer grip) {
            grip
              ..isHolding = (() => _mouse.isDragging)
              ..onDown = _handlePanDown
              ..onUpdate = _handlePanUpdate
              ..onEnd = ((_) => _handlePanEnd())
              ..onCancel = _handlePanEnd;
          },
        ),
      if (wantsTap)
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(debugOwner: this),
          (TapGestureRecognizer tap) => tap.onTapUp = _handleTapUp,
        ),
      if (widget.onDoubleTapBody != null)
        DoubleTapGestureRecognizer: GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
          () => DoubleTapGestureRecognizer(debugOwner: this),
          (DoubleTapGestureRecognizer doubleTap) {
            doubleTap
              ..onDoubleTapDown = ((details) => _doubleTapAt = details.localPosition)
              ..onDoubleTap = _handleDoubleTap;
          },
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final bool wantsTap = widget.onTapWorld != null || widget.onTapBody != null;
    final bool wantsGestures = widget.enableDrag || wantsTap || widget.onDoubleTapBody != null;
    final void Function(PointerEvent event)? onPointer = widget.onPointerEvent == null ? null : _handlePointer;

    // The same widgets whatever is switched on, so that turning dragging or a callback on or off never moves the
    // children to another place in the tree (which would throw their state away).
    return WorldBox(
      worldWidth: widget.worldWidth,
      worldHeight: widget.worldHeight,
      child: ClipRect(
        child: Listener(
          behavior: onPointer != null ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
          onPointerDown: onPointer,
          onPointerMove: onPointer,
          onPointerHover: onPointer,
          onPointerUp: onPointer,
          onPointerCancel: onPointer,
          child: RawGestureDetector(
            behavior: wantsGestures ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
            gestures: _gestures(wantsTap),
            child: Stack(
              // Nothing here depends on the reading direction: do not ask for one.
              alignment: Alignment.topLeft,
              fit: StackFit.expand,
              children: [
                if (widget.renderBodies ||
                    widget.painterBuilder != null ||
                    widget.background != null ||
                    widget.foregroundPainter != null ||
                    widget.paintBackground != null ||
                    widget.paintForeground != null)
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _buildPainter(),
                      foregroundPainter: widget.foregroundPainter,
                      isComplex: true,
                      willChange: widget.running,
                    ),
                  ),
                if (widget.children.isNotEmpty)
                  Flow(delegate: _BodyFlowDelegate(this, _frame), children: widget.children),
                if (widget.child != null) widget.child!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The recognizer behind the built-in drag: a pan that belongs to the pointer that grabbed a body.
///
/// - Only that pointer moves the body. A plain pan recognizer follows whichever finger went down last, so a second
///   finger would pull the body across the view.
/// - A press that grabs nothing is given up at once, so that a scroll view around the `PhysicsView` scrolls.
/// - A press that grabs a body claims the gesture as soon as the pointer has moved as far as a tap allows, before
///   a scroll view would take it.
/// - Scrolling with two fingers on a trackpad is not a drag.
class _GripRecognizer extends PanGestureRecognizer {
  _GripRecognizer({super.debugOwner})
    : super(
        supportedDevices: const <PointerDeviceKind>{
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.unknown,
        },
      ) {
    // The first movement that is reported takes the body to where the pointer is, not to where the pointer was
    // when the gesture was told apart from a tap.
    dragStartBehavior = DragStartBehavior.down;
  }

  /// Whether the press that just went down grabbed a body.
  bool Function() isHolding = () => false;

  int? _pointer;

  @override
  bool isPointerAllowed(PointerEvent event) {
    return (_pointer == null || _pointer == event.pointer) && super.isPointerAllowed(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointer = event.pointer;
    // Reports the press (`onDown`), on which the view grabs the body under the pointer, if there is one.
    super.addAllowedPointer(event);
    if (!isHolding()) resolve(GestureDisposition.rejected);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) {
    return globalDistanceMoved.abs() > computeHitSlop(pointerDeviceKind, gestureSettings);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    super.didStopTrackingLastPointer(pointer);
  }
}

/// A widget that follows a [Body] inside a [PhysicsView].
///
/// The [child] is centred on the body's position and rotated to its angle
/// every frame. There are two ways to pair a widget with a body:
///
/// - [BodyWidget.new] takes a body you made. Give it the size of the widget.
/// - [BodyWidget.auto] makes the body for you, the size the widget turns out
///   to have, and takes it out of the world again when the widget goes.
///
/// ```dart
/// PhysicsView(
///   engine: engine,
///   worldWidth: 400,
///   worldHeight: 600,
///   renderBodies: false,
///   children: [
///     // A body of your own: 120 x 40, like the widget.
///     BodyWidget(body: chipBody, child: const SizedBox(width: 120, height: 40, child: Chip(label: Text('Flutter')))),
///     // No body, no sizes: whatever the chip measures, a body of that size is dropped at (200, 0).
///     BodyWidget.auto(position: Vector(200, 0), child: const Chip(label: Text('Dart'))),
///   ],
/// )
/// ```
class BodyWidget extends StatelessWidget {
  /// Creates a widget that follows [body].
  const BodyWidget({super.key, required Body body, required this.child})
    : _given = body,
      position = null,
      shape = BodyWidgetShape.rectangle,
      options = null,
      onBodyCreated = null;

  /// Creates a widget that gets a body of its own, made to its size.
  ///
  /// When the widget has been laid out, the view makes a body the size of
  /// the widget (in world units: one unit to the logical pixel, before the
  /// view scales the world) with its centre at [position], adds it to the
  /// engine's world, and from then on moves the widget with it. The widget
  /// is not shown before its body exists, one frame after it is first built.
  ///
  /// - [shape]: a rectangle (the default), a circle as wide as the shorter
  ///   side of the widget, or a stadium (a rectangle with rounded ends).
  /// - [options]: the material and state of the body, as for `Bodies.*`:
  ///   `restitution`, `friction`, `angle`, `velocity`, `isStatic`, `label`...
  /// - [onBodyCreated]: called once with the body, to keep it for applying
  ///   forces, attaching constraints or recognising it in collisions.
  ///
  /// If the widget changes size (its text changes, it is rebuilt larger),
  /// the body is resized to match: it stays the same body, in the same
  /// place, keeping its velocity. When the widget is removed from the tree,
  /// the body is removed from the world.
  ///
  /// ```dart
  /// // Tags that rain down and pile up, each as large as its text.
  /// children: [
  ///   for (final (int i, String tag) in tags.indexed)
  ///     BodyWidget.auto(
  ///       key: ValueKey(tag),
  ///       position: Vector(60.0 + 70 * (i % 5), -40.0 * i),
  ///       shape: BodyWidgetShape.stadium,
  ///       options: BodyOptions(restitution: 0.3),
  ///       child: Chip(label: Text(tag)),
  ///     ),
  /// ]
  /// ```
  ///
  /// Give each such widget a [key] if the list of children can change, as
  /// for any widget that has state, so that each keeps its own body.
  const BodyWidget.auto({
    super.key,
    required Vector this.position,
    this.shape = BodyWidgetShape.rectangle,
    this.options,
    this.onBodyCreated,
    required this.child,
  }) : _given = null;

  final Body? _given;

  /// The body whose position and rotation the [child] follows.
  ///
  /// For a widget made with [BodyWidget.auto] this is the body the view made
  /// for it. It does not exist until the widget has been laid out once, and
  /// asking for it before then throws a [StateError]: use [onBodyCreated] to
  /// be told when it is there.
  Body get body {
    final Body? body = _current;
    if (body == null) throw StateError('The body of this BodyWidget.auto has not been made yet: see onBodyCreated');
    return body;
  }

  /// Where the centre of the body is put when it is made, for a widget made
  /// with [BodyWidget.auto]. Later changes are ignored: from then on the
  /// body moves by itself.
  final Vector? position;

  /// The shape of the body made by [BodyWidget.auto].
  final BodyWidgetShape shape;

  /// The options of the body made by [BodyWidget.auto].
  final BodyOptions? options;

  /// Called with the body made by [BodyWidget.auto], once, when it has been
  /// added to the world.
  final void Function(Body body)? onBodyCreated;

  /// The widget to show.
  final Widget child;

  /// The bodies made for the widgets of [BodyWidget.auto], by widget.
  static final Expando<Body> _made = Expando<Body>('BodyWidget.auto');

  /// The body this widget follows at the moment, if it has one yet.
  Body? get _current => _given ?? _made[this];

  @override
  Widget build(BuildContext context) => position == null ? child : _AutoBody(this);
}

/// The shape of the body that [BodyWidget.auto] makes for a widget.
enum BodyWidgetShape {
  /// A rectangle the size of the widget.
  rectangle,

  /// A circle whose diameter is the shorter side of the widget. For round
  /// widgets: avatars, badges, balls.
  circle,

  /// A rectangle the size of the widget with fully rounded ends, like a
  /// chip or a pill-shaped button.
  stadium,
}

/// Makes and looks after the body of a [BodyWidget.auto].
class _AutoBody extends StatefulWidget {
  const _AutoBody(this.owner);

  /// The widget in the view's list of children that this body is for.
  final BodyWidget owner;

  @override
  State<_AutoBody> createState() => _AutoBodyState();
}

class _AutoBodyState extends State<_AutoBody> {
  Body? _body;

  /// The world the body was added to.
  Composite? _world;

  /// The size the body was last made or resized for, and the one the widget has now.
  Size? _fitted, _measured;
  bool _scheduled = false;

  void _onSize(Size size) {
    _measured = size;
    if (_scheduled || size == _fitted) return;
    _scheduled = true;
    // After the frame: adding a body tells the world's listeners, who may well want to call setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _fit();
    });
  }

  void _fit() {
    final Size? size = _measured;
    final _PhysicsViewState? view = context.findAncestorStateOfType<_PhysicsViewState>();
    if (size == null || size.isEmpty || view == null) return;

    final Body? body = _body;
    if (body == null) {
      final BodyWidget owner = widget.owner;
      final Body made = _create(owner, size);
      _body = made;
      _fitted = size;
      _world = view.widget.engine.world..add(made);
      BodyWidget._made[owner] = made;
      owner.onBodyCreated?.call(made);
    } else if (size != _fitted) {
      final Size from = _fitted!;
      if (widget.owner.shape == BodyWidgetShape.circle) {
        final double ratio = size.shortestSide / from.shortestSide;
        body.scale(ratio, ratio);
      } else {
        // Scaled as it lies: about its own centre, along its own sides.
        final double angle = body.angle;
        if (angle != 0) body.setAngle(0);
        body.scale(size.width / from.width, size.height / from.height);
        if (angle != 0) body.setAngle(angle);
      }
      _fitted = size;
    }
    view._frame.notify();
  }

  static Body _create(BodyWidget owner, Size size) {
    final Vector at = owner.position!;
    final BodyOptions? options = owner.options;
    switch (owner.shape) {
      case BodyWidgetShape.circle:
        return Bodies.circle(at.x, at.y, size.shortestSide / 2, options);
      case BodyWidgetShape.stadium:
        final BodyOptions rounded =
            (options?.copy() ?? BodyOptions())..chamfer = ChamferOptions(radius: [size.shortestSide / 2]);
        return Bodies.rectangle(at.x, at.y, size.width, size.height, rounded);
      case BodyWidgetShape.rectangle:
        return Bodies.rectangle(at.x, at.y, size.width, size.height, options);
    }
  }

  @override
  void dispose() {
    final Body? body = _body;
    if (body != null) _world?.remove(body);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The view finds the body by the widget in its list, which is a new one after every rebuild of the view.
    final Body? body = _body;
    if (body != null) BodyWidget._made[widget.owner] = body;
    return _Measured(onSize: _onSize, child: widget.owner.child);
  }
}

/// Reports the size its child is laid out at, whenever that changes.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onSize, super.child});

  final void Function(Size size) onSize;

  @override
  _RenderMeasured createRenderObject(BuildContext context) => _RenderMeasured(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onSize);

  void Function(Size size) onSize;
  Size? _reported;

  @override
  void performLayout() {
    super.performLayout();
    if (size != _reported) {
      _reported = size;
      onSize(size);
    }
  }
}

class _FrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Paints the engine's current state. Reads the body lists at paint time so
/// the widget does not have to rebuild every frame.
class _EnginePainter extends CustomPainter {
  _EnginePainter(this.state, Listenable? repaint, {this.paintsBackground = true}) : super(repaint: repaint);

  final _PhysicsViewState state;

  /// Whether the view's background colour is this painter's to draw (it is not when something has to be drawn
  /// between the colour and the bodies).
  final bool paintsBackground;

  @override
  void paint(Canvas canvas, Size size) {
    final PhysicsView view = state.widget;
    final Engine engine = view.engine;
    final Rect visible = state._visible;

    WorldPainter(
      bodies: view.renderBodies ? engine.world.allBodies() : const <Body>[],
      constraints: view.renderBodies ? engine.world.allConstraints() : const [],
      worldWidth: visible.width,
      worldHeight: visible.height,
      worldLeft: visible.left,
      worldTop: visible.top,
      fit: view.fit,
      background: paintsBackground ? view.background : null,
      wireframes: view.wireframes,
      showAngleIndicator: view.showAngleIndicator,
      showVelocity: view.showVelocity,
      showBounds: view.showBounds,
      showSleeping: view.showSleeping,
      showCollisions: view.showCollisions,
      pairs: view.showCollisions ? engine.pairs.list : const [],
      defaultFillStyle: view.defaultFillStyle,
      defaultStrokeStyle: view.defaultStrokeStyle,
      constraintColor: view.constraintColor,
      highlightedBody: view.highlightColor != null ? state._mouse.body : null,
      highlightColor: view.highlightColor ?? const Color(0xFFFFD166),
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _EnginePainter oldDelegate) => true;
}

/// Paints what the app draws in world units under and over the bodies, with the bodies (or the app's own painter
/// for them) in between.
class _LayeredPainter extends CustomPainter {
  _LayeredPainter(this.state, this.custom, Listenable repaint)
    : _bodies = _EnginePainter(state, null, paintsBackground: false),
      super(repaint: repaint);

  final _PhysicsViewState state;

  /// The painter from `painterBuilder`, if the view has one.
  final CustomPainter? custom;

  final _EnginePainter _bodies;

  @override
  void paint(Canvas canvas, Size size) {
    final PhysicsView view = state.widget;
    final WorldTransform transform = state._transformFor(size);
    final Vector topLeft = transform.toWorld(Offset.zero),
        bottomRight = transform.toWorld(size.bottomRight(Offset.zero));
    final Rect visibleWorld = Rect.fromLTRB(topLeft.x, topLeft.y, bottomRight.x, bottomRight.y);

    void inWorldUnits(void Function(Canvas canvas, Rect visibleWorld)? draw, {Color? colour}) {
      if (draw == null && colour == null) return;
      canvas.save();
      canvas.translate(transform.offsetX, transform.offsetY);
      canvas.scale(transform.scaleX, transform.scaleY);
      if (colour != null) canvas.drawRect(state._visible, Paint()..color = colour);
      draw?.call(canvas, visibleWorld);
      canvas.restore();
    }

    // The background colour belongs under what the app draws behind the bodies. With a painter of the app's own
    // there is no colour of ours to draw: that painter decides.
    inWorldUnits(view.paintBackground, colour: custom == null ? view.background : null);
    (custom ?? _bodies).paint(canvas, size);
    inWorldUnits(view.paintForeground);
  }

  @override
  bool shouldRepaint(covariant _LayeredPainter oldDelegate) => true;
}

/// Positions each [BodyWidget] on its body.
class _BodyFlowDelegate extends FlowDelegate {
  _BodyFlowDelegate(this.state, Listenable repaint) : super(repaint: repaint);

  final _PhysicsViewState state;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    final PhysicsView view = state.widget;
    final WorldTransform transform = state._transformFor(context.size);

    final int count = context.childCount < view.children.length ? context.childCount : view.children.length;
    for (int i = 0; i < count; i++) {
      // A widget that is still waiting for its body is not shown: there is nowhere to show it yet.
      final Body? body = view.children[i]._current;
      if (body == null) continue;
      final Size childSize = context.getChildSize(i) ?? Size.zero;
      context.paintChild(i, transform: bodyMatrix(body, childSize, transform));
    }
  }

  @override
  bool shouldRepaint(covariant _BodyFlowDelegate oldDelegate) => true;
}

/// Returns the matrix that paints a widget of [childSize] centred on [body]
/// and rotated with it, under the world-to-widget [transform].
Matrix4 bodyMatrix(Body body, Size childSize, WorldTransform transform) {
  final double cos = math.cos(body.angle);
  final double sin = math.sin(body.angle);
  final double sx = transform.scaleX;
  final double sy = transform.scaleY;

  // Linear part: world scale applied after the body's rotation.
  final double a = sx * cos, b = sy * sin; // first column
  final double c = -sx * sin, d = sy * cos; // second column

  final Offset centre = transform.toLocal(body.position);
  final double hw = childSize.width / 2, hh = childSize.height / 2;
  final double tx = centre.dx - (a * hw + c * hh);
  final double ty = centre.dy - (b * hw + d * hh);

  return Matrix4(a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1);
}

/// Moves, zooms and shakes the window a [PhysicsView] shows of its world.
///
/// Give one to `PhysicsView(camera: ...)` and the view shows what the camera
/// looks at instead of a fixed rectangle. The view listens to the camera, so
/// moving it repaints the view without rebuilding it or the widgets in it.
///
/// ```dart
/// class _LevelState extends State<Level> {
///   final camera = PhysicsCamera();
///
///   @override
///   void initState() {
///     super.initState();
///     // Keep the player in the middle 80 x 60 of the view, a little ahead of where it is going,
///     // easing after it, and never show anything outside the level.
///     camera.follow(
///       player,
///       lookAhead: 10,
///       smoothing: 0.9,
///       deadZone: const Size(80, 60),
///       bounds: Bounds.fromLTRB(0, 0, 4000, 600),
///     );
///   }
///
///   @override
///   void dispose() {
///     camera.dispose();
///     super.dispose();
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600, camera: camera);
///   }
/// }
/// ```
///
/// The view's `worldWidth` and `worldHeight` are how much of the world is
/// seen at a [zoom] of 1; its `worldLeft` and `worldTop` are where the camera
/// starts if it is given no [position]. Positions and sizes are in world
/// units.
///
/// - [lookAt] and [position] move the camera at once; [follow] makes it track
///   a body, after every engine step.
/// - [zoom] enlarges (above 1) or shrinks what is shown, about the centre.
/// - [shake] rattles the picture for a moment: an impact, an explosion.
/// - [screenToWorld] and [worldToScreen] convert between the view's own
///   pixels and the world as it is shown right now; [visibleWorld] is the
///   rectangle on show.
class PhysicsCamera extends ChangeNotifier {
  /// Creates a camera.
  ///
  /// Without a [position] it starts on the rectangle of the view it is given
  /// to. [random] is the source of the [shake]: pass a seeded one for a shake
  /// that is the same on every run.
  PhysicsCamera({Vector? position, double zoom = 1, math.Random? random})
    : _position = position == null ? null : Vector(position.x, position.y),
      _zoom = zoom > 0 ? zoom : 1,
      _random = random ?? math.Random();

  final math.Random _random;
  final List<_PhysicsViewState> _views = <_PhysicsViewState>[];

  Vector? _position;
  double _zoom;
  Bounds? _bounds;

  Body? _target;
  double _lookAhead = 0;
  double _smoothing = 0;
  Size _deadZone = Size.zero;

  double _shake = 0, _shakeDecay = 0.85, _shakeX = 0, _shakeY = 0;

  /// The rectangle of the view the camera was last given to: what it shows at a zoom of 1 with no position.
  double _homeLeft = 0, _homeTop = 0, _homeWidth = 0, _homeHeight = 0;

  /// The engine time of the step the camera last caught up with.
  Object? _lastStep;

  /// The world point in the middle of the view, or null while the camera
  /// still sits on the view's own rectangle.
  ///
  /// Setting it moves the camera at once (within [bounds]). A camera that is
  /// following a body moves on from there at the next step.
  Vector? get position => _position == null ? null : Vector(_position!.x, _position!.y);
  set position(Vector? value) {
    if (value == null) {
      if (_position == null) return;
      _position = null;
    } else {
      if (_position != null && _position!.x == value.x && _position!.y == value.y) return;
      _position = Vector(value.x, value.y);
      _keepInBounds();
    }
    notifyListeners();
  }

  /// How much the view is enlarged: 1 shows the view's `worldWidth` by
  /// `worldHeight`, 2 shows half as much in each direction at twice the
  /// size, 0.5 twice as much at half the size. Must be greater than 0.
  double get zoom => _zoom;
  set zoom(double value) {
    if (!(value > 0) || value == _zoom) return;
    _zoom = value;
    _keepInBounds();
    notifyListeners();
  }

  /// A rectangle of the world that the camera never shows beyond: the edges
  /// of a level. Where the view is larger than the rectangle, the rectangle
  /// is centred in it. Null for no limit.
  Bounds? get bounds => _bounds;
  set bounds(Bounds? value) {
    _bounds = value;
    if (_keepInBounds()) notifyListeners();
  }

  /// The body the camera is following, or null.
  Body? get target => _target;

  /// Moves the camera so that [point] is in the middle of the view, at once.
  ///
  /// ```dart
  /// camera.lookAt(Vector(1200, 300)); // cut to the boss room
  /// ```
  void lookAt(Vector point) => position = point;

  /// Makes the camera track [body]. The view moves the camera after every
  /// engine step; nothing has to be rebuilt.
  ///
  /// - [lookAhead]: aim this many steps ahead of the body along its
  ///   velocity, to show more of where it is going. 0 aims at the body.
  /// - [smoothing]: how much of the remaining way the camera puts off at
  ///   each step, from 0 (it is there at once) towards 1 (it eases after the
  ///   body; 0.9 is a soft follow).
  /// - [deadZone]: a box of this size, in world units, in the middle of the
  ///   view, inside which the body may move without the camera moving at
  ///   all.
  /// - [bounds]: sets [PhysicsCamera.bounds], if given.
  ///
  /// ```dart
  /// camera.follow(car, lookAhead: 12, smoothing: 0.85);
  /// ```
  void follow(Body body, {double lookAhead = 0, double smoothing = 0, Size deadZone = Size.zero, Bounds? bounds}) {
    _target = body;
    _lookAhead = lookAhead;
    _smoothing = smoothing.clamp(0.0, 0.999).toDouble();
    _deadZone = deadZone;
    if (bounds != null) _bounds = bounds;
  }

  /// Stops following. The camera stays where it is.
  void stopFollowing() => _target = null;

  /// Shakes the picture: for a few steps the view is shown up to [amount]
  /// world units off, less at every step. A second shake while one is going
  /// on takes the larger of the two.
  ///
  /// [decay] is the share of the shake left after each step (0.85 dies away
  /// in about half a second).
  ///
  /// ```dart
  /// engine.onCollisionStart((pairs) => camera.shake(6));
  /// ```
  void shake(double amount, {double decay = 0.85}) {
    if (!(amount > _shake)) return;
    _shake = amount;
    _shakeDecay = decay.clamp(0.0, 0.99).toDouble();
  }

  /// Advances the following and the shake by one step.
  ///
  /// A `PhysicsView` calls this after every step of its engine. Call it
  /// yourself, once per step, only if you use the camera without one.
  void update() {
    bool changed = false;

    final Body? body = _target;
    if (body != null) {
      final Vector centre = _position ?? Vector(_homeLeft + _homeWidth / 2, _homeTop + _homeHeight / 2);
      final double aimX = body.position.x + body.velocity.x * _lookAhead;
      final double aimY = body.position.y + body.velocity.y * _lookAhead;
      // Where the centre has to be for the aim to be inside the dead zone: nowhere else, if it already is.
      final double halfWidth = _deadZone.width / 2, halfHeight = _deadZone.height / 2;
      final double wantX = centre.x + _beyond(aimX - centre.x, halfWidth);
      final double wantY = centre.y + _beyond(aimY - centre.y, halfHeight);
      final double nextX = centre.x + (wantX - centre.x) * (1 - _smoothing);
      final double nextY = centre.y + (wantY - centre.y) * (1 - _smoothing);
      if (_position == null || nextX != centre.x || nextY != centre.y) {
        _position = Vector(nextX, nextY);
        changed = true;
      }
      if (_keepInBounds()) changed = true;
    }

    if (_shake > 0) {
      _shakeX = (_random.nextDouble() * 2 - 1) * _shake;
      _shakeY = (_random.nextDouble() * 2 - 1) * _shake;
      _shake *= _shakeDecay;
      if (_shake < 0.05) _shake = 0;
      changed = true;
    } else if (_shakeX != 0 || _shakeY != 0) {
      _shakeX = 0;
      _shakeY = 0;
      changed = true;
    }

    if (changed) notifyListeners();
  }

  /// How far [offset] lies outside the range from -[half] to [half].
  static double _beyond(double offset, double half) {
    if (offset > half) return offset - half;
    if (offset < -half) return offset + half;
    return 0;
  }

  /// Brings the position back inside [bounds], and returns whether it had to.
  bool _keepInBounds() {
    final Bounds? limit = _bounds;
    final Vector? centre = _position;
    if (limit == null || centre == null) return false;
    final double width = _homeWidth / _zoom, height = _homeHeight / _zoom;
    final double x = _within(centre.x, limit.min.x, limit.max.x, width);
    final double y = _within(centre.y, limit.min.y, limit.max.y, height);
    if (x == centre.x && y == centre.y) return false;
    centre
      ..x = x
      ..y = y;
    return true;
  }

  /// The place nearest to [centre] at which a window of [size] lies between [min] and [max], or the middle
  /// between them if the window is the larger.
  static double _within(double centre, double min, double max, double size) {
    if (max - min <= size) return (min + max) / 2;
    if (centre < min + size / 2) return min + size / 2;
    if (centre > max - size / 2) return max - size / 2;
    return centre;
  }

  /// The world rectangle shown by a view whose own rectangle is the one given.
  Rect _window(double left, double top, double width, double height) {
    if (left != _homeLeft || top != _homeTop || width != _homeWidth || height != _homeHeight) {
      _homeLeft = left;
      _homeTop = top;
      _homeWidth = width;
      _homeHeight = height;
      _keepInBounds();
    }
    final double shownWidth = width / _zoom, shownHeight = height / _zoom;
    final double centreX = _position?.x ?? left + width / 2, centreY = _position?.y ?? top + height / 2;
    return Rect.fromLTWH(
      centreX - shownWidth / 2 + _shakeX,
      centreY - shownHeight / 2 + _shakeY,
      shownWidth,
      shownHeight,
    );
  }

  void _attach(_PhysicsViewState view) {
    _views.add(view);
    addListener(view._onCameraChanged);
    final PhysicsView widget = view.widget;
    _window(widget.worldLeft, widget.worldTop, widget.worldWidth, widget.worldHeight);
  }

  void _detach(_PhysicsViewState view) {
    _views.remove(view);
    removeListener(view._onCameraChanged);
  }

  /// Called by each view of the camera after a step of its engine: once per step is enough.
  void _afterStep(Object? step) {
    if (step != null && step == _lastStep) return;
    _lastStep = step;
    update();
  }

  /// The world rectangle on show in the view the camera was given to, the
  /// shake included. Before the camera has a view it is empty.
  ///
  /// ```dart
  /// final onScreen = Query.region(bodies, Bounds.fromLTRB(
  ///   camera.visibleWorld.left, camera.visibleWorld.top, camera.visibleWorld.right, camera.visibleWorld.bottom));
  /// ```
  Rect get visibleWorld {
    if (_views.isEmpty) return Rect.fromLTWH(_position?.x ?? 0, _position?.y ?? 0, 0, 0);
    final WorldTransform transform = _views.last._transform;
    final RenderObject? box = _views.last.context.findRenderObject();
    final Size size = box is RenderBox && box.hasSize ? box.size : Size.zero;
    final Vector topLeft = transform.toWorld(Offset.zero),
        bottomRight = transform.toWorld(size.bottomRight(Offset.zero));
    return Rect.fromLTRB(topLeft.x, topLeft.y, bottomRight.x, bottomRight.y);
  }

  /// The transform between the view's own coordinates and the world, as the
  /// camera shows it right now. For custom painters that draw over the view.
  ///
  /// Refers to the view the camera was given to (the latest, if several).
  /// Before it has one, world and view coordinates are taken to be the same.
  WorldTransform get transform {
    if (_views.isEmpty) return const WorldTransform(scaleX: 1, scaleY: 1, offsetX: 0, offsetY: 0);
    return _views.last._transform;
  }

  /// Converts a position in the view (for example `details.localPosition`
  /// of a gesture on it) to the world position shown there right now.
  ///
  /// ```dart
  /// final Vector aim = camera.screenToWorld(details.localPosition);
  /// ```
  Vector screenToWorld(Offset local) => transform.toWorld(local);

  /// Converts a world position to where it is drawn in the view right now.
  ///
  /// ```dart
  /// final Offset label = camera.worldToScreen(enemy.position); // put a name tag there
  /// ```
  Offset worldToScreen(Vector world) => transform.toLocal(world);
}
