import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:matter_dart/matter_dart.dart';

/// Where a game is in its life cycle.
enum GamePhase {
  /// Built and waiting for the player to start.
  ready,

  /// Running: the world is simulated and input is live.
  playing,

  /// Frozen by the player.
  paused,

  /// Over, and the player reached the goal.
  won,

  /// Over, and the player did not.
  lost;

  /// Whether the game has ended, one way or the other.
  bool get isOver => this == GamePhase.won || this == GamePhase.lost;
}

/// One read-out in the bar above the playfield, next to the score: lives, level, shots left.
@immutable
class GameStat {
  const GameStat(this.label, this.value, {this.icon});

  final String label;
  final String value;
  final IconData? icon;
}

/// Ticks once per simulated step. Painters and camera-following widgets listen to it (`repaint: game.frame`), so
/// that a new frame does not rebuild the score bar.
class FrameNotifier extends ChangeNotifier {
  /// Tells the listeners that the world has moved on.
  void tick() => notifyListeners();
}

/// A small game built on matter_dart: the rules, the world and the playfield widget of one game.
///
/// The page around it ([GamePage]) owns the chrome: score bar, pause, restart, the "ready" and "game over" cards and
/// the keyboard shortcuts. A game only has to:
///
/// * create its [engine] and bodies in [build],
/// * apply input and rules in [tick], which runs before every engine step,
/// * return its playfield from [buildStage], normally a `PhysicsView` on [engine] with
///   `running: isRunning` and `onBeforeUpdate: beforeStep`,
/// * call [win] or [lose] when it is over, and set [score] as it changes.
///
/// A game listens to the engine's own events (`collisionStart`, `afterUpdate`) for everything that happens during
/// a step.
///
/// The same object also runs with no widgets at all, which is how the tests play it:
///
/// ```dart
/// final game = TowerGame(preview: false)..restart();
/// game.start();
/// game.advance(steps: 120); // two simulated seconds
/// expect(game.phase, GamePhase.playing);
/// ```
///
/// With [preview] set the game plays itself (see [autoplay]) for the card on the home page.
abstract class PhysicsGame extends ChangeNotifier {
  PhysicsGame({required this.preview, int seed = 7}) : rng = math.Random(seed), autoplay = preview;

  /// True for the miniature on the home page: no player, no score bar, and as few bodies and effects as will still
  /// look like the game. A preview never ends: when it is lost or won it starts again.
  final bool preview;

  /// Whether the game plays itself: [tick] makes the moves a player would. On in a [preview]; the screenshot tool
  /// also turns it on for a full-size game.
  bool autoplay;

  /// The only source of randomness for anything that affects the simulation, so that a game replays exactly.
  final math.Random rng;

  /// Ticks after every step; see [FrameNotifier].
  final FrameNotifier frame = FrameNotifier();

  /// The simulation. [build] creates a new one for every run.
  Engine get engine;

  GamePhase _phase = GamePhase.ready;
  int _score = 0;
  double _elapsed = 0;
  bool _disposed = false;

  /// A preview that has ended and starts again once the current frame is over.
  bool _restartPending = false;

  /// Where the game is in its life cycle.
  GamePhase get phase => _phase;

  /// Whether the world should be simulated right now.
  bool get isRunning => _phase == GamePhase.playing;

  /// Seconds of play in this run (paused time does not count).
  double get elapsed => _elapsed;

  /// The player's score in this run. Setting it updates the score bar.
  int get score => _score;
  set score(int value) {
    if (value == _score) return;
    _score = value;
    changed();
  }

  /// Extra read-outs for the score bar. Call [changed] when one of them changes.
  List<GameStat> get stats => const <GameStat>[];

  /// The headline of the card shown when the game ends; null picks "You win" or "Game over".
  String? get resultTitle => null;

  /// One line under that headline, such as "Tower of 23 blocks".
  String? get resultDetail => null;

  /// Builds a fresh world: create [engine], add the bodies and reset every field of the game. Called by [restart],
  /// never directly.
  @protected
  void build();

  /// Game logic for one step of [delta] milliseconds, run before the engine moves the bodies: turn input into
  /// forces, run timers, spawn and remove bodies, check for the end. When [autoplay] is on, also decide the moves here.
  @protected
  void tick(double delta);

  /// The playfield. Called again whenever the game notifies its listeners (phase or score changed), so it must be
  /// cheap and must not create the engine.
  Widget buildStage(BuildContext context);

  /// A key the page did not use itself (it keeps Space, Enter, P, R and Escape). Return true if the game used it.
  bool handleKey(KeyEvent event) => false;

  /// Rebuilds the world and returns to [GamePhase.ready] (or straight to playing in a [preview]).
  void restart() {
    _restartPending = false;
    _score = 0;
    _elapsed = 0;
    build();
    _phase = preview ? GamePhase.playing : GamePhase.ready;
    changed();
    frame.tick();
  }

  /// Starts a game that is [GamePhase.ready].
  void start() {
    if (_phase != GamePhase.ready) return;
    _phase = GamePhase.playing;
    changed();
  }

  /// Freezes a running game.
  void pause() {
    if (_phase != GamePhase.playing) return;
    _phase = GamePhase.paused;
    changed();
  }

