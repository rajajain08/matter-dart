import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'bricks_autoplay.dart';
import 'bricks_view.dart';
import 'bricks_world.dart';

/// Bricks: a brick breaker in which nothing vanishes. A brick that has taken enough hits comes loose and falls.
final GameInfo bricksGame = GameInfo(
  slug: 'bricks',
  name: 'Bricks',
  tagline: 'Break the wall, dodge the rubble.',
  description:
      'A brick breaker where the bricks do not vanish: one that has taken enough hits comes loose as a rigid body '
      'and tumbles down. Clear five walls, catch the capsules and keep the paddle out from under the rubble.',
  icon: Icons.grid_view_rounded,
  accent: const Color(0xFFC084FC),
  howToPlay: const <String>[
    'Move the pointer, or drag, to slide the paddle. Tap to launch the ball.',
    'Keys: Left / Right or A / D to move, Space to launch.',
    'Rubble that lands on the paddle chips a piece off it: step aside, or bat it away with a moving paddle.',
    'Where the ball lands on the paddle sets its angle, and a moving paddle adds to it.',
    'Bricks with a light drop a capsule: W wide paddle, M three balls, S slow ball, H heavy ball.',
    'Bricks knocked loose in a row, before the ball comes back to the paddle, are worth up to four times as much.',
  ],
  uses: const <String>[
    'Body.setStatic',
    'CollisionFilter',
    'Engine.onCollisionStart',
    'Body.setPosition',
    'BodyOptions.isSensor',
    'BodyOptions.restitution',
    'Body.applyForce',
    'Body.setVelocity',
    'Body.scale',
    'EngineOptions.subSteps',
    'Query.raycast',
    'PhysicsView.painterBuilder',
  ],
  sourceDir: 'bricks',
  create: ({required bool preview}) => BricksGame(preview: preview),
);

/// The rules of Bricks.
///
/// Everything on the field is a body of one engine. The world has no gravity, so the ball flies straight; bricks
/// are static until they have taken their hits, then become dynamic and are pulled down by a force of the game's
/// own. A collision filter keeps the ball out of the rubble, the paddle is a static body moved by hand, and the
/// capsules are sensors.
///
/// Input is three methods, used by the stage, the keyboard, the tests and the autoplay alike: [movePaddleTo],
/// [steer] and [launch].
class BricksGame extends PhysicsGame {
  BricksGame({required super.preview});

  static const int startLives = 3;
  static const int maxBalls = 9;
  static const int capsulePoints = 50;
  static const int batPoints = 15;
  static const int levelBonus = 100;

  /// How fast the paddle has to be moving, in units per step, to bat rubble away instead of being chipped by it.
  static const double batSpeed = 3;

  /// How many pieces of rubble can chip the paddle, and how much of its width each one costs.
  static const int maxChips = 4;
  static const double chipShare = 0.1;

  static const double wideFactor = 1.5;
  static const double slowFactor = 0.7;

  /// How much faster the ball is on each new level.
  static const double levelSpeedUp = 0.08;

  /// The angle from straight up, in radians, at which a ball leaves the very end of the paddle.
  static const double steerAngle = 1.0;

  /// The smallest share of the ball's speed that is vertical, and that is horizontal: a ball can neither skim
  /// from side to side for ever nor bounce up and down on one spot.
  static const double minRise = 0.2;
  static const double minDrift = 0.05;

  /// The stage of a phone, width over height: the field a game has before any stage has been laid out.
  static const double _phoneAspect = 0.585;

  /// Sparks, floating texts and screen shake. Cosmetic: none of it feeds back into the simulation.
  final GameFx fx = GameFx();

  final List<Brick> _wall = <Brick>[];
  final List<Brick> _rubble = <Brick>[];
  final List<BrickBall> _balls = <BrickBall>[];
  final List<Capsule> _capsules = <Capsule>[];
  final Map<CapsuleKind, double> _effects = <CapsuleKind, double>{};

