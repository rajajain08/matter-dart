import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'tower_view.dart';
import 'tower_world.dart';

/// Tower: stack swinging blocks as high as you dare.
final GameInfo towerGame = GameInfo(
  slug: 'tower',
  name: 'Tower',
  tagline: 'Stack swinging blocks as high as you dare.',
  description:
      'A crane swings each block over the tower on a rope. Let go at the right moment: the block keeps its swing '
      'as it falls, and every block of the tower is a real body that leans, wobbles and topples.',
  icon: Icons.layers_rounded,
  accent: kTowerAccent,
  howToPlay: const <String>[
    'Tap or click anywhere to let go of the block. Keys: Space, Enter or the down arrow.',
    'The block keeps its swing while it falls, so let go a little early.',
    'Land dead centre for a Perfect. Perfect drops in a row are worth more each time.',
    'A drop that sends blocks off the tower costs one of three lives. Four blocks at once is a collapse: game over.',
    'The crane speeds up, the rope grows, the blocks shrink, and from the eighth block on the wind blows.',
  ],
  uses: const <String>[
    'Constraint',
    'Composite.remove',
    'Engine.onCollisionStart',
    'Body.setStatic',
    'Sleeping.set',
    'EngineOptions.subSteps',
    'Body.applyForce',
    'Body.setPosition',
    'CollisionFilter',
    'Body.userData',
    'PhysicsView.worldTop',
  ],
  sourceDir: 'tower',
  create: ({required bool preview}) => TowerGame(preview: preview),
);

/// The rules of Tower.
///
/// A static trolley runs back and forth along a rail and carries a block on a rope (a [Constraint]). [drop] removes
/// the rope, and from then on the block is an ordinary body: it falls with the velocity the swing gave it, lands on
/// the tower and is counted once it lies still. Blocks deep in the tower are turned static; the top few stay
/// dynamic, so a clumsy drop can still push them over. Blocks that fall off cost a life, and four at once end the
/// game.
class TowerGame extends PhysicsGame {
  TowerGame({required super.preview, super.seed});

  static const int startLives = 3;

  /// This many blocks coming down together is a collapse, which ends the game whatever lives are left.
  static const int collapseSize = 4;

  /// Blocks that fall off within this many seconds of each other fell together. It is less than the time the
  /// crane needs to bring and lower the next block, so that two bad drops in a row are two mishaps.
  static const double _together = 0.8;

  /// A block that rests within this many units of the centre of the one below, and this close to level with it
  /// (in radians), is a perfect drop.
  static const double perfectOffset = 6;
  static const double perfectTilt = 0.05;

  /// The bonus of a perfect drop is the length of the streak, up to this.
  static const int maxStreakBonus = 5;

  /// Milliseconds between letting a block go and the next one appearing, and how long the winch then takes.
  static const double _spawnDelay = 350;
  static const double _reelTime = 550;

  /// The sideways push of a gust at full strength, as a fraction of gravity.
  static const double _gustPush = 0.2;

  /// The autoplay holds on to a block that swings faster than this, in units per step.
  static const double _tooFast = 4.5;

  /// A block that has landed counts once it has moved less than this (units and radians per step) for this many
  /// steps in a row.
  static const double _stillSpeed = 0.25;
  static const double _stillSpin = 0.004;
  static const int _stillSteps = 12;

  /// The loose blocks are put to sleep once every one of them has moved less than this for this many steps.
  static const double _calmSpeed = 0.05;
  static const double _calmSpin = 0.001;
  static const int _calmStepsToSleep = 20;

  /// Sparks, floating texts and screen shake. Painted by the stage.
  final GameFx fx = GameFx();

  late Engine _engine;
  late Body _roof;
  late Body _trolley;
  late TowerLevel _level;
  Constraint? _rope;
  TowerBlock? _hanging;

  /// Every block that has been let go and is still in the world, oldest first.
  final List<TowerBlock> _blocks = <TowerBlock>[];

  /// How far the trolley moved in the last step: its velocity.
  final Vector _trolleyStep = Vector(0, 0);

  /// Landings reported by the collision callback, waiting for [tick].
  final List<({TowerBlock block, Vector at, double speed})> _touchdowns = [];

