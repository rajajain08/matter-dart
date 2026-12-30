import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/demo.dart';
import '../core/demo_session.dart';
import '../core/world_dimensions.dart';
import 'demo_stage.dart';

/// Decides which of the home page's live previews are allowed to simulate.
///
/// Every [DemoPreview] under a [PreviewScope] registers here. After each
/// scroll, resize or finished loop the coordinator looks at which previews
/// are actually on screen and lets at most [maxActive] of them run; the rest
/// stay frozen on their current frame, which costs nothing. A preview that
/// has played its loop goes to the back of the queue, so with more cards on
/// screen than slots the animation moves from card to card.
///
/// If frames start to take too long the budget shrinks by itself, down to a
/// single running preview.
class PreviewCoordinator {
  PreviewCoordinator({required int maxActive}) : _maxActive = maxActive, _budget = maxActive;

  int _maxActive;
  int _budget;
  bool _scheduled = false;
  bool _disposed = false;
  Duration? _lastFrame;
  double _slowMs = 0;

  final List<_DemoPreviewState> _queue = <_DemoPreviewState>[];

  /// The most previews that may simulate at once.
  int get maxActive => _maxActive;
  set maxActive(int value) {
    if (value == _maxActive) return;
    _maxActive = value;
    _budget = value;
    schedule();
  }

  /// How many previews are simulating right now.
  int get activeCount => _queue.where((preview) => preview._running).length;

  /// Re-evaluates which previews run, after the current frame. Call it when
  /// something may have moved previews on or off the screen.
  void schedule() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_disposed) _evaluate();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _disposed = true;
    _queue.clear();
  }

  void _attach(_DemoPreviewState preview) {
    _queue.add(preview);
    schedule();
  }

  void _detach(_DemoPreviewState preview) {
    _queue.remove(preview);
    schedule();
  }

  /// [preview] has played one loop: let the others have a turn.
  void _loopFinished(_DemoPreviewState preview) {
    if (_queue.remove(preview)) _queue.add(preview);
    preview._running = false;
    schedule();
  }

  /// Called by running previews once per frame, to notice an overloaded device.
  void _reportFrame(Duration timestamp) {
    final Duration? last = _lastFrame;
    if (last == timestamp) return;
    _lastFrame = timestamp;
    if (last == null) return;

    final double ms = (timestamp - last).inMicroseconds / 1000;
    if (ms <= 0 || ms > 250) return; // a paused tab, not a slow frame
    // More than ~1.5 frames at 60 Hz counts as slow; a second of that costs a slot.
    _slowMs = ms > 25 ? _slowMs + ms : 0;
    if (_slowMs > 1000 && _budget > 1) {
      _budget--;
      _slowMs = 0;
      schedule();
    }
  }

  void _evaluate() {
    final List<_DemoPreviewState> visible = [
      for (final preview in _queue)
        if (preview._canRun && preview._isOnScreen()) preview,
    ];

    // Pinned and hovered previews go first, then those already playing, then whoever has waited longest.
    final Set<_DemoPreviewState> chosen = <_DemoPreviewState>{
      for (final preview in visible)
        if (preview.widget.priority) preview,
    };
    for (final preview in visible) {
      if (chosen.length >= _budget) break;
      if (preview._running) chosen.add(preview);
    }
    for (final preview in visible) {
      if (chosen.length >= _budget) break;
      chosen.add(preview);
    }

    for (final preview in List<_DemoPreviewState>.of(_queue)) {
      preview._setRunning(chosen.contains(preview));
    }
  }
}

/// Provides a [PreviewCoordinator] to the [DemoPreview]s below it.
class PreviewScope extends InheritedWidget {
  const PreviewScope({super.key, required this.coordinator, required super.child});

  final PreviewCoordinator coordinator;

  static PreviewCoordinator? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PreviewScope>()?.coordinator;
  }

  @override
  bool updateShouldNotify(PreviewScope oldWidget) => !identical(coordinator, oldWidget.coordinator);
}

