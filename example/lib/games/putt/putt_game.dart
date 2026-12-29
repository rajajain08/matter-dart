import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'putt_caddie.dart';
import 'putt_course.dart';
import 'putt_hole.dart';
import 'putt_view.dart';

/// Putt: nine holes of mini golf seen from above.
final GameInfo puttGame = GameInfo(
  slug: 'putt',
  name: 'Putt',
  tagline: 'Nine holes of mini golf with moving trouble.',
  description:
      'Mini golf seen from above. Every hole brings a new kind of trouble: a bank shot, bumpers, sand, a sliding '
      'door, a windmill, water, a slope. The roll, every bounce and every kick is the physics engine at work.',
  icon: Icons.golf_course_rounded,
  accent: const Color(0xFFA3E635),
  howToPlay: const <String>[
    'Drag back anywhere and let go to putt: the longer the pull, the harder the shot.',
    'The dotted line shows the first bounce. Wait for the ball to stop before the next putt.',
    'Keys: Left and Right turn the aim, Up and Down set the power, Space putts.',
    'Water costs a stroke, and a hole is picked up after $kStrokeLimit. The fewest strokes win.',
  ],
  uses: const <String>[
    'BodyOptions.isSensor',
    'Engine.onCollisionStart',
    'Engine.onCollisionEnd',
    'Body.frictionAir',
    'Body.setPosition',
    'Body.setAngle',
    'Query.raycast',
    'BodyOptions.restitution',
    'Forces.accelerate',
    'Forces.attract',
    'Engine.gravity',
    'EngineOptions.subSteps',
    'EngineOptions.restingThreshold',
    'Sleeping.set',
  ],
  sourceDir: 'putt',
  scoreLabel: 'Strokes',
  lowerScoreIsBetter: true,
  create: ({required bool preview}) => PuttGame(preview: preview),
);

/// Where a round is between two putts.
enum _Stage {
  /// The ball is being aimed or is rolling.
  play,

  /// The hole is finished and its result is on show.
  done,

  /// The finished hole is sliding out.
  leaving,

  /// The next hole is sliding in.
  arriving,
}

/// The rules of Putt: strokes, par, the order of the holes, and autoplay. The physics of a hole is in [PuttHole].
///
/// Everything a player can do is a plain method, so the game plays the same from a gesture, a key, a test or
/// autoplay:
///
/// ```dart
/// final game = PuttGame(preview: false)..restart();
/// game.start();
/// game.aim(-math.pi / 2, 0.55); // straight up the green, a little over half power
/// game.putt();
/// game.advance(steps: 240);
/// ```
class PuttGame extends PhysicsGame {
  PuttGame({required super.preview, super.seed, int? firstHole}) : firstHole = firstHole ?? (preview ? 5 : 0);

  /// Index in [kCourse] of the hole the round starts on. The round is always all nine holes, in order, wrapping
  /// round. The miniature starts on the windmill, which shows what the game is at a glance.
  final int firstHole;

  /// Length of a pull, in world units, that gives full power.
  static const double fullPull = 110;

  /// Putts weaker than this are not made: letting go of a pull this short cancels it.
  static const double minPower = 0.06;

  static const int _slideSteps = 22;

  // Autoplay: steps it thinks about a putt, and steps it takes to draw the putter back.
  static const int _thinkSteps = 40;
  static const int _drawBackSteps = 26;

  /// Sparks and screen shake.
  final GameFx fx = GameFx();

  /// Strokes taken on each hole of [kCourse], or null for a hole not finished yet.
  final List<int?> card = List<int?>.filled(kCourse.length, null);

  /// The last few places of the rolling ball, oldest first.
  final List<Vector> trail = <Vector>[];

  late PuttHole _hole;
  PuttCaddie? _caddie;
  int _index = 0;
  int _played = 0;
  int _strokes = 0;
  int _banked = 0;
  _Stage _stage = _Stage.play;
  int _wait = 0;
  double _slide = 0;

