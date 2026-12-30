import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'puck_pilot.dart';
import 'puck_table.dart';
import 'puck_view.dart';

/// Air hockey against the machine: first to seven goals.
///
/// A top-down table with no gravity. The puck is the only body that the engine moves; the two mallets are static
/// bodies moved by hand every step, the player's after the pointer or the arrow keys and the machine's by a
/// [MalletPilot].
///
/// ```dart
/// final game = PuckGame(preview: false)..restart();
/// game.start();
/// game.aimAt(Vector(180, 400)); // the player's mallet heads there
/// game.advance(steps: 60);
/// print('${game.score} : ${game.machineScore}');
/// ```
class PuckGame extends PhysicsGame {
  /// [level] is how good the machine is in the first match, from 1 to [PilotSkill.levels]. [seed] decides the
  /// serves and the machine's choices.
  PuckGame({required super.preview, super.seed, int level = 1}) : _nextLevel = level;

  /// The player's colour and the machine's.
  static const Color playerColor = Color(0xFF34D399);
  static const Color machineColor = Color(0xFFFB7185);

  static const int goalsToWin = 7;

  /// The lowest level that the game plays itself at (in a preview, or with [autoplay] on).
  static const int demoLevel = 4;

  /// The fastest the player's mallet follows the pointer, in units per step. It also keeps a flick of the finger
  /// from jumping the mallet over the puck.
  static const double maxMalletSpeed = 14;

  /// How fast the arrow keys move the mallet, in units per step.
  static const double keySpeed = 9;

  static const double _serveSpeed = 2.6;
  static const double _serveDelay = 1.1;

  /// Sparks and screen shake. Cosmetic: nothing in the game reads them.
  final GameFx fx = GameFx();

  /// The streak behind the puck.
  final PuckTrail trail = PuckTrail();

  late Engine _engine;
  late PuckTable _table;
  late MalletPilot _machine;
  late MalletPilot _standIn;
  Body? _puck;

  // The level of the next match. The only thing a restart keeps: it lasts for as long as the page is open.
  int _nextLevel;
  int _level = 1;
  int _machineScore = 0;

  // Input: where the pointer wants the mallet, which of left, right, up and down are held, and the direction
  // they add up to.
  Vector? _aim;
  final List<bool> _held = List<bool>.filled(4, false);
  Vector _steer = Vector(0, 0);

  // Set by the collision callback, acted on by the next tick.
  Side? _scored;
  Side? _winner;
  Side _serveTo = Side.player;
  double _wait = 0;
  double _still = 0;

  /// Which way the stage has turned the table: with the player on the left (true) or at the bottom. The stage sets
  /// it, and it only decides what the arrow keys mean.
  bool landscape = false;

  /// Who scored last, and how far the celebration of that goal has faded: 1 at the goal, 0 a second later.
  Side? lastScorer;
  double celebration = 0;

  @override
  Engine get engine => _engine;

  /// The puck, or null between a goal and the next serve.
  Body? get puck => _puck;

  /// The mallet of [side].
  Body mallet(Side side) => _table.mallets[side]!;

  /// Goals against the player in this match. ([score] is the player's own.)
  int get machineScore => _machineScore;