/// Owns a [PreviewCoordinator] for the scrollable [child] and re-evaluates
/// it whenever the content scrolls. Wrap a page's scroll view in this to
/// give the [DemoPreview]s inside it a shared budget of [maxActive].
class LivePreviewArea extends StatefulWidget {
  const LivePreviewArea({super.key, required this.maxActive, required this.child});

  final int maxActive;
  final Widget child;

  @override
  State<LivePreviewArea> createState() => _LivePreviewAreaState();
}

class _LivePreviewAreaState extends State<LivePreviewArea> {
  late final PreviewCoordinator _coordinator = PreviewCoordinator(maxActive: widget.maxActive);

  @override
  void didUpdateWidget(covariant LivePreviewArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    _coordinator.maxActive = widget.maxActive;
  }

  @override
  void dispose() {
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PreviewScope(
      coordinator: _coordinator,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          _coordinator.schedule();
          return false;
        },
        child: widget.child,
      ),
    );
  }
}

/// A small, non-interactive, looping view of a scene: the real scene in the
/// wide world layout, scaled down.
///
/// Under a [PreviewScope] it only simulates while it is on screen and has
/// been given a slot (see [PreviewCoordinator]); otherwise it shows a still
/// frame. Without a scope it always runs.
class DemoPreview extends StatefulWidget {
  const DemoPreview({super.key, required this.demo, this.priority = false});

  final Demo demo;

  /// Play whenever on screen, ahead of the other previews: for the card
  /// under the mouse and for featured previews.
  final bool priority;

  /// The world layout previews are built in.
  static const WorldLayout layout = WorldLayout.web;

  @override
  State<DemoPreview> createState() => _DemoPreviewState();
}

class _DemoPreviewState extends State<DemoPreview> {
  late DemoSession _session;
  // One step per frame at most: a busy page slows the preview down instead of making it catch up.
  final Runner _runner = Runner(maxUpdates: 1);
  PreviewCoordinator? _coordinator;
  Size _screen = Size.zero;
  bool _running = false;
  bool _reduceMotion = false;

  bool get _canRun => widget.demo.livePreview && !_reduceMotion;

  @override
  void initState() {
    super.initState();
    _session = _createSession();
  }

  DemoSession _createSession() => DemoSession(widget.demo, layout: DemoPreview.layout, isPreview: true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screen = MediaQuery.sizeOf(context);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);

    final PreviewCoordinator? coordinator = PreviewScope.maybeOf(context);
    if (!identical(coordinator, _coordinator)) {
      _coordinator?._detach(this);
      _coordinator = coordinator;
      coordinator?._attach(this);
    }
    if (coordinator == null) {
      _running = _canRun;
    } else {
      coordinator.schedule();
    }
  }

  @override
  void didUpdateWidget(covariant DemoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.demo, widget.demo)) {
      _session.dispose();
      _session = _createSession();
    }
    if (oldWidget.priority != widget.priority) _coordinator?.schedule();
  }

  @override
  void dispose() {
    _coordinator?._detach(this);
    _session.dispose();
    super.dispose();
  }

  void _setRunning(bool value) {
    if (_running == value || !mounted) return;
    setState(() => _running = value);
  }

  /// Whether a meaningful part of the preview is inside the screen.
  bool _isOnScreen() {
    if (!mounted) return false;
    final RenderObject? box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final Rect rect = box.localToGlobal(Offset.zero) & box.size;
    final Rect seen = rect.intersect(Offset.zero & _screen);
    return seen.width > 24 && seen.height > 24;
  }

  void _onTick() {
    _coordinator?._reportFrame(SchedulerBinding.instance.currentFrameTimeStamp);
    if (_session.elapsed < widget.demo.previewSeconds) return;

    // The loop is over: start again from the first frame.
    setState(() {
      _session.dispose();
      _session = _createSession();
    });
    _coordinator?._loopFinished(this);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DemoStage(
        session: _session,
        running: _running && _canRun,
        interactive: false,
        runner: _runner,
        onTick: _onTick,
      ),
    );
  }
}
