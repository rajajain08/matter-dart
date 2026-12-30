import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/demo.dart';
import 'demo_stage.dart';

/// The numbers shown in the stage's stats read-out.
@immutable
class DemoStats {
  const DemoStats({this.bodies = 0, this.fps = 0, this.stepMs = 0, this.sleeping = 0});

  /// Bodies in the world, static ones included.
  final int bodies;

  /// Frames per second, averaged over the last sampling window.
  final double fps;

  /// Average duration of one `engine.update`, in milliseconds.
  final double stepMs;

  /// How many bodies are asleep.
  final int sleeping;
}

/// Where gravity points on the demo page.
enum GravityChoice {
  /// Whatever the scene started with (a request, never a displayed state).
  scene,
  left,
  up,
  down,
  right,
  off,
}

/// Keys of the demo page controls, for tests.
abstract final class DemoKeys {
  static const Key back = Key('demo-back');
  static const Key source = Key('demo-source');
  static const Key panelToggle = Key('demo-panel-toggle');
  static const Key panel = Key('demo-panel');
  static const Key reset = Key('demo-reset');
  static const Key pause = Key('demo-pause');
  static const Key step = Key('demo-step');
  static const Key speed = Key('demo-speed');
  static const Key gravity = Key('demo-gravity');
  static const Key speedSlider = Key('demo-speed-slider');
  static const Key stats = Key('demo-stats');
  static const Key hint = Key('demo-hint');
  static const Key copyLink = Key('demo-copy-link');

  static Key gravityPad(GravityChoice choice) => Key('demo-gravity-${choice.name}');
  static Key debug(String name) => Key('demo-debug-$name');
}

const Color _surface = Color(0x0AFFFFFF);
const Color _outline = Color(0x14FFFFFF);
const Color _muted = Color(0x99FFFFFF);

/// Formats a time scale for display: `1×`, `0.5×`, `0.25×`.
String formatTimeScale(double scale) {
  final String text = scale.toStringAsFixed(2);
  final String trimmed = text.endsWith('0') ? text.substring(0, text.length - 1) : text;
  return '${trimmed.endsWith('.0') ? trimmed.substring(0, trimmed.length - 2) : trimmed}×';
}

/// Back button, scene name and description, and the page-level actions.
class DemoTopBar extends StatelessWidget {
  const DemoTopBar({
    super.key,
    required this.demo,
    required this.panelOpen,
    required this.onBack,
    required this.onViewSource,
    required this.onTogglePanel,
  });

  final Demo demo;
  final bool panelOpen;
  final VoidCallback onBack;
  final VoidCallback onViewSource;
  final VoidCallback onTogglePanel;