  /// Continues a paused game.
  void resume() {
    if (_phase != GamePhase.paused) return;
    _phase = GamePhase.playing;
    changed();
  }

  /// Ends the run as a win.
  @protected
  void win() => _finish(GamePhase.won);

  /// Ends the run as a loss. In a [preview] the game simply starts again.
  @protected
  void lose() => _finish(GamePhase.lost);

  void _finish(GamePhase result) {
    if (_phase.isOver || _restartPending) return;
    if (preview) {
      // Not here: this is usually called from tick(), in the middle of a step that the view is about to finish on
      // the current engine. Replacing the engine now would leave the view stepping a world the game has dropped,
      // with its collision listeners firing into the new one. The restart happens when the frame is over.
      _restartPending = true;
      return;
    }
    _phase = result;
    changed();
  }

  /// Tells the page that something it shows (phase, score, [stats]) has changed.
  @protected
  void changed() {
    if (!_disposed) notifyListeners();
  }

  /// Runs [tick] if the game is running. Pass it to `PhysicsView.onBeforeUpdate`.
  void beforeStep(double delta) {
    if (!isRunning || _restartPending) return;
    _elapsed += delta / 1000;
    tick(delta);
  }

  /// Tells painters that a frame has finished, and starts a preview that ended during it again. Pass it to
  /// `PhysicsView.onTick`.
  void afterFrame() {
    if (_disposed) return;
    if (_restartPending) {
      restart(); // builds the new world and ticks [frame]
    } else {
      frame.tick();
    }
  }

  /// Plays [steps] steps of [delta] milliseconds without any widget: [tick], then the engine. Stops early when the
  /// game is no longer running. This is what the tests and the still picture of a preview use.
  void advance({int steps = 1, double delta = 1000 / 60}) {
    for (int i = 0; i < steps; i++) {
      if (!isRunning) break;
      beforeStep(delta);
      if (_restartPending) {
        // A preview ended in tick(). No view is in the middle of a step here, so start again at once.
        restart();
        continue;
      }
      // tick() may have ended the game.
      if (!isRunning) break;
      engine.update(delta);
    }
    afterFrame();
  }

  @override
  void dispose() {
    _disposed = true;
    frame.dispose();
    super.dispose();
  }
}

/// A game in the gallery: what the home page card and the page chrome need to know, and how to create it.
@immutable
class GameInfo {
  const GameInfo({
    required this.slug,
    required this.name,
    required this.tagline,
    required this.description,
    required this.icon,
    required this.accent,
    required this.howToPlay,
    required this.uses,
    required this.sourceDir,
    this.create,
    this.routeOverride,
    this.scoreLabel = 'Score',
    this.lowerScoreIsBetter = false,
  });

  /// URL-safe unique id: lower case letters, digits and dashes. The game lives at `/game/<slug>`.
  final String slug;

  /// Short title, such as `'Tower'`.
  final String name;

  /// A few words for the card: what the player does.
  final String tagline;

  /// One or two sentences for the page: the goal and what makes it a physics game.
  final String description;

  final IconData icon;

  /// The game's signature colour.
  final Color accent;

  /// The controls and rules, one short line each (touch first, then keyboard).
  final List<String> howToPlay;

  /// The matter_dart API the game is built from, most important first.
  final List<String> uses;

  /// Folder of the game's source under `example/lib/games/`.
  final String sourceDir;

  /// Creates the game. Null for a game that brings its own page (see [routeOverride]).
  final PhysicsGame Function({required bool preview})? create;

  /// The route of a game that is not shown by [GamePage].
  final String? routeOverride;

  /// What the number in the score bar is called.
  final String scoreLabel;

  /// True when a smaller score is the better one (strokes, seconds).
  final bool lowerScoreIsBetter;

  /// The game's URL inside the app.
  String get route => routeOverride ?? '/game/$slug';

  /// Browser tab title of the game's page.
  String get pageTitle => '$name — a game built with matter_dart';
}

/// The best score of every game since the app was opened. (The gallery has no dependencies, so nothing is stored
/// on disk.)
abstract final class BestScores {
  static final Map<String, int> _best = <String, int>{};

  /// The best score recorded for [game], or null if it has not been finished yet.
  static int? of(GameInfo game) => _best[game.slug];

  /// Records [score] if it beats the best one so far. Returns true if it did.
  static bool submit(GameInfo game, int score) {
    final int? best = _best[game.slug];
    final bool better = best == null || (game.lowerScoreIsBetter ? score < best : score > best);
    if (better) _best[game.slug] = score;
    return better;
  }

  /// Forgets every score (for tests).
  @visibleForTesting
  static void clear() => _best.clear();
}

/// True for the keys that mean "left" in a game: the left arrow and A.
bool isLeftKey(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA;

/// True for the keys that mean "right" in a game: the right arrow and D.
bool isRightKey(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD;

/// True for the keys that mean "up" in a game: the up arrow and W.
bool isUpKey(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW;

/// True for the keys that mean "down" in a game: the down arrow and S.
bool isDownKey(LogicalKeyboardKey key) => key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS;
