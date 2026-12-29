import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/scene_kit.dart';
import '../../ui/home_sections.dart' show LinkChip;
import '../../ui/project_about.dart';
import 'game.dart';

/// The page of one game: the bar with the score, the playfield, and the cards for "ready", "paused" and
/// "game over". The game itself ([PhysicsGame]) only supplies the playfield and the rules.
///
/// Keyboard: Space or Enter starts and restarts, P pauses, R restarts, Escape pauses or goes back. Every other key
/// goes to the game.
class GamePage extends StatefulWidget {
  const GamePage({super.key, required this.info, this.game});

  final GameInfo info;

  /// A game created (and later disposed) by the caller, already built with `restart()`. Tests and the screenshot
  /// tool pass one in so they can drive it; normally the page creates its own.
  final PhysicsGame? game;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  late final PhysicsGame _game;
  final FocusNode _focus = FocusNode(debugLabel: 'game');
  GamePhase _lastPhase = GamePhase.ready;
  bool _newBest = false;

  GameInfo get _info => widget.info;

  @override
  void initState() {
    super.initState();
    _game = widget.game ?? (_info.create!(preview: false)..restart());
    _lastPhase = _game.phase;
    _game.addListener(_onGameChanged);
  }

  @override
  void dispose() {
    _game.removeListener(_onGameChanged);
    if (widget.game == null) _game.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onGameChanged() {
    final GamePhase phase = _game.phase;
    if (phase != _lastPhase) {
      if (phase.isOver) _newBest = BestScores.submit(_info, _game.score);
      _lastPhase = phase;
    }
    setState(() {});
  }

  void _restart() {
    _game.restart();
    _focus.requestFocus();
  }

  void _togglePause() => _game.phase == GamePhase.paused ? _game.resume() : _game.pause();

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final LogicalKeyboardKey key = event.logicalKey;
      final GamePhase phase = _game.phase;
      final bool confirm = key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter;
      if (confirm && phase != GamePhase.playing) {
        switch (phase) {
          case GamePhase.ready:
            _game.start();
          case GamePhase.paused:
            _game.resume();
          default:
            _restart();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyP && !phase.isOver && phase != GamePhase.ready) {
        _togglePause();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyR) {
        _restart();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        if (phase == GamePhase.playing) {
          _game.pause();
        } else {
          Navigator.of(context).maybePop();
        }
        return KeyEventResult.handled;
      }
    }
    return _game.handleKey(event) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _showInfo() {
    final bool wasPlaying = _game.phase == GamePhase.playing;
    if (wasPlaying) _game.pause();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12131C),
      showDragHandle: true,
      isScrollControlled: true,
      builder:
          (context) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: GameInfoPanel(info: _info),
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = _info.accent;
    return Title(
      title: _info.pageTitle,
      color: const Color(0xFF0B0C14),
      child: Scaffold(
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bool wide = constraints.maxWidth >= 900;
                final double side = constraints.maxWidth >= 600 ? 16 : 8;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _GameBar(
                      info: _info,
                      phase: _game.phase,
                      onPause: _togglePause,
                      onRestart: _restart,
                      onInfo: wide ? null : _showInfo,
                    ),
                    _StatRow(info: _info, score: _game.score, stats: _game.stats, side: side),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(side, 6, side, side),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _StageFrame(
                                accent: accent,
                                stage: _game.buildStage(context),
                                overlay: _overlayFor(_game.phase),
                              ),
                            ),
                            if (wide) ...[
                              const SizedBox(width: 16),
                              SizedBox(
                                width: 300,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF12131C),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: const Color(0x14FFFFFF)),
                                  ),
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(18),
                                    child: GameInfoPanel(info: _info),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget? _overlayFor(GamePhase phase) {
    final Color accent = _info.accent;
    switch (phase) {
      case GamePhase.playing:
        return null;
      case GamePhase.ready:
        return _OverlayCard(
          key: const ValueKey<String>('game-ready'),
          accent: accent,
          icon: _info.icon,
          title: _info.name,
          lines: <String>[_info.tagline, ..._info.howToPlay.take(3)],
          primaryLabel: 'Play',
          onPrimary: _game.start,
          tapAnywhere: true,
        );
      case GamePhase.paused:
        return _OverlayCard(
          key: const ValueKey<String>('game-paused'),
          accent: accent,
          icon: Icons.pause_rounded,
          title: 'Paused',
          primaryLabel: 'Resume',
          onPrimary: _game.resume,
          secondaryLabel: 'Restart',
          onSecondary: _restart,
        );
      case GamePhase.won:
      case GamePhase.lost:
        final int? best = BestScores.of(_info);
        return _OverlayCard(
          key: const ValueKey<String>('game-over'),
          accent: accent,
          icon: phase == GamePhase.won ? Icons.emoji_events_rounded : Icons.flag_rounded,
          title: _game.resultTitle ?? (phase == GamePhase.won ? 'You win' : 'Game over'),
          lines: <String>[
            if (_game.resultDetail != null) _game.resultDetail!,
            '${_info.scoreLabel}: ${_game.score}',
            if (_newBest) 'New best!' else if (best != null) 'Best: $best',
          ],
          primaryLabel: 'Play again',
          onPrimary: _restart,
        );
    }
  }
}

/// Back button, the game's name, and pause, restart and help.
class _GameBar extends StatelessWidget {
  const _GameBar({
    required this.info,
    required this.phase,
    required this.onPause,
    required this.onRestart,
    required this.onInfo,
  });