  double _aimAngle = 0;
  double _aimPower = 0.5;
  bool _pulling = false;
  bool _aimedByHand = false;
  bool _left = false, _right = false, _up = false, _down = false;
  int _turnHeld = 0;
  int _drawnBack = 0;
  Putt? _plan;
  int _puttAt = 0;

  String _bannerTitle = '';
  String _bannerDetail = '';
  bool _bannerIsResult = false;
  int _bannerAge = 1 << 20;

  /// The hole being played.
  PuttHole get hole => _hole;

  @override
  Engine get engine => _hole.engine;

  /// Index in [kCourse] of the hole being played.
  int get holeIndex => _index;

  /// Strokes taken on this hole so far, penalties included.
  int get strokes => _strokes;

  /// Holes finished in this round.
  int get holesPlayed => _played;

  /// Direction of the next putt, in radians.
  double get aimAngle => _aimAngle;

  /// Power of the next putt, from 0 to 1.
  double get aimPower => _aimPower;

  /// Whether the next putt is being lined up right now (a pull, the keys, or autoplay drawing back).
  bool get isAiming => _pulling || _aimedByHand || _drawnBack > 0;

  /// Whether a putt can be made now: the ball has stopped and the hole is still on.
  bool get canPutt {
    return phase == GamePhase.playing && _stage == _Stage.play && _hole.atRest && _strokes < kStrokeLimit;
  }

  /// How far the green is off the stage while holes change: 0 in place, towards 1 on its way out, from -1 on
  /// its way in.
  double get slide => _slide;

  /// The message over the green ("Birdie!", "Splash!"), the words that go with it, and its age in steps.
  String get bannerTitle => _bannerTitle;
  String get bannerDetail => _bannerDetail;
  int get bannerAge => _bannerAge;