  // What happened during the last engine step, noted by the collision listener and acted on in [tick].
  final List<({Brick brick, Vector direction, Vector at})> _hits = <({Brick brick, Vector direction, Vector at})>[];
  final List<Brick> _landed = <Brick>[];
  final List<Brick> _batted = <Brick>[];
  final List<Capsule> _caught = <Capsule>[];

  late Engine _engine;
  late BricksField _field;
  late Body _paddle;
  late BricksAutoplay _autoplayer;
  double _aspect = _phoneAspect;

  int _levelIndex = 0;
  int _lives = startLives;
  int _breakableLeft = 0;
  int _knockedLoose = 0;
  int _streak = 0;
  int _chips = 0;
  bool _serving = true;
  double _speedNow = 0;
  double _bannerLeft = 0;

  double _paddleWidth = 0;
  double _paddleStep = 0;
  double _paddleFlash = 0;
  double _targetX = 0;
  int _steer = 0;
  int _steerTicks = 0;
  bool _leftHeld = false;
  bool _rightHeld = false;

  @override
  Engine get engine => _engine;

  BricksField get field => _field;
  Body get paddle => _paddle;

  /// The bricks still in the wall, the ones that have come loose, the balls in flight and the capsules on their
  /// way down: for the painter and the tests to read, not to change.
  List<Brick> get wall => _wall;
  List<Brick> get rubble => _rubble;
  List<BrickBall> get balls => _balls;
  List<Capsule> get capsules => _capsules;

  int get lives => _lives;

  /// The current level, counting from 1.
  int get level => _levelIndex + 1;

  /// The wall being played.
  BrickLevel get currentLevel => preview ? previewLevel : brickLevels[_levelIndex];

  /// Whether a ball is sitting on the paddle, waiting for [launch].
  bool get isServing => _serving;

  /// Where that ball sits.
  Vector get servePosition => Vector(_paddle.position.x, _field.paddleTop - BricksField.ballRadius - 1);

  /// The paddle's width right now, and how many pieces of rubble have chipped it.
  double get paddleWidth => _paddleWidth;
  int get chips => _chips;

  /// From 1 just after rubble has hit the paddle down to 0: the painter flashes the paddle with it.
  double get paddleFlash => (_paddleFlash / 0.45).clamp(0.0, 1.0);

  /// Seconds for which the name of the level is still shown.
  double get bannerLeft => _bannerLeft;

  /// Seconds of [kind] left; 0 when it is not active.
  double effectLeft(CapsuleKind kind) => _effects[kind] ?? 0;

  /// The speed every ball is held at, in units per step.
  double get ballSpeed {
    final double slow = effectLeft(CapsuleKind.slow) > 0 ? slowFactor : 1;
    return _field.ballSpeed * (1 + levelSpeedUp * _levelIndex) * slow;
  }