  final GameInfo info;
  final GamePhase phase;
  final VoidCallback onPause;
  final VoidCallback onRestart;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    final bool canPause = phase == GamePhase.playing || phase == GamePhase.paused;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: info.accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(info.icon, color: info.accent, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              info.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: phase == GamePhase.paused ? 'Resume (P)' : 'Pause (P)',
            onPressed: canPause ? onPause : null,
            icon: Icon(phase == GamePhase.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
          ),
          IconButton(tooltip: 'Restart (R)', onPressed: onRestart, icon: const Icon(Icons.refresh_rounded)),
          if (onInfo != null)
            IconButton(tooltip: 'How to play', onPressed: onInfo, icon: const Icon(Icons.help_outline_rounded)),
        ],
      ),
    );
  }
}

/// The score, the best score and the game's own read-outs.
///
/// On a narrow screen the read-outs lose their icons and some padding, so that four of them fit a phone with
/// their names; whatever still does not fit scrolls sideways.
class _StatRow extends StatelessWidget {
  const _StatRow({required this.info, required this.score, required this.stats, required this.side});

  final GameInfo info;
  final int score;
  final List<GameStat> stats;
  final double side;

  @override
  Widget build(BuildContext context) {
    final int? best = BestScores.of(info);
    return SizedBox(
      height: 40,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool compact = constraints.maxWidth < 520;
          return ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side),
            children: [
              _StatChip(label: info.scoreLabel, value: '$score', accent: info.accent, strong: true, compact: compact),
              if (best != null) _StatChip(label: 'Best', value: '$best', accent: info.accent, compact: compact),
              for (final GameStat stat in stats)
                _StatChip(label: stat.label, value: stat.value, icon: stat.icon, accent: info.accent, compact: compact),
            ],
          );
        },
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.accent,
    this.icon,
    this.strong = false,
    this.compact = false,
  });

  final String label;
  final String value;
  final Color accent;
  final IconData? icon;
  final bool strong;

  /// Tighter, and without the icon: the name says the same and reads better.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(right: compact ? 6 : 8, top: 4, bottom: 4),
      child: Semantics(
        label: '$label $value',
        excludeSemantics: true,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12),
          decoration: BoxDecoration(
            color: strong ? accent.withValues(alpha: 0.16) : const Color(0x12FFFFFF),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: strong ? accent.withValues(alpha: 0.45) : const Color(0x1FFFFFFF)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null && !compact) ...[Icon(icon, size: 14, color: accent), const SizedBox(width: 6)],
              Text(label, style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12, fontWeight: FontWeight.w500)),
              SizedBox(width: compact ? 6 : 8),
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rounded frame around the playfield, with the current card on top of it.
class _StageFrame extends StatelessWidget {
  const _StageFrame({required this.accent, required this.stage, required this.overlay});

  final Color accent;
  final Widget stage;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.12), blurRadius: 40, spreadRadius: -12)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: ColoredBox(
          color: kStageColor,
          child: Stack(
            fit: StackFit.expand,
            children: [
              stage,
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: overlay ?? const SizedBox.shrink(key: ValueKey<String>('game-playing')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card in the middle of a playfield that is not running: ready, paused or over.
class _OverlayCard extends StatelessWidget {
  const _OverlayCard({
    super.key,
    required this.accent,
    required this.icon,
    required this.title,
    required this.primaryLabel,
    required this.onPrimary,
    this.lines = const <String>[],
    this.secondaryLabel,
    this.onSecondary,
    this.tapAnywhere = false,
  });

  final Color accent;
  final IconData icon;
  final String title;
  final List<String> lines;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// Whether a tap on the dimmed playfield counts as the primary button.
  final bool tapAnywhere;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tapAnywhere ? onPrimary : null,
      child: ColoredBox(
        color: const Color(0xB30B0C14),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xF212131C),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 40, spreadRadius: -8)],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(color: accent.withValues(alpha: 0.18), shape: BoxShape.circle),
                        child: Icon(icon, color: accent, size: 28),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      for (int i = 0; i < lines.length; i++)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 8 : 4),
                          child: Text(
                            lines[i],
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: i == 0 ? const Color(0xE6FFFFFF) : const Color(0x99FFFFFF),
                              fontSize: i == 0 ? 14 : 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          if (secondaryLabel != null)
                            OutlinedButton(
                              onPressed: onSecondary,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Color(0x3DFFFFFF)),
                              ),
                              child: Text(secondaryLabel!),
                            ),
                          FilledButton(
                            onPressed: onPrimary,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: const Color(0xFF0B0C14),
                              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
                            ),
                            // Styled here, not in styleFrom, so the button keeps the app's font.
                            child: Text(
                              primaryLabel,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// What the game is, how to play it and which parts of matter_dart it is built from. Shown beside the playfield
/// on wide screens and in a sheet on narrow ones.
class GameInfoPanel extends StatelessWidget {
  const GameInfoPanel({super.key, required this.info});

  final GameInfo info;

  @override
  Widget build(BuildContext context) {
    const TextStyle heading = TextStyle(
      color: Color(0x99FFFFFF),
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.8,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(info.description, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 13.5, height: 1.45)),
        const SizedBox(height: 18),
        const Text('HOW TO PLAY', style: heading),
        const SizedBox(height: 8),
        for (final String line in info.howToPlay)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 9),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(color: info.accent, shape: BoxShape.circle),
                  ),
                ),
                Expanded(
                  child: Text(line, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13, height: 1.4)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        const Text('BUILT WITH', style: heading),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final String api in info.uses)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: info.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: info.accent.withValues(alpha: 0.28)),
                ),
                child: Text(
                  api,
                  style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        LinkChip(
          icon: Icons.code_rounded,
          label: 'Source code',
          url: '${ProjectAbout.repoUrl}/tree/main/example/lib/games/${info.sourceDir}',
        ),
      ],
    );
  }
}