  double _sweep = 0;
  double _reach = 0;
  double _railY = 0;
  double _railStart = 0;
  double _reel = 1;
  double _spawnIn = 0;
  double _sinceDrop = 0;
  double _nextGust = 0;
  double _aimError = 0;
  double _towerTop = 0;
  late Body _topBody;
  Gust? _gust;
  int _drops = 0;
  int _height = 0;
  int _peak = 0;
  int _streak = 0;
  int _lives = startLives;
  int _fellTogether = 0;
  int _calmSteps = 0;
  double _lastFallAt = double.negativeInfinity;

  @override
  Engine get engine => _engine;

  /// The trolley the rope hangs from.
  Body get trolley => _trolley;

  /// The block on the rope, if there is one.
  TowerBlock? get hanging => _hanging;

  /// Whether that block has been lowered all the way and can be let go.
  bool get isLoaded => _hanging != null && _reel >= 1;

  /// The blocks that have been let go and are still in the world, oldest first.
  Iterable<TowerBlock> get blocks => _blocks;

  /// Where the loose end of the rope is: on the hanging block, or springing back up to the trolley after a drop.
  /// Only the stage reads it, to draw the hook.
  final Vector hook = Vector(0, 0);

  /// World y of the crane's rail. The camera hangs from it.
  double get railY => _railY;

  /// How far the rail has risen since the run began.
  double get climb => _railStart - _railY;

  /// World y of the highest point of the tower, and the body that point belongs to (the roof while it is empty).
  double get towerTop => _towerTop;
  Body get topBody => _topBody;

  /// The current difficulty.
  TowerLevel get level => _level;

  /// The gust that is announced or blowing, if any.
  Gust? get gust => _gust;

  /// Blocks let go so far.
  int get drops => _drops;

  /// Blocks resting on the tower now, and the most there have been in this run.
  int get height => _height;
  int get peak => _peak;

  /// Perfect drops in a row.
  int get streak => _streak;