  /// What a brick is worth times this: it grows with every four bricks knocked loose since the ball last met the
  /// paddle.
  int get multiplier => 1 + math.min(_streak ~/ 4, 3);

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Lives', '$_lives', icon: Icons.favorite_rounded),
    GameStat('Level', '$level/${brickLevels.length}'),
  ];

  @override
  String? get resultTitle => phase == GamePhase.won ? 'All five walls down' : 'Out of balls';

  @override
  String? get resultDetail {
    if (phase == GamePhase.won) return _lives == 1 ? 'On your last ball' : '$_lives balls to spare';
    return 'Level $level of ${brickLevels.length}, $_knockedLoose bricks knocked loose';
  }

  @override
  Widget buildStage(BuildContext context) => BricksStage(game: this);

  // ---------------------------------------------------------------------------------------------------- the world

  @override
  void build() => _buildWorld();

  /// Lays the field out for a stage that is [aspect] times as wide as it is tall. A game that is still waiting for
  /// the player is rebuilt for it there and then; one in progress keeps its field (the view letterboxes it) and
  /// takes the new shape at the next restart.
  void fitStage(double aspect) {
    if (preview || !aspect.isFinite || aspect <= 0) return;
    _aspect = aspect;
    if (phase == GamePhase.ready && BricksField.forStage(aspect) != _field) _buildWorld();
  }

  void _buildWorld() {
    _field = preview ? BricksField.preview : BricksField.forStage(_aspect);

    // No gravity: the ball must stay weightless. Rubble is pulled down by a force of its own, in [tick].
    //
    // Three sub-steps, against tunnelling (the engine has no continuous collision detection). The game holds the
    // ball at 9.3 units a step at most, on the fifth wall: about 3 units between collision checks, where the
    // thinnest thing it meets, the paddle, is 12 thick. It also bounces where it touches, not a third of a brick
    // deep. Even a ball batted by the corner of the paddle cannot beat `Body.maxVelocity` (25 a step, 8 a check).
    final Engine engine = Engine.create(EngineOptions(gravity: EngineGravityOptions(scale: 0), subSteps: 3));
    _engine = engine;
    _paddle = _field.paddle();
    engine.world.add(<Body>[..._field.walls(), _paddle]);
    // A preview that is lost restarts from inside a step: the engine it was running on must then stay silent.
    engine.onCollisionStart((pairs) {
      if (identical(engine, _engine)) _onContacts(pairs, started: true);
    });
    engine.onCollisionActive((pairs) {
      if (identical(engine, _engine)) _onContacts(pairs, started: false);
    });

    fx.clear();
    _wall.clear();
    _rubble.clear();
    _balls.clear();
    _capsules.clear();
    _effects.clear();
    _hits.clear();
    _landed.clear();
    _batted.clear();
    _caught.clear();
    _lives = startLives;
    _knockedLoose = 0;
    _streak = 0;
    _chips = 0;
    _paddleWidth = _field.paddleWidth;
    _paddleStep = 0;
    _paddleFlash = 0;
    _targetX = _field.centre;
    _steer = 0;
    _steerTicks = 0;
    _leftHeld = false;
    _rightHeld = false;
    _autoplayer = BricksAutoplay(this);
    _startLevel(0);
  }

  void _startLevel(int index) {
    _levelIndex = index;
    final BrickLevel level = currentLevel;
    for (int row = 0; row < level.rows.length; row++) {
      for (int column = 0; column < _field.columns; column++) {
        final BrickKind? kind = level.kindAt(row, column, _field.columns);
        if (kind != null) _wall.add(_field.brick(kind, row, column));
      }
    }
    _engine.world.add(<Body>[for (final Brick brick in _wall) brick.body]);

    // Hide the capsules in bricks of the game's choosing, one of each kind before any kind comes twice.
    final List<Brick> carriers = <Brick>[
      for (final Brick brick in _wall)
        if (brick.kind.breakable) brick,
    ]..shuffle(rng);
    final List<CapsuleKind> kinds = List<CapsuleKind>.of(CapsuleKind.values)..shuffle(rng);
    for (int i = 0; i < level.capsules && i < carriers.length; i++) {
      carriers[i].capsule = kinds[i % kinds.length];
    }

    _breakableLeft = carriers.length;
    _speedNow = ballSpeed;
    _bannerLeft = 2.2;
    _serving = true;
  }

  // -------------------------------------------------------------------------------------------------------- input

  /// Slides the paddle towards the world coordinate [x], as fast as it can go: the pointer and the finger.
  void movePaddleTo(double x) {
    if (isRunning) _targetX = x;
  }

  /// Holds the paddle moving left (-1) or right (1), or lets it go (0): the keys.
  void steer(int direction) {
    // Letting go always counts, so a key released while the game is paused does not stick.
    if (direction != 0 && !isRunning) return;
    if (direction.sign != _steer) _steerTicks = 0;
    _steer = direction.sign;
  }

  /// Sends the waiting ball off the paddle.
  void launch() {
    if (!isRunning || !_serving) return;
    _serving = false;
    // A paddle on the move throws the ball its way; a still one sends it up, a little to one side.
    final double lean =
        _paddleStep.abs() > 0.5 ? (_paddleStep * 0.08).clamp(-0.7, 0.7) : (rng.nextBool() ? 0.25 : -0.25);
    _addBall(servePosition, Vector(math.sin(lean), -math.cos(lean)) * _speedNow);
  }

  @override
  bool handleKey(KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    if (isLeftKey(key) || isRightKey(key)) {
      final bool held = event is! KeyUpEvent;
      if (isLeftKey(key)) {
        _leftHeld = held;
      } else {
        _rightHeld = held;
      }
      steer((_rightHeld ? 1 : 0) - (_leftHeld ? 1 : 0));
      return true;
    }
    if (event is KeyDownEvent && isRunning && (key == LogicalKeyboardKey.space || isUpKey(key))) {
      launch();
      return true;
    }
    return false;
  }

  // --------------------------------------------------------------------------------------------------- every step

  @override
  void tick(double delta) {
    final double seconds = delta / 1000;
    fx.update(delta);
    _settleContacts();
    _runTimers(seconds);
    if (autoplay) _autoplayer.play();
    _movePaddle();
    _flyBalls(seconds);
    _dropRubble(seconds);
    _capsules.removeWhere((capsule) {
      final bool gone = capsule.body.position.y > _field.height + BricksField.capsuleHeight;
      if (gone) _engine.world.remove(capsule.body);
      return gone;
    });

    // Either of these can end the game (and a preview then starts again), so they come last.
    if (_breakableLeft == 0) {
      _clearLevel();
    } else if (!_serving && _balls.isEmpty) {
      _loseBall();
    }
  }

  void _runTimers(double seconds) {
    for (final CapsuleKind kind in CapsuleKind.values) {
      final double left = effectLeft(kind);
      if (left > 0) _effects[kind] = math.max(0, left - seconds);
    }
    if (_paddleFlash > 0) _paddleFlash -= seconds;
    if (_bannerLeft > 0) _bannerLeft -= seconds;
    for (final Brick brick in _wall) {
      if (brick.flash > 0) brick.flash -= seconds;
    }
    for (final Brick brick in _rubble) {
      if (brick.flash > 0) brick.flash -= seconds;
    }
  }

  void _movePaddle() {
    // Capsules and rubble change the paddle's width. The body itself is rescaled (a static body can be), a little
    // each step so that it grows and shrinks instead of jumping.
    final double wide = effectLeft(CapsuleKind.wide) > 0 ? wideFactor : 1;
    final double wanted = _field.paddleWidth * wide * (1 - chipShare * _chips);
    if ((wanted - _paddleWidth).abs() > 0.01) {
      final double width = (wanted - _paddleWidth).abs() < 0.5 ? wanted : _paddleWidth + (wanted - _paddleWidth) * 0.25;
      _paddle.scale(width / _paddleWidth, 1);
      _paddleWidth = width;
    }

    if (_steer != 0) {
      // A held key eases in, so that a tap is a nudge.
      _steerTicks++;
      _targetX = _paddle.position.x + _steer * _field.keyStep * math.min(1, 0.35 + _steerTicks * 0.13);
    }
    final double half = _paddleWidth / 2;
    _targetX = _targetX.clamp(_field.left + half, _field.right - half);
    _paddleStep = (_targetX - _paddle.position.x).clamp(-BricksField.paddleMaxStep, BricksField.paddleMaxStep);

    // The paddle is a static body moved by hand. The `true` makes this move its velocity for the coming step: that
    // is what the rubble it strikes is batted away with. (A plain `setPosition` would be a teleport.)
    _paddle.setPosition(Vector(_paddle.position.x + _paddleStep, _field.paddleY), true);
  }

  void _flyBalls(double seconds) {
    _speedNow += (ballSpeed - _speedNow) * 0.12;
    for (int i = _balls.length - 1; i >= 0; i--) {
      final BrickBall ball = _balls[i];
      if (ball.body.position.y > _field.height + BricksField.ballRadius * 3) {
        _engine.world.remove(ball.body);
        _balls.removeAt(i);
        continue;
      }
      if (!ball.isOut && ball.body.position.y > _field.paddleTop) {
        // Past the top of the paddle: out. From here on it meets only the walls, so the end of the paddle can
        // neither swat it back into play nor squeeze it against a wall.
        ball.isOut = true;
        ball.body.collisionFilter = CollisionFilter(category: Layer.ball, mask: Layer.wall);
      }
      _steady(ball, seconds);
      ball.trail.add(Offset(ball.body.position.x, ball.body.position.y));
      if (ball.trail.length > 9) ball.trail.removeAt(0);
    }
  }

  /// Keeps a ball in flight honest: one speed, never stuck to a surface, never caught in a flat or an upright loop.
  void _steady(BrickBall ball, double seconds) {
    final Body body = ball.body;
    double x = body.velocity.x;
    double y = body.velocity.y;

    // A contact that closes at under two units a step is a resting one to the solver by default, which does not
    // bounce it whatever the restitution: a ball that grazes a wall would slide along it.
    // (`EngineOptions(restingThreshold: ...)` lowers that limit for one engine. This game keeps the default and
    // does the job here, where it can also turn round a ball still pressing on a contact from an earlier step.)
    // Wherever the ball is not parting from a surface it touched, finish the bounce: keep what it has along the
    // surface and send it out as steeply as it came in.
    for (final touch in ball.touching) {
      final Vector normal = touch.normal;
      final double out = x * normal.x + y * normal.y;
      if (out > 1e-9) continue; // Bounced by the solver.
      final double alongX = x - out * normal.x;
      final double alongY = y - out * normal.y;
      final double closing = math.min(touch.closing, 0.999);
      // For a contact that began earlier there is no way in to mirror: turn its remaining approach round.
      final double away =
          closing > 0
              ? math.sqrt(alongX * alongX + alongY * alongY) * closing / math.sqrt(1 - closing * closing)
              : -out;
      x = alongX + away * normal.x;
      y = alongY + away * normal.y;
    }
    ball.touching.clear();

    final double speed = math.sqrt(x * x + y * y);
    if (speed < 1e-6) {
      x = 0;
      y = -1;
    } else {
      x /= speed;
      y /= speed;
    }

    // A ball that has seen neither the paddle nor a breakable brick for a long time is going round in circles
    // somewhere, between steel bricks perhaps. Turn it a little.
    ball.idle += seconds;
    if (ball.idle > 12) {
      ball.idle = 8;
      final double turn = (0.25 + rng.nextDouble() * 0.35) * (rng.nextBool() ? 1 : -1);
      final double turnedX = x * math.cos(turn) - y * math.sin(turn);
      y = x * math.sin(turn) + y * math.cos(turn);
      x = turnedX;
    }

    // Never nearly level (it would cross the field for ever without coming down) and never dead upright (it would
    // bounce on one spot).
    if (y.abs() < minRise) {
      y = y > 0 ? minRise : -minRise;
      x = (x < 0 ? -1 : 1) * math.sqrt(1 - y * y);
    } else if (x.abs() < minDrift) {
      x = (x == 0 ? body.position.x < _field.centre : x > 0) ? minDrift : -minDrift;
      y = (y < 0 ? -1 : 1) * math.sqrt(1 - x * x);
    }

    // Nothing slows the ball (no gravity, no drag, a perfect bounce), but a bounce off a corner or a moving paddle
    // can leave it a little fast or slow. Hold it at the speed of the level.
    body.setVelocity(Vector(x * _speedNow, y * _speedNow));
  }

  void _dropRubble(double seconds) {
    for (int i = _rubble.length - 1; i >= 0; i--) {
      final Brick brick = _rubble[i];
      final Body body = brick.body;
      if (body.position.y > _field.height + 40 || brick.crumbleIn <= 0) {
        _engine.world.remove(body);
        _rubble.removeAt(i);
        continue;
      }
      // Gravity for rubble only: a force in proportion to the mass, applied every step.
      body.applyForce(body.position, Vector(0, body.mass * BricksField.rubbleGravity));

      // Rubble that has come to rest (it can only be lying on the paddle) crumbles away.
      brick.stillFor = body.speed < 0.3 ? brick.stillFor + seconds : 0;
      if (brick.stillFor > 2) brick.crumbleIn = math.min(brick.crumbleIn, 0.4);
      brick.crumbleIn -= seconds;
    }
  }

  // --------------------------------------------------------------------------------------------------- collisions

  /// Notes what the collisions of this step mean for the game. Nothing is added to or removed from the world
  /// here, in the middle of a step: [_settleContacts] does that before the next one.
  void _onContacts(List<Pair> pairs, {required bool started}) {
    for (final Pair pair in pairs) {
      final Object? a = pair.bodyA.userData;
      final Object? b = pair.bodyB.userData;
      if (a is BrickBall) {
        _ballTouches(a, pair.bodyB, pair, 1, started);
      } else if (b is BrickBall) {
        _ballTouches(b, pair.bodyA, pair, -1, started);
      } else if (started && pair.involves(_paddle)) {
        final bool paddleIsA = identical(pair.bodyA, _paddle);
        final Object? other = paddleIsA ? b : a;
        if (other is Capsule) {
          _caught.add(other);
        } else if (other is Brick && !other.isSpent) {
          if (_paddleStep.abs() >= batSpeed) {
            // Struck by a paddle on the move: batted away. The kick itself is the engine's work.
            _batted.add(other);
          } else {
            // Come down on top of a paddle that was (nearly) at rest: its centre is above the paddle and the
            // contact faces up.
            final double up = pair.collision.normal!.y * (paddleIsA ? -1 : 1);
            if (up < -0.3 && other.body.position.y < _field.paddleTop) _landed.add(other);
          }
        }
      }
    }
  }

  /// [ball] is touching [other]. The collision normal points from the pair's second body to its first; [side]
  /// turns it so that it points at the ball.
  void _ballTouches(BrickBall ball, Body other, Pair pair, double side, bool started) {
    final Vector normal = pair.collision.normal!;
    final Vector towardsBall = Vector(normal.x * side, normal.y * side);
    // Inside a step a body's velocity is per sub-step, so only its direction is used, here and below.
    final Vector heading = ball.body.velocity.normalise();
    final double closing = started ? math.max(0.0, -Vector.dot(heading, towardsBall)) : 0.0;
    ball.touching.add((normal: towardsBall, closing: closing));
    if (!started) return;

    final Vector at = pair.collision.supports.first;
    if (identical(other, _paddle)) {
      _offPaddle(ball, towardsBall, at);
      return;
    }
    final Object? data = other.userData;
    if (data is Brick) {
      _hits.add((brick: data, direction: heading, at: Vector.copy(at)));
      if (data.kind.breakable) ball.idle = 0;
    } else {
      fx.burst(at, const Color(0xFF8B8FA8), count: _sparks(3), speed: 1.2, life: 0.22, size: 1.5);
    }
  }

  /// A ball has come down on the paddle. Where it lands decides where it goes, as players expect: straight up
  /// from the middle, steeper towards the ends, and a moving paddle adds its "english". The new velocity is set
  /// right here, in the collision event: the solver then finds the two already parting and leaves them alone.
  void _offPaddle(BrickBall ball, Vector towardsBall, Vector at) {
    // Only a ball that is still above the top face is steered, a corner catch included. One that is dropping
    // past the end of the paddle is left to the solver, and is out a moment later.
    if (ball.body.position.y > _field.paddleTop || towardsBall.y >= 0) return;
    final double reach = (ball.body.position.x - _paddle.position.x) / (_paddleWidth / 2);
    final double angle = (reach.clamp(-1.0, 1.0) * steerAngle + _paddleStep * 0.03).clamp(-1.2, 1.2);
    ball.body.setVelocity(Vector(math.sin(angle), -math.cos(angle)) * _speedNow);
    ball.idle = 0;
    _streak = 0;
    fx.burst(at, shade(bricksGame.accent, 0.5), count: _sparks(4), speed: 1.6, life: 0.25, size: 1.6);
  }

  void _settleContacts() {
    for (final hit in _hits) {
      _hitBrick(hit.brick, hit.direction, hit.at);
    }
    _hits.clear();
    for (final Brick brick in _landed) {
      _chipPaddle(brick);
    }
    _landed.clear();
    for (final Brick brick in _batted) {
      _bat(brick);
    }
    _batted.clear();
    for (final Capsule capsule in _caught) {
      _collect(capsule);
    }
    _caught.clear();
  }

  void _hitBrick(Brick brick, Vector direction, Vector at) {
    if (brick.isLoose) return; // Two balls, one brick.
    final Color color = brick.kind.color;
    if (!brick.kind.breakable) {
      fx.burst(at, shade(color, 0.5), count: _sparks(4), speed: 1.4, life: 0.25, size: 1.5);
      return;
    }
    brick.hitsLeft = effectLeft(CapsuleKind.heavy) > 0 ? 0 : brick.hitsLeft - 1;
    brick.flash = Brick.flashSeconds;
    if (brick.hitsLeft > 0) {
      fx.burst(at, shade(color, 0.35), count: _sparks(5), speed: 2, life: 0.3, size: 1.8);
      return;
    }
    knockLoose(brick, direction: direction, at: at);
  }

  /// Takes [brick] out of the wall: it becomes a dynamic body and falls. [direction] is the way the ball was
  /// going and [at] where it struck.
  @visibleForTesting
  void knockLoose(Brick brick, {Vector? direction, Vector? at}) {
    if (brick.isLoose || !_wall.remove(brick)) return;
    final Body body = brick.body;
    direction ??= Vector(0, -1);
    at ??= body.position;
    brick
      ..isLoose = true
      ..hitsLeft = 0;
    _rubble.add(brick);

    // Static to dynamic at run time: the body takes back the mass, bounce and friction it was created with. As
    // rubble it also changes layer: the ball and the standing bricks no longer meet it, the paddle and the other
    // rubble do.
    body.collisionFilter = BricksField.rubbleFilter();
    body.setStatic(false);
    // A shove the way the ball was going, and a spin from where it was struck.
    body.setVelocity(Vector(direction.x * 1.6, direction.y * 1.6 - 0.4));
    final double lever = (at.x - body.position.x) * direction.y - (at.y - body.position.y) * direction.x;
    body.setAngularVelocity((lever * 0.02).clamp(-0.3, 0.3));

    if (brick.kind.breakable) _breakableLeft--;
    _knockedLoose++;
    final int points = brick.kind.points * multiplier;
    final String bonus = multiplier > 1 ? ' x$multiplier' : '';
    _streak++;
    score += points;

    // The tougher the brick, the bigger the bang.
    final int toughness = brick.kind.hits;
    fx.burst(at, shade(brick.kind.color, 0.2), count: _sparks(5 + 4 * toughness), speed: 2 + 0.6 * toughness);
    if (toughness > 1) fx.shake(toughness == 2 ? 1.5 : 4);
    _popup(body.position, '+$points$bonus', shade(brick.kind.color, 0.3));

    final CapsuleKind? capsule = brick.capsule;
    if (capsule != null) {
      final Capsule dropped = _field.capsule(capsule, body.position);
      _capsules.add(dropped);
      _engine.world.add(dropped.body);
    }
  }

  void _chipPaddle(Brick brick) {
    if (brick.isSpent) return;
    brick
      ..isSpent = true
      ..crumbleIn = math.min(brick.crumbleIn, 1.0);
    if (_chips < maxChips) _chips++;
    _paddleFlash = 0.45;
    const Color red = Color(0xFFF87171);
    fx.shake(2.5);
    fx.burst(brick.body.position, red, count: _sparks(10), speed: 2.4, life: 0.4);
    _popup(Vector(_paddle.position.x, _field.paddleTop - 14), 'Chipped!', red);
  }

  void _bat(Brick brick) {
    if (brick.isSpent) return;
    brick
      ..isSpent = true
      ..crumbleIn = math.min(brick.crumbleIn, 1.2);
    score += batPoints;
    fx.burst(brick.body.position, Colors.white, count: _sparks(8), speed: 2.6, life: 0.35);
    _popup(brick.body.position, 'Batted +$batPoints', Colors.white);
  }

  void _collect(Capsule capsule) {
    if (!_capsules.remove(capsule)) return;
    _engine.world.remove(capsule.body);
    final CapsuleKind kind = capsule.kind;
    if (kind == CapsuleKind.multi) {
      _splitBalls();
    } else {
      _effects[kind] = kind.seconds;
      // A wide paddle is also a mended one.
      if (kind == CapsuleKind.wide) _chips = 0;
    }
    score += capsulePoints;
    fx.burst(capsule.body.position, kind.color, count: _sparks(14), speed: 2.6, life: 0.45);
    _popup(Vector(_paddle.position.x, _field.paddleTop - 14), kind.label, kind.color);
  }

  /// Every ball in flight becomes three.
  void _splitBalls() {
    if (_serving) launch();
    for (final BrickBall ball in List<BrickBall>.of(_balls)) {
      for (final double turn in const <double>[-0.5, 0.5]) {
        if (_balls.length >= maxBalls) return;
        _addBall(ball.body.position, ball.body.velocity.rotate(turn));
      }
    }
  }

  void _addBall(Vector at, Vector velocity) {
    final BrickBall ball = _field.ball(at, velocity);
    _balls.add(ball);
    _engine.world.add(ball.body);
  }

  // ------------------------------------------------------------------------------------------------ lives, levels

  void _loseBall() {
    _lives--;
    _effects.clear();
    _chips = 0;
    _streak = 0;
    fx.shake(4);
    changed();
    if (_lives == 0) {
      lose();
      return;
    }
    _popup(Vector(_field.centre, _field.paddleTop - 40), _lives == 1 ? 'Last ball' : 'Ball lost', Colors.white);
    _serving = true;
  }

  void _clearLevel() {
    score += levelBonus * level;
    fx.shake(5);
    if (preview || _levelIndex + 1 >= brickLevels.length) {
      win();
      return;
    }

    // The balls leave the field and whatever steel is left goes with a puff. Rubble still in the air keeps falling.
    for (final BrickBall ball in _balls) {
      fx.burst(ball.body.position, Colors.white, count: _sparks(10), speed: 2.5);
      _engine.world.remove(ball.body);
    }
    _balls.clear();
    for (final Brick brick in _wall) {
      fx.burst(brick.body.position, shade(brick.kind.color, 0.3), count: _sparks(6));
      _engine.world.remove(brick.body);
    }
    _wall.clear();
    _chips = 0;
    _streak = 0;
    _startLevel(_levelIndex + 1);
    changed();
  }

  // ------------------------------------------------------------------------------------------------------ effects

  /// A preview keeps its effects light: half the sparks and no texts.
  int _sparks(int count) => preview ? (count + 1) ~/ 2 : count;

  void _popup(Vector at, String text, Color color) {
    if (preview) return;
    // Kept clear of the side walls, which would cut the text in half.
    fx.popup(Vector(at.x.clamp(_field.left + 40, _field.right - 40), at.y), text, color: color, fontSize: 12);
  }
}
