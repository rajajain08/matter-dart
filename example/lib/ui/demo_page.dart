import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/demo.dart';
import '../core/demo_session.dart';
import '../core/scene_kit.dart';
import '../core/world_dimensions.dart';
import 'app_routes.dart';
import 'demo_controls.dart';
import 'demo_stage.dart';
import 'project_about.dart';

/// One scene, full screen, with its controls.
///
/// The stage is a `PhysicsView` (inside [DemoStage]) that steps and paints
/// the scene by itself, so this page only rebuilds when a control changes;
/// the stats read-out updates through a `ValueNotifier` a few times a second.
class DemoPage extends StatefulWidget {
  const DemoPage({super.key, required this.demo});

  final Demo demo;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  static const List<double> _speedCycle = <double>[1, 0.5, 0.25];
  static const String _defaultHint = 'Drag bodies to throw them, tap to add one';

  late DemoSession _session;
  bool _started = false;

  bool _paused = false;

  // What the speed and gravity controls show. Both mirror the engine, because a scene is free to change
  // `engine.timing.timeScale` and `engine.gravity` itself: see [_syncWithEngine].
  double _timeScale = 1;
  GravityChoice _gravity = GravityChoice.down;

  /// The speed the user chose, if any. It carries over a reset.
  double? _pickedTimeScale;

  DebugView _view = const DebugView();
  bool? _panelOpen;
  bool _touched = false;