  int get lives => _lives;

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Height', '$_height', icon: Icons.layers_rounded),
    GameStat('Lives', '$_lives', icon: Icons.favorite_rounded),
    if (_streak > 1) GameStat('Streak', 'x$_streak', icon: Icons.bolt_rounded),
  ];

  @override
  String? get resultTitle => _fellTogether >= collapseSize ? 'The tower collapsed' : 'Out of lives';

  @override
  String? get resultDetail => switch (_peak) {
    0 => 'Nothing stayed on the roof.',
    1 => 'Your tower was a single block.',
    _ => 'Your tower stood $_peak blocks tall.',
  };

  @override
  void build() {
    // Three sub-steps and a few more solver iterations than usual make a stack of offset blocks the rigid thing it
    // should be: with the defaults it sags under every landing and slowly shears. Sleeping is on for the blocks the
    // game puts to sleep once the tower is at rest (see _judgeBlocks).
    _engine = Engine.create(
      EngineOptions(enableSleeping: true, subSteps: 3, positionIterations: 10, velocityIterations: 8),
    );
    _engine.onCollisionStart(_onCollisionStart);

    _blocks.clear();
    _touchdowns.clear();
    fx.clear();
    _rope = null;
    _hanging = null;
    _gust = null;
    _drops = _height = _peak = _streak = _fellTogether = _calmSteps = 0;
    _lives = startLives;
    _lastFallAt = double.negativeInfinity;
    _spawnIn = _sinceDrop = _aimError = 0;
    _nextGust = 2500;

    _level = TowerLevel(0);
    _roof = buildRoof();
    _topBody = _roof;
    _towerTop = 0;
    // The trolley starts at rest at the left end of its run, with the first block already lowered.
    _sweep = -math.pi / 2;
    _reach = _level.trolleyReach;
    _railY = _railStart = _railTarget;
    _trolley = buildTrolley(-_reach, _railY);
    _trolleyStep
      ..x = 0
      ..y = 0;
    _engine.world.add(<Body>[_roof, _trolley]);
    _hang(reel: 1);
  }

  @override
  Widget buildStage(BuildContext context) => TowerStage(game: this);

  @override
  bool handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key != LogicalKeyboardKey.space && key != LogicalKeyboardKey.enter && !isDownKey(key)) return false;
    drop();
    return true;
  }

  /// Lets go of the hanging block: the one move of the game. Returns false if there was nothing to drop, which
  /// includes a block that the winch is still lowering.
  bool drop() {
    final TowerBlock? block = _hanging;
    if (!isRunning || block == null || !isLoaded) return false;
    // Taking the rope out of the world is all it takes: the block keeps the velocity the swing gave it.
    _engine.world.remove(_rope!);
    _rope = null;
    _hanging = null;
    block.state = BlockState.falling;
    _blocks.add(block);
    _drops++;
    _spawnIn = _spawnDelay;
    _sinceDrop = 0;
    return true;
  }

  @override
  void tick(double delta) {
    if (delta <= 0) return;
    fx.update(delta);
    _sinceDrop += delta;
    _driveCrane(delta);
    _blowGust(delta);
    _feelTouchdowns();
    _judgeBlocks();

    if (_hanging == null && (_spawnIn -= delta) <= 0) _hang();
    if (autoplay) _autoDrop();
    if (_lives <= 0 || _fellTogether >= collapseSize) lose();
  }

  /// Where the rail wants to be: far enough above the tower for the rope, the block and the free fall.
  double get _railTarget =>
      _towerTop - TowerSite.dropGap - TowerSite.blockHeight - _level.ropeLength - TowerSite.trolleyHeight / 2;

  /// Moves the trolley along the rail, lifts the rail after the tower and runs the winch.
  void _driveCrane(double delta) {
    final double steps = delta / Common.baseDelta;
    _sweep += _level.trolleySpeed * delta / 1000;
    _reach += (_level.trolleyReach - _reach) * 0.03 * steps;
    // Eased, and never faster than a few units a step, so that the hanging block is not yanked about.
    _railY += ((_railTarget - _railY) * 0.08).clamp(-2.5, 2.5) * steps;
    // The trolley is static, so nothing moves it but this. It touches nothing, so a plain move will do; a paddle or
    // a lift would pass `true` as well, to strike or carry what it touches. The step it took is what the next block
    // starts with (see _hang).
    final Vector to = Vector(_reach * math.sin(_sweep), _railY);
    _trolleyStep
      ..x = (to.x - _trolley.position.x) / steps
      ..y = (to.y - _trolley.position.y) / steps;
    _trolley.setPosition(to);

    final Constraint? rope = _rope;
    if (rope != null && _reel < 1) {
      // Paying out rope is nothing more than changing the length of the constraint.
      _reel = math.min(1, _reel + delta / _reelTime);
      rope.length = _ropeLengthAt(_reel);
      _hanging!.body.render.opacity = math.min(1, _reel * 4);
    }
    _trackHook(steps);
  }

  /// Keeps [hook] on the hanging block, or lets it spring back to just under the trolley when there is none.
  void _trackHook(double steps) {
    final Body? load = _hanging?.body;
    if (load != null) {
      hook
        ..x = load.position.x
        ..y = load.position.y - TowerSite.blockHeight / 2;
    } else {
      final double ease = math.min(1, 0.22 * steps);
      hook
        ..x += (_trolley.position.x - hook.x) * ease
        ..y += (_trolley.position.y + TowerSite.trolleyHeight / 2 + TowerSite.reeledIn - hook.y) * ease;
    }
  }

  double _ropeLengthAt(double reel) {
    final double eased = reel * reel * (3 - 2 * reel);
    return TowerSite.reeledIn + (_level.ropeLength - TowerSite.reeledIn) * eased;
  }

  /// Puts a new block on the rope, under the trolley. With [reel] at 0 it starts tucked up and is lowered.
  void _hang({double reel = 0}) {
    _level = TowerLevel(_drops);
    final double length = _ropeLengthAt(reel);
    final Vector at = _trolley.position;
    final TowerBlock block = TowerBlock(
      _drops,
      at.x,
      at.y + TowerSite.trolleyHeight / 2 + length + TowerSite.blockHeight / 2,
      _level.blockWidth,
    );
    block.body
      ..setVelocity(_trolleyStep)
      ..render.opacity = math.min(1, reel * 4);
    _rope = buildRope(_trolley, block.body, length);
    _engine.world.add(<Object>[block.body, _rope!]);
    _hanging = block;
    _reel = reel;
    _trackHook(1);
    // How far off this drop of the autoplay will be: mostly a little, so it is good but not perfect.
    if (autoplay) _aimError = rng.nextDouble() - rng.nextDouble();
  }

  /// Announces gusts and lets them push the hanging block.
  void _blowGust(double delta) {
    final Gust? gust = _gust;
    if (gust == null) {
      if (_level.gusts && (_nextGust -= delta) <= 0) _gust = Gust(rng.nextBool() ? 1 : -1);
      return;
    }
    gust.age += delta;
    final Body? body = _hanging?.body;
    if (body != null && gust.strength > 0) {
      // A force lasts one step, so it is applied again every step. Scaled by the mass, it is an acceleration.
      final double push = _gustPush * _engine.gravity.scale * body.mass * gust.strength * gust.direction;
      body.applyForce(body.position, Vector(push, 0));
    }
    if (gust.isOver) {
      _gust = null;
      _nextGust = 3500 + rng.nextDouble() * 4000;
    }
  }

  void _onCollisionStart(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      _touchDown(pair.bodyA, pair);
      _touchDown(pair.bodyB, pair);
    }
  }

  /// Notes the first thing a falling block touches. Called during the engine step, so it only takes notes: the
  /// effects and the waking of the tower happen in the next [tick].
  void _touchDown(Body body, Pair pair) {
    final Object? block = body.userData;
    if (block is! TowerBlock || block.state != BlockState.falling) return;
    block.state = BlockState.landed;
    block.support = pair.other(body);
    final List<Vector> contacts = pair.collision.supports;
    final Vector at = contacts.isEmpty ? body.position : contacts.first;
    _touchdowns.add((block: block, at: Vector(at.x, at.y), speed: body.speed));
  }

  /// Dust for every landing since the last step, and a wake-up call for the tower.
  void _feelTouchdowns() {
    if (_touchdowns.isEmpty) return;
    for (final touchdown in _touchdowns) {
      final double impact = (touchdown.speed / 8).clamp(0.2, 1.0);
      fx.burst(
        touchdown.at,
        const Color(0xFFE5E7EB),
        count: preview ? 4 : (4 + 8 * impact).round(),
        speed: 1 + 2 * impact,
        life: 0.4,
        size: 2,
      );
      if (!preview) fx.shake(2.5 * impact);
    }
    _touchdowns.clear();
    // To the solver a sleeping body is as good as a static one. Wake the dynamic part of the tower so that it feels
    // the new load, and leans or topples if it must; whatever holds is asleep again within a second.
    for (final TowerBlock block in _blocks) {
      if (!block.body.isStatic) Sleeping.set(block.body, false);
    }
  }

  /// Gives up the blocks that fell, notices when the tower has come to rest, and keeps the deep tower cheap.
  void _judgeBlocks() {
    final double lostBelow = _railY + TowerSite.fallLimit;
    bool calm = true, awake = false;
    for (int i = _blocks.length - 1; i >= 0; i--) {
      final TowerBlock block = _blocks[i];
      final Body body = block.body;
      if (body.isStatic) {
        // Frozen long ago and far below the screen by now.
        if (body.position.y > lostBelow + 300) {
          _engine.world.remove(body);
          _blocks.removeAt(i);
        }
        continue;
      }
      if (body.position.y > lostBelow) {
        _blocks.removeAt(i);
        _giveUp(block);
        continue;
      }
      if (block.state == BlockState.landed) {
        // Counted as soon as it has lain still for a moment where it landed.
        final bool still = body.speed < _stillSpeed && body.angularSpeed < _stillSpin;
        block.stillSteps = still ? block.stillSteps + 1 : 0;
        if (block.stillSteps >= _stillSteps) _count(block);
      }
      awake = awake || !body.isSleeping;
      calm = calm && block.state == BlockState.resting && body.speed < _calmSpeed && body.angularSpeed < _calmSpin;
    }

    // The tower as a whole is at rest when every loose block has all but stopped, which takes a good deal longer:
    // a stack sways back for a second or two after a landing. Then the loose blocks are put to sleep, together.
    //
    // Asleep, a block is skipped by the solver, which also ends the slow creep of a stack that leans. The engine
    // would put bodies to sleep by itself, but its idea of "resting" is generous enough to catch a column that is
    // slowly toppling and leave it hanging in mid-air, so the blocks opt out (`sleepThreshold: 0`) and the game
    // decides. Waking is still the engine's job: whatever a falling block hits wakes up in the same step.
    _calmSteps = calm && awake ? _calmSteps + 1 : 0;
    if (_calmSteps >= _calmStepsToSleep) {
      _calmSteps = 0;
      for (final TowerBlock block in _blocks) {
        if (!block.body.isStatic) Sleeping.set(block.body, true);
      }
    }

    _towerTop = 0;
    _topBody = _roof;
    for (final TowerBlock block in _blocks) {
      if (block.state != BlockState.resting) continue;
      final double top = block.top;
      if (top < _towerTop) {
        _towerTop = top;
        _topBody = block.body;
      }
    }
    // Blocks deep under the top are turned static as soon as they lie still, so that only the top few can move.
    for (final TowerBlock block in _blocks) {
      final Body body = block.body;
      if (body.isStatic || block.state != BlockState.resting || block.top < _towerTop + TowerSite.liveDepth) continue;
      if (body.speed < _stillSpeed && body.angularSpeed < _stillSpin) block.freeze();
    }
  }

  /// Scores a block that has come to rest on the tower.
  void _count(TowerBlock block) {
    block.state = BlockState.resting;
    _height++;
    _peak = math.max(_peak, _height);

    final Body body = block.body;
    final Body support = block.support!;
    // A rectangle looks the same after half a turn, so tilt is measured to the nearest half turn.
    final double turn = body.angle - support.angle;
    final double tilt = (turn - math.pi * (turn / math.pi).roundToDouble()).abs();
    final double offset = (body.position.x - support.position.x).abs();
    final bool perfect = offset <= perfectOffset && tilt <= perfectTilt && body.position.y < support.position.y;

    _streak = perfect ? _streak + 1 : 0;
    final int points = 1 + math.min(_streak, maxStreakBonus);
    score += points;
    changed();

    final Vector above = Vector(body.position.x, block.top - 16);
    if (perfect) fx.burst(above, kTowerAccent, count: preview ? 8 : 18, speed: 3.2, life: 0.7);
    if (preview) return;
    final String praise = _streak > 1 ? 'Perfect x$_streak  ' : 'Perfect  ';
    fx.popup(above, perfect ? '$praise+$points' : '+1', color: perfect ? kTowerAccent : Colors.white);
  }

  /// Takes a block that fell off out of the world, and a life with it.
  void _giveUp(TowerBlock block) {
    _engine.world.remove(block.body);
    if (block.state == BlockState.resting) _height--;
    _streak = 0;
    // Blocks that go within a moment of each other came down together: one mishap, one life.
    if (elapsed - _lastFallAt > _together) {
      _lives--;
      _fellTogether = 0;
      if (!preview) {
        fx.shake(5);
        fx.popup(Vector(_topBody.position.x, _towerTop - 44), 'Lost a life', color: const Color(0xFFF87171));
      }
    }
    _fellTogether++;
    _lastFallAt = elapsed;
    changed();
  }

  /// The autoplay: let go when the block would come down on the middle of the top of the tower, give or take.
  void _autoDrop() {
    if (!isLoaded) return;
    final Body body = _hanging!.body;
    // Like a careful player, wait for the last block to settle first (but not for ever).
    final bool unsettled = _blocks.any((b) => b.state == BlockState.falling || b.state == BlockState.landed);
    if (unsettled && _sinceDrop < 3000) return;

    final double speed = body.velocity.x.abs();
    if (speed > _tooFast) return;
    // The error is a couple of steps of bad timing plus a few units of bad judgement.
    final double aim = _topBody.position.x + _aimError * (7 + 3.5 * speed);
    if ((landingX! - aim).abs() <= math.max(1.5, speed * 0.55)) drop();
  }

  /// Where the hanging block would touch the top of the tower if it were let go now, or null while nothing hangs.
  ///
  /// It is the block's free flight, stepped the way the engine integrates it: air drag, then gravity, once per
  /// sub-step. The autoplay aims with it. The stage does not show it, on purpose: judging it is the game.
  double? get landingX {
    final Body? body = _hanging?.body;
    if (body == null) return null;
    final int subSteps = _engine.subSteps;
    final double dt = Common.baseDelta / subSteps;
    final double gravity = _engine.gravity.y * _engine.gravity.scale * dt * dt;
    final double drag = 1 - body.frictionAir / subSteps;
    double x = body.position.x, y = body.position.y + TowerSite.blockHeight / 2;
    double vx = body.velocity.x / subSteps, vy = body.velocity.y / subSteps;
    for (int i = 0; i < 720 && y < _towerTop; i++) {
      vx *= drag;
      vy = vy * drag + gravity;
      x += vx;
      y += vy;
    }
    return x;
  }
}
