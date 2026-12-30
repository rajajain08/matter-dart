import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'siege_levels.dart';
import 'siege_view.dart';
import 'siege_world.dart';

/// Siege in the gallery: its card, its page and how to create it.
final GameInfo siegeGame = GameInfo(
  slug: 'siege',
  name: 'Siege',
  tagline: 'Sling stones at towers to topple the crystals.',
  description:
      'Pull the stone back on its elastic and let go. Seven strongholds of wood and heavy stone guard glowing '
      'crystals: a crystal shatters when it is hit hard or falls off its perch. Every launch, wobble and collapse '
      'is the physics engine at work.',
  icon: Icons.castle_rounded,
  accent: SiegeWorld.stoneColor,
  howToPlay: const <String>[
    'Drag back from the stone (or anywhere) and let go to sling it.',
    'Arrow keys aim: up and down turn, left and right set the power. Space fires.',
    'Shatter every crystal to clear a stronghold. Stones you do not need are worth 250 each.',
    'One stone through several crystals pays more for each: 100, 150, 200...',
  ],
  uses: const <String>[
    'Constraint',
    'Engine.onCollisionStart',
    'Composites.stack',
    'Composites.pyramid',
    'EngineOptions.enableSleeping',
    'Sleeping.set',
    'Body.setStatic',
    'Bodies.fromVertices',
    'BodyOptions.density',
    'PhysicsView.painterBuilder',
  ],
  sourceDir: 'siege',
  create: ({required bool preview}) => SiegeGame(preview: preview),
);

/// What the sling and its stone are doing.
enum SiegeState {
  /// A stone hangs in the sling, waiting to be pulled.
  loaded,

  /// The stone is held back at the pull point.
  aiming,

  /// Let go: the elastic is accelerating the stone towards the anchor.
  launching,

  /// The elastic has let go of the stone.
  flying,

  /// No stone is in play: the next one is on its way, or the last one is gone and the world is coming to rest.
  resting,
}

/// A crystal and the height it has to keep.
class Crystal {
  /// Wraps [body], which must already stand where the level wants it.
  Crystal(this.body) : homeY = body.position.y {
    body.userData = this;
  }

  /// The body in the world. Its `userData` points back at this object, for the collision listener.
  final Body body;

  /// Where the crystal stood when the level was built.
  final double homeY;
}

/// What the camera should show, in terms that do not depend on the size of the screen. The stage turns it into
/// a rectangle of the world (see `siegeViewport`).
class SiegeCamera {
  /// From 0, the overview for aiming, to 1, a close view of the action. Only narrow screens zoom.
  double focus = 0;

  /// The x the close view is centred on.
  double lookX = SiegeWorld.width / 2;

  /// The highest line that must be visible: it rises with a lobbed stone.
  double skyY = SiegeWorld.skyY;
}

/// Siege: sling stones at strongholds until every crystal has shattered.
///
/// The rules live here; the bodies come from `siege_world.dart` and `siege_levels.dart`, the picture from
/// `siege_view.dart`. Everything the player can do is a method ([aim], [nudge], [fire], [cancelAim]), so tests and
/// the self-playing preview use the game exactly like the pointer and the keyboard do.
class SiegeGame extends PhysicsGame {
  /// Creates the game. A run begins at [startLevel] (tests jump straight to a level with it); the card on the home
  /// page begins at the twin towers, which make the better picture.
  SiegeGame({required super.preview, super.seed, int? startLevel}) : startLevel = startLevel ?? (preview ? 2 : 0);

  /// Index into [siegeLevels] of the first level of a run.
  final int startLevel;

  /// A crystal shatters when something meets it faster than this, in world units per step. A crystal that merely
  /// tips over on its perch lands at about 2; one that falls its own height arrives at more than 4.
  static const double breakSpeed = 3.2;

  /// A crystal that ends up this far below where it was built has fallen off its perch, and shatters.
  static const double fallLimit = 28;

  /// Points for a crystal, and how much more each further crystal pays for the same stone.
  static const int crystalPoints = 100, chainPoints = 50;