  @override
  Widget build(BuildContext context) {
    final bool roomy = MediaQuery.sizeOf(context).width >= 700;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
      child: Row(
        children: [
          IconButton(
            key: DemoKeys.back,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: onBack,
            color: Colors.white,
            tooltip: 'All demos',
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: demo.accent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(demo.icon, color: demo.accent, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  demo.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  demo.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          if (roomy)
            TextButton.icon(
              key: DemoKeys.source,
              onPressed: onViewSource,
              icon: const Icon(Icons.code_rounded, size: 18),
              label: const Text('View source'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
            )
          else
            IconButton(
              key: DemoKeys.source,
              icon: const Icon(Icons.code_rounded),
              onPressed: onViewSource,
              color: Colors.white,
              tooltip: 'View source on GitHub',
            ),
          IconButton(
            key: DemoKeys.panelToggle,
            icon: const Icon(Icons.tune_rounded),
            onPressed: onTogglePanel,
            color: panelOpen ? demo.accent : Colors.white,
            tooltip: panelOpen ? 'Hide controls' : 'Speed, gravity and debug view',
          ),
        ],
      ),
    );
  }
}

/// The always-visible transport row: reset, pause, step, slow motion, gravity.
class DemoControlBar extends StatelessWidget {
  const DemoControlBar({
    super.key,
    required this.accent,
    required this.paused,
    required this.timeScale,
    required this.gravityOn,
    required this.onReset,
    required this.onTogglePause,
    required this.onStep,
    required this.onCycleSpeed,
    required this.onToggleGravity,
  });

  final Color accent;
  final bool paused;
  final double timeScale;
  final bool gravityOn;
  final VoidCallback onReset;
  final VoidCallback onTogglePause;
  final VoidCallback onStep;
  final VoidCallback onCycleSpeed;
  final VoidCallback onToggleGravity;

  @override
  Widget build(BuildContext context) {
    final bool roomy = MediaQuery.sizeOf(context).width >= 900;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          _BarButton(
            key: DemoKeys.reset,
            icon: Icons.refresh_rounded,
            tooltip: 'Reset (R)',
            accent: accent,
            onPressed: onReset,
          ),
          const SizedBox(width: 8),
          _BarButton(
            key: DemoKeys.pause,
            icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            tooltip: paused ? 'Resume (Space)' : 'Pause (Space)',
            accent: accent,
            active: paused,
            onPressed: onTogglePause,
          ),
          const SizedBox(width: 8),
          _BarButton(
            key: DemoKeys.step,
            icon: Icons.skip_next_rounded,
            tooltip: paused ? 'Advance one step (S)' : 'Pause to step one frame at a time',
            accent: accent,
            onPressed: paused ? onStep : null,
          ),
          const SizedBox(width: 8),
          _BarButton(
            key: DemoKeys.speed,
            label: formatTimeScale(timeScale),
            tooltip: 'Slow motion',
            accent: accent,
            active: timeScale != 1,
            width: 56,
            onPressed: onCycleSpeed,
          ),
          const SizedBox(width: 8),
          _BarButton(
            key: DemoKeys.gravity,
            icon: gravityOn ? Icons.south_rounded : Icons.block_rounded,
            tooltip: gravityOn ? 'Turn gravity off' : 'Turn gravity on',
            accent: accent,
            active: !gravityOn,
            onPressed: onToggleGravity,
          ),
          if (roomy) ...[
            const SizedBox(width: 16),
            const Expanded(
              child: Text(
                'Space pause  ·  R reset  ·  S step',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Color(0x59FFFFFF), fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    super.key,
    this.icon,
    this.label,
    required this.tooltip,
    required this.accent,
    required this.onPressed,
    this.active = false,
    this.width = 42,
  }) : assert(icon != null || label != null);

  final IconData? icon;
  final String? label;
  final String tooltip;
  final Color accent;
  final VoidCallback? onPressed;
  final bool active;
  final double width;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final Color foreground = !enabled ? const Color(0x40FFFFFF) : (active ? accent : Colors.white);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? accent.withValues(alpha: 0.18) : _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: active ? accent.withValues(alpha: 0.5) : _outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: width,
            height: 40,
            child: Center(
              child:
                  icon != null
                      ? Icon(icon, size: 20, color: foreground)
                      : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            label!,
                            style: TextStyle(
                              color: foreground,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The secondary controls: time scale, gravity direction, debug drawings,
/// and links. Shown as a sidebar on wide screens and as a collapsible sheet
/// under the stage on phones ([compact]).
class DemoControlPanel extends StatelessWidget {
  const DemoControlPanel({
    super.key,
    required this.demo,
    required this.compact,
    required this.timeScale,
    required this.onTimeScale,
    required this.gravity,
    required this.onGravity,
    required this.view,
    required this.onToggleDebug,
    required this.sleepingEnabled,
    required this.onViewSource,
    required this.onCopyLink,
  });

  final Demo demo;
  final bool compact;
  final double timeScale;
  final ValueChanged<double> onTimeScale;

  /// The direction currently in effect; never [GravityChoice.scene].
  final GravityChoice gravity;
  final ValueChanged<GravityChoice> onGravity;
  final DebugView view;

  /// Called with the debug drawing whose chip was tapped.
  final ValueChanged<DebugFlag> onToggleDebug;

  /// Whether the scene's engine has sleeping on (the sleeping toggle is
  /// meaningless otherwise).
  final bool sleepingEnabled;
  final VoidCallback onViewSource;
  final VoidCallback onCopyLink;

  static const double minTimeScale = 0.1;
  static const double maxTimeScale = 2;

  @override
  Widget build(BuildContext context) {
    final Color accent = demo.accent;
    return Column(
      key: DemoKeys.panel,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          const _SectionTitle('About this scene'),
          Text(demo.description, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13, height: 1.4)),
          if (demo.uses.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final api in demo.uses) _ApiTag(api)]),
          ],
          const SizedBox(height: 18),
          const _SectionTitle('Simulation'),
        ],
        _LabeledRow(
          label: 'Speed',
          child: Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: accent,
                    inactiveTrackColor: _outline,
                    thumbColor: accent,
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    key: DemoKeys.speedSlider,
                    value: timeScale.clamp(minTimeScale, maxTimeScale),
                    min: minTimeScale,
                    max: maxTimeScale,
                    divisions: 19,
                    onChanged: onTimeScale,
                  ),
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  formatTimeScale(timeScale),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        _LabeledRow(
          label: 'Gravity',
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final (choice, icon, tooltip) in const [
                (GravityChoice.left, Icons.west_rounded, 'Gravity pulls left'),
                (GravityChoice.up, Icons.north_rounded, 'Gravity pulls up'),
                (GravityChoice.down, Icons.south_rounded, 'Gravity pulls down'),
                (GravityChoice.right, Icons.east_rounded, 'Gravity pulls right'),
                (GravityChoice.off, Icons.block_rounded, 'No gravity'),
              ])
                _PadButton(
                  key: DemoKeys.gravityPad(choice),
                  icon: icon,
                  tooltip: tooltip,
                  accent: accent,
                  selected: gravity == choice,
                  onPressed: () => onGravity(choice),
                ),
            ],
          ),
        ),
        SizedBox(height: compact ? 10 : 18),
        if (!compact) const _SectionTitle('Debug view'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final flag in DebugFlag.values)
              if (flag != DebugFlag.sleeping || sleepingEnabled)
                _ToggleChip(
                  key: DemoKeys.debug(flag.name),
                  label: flag.label,
                  accent: accent,
                  selected: view.isOn(flag),
                  onChanged: (_) => onToggleDebug(flag),
                ),
          ],
        ),
        SizedBox(height: compact ? 6 : 18),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: onViewSource,
              icon: const Icon(Icons.code_rounded, size: 16),
              label: Text(demo.sourceFile, maxLines: 1, overflow: TextOverflow.ellipsis, style: _linkText),
              style: _linkStyle,
            ),
            TextButton.icon(
              key: DemoKeys.copyLink,
              onPressed: onCopyLink,
              icon: const Icon(Icons.link_rounded, size: 16),
              label: const Text('Copy link', style: _linkText),
              style: _linkStyle,
            ),
          ],
        ),
      ],
    );
  }

  static const TextStyle _linkText = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);

  static final ButtonStyle _linkStyle = TextButton.styleFrom(
    foregroundColor: const Color(0xFF93C5FD),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 36),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Color(0x73FFFFFF),
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