  /// Whether the message is the result of a hole, which is shown large.
  bool get bannerIsResult => _bannerIsResult;

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Hole', '${_index + 1}/${kCourse.length}', icon: Icons.flag_rounded),
    GameStat('Par', '${_hole.spec.par}'),
    GameStat('Shots', '$_strokes'),
  ];

  @override
  String? get resultTitle {
    final int over = score - kCoursePar;
    return over < 0 ? 'Under par!' : (over == 0 ? 'Level par' : 'Round complete');
  }

  @override
  String? get resultDetail {
    final int over = score - kCoursePar;
    if (over == 0) return 'Exactly the par of $kCoursePar';
    return '${over.abs()} ${over < 0 ? 'under' : 'over'} the par of $kCoursePar';
  }

  @override
  void build() {
    fx.clear();
    card.fillRange(0, card.length, null);
    _played = 0;
    _banked = 0;
    _stage = _Stage.play;
    _wait = 0;
    _slide = 0;
    _aimPower = 0.5;
    _left = _right = _up = _down = false;
    _teeUp(firstHole % kCourse.length);
  }

  /// Starts hole [index] of [kCourse]: a new little world with the ball on the tee.
  void _teeUp(int index) {
    _index = index;
    _hole = PuttHole(kCourse[index]);
    _caddie = null;
    _strokes = 0;
    trail.clear();
    _pulling = false;
    _settleAim();
    _say('Hole ${index + 1}', '${_hole.spec.name}, par ${_hole.spec.par}');
    // The page shows the new hole number and par, and the stage has to pick up the new engine.
    changed();
  }

  /// Points the aim at the cup: the starting point for the keys, and a hint on a new lie.
  void _settleAim() {
    _aimAngle = Vector.angle(_hole.ball.position, _hole.cup);
    _aimedByHand = false;
    _plan = null;
    _drawnBack = 0;
    _turnHeld = 0;
  }

  void _say(String title, String detail, {bool result = false}) {
    _bannerTitle = title;
    _bannerDetail = detail;
    _bannerIsResult = result;
    _bannerAge = 0;
  }

  // ---- What the player can do -------------------------------------------------------------------------------

  /// Sets the direction ([angle], radians) and [power] (0 to 1) of the next putt.
  void aim(double angle, double power) {
    if (phase != GamePhase.playing) return;
    _aimAngle = angle;
    _aimPower = power.clamp(0.0, 1.0);
    _aimedByHand = true;
  }

  /// Aims by pulling back, like a slingshot: [drag] is how far the pointer has moved since it went down, in
  /// world units. The putt goes the opposite way, harder the longer the pull.
  void pull(Vector drag) {
    if (phase != GamePhase.playing) return;
    final double length = drag.magnitude();
    if (length < 1) return;
    _pulling = true;
    aim(math.atan2(-drag.y, -drag.x), length / fullPull);
  }

  /// Lets go of a pull: putts, unless the pull was too short to mean it or the ball is still rolling.
  void release() {
    if (!_pulling) return;
    final bool meant = _aimPower >= minPower;
    cancelPull();
    if (meant) putt();
  }

  /// Abandons a pull without putting.
  void cancelPull() {
    _pulling = false;
    _aimedByHand = false;
  }

  /// Strikes the ball with the current aim. Returns false (and does nothing) while the ball is still rolling,
  /// between holes, or when the game is not running.
  bool putt() {
    if (!canPutt) return false;
    _hole.strike(_aimAngle, math.max(_aimPower, minPower));
    _caddie?.forget();
    _plan = null;
    _aimedByHand = false;
    _drawnBack = 0;
    _strokes++;
    score = _banked + _strokes;
    return true;
  }

  @override
  bool handleKey(KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    final bool isArrow = isLeftKey(key) || isRightKey(key) || isUpKey(key) || isDownKey(key);
    if (event is KeyDownEvent && key == LogicalKeyboardKey.space) return putt();
    if (!isArrow || event is KeyRepeatEvent) return isArrow;

    final bool held = event is KeyDownEvent;
    if (isLeftKey(key)) _left = held;
    if (isRightKey(key)) _right = held;
    if (isUpKey(key)) _up = held;
    if (isDownKey(key)) _down = held;
    // Answer on this very frame; a key that stays down goes on turning in tick().
    if (held) _steerWithKeys();
    return true;
  }

  /// Turns the aim and changes the power for the keys that are down: slowly at first, for fine aiming.
  void _steerWithKeys() {
    final int turn = (_right ? 1 : 0) - (_left ? 1 : 0);
    final int push = (_up ? 1 : 0) - (_down ? 1 : 0);
    _turnHeld = turn == 0 ? 0 : _turnHeld + 1;
    if (turn == 0 && push == 0) return;
    aim(_aimAngle + turn * (_turnHeld < 20 ? 0.006 : 0.03), _aimPower + push * 0.012);
  }

  // ---- One step ---------------------------------------------------------------------------------------------

  @override
  void tick(double delta) {
    fx.update(delta);
    _bannerAge++;

    final bool wasAtRest = _hole.atRest;
    _hole.step();
    for (final HoleEvent event in _hole.events) {
      _react(event);
    }
    _hole.events.clear();
    _leaveTrail();
    // A ball that has just stopped: aim at the cup again, unless the player is already lining up the next putt.
    if (_hole.atRest && !wasAtRest && !isAiming) _settleAim();

    switch (_stage) {
      case _Stage.play:
        if (_hole.atRest && _strokes >= kStrokeLimit) {
          _finishHole('Picked up');
        } else {
          _steerWithKeys();
          if (autoplay) _playItself();
        }
      case _Stage.done:
        if (--_wait > 0) return;
        if (_played == kCourse.length) {
          win();
        } else {
          _stage = _Stage.leaving;
        }
      case _Stage.leaving:
        _slide += 1 / _slideSteps;
        if (_slide < 1) return;
        _teeUp((_index + 1) % kCourse.length);
        _slide = -1;
        _stage = _Stage.arriving;
      case _Stage.arriving:
        _slide += 1 / _slideSteps;
        if (_slide < 0) return;
        _slide = 0;
        _stage = _Stage.play;
    }
  }

  void _react(HoleEvent event) {
    switch (event.kind) {
      case HoleEventKind.wall:
        // Only a hard knock is worth a shake.
        if (event.speed > 7) fx.shake(preview ? 1 : math.min(3, event.speed * 0.25));
        if (event.speed > 3) fx.burst(event.at, const Color(0xFFE5E7EB), count: 4, speed: 1.6, life: 0.3, size: 1.6);
      case HoleEventKind.bumper:
        fx.shake(preview ? 1 : 2);
        fx.burst(event.at, const Color(0xFFF9A8D4), count: preview ? 5 : 10, speed: 3);
      case HoleEventKind.lipOut:
        _say('Lip out!', 'too fast for the cup');
      case HoleEventKind.splash:
        trail.clear();
        fx.burst(event.at, const Color(0xFF7DD3FC), count: preview ? 8 : 18, speed: 2.4, life: 0.7);
        _strokes = math.min(_strokes + 1, kStrokeLimit);
        score = _banked + _strokes;
        _say('Splash!', 'one stroke penalty');
        if (_strokes >= kStrokeLimit) _finishHole('Picked up');
      case HoleEventKind.holed:
        fx.burst(event.at, puttGame.accent, count: preview ? 12 : 28, speed: 3.4, life: 0.8);
        _finishHole(_resultName(_strokes, _hole.spec.par));
    }
  }

  /// Writes the hole on the card and shows its result for a moment.
  void _finishHole(String result) {
    card[_index] = _strokes;
    _banked += _strokes;
    _strokes = 0;
    _played++;
    _pulling = false;
    final int taken = card[_index]!;
    _say(result, '$taken ${taken == 1 ? 'stroke' : 'strokes'}  ·  par ${_hole.spec.par}', result: true);
    _stage = _Stage.done;
    _wait = preview ? 60 : 110;
    changed();
  }

  static String _resultName(int strokes, int par) {
    if (strokes == 1) return 'Hole in one!';
    return switch (strokes - par) {
      <= -2 => 'Eagle!',
      -1 => 'Birdie!',
      0 => 'Par',
      1 => 'Bogey',
      2 => 'Double bogey',
      final int over => '$over over par',
    };
  }

  void _leaveTrail() {
    if (_hole.ball.speed > 0.4 && !_hole.holed) {
      trail.add(_hole.ball.position.clone());
      if (trail.length > 14) trail.removeAt(0);
    } else if (trail.isNotEmpty) {
      trail.removeAt(0);
    }
  }

  // ---- Autoplay ---------------------------------------------------------------------------------------------

  /// Plays like a careful beginner: lets the caddie find a putt, draws back and lets go, a little off.
  void _playItself() {
    if (!_hole.atRest) return;
    // The caddie comes with a copy of the hole to try putts on, so there is one only while autoplay needs it.
    final PuttCaddie caddie = _caddie ??= PuttCaddie(_hole.spec, quick: preview);
    final Vector ball = _hole.ball.position;
    // Thinking starts when the ball has stopped, and starts again if something knocks it on. The moment of the
    // putt is fixed now, because the caddie has to know where the door and the blades will be.
    if (caddie.lie == null || Vector.distance(caddie.lie!, ball) > 0.5) {
      _puttAt = _hole.clock + _thinkSteps + _drawBackSteps;
      caddie.study(ball, _puttAt);
      _plan = null;
      _drawnBack = 0;
    }
    caddie.think(preview ? 180 : 500);
    final int left = _puttAt - _hole.clock;
    if (left > _drawBackSteps) return;

    if (_plan == null) {
      // Time is up: go with the best idea so far.
      caddie.settle();
      final Putt? advice = caddie.choice;
      if (advice == null) {
        caddie.forget();
        return;
      }
      // The player's own error on top of the caddie's advice: a degree or two, and the power only roughly.
      _plan = (
        angle: advice.angle + (rng.nextDouble() - 0.5) * 0.06,
        power: (advice.power * (1 + (rng.nextDouble() - 0.5) * 0.28)).clamp(minPower, 1.0),
      );
    }
    _drawnBack++;
    _aimAngle = _plan!.angle;
    _aimPower = _plan!.power * math.min(1, _drawnBack / _drawBackSteps);
    if (left <= 0) putt();
  }

  @override
  Widget buildStage(BuildContext context) => PuttStage(game: this);
}