  /// Points for every stone left over when a level is cleared.
  static const int stoneBonus = 250;

  /// Steps between the last crystal of a level and the next level (or the end of the game).
  static const int clearedSteps = 110;

  /// Sparks, floating scores and screen shake.
  final GameFx fx = GameFx();

  /// The sling's own little engine: it predicts flights and is measured for [autoplay].
  final Sling sling = Sling();

  /// Where the camera should be looking.
  final SiegeCamera camera = SiegeCamera();

  late Engine _engine;
  SiegeState _state = SiegeState.loaded;
  int _stateAge = 0;
  int _level = 0;
  int _levelAge = 0;
  int? _clearedAge;
  int _stones = 0;
  int _stonesSaved = 0;
  int _chain = 0;
  List<Body> _pieces = <Body>[];
  List<Crystal> _crystals = <Crystal>[];
  final Set<Crystal> _struck = <Crystal>{};
  Body? _stone;
  Constraint? _elastic;
  Vector _pull = Vector(0, 0);
  double _aimAngle = 30;
  double _aimPower = 0.8;
  bool _stoneLanded = false;
  int _stoneCalm = 0;
  List<Vector> _arc = const <Vector>[];
  final List<Vector> _trail = <Vector>[];
  int _keyTurn = 0;
  int _keyPower = 0;
  Vector _autoPull = Vector(0, 0);

  @override
  Engine get engine => _engine;

  /// What the sling and its stone are doing right now.
  SiegeState get state => _state;

  /// Index of the current level in [siegeLevels].
  int get level => _level;

  /// Steps since the current level was built.
  int get levelAge => _levelAge;

  /// Whether every crystal of the level is gone. The next level (or the end of the game) follows [clearedSteps]
  /// later.
  bool get isCleared => _clearedAge != null;

  /// Stones left for this level, counting the one in the sling.
  int get stones => _stones;

  /// The crystals still standing.
  List<Crystal> get crystals => _crystals;

  /// The blocks, planks and ledges of the current stronghold.
  List<Body> get pieces => _pieces;

  /// The stone in the sling or in the air, if there is one.
  Body? get stone => _stone;

  /// Whether the stone is still on its elastic.
  bool get isStoneAttached => _elastic != null;

  /// Whether a stone is in the sling and may be pulled.
  bool get canAim => isRunning && !isCleared && (_state == SiegeState.loaded || _state == SiegeState.aiming);

  /// The stone's offset from the sling's anchor while it is in the sling: when aiming, the pull.
  Vector get pull => isStoneAttached ? Vector.sub(_stone!.position, Sling.anchor) : Vector(0, 0);

  /// Degrees above the horizon the sling is aimed at.
  double get aimAngle => _aimAngle;

  /// How far the sling is drawn, from 0 to 1.
  double get aimPower => _aimPower;

  /// The first part of the flight the current pull would give: one point per step. Empty unless aiming.
  List<Vector> get predictedArc => _arc;