class _LabeledRow extends StatelessWidget {
  const _LabeledRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: const TextStyle(color: _muted, fontSize: 12.5),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.accent,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color accent;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? accent.withValues(alpha: 0.22) : _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: selected ? accent.withValues(alpha: 0.6) : _outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(width: 34, height: 32, child: Icon(icon, size: 17, color: selected ? accent : Colors.white)),
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    super.key,
    required this.label,
    required this.accent,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final Color accent;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? accent.withValues(alpha: 0.22) : _surface,
        shape: StadiumBorder(side: BorderSide(color: selected ? accent.withValues(alpha: 0.6) : _outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!selected),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : const Color(0xCCFFFFFF),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ApiTag extends StatelessWidget {
  const _ApiTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _outline),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Color(0xFFBFDBFE), fontSize: 11, fontFamily: 'monospace', height: 1.2),
      ),
    );
  }
}

/// The live read-out in the corner of the stage: frame rate, body count,
/// engine step time and (when sleeping is on) how many bodies are asleep.
///
/// Only this widget rebuilds when [stats] changes, a few times a second.
class StatsHud extends StatelessWidget {
  const StatsHud({super.key, required this.stats, required this.paused, required this.showSleeping});

  final ValueListenable<DemoStats> stats;
  final bool paused;
  final bool showSleeping;

  static const TextStyle _value = TextStyle(color: Colors.white, fontWeight: FontWeight.w700);
  static const TextSpan _gap = TextSpan(text: '   ');

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(color: const Color(0x8C0B0C14), borderRadius: BorderRadius.circular(8)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: ValueListenableBuilder<DemoStats>(
              valueListenable: stats,
              builder: (context, value, _) {
                return Text.rich(
                  key: DemoKeys.stats,
                  TextSpan(
                    children: [
                      if (paused)
                        const TextSpan(
                          text: 'PAUSED',
                          style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w700),
                        )
                      else ...[
                        // No frame rate until the first sampling window has passed.
                        TextSpan(text: value.fps > 0 ? value.fps.toStringAsFixed(0) : '–', style: _value),
                        const TextSpan(text: ' fps'),
                      ],
                      _gap,
                      TextSpan(text: '${value.bodies}', style: _value),
                      const TextSpan(text: ' bodies'),
                      _gap,
                      TextSpan(text: value.stepMs.toStringAsFixed(2), style: _value),
                      const TextSpan(text: ' ms'),
                      if (showSleeping) ...[
                        _gap,
                        TextSpan(text: '${value.sleeping}', style: _value),
                        const TextSpan(text: ' asleep'),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    color: Color(0x99FFFFFF),
                    fontSize: 10.5,
                    height: 1.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The "what to try" line at the bottom of the stage. Fades away once the
/// user has touched the stage.
class StageHint extends StatelessWidget {
  const StageHint({super.key, required this.text, required this.visible});

  final String text;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 300),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x8C0B0C14), borderRadius: BorderRadius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.touch_app_rounded, size: 13, color: Color(0x99FFFFFF)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      text,
                      key: DemoKeys.hint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11.5, height: 1.25),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