  /// How good the machine is in this match: 1 to [PilotSkill.levels].
  int get level => _level;

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Machine', '$_machineScore', icon: Icons.smart_toy_outlined),
    GameStat('Level', '$_level', icon: Icons.speed_rounded),
  ];

  @override
  String? get resultTitle =>
      _winner == Side.player ? 'You win $score–$_machineScore' : 'You lose $score–$_machineScore';

  @override
  String? get resultDetail {
    if (_nextLevel > _level) return 'A clear win. The machine steps up to level $_nextLevel.';
    if (_nextLevel < _level) return 'The machine eases off to level $_nextLevel.';
    if (_winner != Side.player) return 'Block its shots, then hit back while it is out of position.';
    return _level == PilotSkill.levels ? 'That was the machine at its best.' : 'Win by three to raise the level.';
  }

  @override
  void build() {
    // A table seen from above: nothing falls.
    _engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(x: 0, y: 0)));
    _table = PuckTable();
    _engine.world.add(_table.bodies);
    _engine.onCollisionStart(_onCollisions);
    _engine.onAfterUpdate(_afterStep);

    // A demonstration is played at [demoLevel] or above. Below that the machine is a beginner on purpose, and two
    // beginners do not make much of an advertisement.
    _level = autoplay ? math.max(_nextLevel, demoLevel) : _nextLevel;
    _machineScore = 0;
    _machine = MalletPilot(Side.machine, PilotSkill.level(_level.toDouble()), rng);
    // In autoplay the player's mallet is flown by a slightly weaker machine.
    _standIn = MalletPilot(Side.player, PilotSkill.level(_level - 0.3), rng);

    _aim = null;
    _held.fillRange(0, _held.length, false);
    _steer = Vector(0, 0);
    _scored = null;
    _winner = null;
    _wait = 0;
    lastScorer = null;
    celebration = 0;
    fx.clear();
    trail.clear();
    _serve(Side.player);
  }

  /// Sends the player's mallet towards [point] (world coordinates). It gets there at [maxMalletSpeed] and stops
  /// at the edge of its own half. Ignored while the game is not running.
  void aimAt(Vector point) {
    if (!isRunning) return;
    _aim = point;
  }

  /// Moves the player's mallet in the direction ([x], [y]), in world axes, at [keySpeed] until it is called again;
  /// `steer(0, 0)` stops it. This is what the arrow keys do. Ignored while the game is not running.
  void steer(double x, double y) {
    if (!isRunning) return;
    _steer = Vector(x, y);
  }

  @override
  bool handleKey(KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    final int direction =
        isLeftKey(key)
            ? 0
            : isRightKey(key)
            ? 1
            : isUpKey(key)
            ? 2
            : isDownKey(key)
            ? 3
            : -1;
    if (direction < 0) return false;
    _held[direction] = event is! KeyUpEvent;

    // The keys mean left, right, up and down on the screen. On a table turned on its side, screen right is up
    // the table (-y) and screen down is across it (+x).
    final double right = (_held[1] ? 1.0 : 0.0) - (_held[0] ? 1.0 : 0.0);
    final double down = (_held[3] ? 1.0 : 0.0) - (_held[2] ? 1.0 : 0.0);
    // Not through steer(): a key let go while the game is paused must still count as let go.
    _steer = landscape ? Vector(down, -right) : Vector(right, down);
    return true;
  }

  @override
  void tick(double delta) {
    final double seconds = delta / 1000;
    fx.update(delta);
    celebration = math.max(0, celebration - seconds);

    final Side? scored = _scored;
    if (scored != null) {
      _scored = null;
      _goal(scored);
    }

    final Vector player = mallet(Side.player).position.clone();
    final Vector machine = mallet(Side.machine).position.clone();
    _place(Side.player, autoplay ? _standIn.next(player, _puck, machine) : _playerNext(player));
    _place(Side.machine, _machine.next(machine, _puck, player));

    final Body? puck = _puck;
    if (puck == null) {
      _wait -= seconds;
      if (_wait > 0) return;
      switch (_winner) {
        case null:
          _serve(_serveTo);
        case Side.player:
          win();
        case Side.machine:
          lose();
      }
      return;
    }

    // A puck that has come to rest gets a push towards the middle, so that play never dies in a quiet spot.
    _still = puck.speed < 0.35 ? _still + seconds : 0;
    if (_still > 3) {
      _still = 0;
      final Vector toCentre = PuckTable.centre - puck.position;
      final double angle = math.atan2(toCentre.y, toCentre.x) + (rng.nextDouble() - 0.5) * 1.2;
      puck.setVelocity(Vector(math.cos(angle), math.sin(angle)) * 3.2);
    }
  }

  /// Runs at the end of every engine update: the solver has just decided how fast the puck leaves whatever it hit.
  void _afterStep() {
    final Body? puck = _puck;
    if (puck == null) {
      trail.fade();
      return;
    }
    // The hard limit behind [PuckTable.fastest]. A mallet at full tilt returns the puck at up to twice the speed
    // they met at; cut here, before the engine moves the puck again, it never travels at more than the limit.
    if (puck.speed > PuckTable.fastest) puck.setSpeed(PuckTable.fastest);
    trail.add(puck.position, puck.speed);
  }

  /// Where the player's mallet, now at [from], goes this step: after the keys if any are held, else towards the
  /// pointer, never faster than [maxMalletSpeed].
  Vector _playerNext(Vector from) {
    if (_steer.x != 0 || _steer.y != 0) {
      // The keys take over from wherever the pointer was last.
      _aim = null;
      return from + _steer.normalise() * keySpeed;
    }
    final Vector step = (_aim ?? from) - from;
    final double distance = step.magnitude();
    return distance <= maxMalletSpeed ? from + step : from + step * (maxMalletSpeed / distance);
  }

  /// Moves the mallet of [side] to [next], or as near to it as a mallet may go.
  void _place(Side side, Vector next) {
    final Vector within = PuckTable.reach(side, _clearOfPinnedPuck(side, PuckTable.reach(side, next)));
    // `true` makes the move the mallet's velocity for the coming update, and the solver hands that on to a puck
    // the mallet meets. Without it the mallet would be teleported, and a puck it landed on merely pushed aside.
    mallet(side).setPosition(within, true);
  }

  /// Stops a mallet that is about to squeeze the puck against something that does not give.
  ///
  /// A mallet is immovable, and so are the rails and the other mallet: a puck caught between two of them has
  /// nowhere to go, and the solver would push it deep into a rail. So when the place that the mallet of [side] at
  /// [next] would shove the puck to is taken, the mallet goes no further than leaning on the puck.
  Vector _clearOfPinnedPuck(Side side, Vector next) {
    final Body? puck = _puck;
    if (puck == null) return next;
    const double touching = PuckTable.malletRadius + PuckTable.puckRadius;
    final Vector apart = puck.position - next;
    final double distance = apart.magnitude();
    if (distance >= touching || distance == 0) return next;

    final Vector shove = apart * (1 / distance);
    final Vector shoved = next + shove * touching;
    final bool free =
        PuckTable.holds(shoved, PuckTable.puckRadius, slack: 1) &&
        Vector.distance(shoved, mallet(side.other).position) > touching - 1;
    return free ? next : puck.position - shove * (touching - 1);
  }

  void _serve(Side to) {
    // Towards [to], and always well off the centre line: 26 to 36 degrees off it, so that a serve nobody touches
    // meets the end wall beside the goal, not the goal. On the first two levels it is wider still, 52 to 62
    // degrees: the puck goes by way of the side rail and is not there to be smashed straight back from the
    // centre line.
    final double widest = _level <= 2 ? 0.9 : 0.45;
    final double angle = (widest + rng.nextDouble() * 0.17) * (rng.nextBool() ? 1 : -1);
    final Body puck = _table.newPuck(PuckTable.centre)
      ..setVelocity(Vector(math.sin(angle), -to.forward * math.cos(angle)) * _serveSpeed);
    _engine.world.add(puck);
    _puck = puck;
    _still = 0;
  }

  void _onCollisions(List<Pair> pairs) {
    final Body? puck = _puck;
    if (puck == null) return;
    for (final Pair pair in pairs) {
      final Body? other = pair.other(puck);
      if (other == null) continue;

      if (pair.isSensor) {
        // The puck is in a goal: a point for the side at the other end. The world is not changed from inside the
        // step; the next tick takes the puck off the table.
        _scored ??= identical(other, _table.goals[Side.player]) ? Side.machine : Side.player;
        continue;
      }

      // How hard they met: the speed at which the two were closing, in units per step.
      final double impact = pair.impactSpeed;
      if (impact < 1.5) continue;
      final Color color =
          identical(other, mallet(Side.player))
              ? playerColor
              : identical(other, mallet(Side.machine))
              ? machineColor
              : const Color(0xFFCBD5E1);
      fx.burst(
        pair.collision.supports.first,
        color,
        count: (impact * (preview ? 0.4 : 0.9)).round().clamp(2, 14),
        speed: 1 + impact * 0.22,
        life: 0.35,
        size: 2,
      );
      if (impact > 16 && !preview) fx.shake(1.5);
    }
  }

  void _goal(Side scorer) {
    final Body puck = _puck!;
    if (scorer == Side.player) {
      score += 1;
    } else {
      _machineScore += 1;
      changed();
    }
    lastScorer = scorer;
    celebration = 1;
    fx.burst(
      Vector(puck.position.x, scorer.other.goalY),
      scorer == Side.player ? playerColor : machineColor,
      count: preview ? 14 : 48,
      speed: 6.5,
      life: 0.9,
      size: 3.5,
    );
    fx.shake(preview ? 2 : 6);
    _engine.world.remove(puck);
    _puck = null;

    if (math.max(score, _machineScore) < goalsToWin) {
      // The side that let it in gets the puck.
      _serveTo = scorer.other;
      _wait = _serveDelay;
      return;
    }

    _winner = scorer;
    _wait = 0.9;
    // A one-sided match changes the level of the next one. A preview stays where it is.
    final int margin = score - _machineScore;
    if (autoplay) return;
    if (margin >= 3 && _level < PilotSkill.levels) _nextLevel = _level + 1;
    if (margin <= -5 && _level > 1) _nextLevel = _level - 1;
  }

  @override
  Widget buildStage(BuildContext context) => PuckStage(game: this);
}

