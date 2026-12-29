import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/scene_kit.dart';
import 'game.dart';

/// The "Games" block of the home page: a heading and a row of [GameCard]s that scrolls sideways.
///
/// Every card shows a still picture of its game playing itself. One card at a time is brought to life (the one
/// under the mouse, otherwise the visible ones in turn), so the home page never simulates all the games at once.
class GamesSection extends StatefulWidget {
  const GamesSection({super.key, required this.games});

  final List<GameInfo> games;

  /// How long a card plays before the next one takes over.
  static const Duration turn = Duration(seconds: 6);

  @override
  State<GamesSection> createState() => _GamesSectionState();
}

class _GamesSectionState extends State<GamesSection> {
  final ScrollController _scroll = ScrollController();
  Timer? _timer;
  int _live = 0;
  int? _hovered;

  /// Width of a card plus the gap after it, and of the row: set by build.
  double _extent = 1;
  double _viewport = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_keepLiveVisible);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(GamesSection.turn, (_) => _next());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// The cards that are fully or mostly inside the row right now and have a miniature to play.
  List<int> _visiblePlayable() {
    final double offset = _scroll.hasClients ? _scroll.offset : 0;
    final int first = ((offset + _extent * 0.4) / _extent).floor();
    final int last = ((offset + _viewport - _extent * 0.6) / _extent).floor();
    return [
      for (int i = 0; i < widget.games.length; i++)
        if (i >= first && i <= last && widget.games[i].create != null) i,
    ];
  }

  void _next() {
    final List<int> visible = _visiblePlayable();
    if (visible.isEmpty || !mounted) return;
    final int at = visible.indexOf(_live);
    setState(() => _live = visible[(at + 1) % visible.length]);
  }

  void _keepLiveVisible() {
    final List<int> visible = _visiblePlayable();
    if (visible.isEmpty || visible.contains(_live)) return;
    setState(() => _live = visible.first);
  }

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;
        final double spacing = width >= 600 ? 14 : 10;
        // A little more than two cards on a phone, so that it is obvious the row scrolls.
        final double cardWidth = width >= 600 ? 250 : ((width - spacing * 2) / 2.25).clamp(140.0, 250.0);
        final double cardHeight = GameCard.heightFor(cardWidth);
        _extent = cardWidth + spacing;
        _viewport = width;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'Games',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '${widget.games.length} playable, each built on matter_dart',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0x80FFFFFF), fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              // Room for the hover scale and glow.
              height: cardHeight + 12,
              child: ListView.separated(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: widget.games.length,
                separatorBuilder: (context, index) => SizedBox(width: spacing),
                itemBuilder: (context, i) {
                  return SizedBox(
                    width: cardWidth,
                    child: GameCard(
                      key: ValueKey<String>(widget.games[i].slug),
                      info: widget.games[i],
                      live: !still && (_hovered ?? _live) == i,
                      onHover: (inside) => setState(() => _hovered = inside ? i : (_hovered == i ? null : _hovered)),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A home page tile for one game: the game playing itself above its name and tagline. Tapping it opens the game.
class GameCard extends StatefulWidget {
  const GameCard({super.key, required this.info, this.live = false, this.onHover});

  final GameInfo info;

  /// Whether the miniature is simulated right now; otherwise it shows a still frame.
  final bool live;

  /// Called when the mouse enters or leaves the card.
  final ValueChanged<bool>? onHover;

  /// Height of the text block under the miniature.
  static const double textHeight = 70;

  /// Width over height of the miniature.
  static const double previewAspect = 1.3;

  /// The height of a card that is [width] wide.
  static double heightFor(double width) => width / previewAspect + textHeight;

  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> {
  bool _hover = false;

  void _setHover(bool value) {
    if (_hover == value) return;
    setState(() => _hover = value);
    widget.onHover?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final GameInfo info = widget.info;
    final Color accent = info.accent;
    return Semantics(
      button: true,
      label: '${info.name}, a game. ${info.tagline}',
      child: MouseRegion(
        onEnter: (_) => _setHover(true),
        onExit: (_) => _setHover(false),
        cursor: SystemMouseCursors.click,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pushNamed(info.route),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF12131C),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: accent.withValues(alpha: _hover ? 0.7 : 0.3)),
                boxShadow:
                    _hover ? [BoxShadow(color: accent.withValues(alpha: 0.3), blurRadius: 24, spreadRadius: -4)] : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: kStageColor,
                          child:
                              info.create == null
                                  ? _Poster(info: info)
                                  : GamePreview(info: info, live: widget.live || _hover),
                        ),
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xCC0B0C14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: accent.withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.sports_esports_rounded, size: 11, color: accent),
                                const SizedBox(width: 4),
                                const Text(
                                  'PLAY',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: GameCard.textHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [accent.withValues(alpha: _hover ? 0.26 : 0.16), accent.withValues(alpha: 0.04)],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(info.icon, color: accent, size: 16),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    info.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Flexible(
                              child: Text(
                                info.tagline,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12, height: 1.3),
                              ),
                            ),
                          ],
                        ),
                      ),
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

/// The picture of a game that has no miniature of its own: its icon on its colour.
class _Poster extends StatelessWidget {
  const _Poster({required this.info});

  final GameInfo info;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          radius: 0.9,
          colors: [info.accent.withValues(alpha: 0.45), info.accent.withValues(alpha: 0.06)],
        ),
      ),
      child: Center(child: Icon(info.icon, color: Colors.white, size: 46)),
    );
  }
}

/// A game playing itself, with no chrome and no input: `info.create(preview: true)`.
///
/// While [live] is false it shows one still frame, taken [warmUpSteps] steps into the game.
class GamePreview extends StatefulWidget {
  const GamePreview({super.key, required this.info, required this.live});

  final GameInfo info;
  final bool live;

  /// How far into the game the still picture is taken: three simulated seconds.
  static const int warmUpSteps = 180;

  @override
  State<GamePreview> createState() => _GamePreviewState();
}

class _GamePreviewState extends State<GamePreview> {
  late final PhysicsGame _game;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _game =
        widget.info.create!(preview: true)
          ..restart()
          ..advance(steps: GamePreview.warmUpSteps);
    if (!widget.live) _game.pause();
    _game.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant GamePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    // This runs during a build, and the build that follows picks the change up: no setState needed.
    _syncing = true;
    if (widget.live) {
      _game.resume();
    } else {
      _game.pause();
    }
    _syncing = false;
  }

  @override
  void dispose() {
    _game.removeListener(_onChanged);
    _game.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted && !_syncing) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(child: ExcludeSemantics(child: _game.buildStage(context)));
  }
}