  final ValueNotifier<DemoStats> _stats = ValueNotifier<DemoStats>(const DemoStats());
  Duration? _windowStart;
  int _frames = 0;
  double _stepMsSum = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The scene is built for a portrait or a landscape world depending on the
    // screen, and rebuilt if a resize crosses the threshold.
    final WorldLayout layout = WorldLayout.forScreenWidth(MediaQuery.sizeOf(context).width);
    if (!_started || _session.layout != layout) _start(layout);
  }

  @override
  void dispose() {
    _session.dispose();
    _stats.dispose();
    super.dispose();
  }

  /// Builds a fresh run of the scene. A speed the user picked and the debug
  /// view carry over; gravity goes back to the scene's own.
  void _start(WorldLayout layout) {
    if (_started) _session.dispose();
    _session = DemoSession(widget.demo, layout: layout);
    _started = true;
    final double? picked = _pickedTimeScale;
    if (picked != null) _session.engine.timing.timeScale = picked;
    _timeScale = _session.engine.timing.timeScale;
    _gravity = _directionOf(_session.engine.gravity);
    _touched = false;
    _windowStart = null;
    _publishStats();
  }

  /// Brings the speed and gravity controls in line with the engine, in case
  /// the scene (or a tap handled by it) has changed them.
  void _syncWithEngine() {
    if (!mounted) return;
    final double timeScale = _session.engine.timing.timeScale;
    final GravityChoice gravity = _directionOf(_session.engine.gravity);
    if (timeScale == _timeScale && gravity == _gravity) return;
    setState(() {
      _timeScale = timeScale;
      _gravity = gravity;
    });
  }

  /// The direction [gravity] mostly points in.
  static GravityChoice _directionOf(EngineGravityOptions gravity) {
    if (gravity.scale == 0 || (gravity.x == 0 && gravity.y == 0)) return GravityChoice.off;
    if (gravity.x.abs() > gravity.y.abs()) return gravity.x > 0 ? GravityChoice.right : GravityChoice.left;
    return gravity.y > 0 ? GravityChoice.down : GravityChoice.up;
  }

  void _reset() => setState(() => _start(_session.layout));

  void _togglePause() {
    setState(() => _paused = !_paused);
    _windowStart = null;
    _publishStats();
  }

  /// Advances exactly one engine update while paused.
  void _step() {
    if (!_paused) return;
    setState(() => _session.step()); // the rebuild makes PhysicsView repaint
    _publishStats(stepMs: _session.engine.timing.lastElapsed);
  }

  void _setTimeScale(double value) {
    _pickedTimeScale = value;
    _session.engine.timing.timeScale = value;
    setState(() => _timeScale = value);
  }

  void _cycleSpeed() {
    final int index = _speedCycle.indexOf(_timeScale);
    _setTimeScale(_speedCycle[(index + 1) % _speedCycle.length]);
  }

  /// Points the engine's gravity in the direction of [choice];
  /// [GravityChoice.scene] restores what the scene started with.
  void _setGravity(GravityChoice choice) {
    final EngineGravityOptions scene = _session.sceneGravity;
    final EngineGravityOptions gravity = _session.engine.gravity;
    // Keep the scene's strength; a zero-gravity scene gets the engine default.
    final bool sceneHasGravity = scene.scale != 0 && (scene.x != 0 || scene.y != 0);
    final double strength = sceneHasGravity ? Vector(scene.x, scene.y).magnitude() : 1;
    gravity.scale = sceneHasGravity ? scene.scale : 0.001;

    switch (choice) {
      case GravityChoice.scene:
        gravity
          ..x = scene.x
          ..y = scene.y
          ..scale = scene.scale;
      case GravityChoice.left:
        gravity
          ..x = -strength
          ..y = 0;
      case GravityChoice.right:
        gravity
          ..x = strength
          ..y = 0;
      case GravityChoice.up:
        gravity
          ..x = 0
          ..y = -strength;
      case GravityChoice.down:
        gravity
          ..x = 0
          ..y = strength;
      case GravityChoice.off:
        gravity
          ..x = 0
          ..y = 0;
    }

    // Sleeping bodies would not notice that "down" has moved.
    for (final body in _session.world.allBodies()) {
      if (body.isSleeping) Sleeping.set(body, false);
    }
    setState(() => _gravity = _directionOf(gravity));
  }

  void _toggleGravity() {
    if (_directionOf(_session.engine.gravity) != GravityChoice.off) {
      _setGravity(GravityChoice.off);
      return;
    }
    final EngineGravityOptions scene = _session.sceneGravity;
    final bool sceneHasGravity = scene.scale != 0 && (scene.x != 0 || scene.y != 0);
    _setGravity(sceneHasGravity ? GravityChoice.scene : GravityChoice.down);
  }

  /// Samples the frame rate and step time, and publishes them 4 times a second.
  void _onTick() {
    final Duration now = SchedulerBinding.instance.currentFrameTimeStamp;
    final Duration? start = _windowStart;
    if (start == null) {
      _windowStart = now;
      _frames = 0;
      _stepMsSum = 0;
      return;
    }
    _frames++;
    _stepMsSum += _session.engine.timing.lastElapsed;
    final int micros = (now - start).inMicroseconds;
    if (micros >= 250000) {
      _publishStats(fps: _frames * 1e6 / micros, stepMs: _stepMsSum / _frames);
      _syncWithEngine();
      _windowStart = now;
      _frames = 0;
      _stepMsSum = 0;
    }
  }

  void _publishStats({double? fps, double? stepMs}) {
    int sleeping = 0;
    final List<Body> bodies = _session.world.allBodies();
    for (final body in bodies) {
      if (body.isSleeping) sleeping++;
    }
    _stats.value = DemoStats(
      bodies: bodies.length,
      fps: fps ?? _stats.value.fps,
      stepMs: stepMs ?? _stats.value.stepMs,
      sleeping: sleeping,
    );
  }

  void _back() {
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.home);
    }
  }

  Future<void> _viewSource() async {
    final messenger = ScaffoldMessenger.of(context);
    final bool opened = await launchUrl(Uri.parse(widget.demo.sourceUrl), mode: LaunchMode.externalApplication);
    if (!opened) messenger.showSnackBar(const SnackBar(content: Text('Could not open the source link')));
  }

  Future<void> _copyLink() async {
    final messenger = ScaffoldMessenger.of(context);
    final String link =
        kIsWeb
            ? Uri.base.replace(fragment: widget.demo.route).toString()
            : '${ProjectAbout.siteUrl}/#${widget.demo.route}';
    await Clipboard.setData(ClipboardData(text: link));
    messenger.showSnackBar(SnackBar(content: Text('Copied $link'), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final Demo demo = widget.demo;
    final Size screen = MediaQuery.sizeOf(context);
    // The controls go beside the stage when there is width to spare (desktops, phones held sideways)
    // and under it otherwise.
    final bool sidePanel = screen.width >= 900 || (screen.width > screen.height && screen.width >= 640);
    final bool panelOpen = _panelOpen ?? (screen.width >= 1100);

    final Widget panel = DemoControlPanel(
      demo: demo,
      compact: !sidePanel,
      timeScale: _timeScale,
      onTimeScale: _setTimeScale,
      gravity: _gravity,
      onGravity: _setGravity,
      view: _view,
      onToggleDebug: (flag) => setState(() => _view = _view.toggled(flag)),
      sleepingEnabled: _session.engine.enableSleeping,
      onViewSource: _viewSource,
      onCopyLink: _copyLink,
    );

    final Widget controlBar = DemoControlBar(
      accent: demo.accent,
      paused: _paused,
      timeScale: _timeScale,
      gravityOn: _gravity != GravityChoice.off,
      onReset: _reset,
      onTogglePause: _togglePause,
      onStep: _step,
      onCycleSpeed: _cycleSpeed,
      onToggleGravity: _toggleGravity,
    );

    final Widget stage = Padding(
      padding: EdgeInsets.symmetric(horizontal: sidePanel ? 16 : 12),
      child: Center(
        child: AspectRatio(
          aspectRatio: _session.layout.aspectRatio,
          child: _StageFrame(
            accent: demo.accent,
            child: Listener(
              onPointerDown: (_) {
                if (!_touched) setState(() => _touched = true);
              },
              // A tap may make the scene change gravity or speed. Its handler runs after this
              // listener, so catch up right after the event, which also works while paused.
              onPointerUp: (_) => scheduleMicrotask(_syncWithEngine),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DemoStage(session: _session, running: !_paused, view: _view, onTick: _onTick),
                  Positioned(
                    left: 8,
                    right: 8,
                    top: 6,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: StatsHud(stats: _stats, paused: _paused, showSleeping: _session.engine.enableSleeping),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 8,
                    // Hidden once the stage has been used, and while the sheet of controls squeezes the stage.
                    child: StageHint(text: demo.hint ?? _defaultHint, visible: !_touched && (sidePanel || !panelOpen)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final Widget body =
        sidePanel
            ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: Column(children: [Expanded(child: stage), controlBar])),
                if (panelOpen)
                  Container(
                    width: 300,
                    margin: const EdgeInsets.fromLTRB(0, 0, 16, 12),
                    decoration: BoxDecoration(
                      color: const Color(0x0AFFFFFF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0x14FFFFFF)),
                    ),
                    child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: panel),
                  ),
              ],
            )
            : Column(
              children: [
                Expanded(child: stage),
                controlBar,
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child:
                      panelOpen
                          ? ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: screen.height * 0.42),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                              child: panel,
                            ),
                          )
                          : const SizedBox(width: double.infinity),
                ),
              ],
            );

    return Title(
      title: AppRoutes.demoTitle(demo),
      color: const Color(0xFF0B0C14),
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.space): _togglePause,
          const SingleActivator(LogicalKeyboardKey.keyR): _reset,
          const SingleActivator(LogicalKeyboardKey.keyS): _step,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.topCenter,
                  radius: 1.6,
                  colors: [demo.accent.withValues(alpha: 0.10), const Color(0xFF0B0C14)],
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    DemoTopBar(
                      demo: demo,
                      panelOpen: panelOpen,
                      onBack: _back,
                      onViewSource: _viewSource,
                      onTogglePanel: () => setState(() => _panelOpen = !panelOpen),
                    ),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The rounded, softly glowing frame around the stage.
class _StageFrame extends StatelessWidget {
  const _StageFrame({required this.accent, required this.child});

  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(18);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: 0.22), blurRadius: 40, spreadRadius: -8),
          const BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 12)),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Container(
          color: kStageColor,
          foregroundDecoration: BoxDecoration(borderRadius: radius, border: Border.all(color: const Color(0x14FFFFFF))),
          child: child,
        ),
      ),
    );
  }
}