/// Puck Duel in the gallery.
final GameInfo puckGame = GameInfo(
  slug: 'puck',
  name: 'Puck Duel',
  tagline: 'Out-shoot the machine on a frictionless table.',
  description:
      'Air hockey on a table with no gravity and no friction. The mallets are static bodies moved by hand: the puck '
      'cannot push them back, and it leaves them with the speed of your swing behind it. First to seven goals wins.',
  icon: Icons.sports_hockey_rounded,
  accent: PuckGame.playerColor,
  howToPlay: const <String>[
    'Drag, or just move the mouse: your mallet follows, inside your half.',
    'Arrow keys or WASD move it too.',
    'Knock the puck into the far goal. The faster you swing, the harder the shot.',
    'A shot across the table from near the centre line is the hardest to stop.',
    'First to 7 wins. Win by three and the machine gets better.',
  ],
  uses: const <String>[
    'Body.setPosition(position, true)',
    'Engine.onCollisionStart',
    'Pair.impactSpeed',
    'BodyOptions.isSensor',
    'BodyOptions.restitution',
    'BodyOptions.frictionAir',
    'EngineGravityOptions(x: 0, y: 0)',
    'Body.setSpeed',
    'Engine.onAfterUpdate',
    'PhysicsView.painterBuilder',
    'WorldTransform',
  ],
  sourceDir: 'puck',
  scoreLabel: 'Goals',
  create: ({required bool preview}) => PuckGame(preview: preview),
);