  /// The path of the stone in the air or, between shots, of the last one: a guide for correcting the aim.
  List<Vector> get trail => _trail;

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Level', '${_level + 1}/${siegeLevels.length}', icon: Icons.flag_rounded),
    GameStat('Stones', '$_stones', icon: Icons.circle),
  ];

  @override
  String? get resultTitle => phase == GamePhase.won ? 'Siege complete' : 'Out of stones';

  @override
  String? get resultDetail {
    if (phase == GamePhase.won) {
      return 'All ${siegeLevels.length} strongholds fell, with $_stonesSaved ${_stonesSaved == 1 ? 'stone' : 'stones'} '
          'to spare.';
    }
    final int left = _crystals.length;
    return '$left ${left == 1 ? 'crystal' : 'crystals'} still standing at stronghold ${_level + 1}, '
        '"${siegeLevels[_level].name}".';
  }

  @override
  void build() {
    // Sleeping lets a stronghold come to a real stop between shots instead of creeping, and makes "has everything
    // come to rest?" a question the engine answers. The extra solver iterations keep tall stacks from sagging.
    _engine = Engine.create(EngineOptions(enableSleeping: true, positionIterations: 8, velocityIterations: 6));
    _engine.world.add(SiegeWorld.ground());
    _engine.onCollisionStart(_onCollisionStart);

    fx.clear();
    camera
      ..focus = 0
      ..lookX = SiegeWorld.width / 2
      ..skyY = _restingSky;
    _stonesSaved = 0;
    _aimAngle = 30;
    _aimPower = 0.8;
    _keyTurn = 0;
    _keyPower = 0;
    _pieces = <Body>[];
    _crystals = <Crystal>[];
    _stone = null;
    _elastic = null;
    _buildLevel(startLevel);
  }

  /// Replaces whatever is left of the old level with level [index] and loads the first stone.
  void _buildLevel(int index) {
    _engine.world.remove(<Object>[..._pieces, for (final Crystal crystal in _crystals) crystal.body]);
    _removeStone();

    final LevelBuilder builder = LevelBuilder();
    siegeLevels[index].build(builder);
    _level = index;
    _levelAge = 0;
    _clearedAge = null;
    _chain = 0;
    _stones = siegeLevels[index].stones;
    _pieces = builder.pieces;
    _crystals = <Crystal>[for (final Body body in builder.crystals) Crystal(body)];
    _struck.clear();
    _trail.clear();
    _engine.world.add(<Object>[..._pieces, ...builder.crystals]);
    _fadeLevelIn();
    _loadStone();
    changed();
  }

  /// Hangs a new stone in the sling.
  void _loadStone() {
    // It starts a little low and to the left, as if dropped in, and the elastic takes it from there. Air drag,
    // which a flying stone does not have, stops it swinging.
    final Body stone = Sling.createStone(Vector(Sling.anchorX - 16, Sling.anchorY + 34))..frictionAir = 0.08;
    final Constraint elastic = Sling.createElastic(stone);
    _engine.world.add(<Object>[stone, elastic]);
    _stone = stone;
    _elastic = elastic;
    _pull = Vector(0, 0);
    _stoneLanded = false;
    _stoneCalm = 0;
    _arc = const <Vector>[];
    _setState(SiegeState.loaded);
  }

  void _removeStone() {
    if (_stone != null) _engine.world.remove(_stone!);
    if (_elastic != null) _engine.world.remove(_elastic!);
    _stone = null;
    _elastic = null;
    _arc = const <Vector>[];
  }

  void _setState(SiegeState state) {
    _state = state;
    _stateAge = 0;
  }

  // ---- Input: the pointer, the keyboard, the tests and the autoplay all go through these. ----

  /// Holds the stone at [pull], its offset from the sling's anchor in world units, within the sling's reach.
  void aim(Vector pull) {
    if (!canAim) return;
    final Body stone = _stone!;
    if (_state == SiegeState.loaded) {
      // A held stone is a static body: it stays exactly where the hand puts it, and the elastic, which does not
      // move static bodies, waits.
      stone.setStatic(true);
      _setState(SiegeState.aiming);
    }
    _pull = Sling.clampPull(pull);
    stone.setPosition(Vector(Sling.anchorX + _pull.x, Sling.anchorY + _pull.y));
    final double length = _pull.magnitude();
    if (length >= Sling.minPull) {
      _aimAngle = Sling.angleOf(_pull);
      _aimPower = length / Sling.maxPull;
      _arc = sling.flight(_pull);
    } else {
      _arc = const <Vector>[];
    }
  }

  /// Turns the aim by [angle] degrees and changes the draw by [power] (1 is the full length of the sling). This
  /// is the keyboard's way of aiming: it starts from the last aim.
  void nudge({double angle = 0, double power = 0}) {
    if (!canAim) return;
    final double nextAngle = (_aimAngle + angle).clamp(Sling.minAngle, Sling.maxAngle);
    final double nextPower = (_aimPower + power).clamp(Sling.minPull / Sling.maxPull, 1.0);
    aim(Sling.pullFor(nextAngle, nextPower));
  }

  /// Lets go of the stone. If it is not being held yet, it is first drawn to the last aim; if it is barely pulled,
  /// it just drops back into the sling.
  void fire() {
    if (!canAim) return;
    if (_state == SiegeState.loaded) aim(Sling.pullFor(_aimAngle, _aimPower));
    if (_pull.magnitude() < Sling.minPull) {
      cancelAim();
      return;
    }
    // Dynamic again, with no drag: from here to the anchor the elastic does the work, so the launch depends on the
    // pull alone and the flight is exactly the predicted one.
    final Body stone = _stone!;
    stone
      ..setStatic(false)
      ..frictionAir = 0;
    _stones--;
    // Whatever breaks from now until the next shot is this stone's doing, however long the collapse takes.
    _chain = 0;
    _trail.clear();
    _arc = const <Vector>[];
    _setState(SiegeState.launching);
    changed();
  }

  /// Lets the stone drop back into the sling without shooting.
  void cancelAim() {
    if (_state != SiegeState.aiming) return;
    _stone!.setStatic(false);
    _arc = const <Vector>[];
    _setState(SiegeState.loaded);
  }

  static const double _turnPerStep = 0.6, _powerPerStep = 0.008;

  @override
  bool handleKey(KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    final bool isAimKey = isUpKey(key) || isDownKey(key) || isLeftKey(key) || isRightKey(key);
    if (event is KeyRepeatEvent) return isAimKey || key == LogicalKeyboardKey.space;
    final bool down = event is KeyDownEvent;

    if (key == LogicalKeyboardKey.space) {
      if (down) fire();
      return true;
    }
    if (!isAimKey) return false;

    // An arrow key turns the aim for as long as it is held (see tick). A press also acts at once, so that a tap
    // that begins and ends between two steps is not lost.
    final int direction = isUpKey(key) || isRightKey(key) ? 1 : -1;
    if (isUpKey(key) || isDownKey(key)) {
      _keyTurn = down ? direction : (_keyTurn == direction ? 0 : _keyTurn);
      if (down) nudge(angle: direction * _turnPerStep);
    } else {
      _keyPower = down ? direction : (_keyPower == direction ? 0 : _keyPower);
      if (down) nudge(power: direction * _powerPerStep);
    }
    return true;
  }

  // ---- One step ----

  @override
  void tick(double delta) {
    fx.update(delta);
    _levelAge++;
    _stateAge++;
    if (_levelAge <= _fadeSteps) _fadeLevelIn();
    if (_keyTurn != 0 || _keyPower != 0) nudge(angle: _keyTurn * _turnPerStep, power: _keyPower * _powerPerStep);
    if (autoplay) _playItself();

    _shatterCrystals();
    _sweepRubble();
    _settleTogether();
    _followStone();
    _referee();
    _moveCamera();
  }

  /// Collects what the impacts of a step did. The engine calls this in the middle of the step, so it only takes
  /// notes: [tick] removes the bodies.
  void _onCollisionStart(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      final Body a = pair.parentA, b = pair.parentB;
      // The event fires before the solver separates the two bodies, so their velocities are still the ones they
      // arrived with: the difference is the speed of the impact.
      final double impact = Vector.sub(a.velocity, b.velocity).magnitude();
      if (impact > breakSpeed) {
        if (a.userData is Crystal) _struck.add(a.userData! as Crystal);
        if (b.userData is Crystal) _struck.add(b.userData! as Crystal);
      }
      if (impact < 3 || pair.collision.supports.isEmpty) continue;

      final bool stoneHit = identical(a, _stone) || identical(b, _stone);
      if (stoneHit) _stoneLanded = true;
      if (preview && !stoneHit) continue;
      // Dust in the colour of the lighter of the two, and a jolt when the stone hits hard.
      final Body lighter = a.mass < b.mass ? a : b;
      final Color dust = lighter.userData is Crystal ? SiegeWorld.crystalColor : lighter.render.fillStyle!;
      fx.burst(pair.collision.supports.first, dust, count: stoneHit ? 7 : 3, speed: impact * 0.2, life: 0.4);
      if (stoneHit && !preview && impact > 7) fx.shake(math.min(impact * 0.3, 5));
    }
  }

  /// Removes the crystals that were struck in the last step and those that have fallen off their perch or out of
  /// the world.
  void _shatterCrystals() {
    for (final Crystal crystal in _crystals) {
      final Vector at = crystal.body.position;
      final bool fell = at.y - crystal.homeY > fallLimit;
      final bool gone = at.x < -60 || at.x > SiegeWorld.width + 60;
      if (fell || gone) _struck.add(crystal);
    }
    if (_struck.isEmpty) return;

    for (final Crystal crystal in _struck) {
      // A crystal can be struck by two bodies in one step, and again while it is already on its way out.
      if (!_crystals.remove(crystal)) continue;
      _engine.world.remove(crystal.body);
      final int points = crystalPoints + chainPoints * _chain;
      _chain++;
      score += points;
      final Vector at = crystal.body.position;
      fx.burst(at, SiegeWorld.crystalColor, count: preview ? 8 : 18, speed: 4, life: 0.7);
      fx.burst(at, Colors.white, count: preview ? 2 : 6, speed: 2, life: 0.4, size: 1.6);
      if (!preview) {
        fx.popup(Vector(at.x, at.y - 24), '+$points', color: SiegeWorld.crystalColor, fontSize: 18);
        fx.shake(2.5);
      }
    }
    _struck.clear();
    changed();
  }

  /// Removes the pieces that have been knocked far out of the playfield, before they reach the end of the ground.
  void _sweepRubble() {
    _pieces.removeWhere((Body piece) {
      final double x = piece.position.x;
      if (x > -250 && x < SiegeWorld.width + 250) return false;
      _engine.world.remove(piece);
      return true;
    });
  }

  /// A piece moving slower than this, and turning slower than [_restSpin], counts as lying still.
  static const double _restSpeed = 0.18, _restSpin = 0.006;

  /// Lets the stronghold fall asleep only as a whole, and only once it is really still.
  ///
  /// The engine judges every body by itself, and calls it calm below about 0.28 units a step. A tower that has
  /// begun to lean can stay under that for the second it takes to fall asleep: it would freeze half-way down,
  /// and whatever it was holding up could be left in the air. So a piece that is still on the move starts its
  /// count again, and while any piece moves the ones already asleep are woken. Rubble that has settled moves far
  /// slower than [_restSpeed], so it still goes to sleep, and "is every piece asleep?" still tells when a shot
  /// has played out.
  void _settleTogether() {
    bool stirring = false;
    for (final Body body in _stronghold) {
      if (body.isStatic || body.isSleeping) continue;
      if (body.speed > _restSpeed || body.angularSpeed > _restSpin) {
        Sleeping.set(body, false);
        stirring = true;
      }
    }
    if (!stirring) return;
    for (final Body body in _stronghold) {
      if (body.isSleeping) Sleeping.set(body, false);
    }
  }

  /// The pieces and the crystals: everything of the level that can move.
  Iterable<Body> get _stronghold sync* {
    yield* _pieces;
    for (final Crystal crystal in _crystals) {
      yield crystal.body;
    }
  }

  /// Cuts the elastic when the stone reaches the anchor, records the flight, and retires the stone once it has
  /// left the world or stopped.
  void _followStone() {
    final Body? stone = _stone;
    if (stone == null) return;

    if (_state == SiegeState.launching && Sling.letsGo(stone.position, _pull, _stateAge)) {
      _engine.world.remove(_elastic!);
      _elastic = null;
      _setState(SiegeState.flying);
    }
    if (_state != SiegeState.flying) return;

    if (!_stoneLanded) {
      if (_stateAge.isEven && _trail.length < 90) _trail.add(stone.position.clone());
    } else if (stone.speed < 6) {
      // A true circle on level ground rolls for ever. Once the stone has landed and slowed to a roll, air drag
      // stands in for rolling resistance and brings it to a stop.
      stone.frictionAir = 0.03;
    }

    final Vector at = stone.position;
    final bool left = at.x < -40 || at.x > SiegeWorld.width + 40;
    _stoneCalm = stone.speed < 0.4 ? _stoneCalm + 1 : 0;
    final bool stopped = stone.isSleeping || _stoneCalm > 30 || _stateAge > 600;
    if (!left && !stopped) return;

    if (!left) fx.burst(at, SiegeWorld.stoneColor, count: preview ? 4 : 10, speed: 1.6, life: 0.5);
    _removeStone();
    _setState(SiegeState.resting);
  }

  /// Decides what happens next: the next stone, the next level, or the end of the game.
  void _referee() {
    final int? clearedAge = _clearedAge;
    if (clearedAge != null) {
      // Let the player look at the rubble, fade it, then move on.
      _clearedAge = clearedAge + 1;
      if (clearedAge >= clearedSteps - _fadeSteps) _fadeLevelOut(clearedSteps - clearedAge);
      if (clearedAge < clearedSteps) return;
      if (_level + 1 < siegeLevels.length) {
        _buildLevel(_level + 1);
      } else {
        win();
      }
    } else if (_crystals.isEmpty) {
      // The stone in the sling, if there is one, was not needed.
      cancelAim();
      _stonesSaved += _stones;
      score += _stones * stoneBonus;
      _clearedAge = 0;
    } else if (_state == SiegeState.resting) {
      if (_stones > 0) {
        // The last stone has stopped or left: half a second later the next one is in the sling.
        if (_stateAge >= 30) _loadStone();
      } else if (_isAtRest || _stateAge > 480) {
        // Nothing left to shoot and nothing left to fall.
        lose();
      }
    }
  }

  /// Whether every piece and crystal has fallen asleep.
  bool get _isAtRest => _stronghold.every((Body body) => body.isStatic || body.isSleeping);

  // ---- Building in and out ----

  static const int _fadeSteps = 36;

  /// Lets the pieces appear from the ground up over the first steps of a level.
  void _fadeLevelIn() {
    final int last = _pieces.length + _crystals.length - 1;
    int index = 0;
    for (final Body body in _stronghold) {
      // Each piece takes 12 steps, and the last one starts 24 steps after the first.
      final double start = last < 1 ? 0 : index++ * (_fadeSteps - 12) / last;
      body.render.opacity = ((_levelAge - start) / 12).clamp(0.0, 1.0);
    }
  }

  /// Lets the rubble of a cleared level fade over its last [stepsLeft] steps.
  void _fadeLevelOut(int stepsLeft) {
    final double opacity = (stepsLeft / _fadeSteps).clamp(0.0, 1.0);
    for (final Body body in _pieces) {
      body.render.opacity = opacity;
    }
    _stone?.render.opacity = opacity;
  }

  // ---- Camera ----

  /// The sky line when no stone is in the air. The card on the home page is small: it shows less sky.
  double get _restingSky => preview ? 250 : SiegeWorld.skyY;

  /// Eases the camera: out to the overview while a stone waits in the sling, in on the stone and then on the
  /// stronghold once it flies.
  void _moveCamera() {
    final Body? stone = _stone;
    final bool inAir = stone != null && _state == SiegeState.flying;
    final bool action = !preview && (isCleared || (_state != SiegeState.loaded && _state != SiegeState.aiming));

    double targetX = camera.lookX;
    if (_crystals.isNotEmpty) {
      // The middle of what is left to hit.
      targetX = 0;
      for (final Crystal crystal in _crystals) {
        targetX += crystal.body.position.x / _crystals.length;
      }
    }
    // In the air, half-way between the stone and where it is going keeps both in a narrow view.
    if (inAir) targetX = (stone.position.x + targetX) / 2;

    camera.focus += ((action ? 1 : 0) - camera.focus) * 0.05;
    camera.lookX += (targetX - camera.lookX) * 0.12;
    // Keep the stone, or the arc it is about to fly, under the top edge.
    double targetSky = inAir ? math.min(_restingSky, stone.position.y - 90) : _restingSky;
    for (final Vector point in _arc) {
      targetSky = math.min(targetSky, point.y - 60);
    }
    camera.skyY += (targetSky - camera.skyY) * 0.12;
  }

  // ---- Autoplay ----

  /// Plays like a patient beginner: picks a crystal, works out a ballistic shot at it, misjudges it a little, draws
  /// the sling and lets go. It never learns from a miss.
  void _playItself() {
    if (_state == SiegeState.loaded) {
      // The card on the home page shows a still picture taken three seconds into the game: its first stone waits,
      // so that the picture catches it in the air.
      final bool waiting = preview ? elapsed < 1.95 : _stateAge < 30;
      if (waiting || _crystals.isEmpty) return;
      _autoPull = _ballisticPull(_crystals[rng.nextInt(_crystals.length)].body.position);
      aim(Vector(0, 0));
    } else if (_state == SiegeState.aiming) {
      // Draw the sling over half a second, hold it for a moment, let go.
      final double t = math.min(1, _stateAge / 28);
      final double eased = 1 - (1 - t) * (1 - t);
      aim(Vector(_autoPull.x * eased, _autoPull.y * eased));
      if (_stateAge >= 40) fire();
    }
  }

  /// The pull for a shot at [target], at a random power and, one time in four, as a lob instead of the flat arc,
  /// with a small random error in angle and power.
  Vector _ballisticPull(Vector target) {
    final double power = 0.7 + rng.nextDouble() * 0.25;
    final bool lob = rng.nextDouble() < 0.25;

    // The textbook formula knows nothing of how the elastic lets go. So the shot is tried out in the sling's own
    // little engine, and the aim is moved by what it missed by: after two rounds it is a couple of units off.
    Vector aimPoint = target;
    Vector pull = _pullTowards(aimPoint, power, lob: lob);
    for (int round = 0; round < 2; round++) {
      Vector nearest = Sling.anchor;
      for (final Vector point in sling.flight(pull, steps: 130)) {
        if (Vector.distance(point, target) < Vector.distance(nearest, target)) nearest = point;
      }
      aimPoint = Vector(aimPoint.x - (nearest.x - target.x), aimPoint.y - (nearest.y - target.y));
      pull = _pullTowards(aimPoint, power, lob: lob);
    }

    // A player's hand: up to a degree and a half off, and three percent too hard or too soft.
    final double turn = (rng.nextDouble() * 2 - 1) * 1.5 * math.pi / 180;
    final double stretch = 1 + (rng.nextDouble() * 2 - 1) * 0.03;
    return Sling.clampPull(pull.rotate(turn) * stretch);
  }

  /// The pull that, by the formula for projectile motion, sends a stone drawn with [power] through [point]. If
  /// the sling cannot reach that far, the pull for the longest shot: 45 degrees at full draw.
  Vector _pullTowards(Vector point, double power, {required bool lob}) {
    final double dx = point.x - Sling.anchorX;
    // Positive when the point is above the place where the elastic lets go.
    final double dy = Sling.anchorY + sling.muzzleDrop - point.y;
    const double g = SiegeWorld.gravityPerStep;
    final double fullSpeed = sling.speedPerPull * Sling.maxPull;

    for (final double draw in <double>[power, 1]) {
      // y = x tan(a) - g x² (1 + tan²(a)) / (2 v²), solved for tan(a): the smaller root is the flat arc.
      final double v2 = fullSpeed * fullSpeed * draw * draw;
      final double root = v2 * v2 - g * (g * dx * dx + 2 * dy * v2);
      if (root < 0) continue;
      final double angle = math.atan((v2 + (lob ? 1 : -1) * math.sqrt(root)) / (g * dx));
      // The elastic gives the stone a velocity proportional to the pull, plus the sag gravity adds meanwhile.
      final double speed = fullSpeed * draw;
      return Sling.clampPull(sling.pullForVelocity(Vector(math.cos(angle) * speed, -math.sin(angle) * speed)));
    }
    return Sling.pullFor(45, 1);
  }

  @override
  Widget buildStage(BuildContext context) => SiegeStage(game: this);
}
