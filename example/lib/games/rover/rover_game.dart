import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'rover_bodies.dart';
import 'rover_course.dart';
import 'rover_view.dart';

/// Rover: drive over endless hills before the battery dies.
final GameInfo roverGame = GameInfo(
  slug: 'rover',
  name: 'Rover',
  tagline: 'Drive over endless hills before the battery dies.',
  description:
      'A rover on sprung wheels, an endless course of hills, bridges, seesaws and gaps, and a battery that is '
      'always running down. The wheels are spun, never pushed: grip, momentum and a good landing do the rest.',
  icon: Icons.directions_car_filled_rounded,
  accent: RoverGame.accent,
  howToPlay: const <String>[
    'Hold the right half of the screen to accelerate, the left half to brake and reverse. Keys: right arrow or D, '
        'left arrow or A.',
    'In the air the same pedals tilt the rover: gas lifts the nose, brake drops it. Land on both wheels.',
    'The battery drains all the time and faster on a pedal, so coast downhill. Green cells recharge it.',
    'Coins are worth 10 points each, on top of the metres you drive.',
    'The run ends when the battery is flat and the rover has stopped, after two seconds on its back, or in a gap.',
  ],
  uses: const <String>[
    'Constraint',
    'Body.setAngularVelocity',
    'Bodies.fromVertices',
    'PhysicsView.worldLeft',
    'PhysicsView.onPointerEvent',
    'Engine.onCollisionActive',
    'Body.isSensor',
    'CollisionFilter',
    'Query.raycast',
    'Composite.remove',
    'BodyOptions.maxSpeed',
    'EngineGravityOptions',
    'EngineOptions.subSteps',
    'WorldTransform.fit',
  ],
  sourceDir: 'rover',
  scoreLabel: 'Score',
  create: ({required bool preview}) => RoverGame(preview: preview),
);

/// The two pedals of the rover.
enum RoverPedal { gas, brake }

/// Why a run ended.
enum RoverEnding {
  batteryFlat('Battery flat'),
  flipped('Flipped over'),
  fell('Lost in a gap');

  const RoverEnding(this.title);

  final String title;
}

/// The rules of Rover.
///
/// The world is a [RoverCourse] that is built ahead of the rover and removed behind it, and a [RoverVehicle]. Each
/// step [tick] turns the pedals into wheel spin, drains the battery, picks up what the rover touched and checks
/// whether the run is over. The camera ([RoverCamera]) is moved after every engine step, so a game played without
/// widgets ([advance]) has the same view as one on screen.
class RoverGame extends PhysicsGame {
  RoverGame({required super.preview, super.seed});

  static const Color accent = Color(0xFF60A5FA);

  /// Points for a coin.
  static const int coinValue = 10;

  /// Share of the battery that a cell gives back.
  static const double cellCharge = 0.4;

  /// Seconds the rover may lie on its back before the run is over.
  static const double flipLimit = 2;

  // Battery used per second: always, and on top of that while a pedal is down.
  static const double _idleDrain = 0.015, _pedalDrain = 0.023;

  // A wheel this far below the surface is in a hole. (Under the rover a bridge sags a third of this.)
  static const double _sunkDepth = 35;

  // How far the course exists ahead of and behind the rover. The widest view shows well under half of this.
  static const double _buildAhead = 2400, _keepBehind = 1100;

  late Engine _engine;

  /// The hills, features and pickups of this run.
  late RoverCourse course;

  late RoverVehicle rover;

  /// Dust, sparks, floating texts and screen shake.
  final GameFx fx = GameFx();

  final RoverCamera camera = RoverCamera();

  /// Charge left, from 1 (full) to 0.
  double battery = 1;

  int coins = 0;

  /// Why the run ended, once it has.
  RoverEnding? ending;

  /// Seconds the rover has been on its back; the run ends at [flipLimit].
  double flippedFor = 0;

  final Set<Object> _gas = <Object>{}, _brake = <Object>{};
  final List<RoverPickup> _touched = <RoverPickup>[];
  final List<Body> _rammed = <Body>[];
  double _furthest = 0;
  double _stalledFor = 0;
  double _sunkFor = 0;
  double _input = 0;
  int _airSteps = 0;
  double _fallSpeed = 0;
  int _step = 0;
  bool _holeAhead = false;
  String _shownStats = '';

  @override
  Engine get engine => _engine;

  /// Metres driven: the furthest point the rover has reached.
  int get metres => (_furthest / kUnitsPerMetre).floor();

  /// Speed in km/h, as shown in the bar.
  int get kmh => (rover.chassis.speed * 60 / kUnitsPerMetre * 3.6).round();

  /// What the pedals ask for: 1 accelerate, -1 brake and reverse, 0 coast. The brake wins over the gas.
  double get throttle => _brake.isNotEmpty ? -1 : (_gas.isNotEmpty ? 1 : 0);

  /// What is driving the rover this step: [throttle], or the autopilot's choice.
  double get input => _input;

  @override
  List<GameStat> get stats => <GameStat>[
    GameStat('Battery', '${(battery * 100).ceil()}%', icon: Icons.battery_charging_full_rounded),
    GameStat('Coins', '$coins', icon: Icons.toll_rounded),
    GameStat('km/h', '$kmh', icon: Icons.speed_rounded),
  ];

  @override
  String? get resultTitle => ending?.title;

  @override
  String? get resultDetail => '$metres m driven, $coins ${coins == 1 ? 'coin' : 'coins'}';

  // ---------------------------------------------------------------- input

  /// Puts a foot on [pedal]. [source] tells fingers and keys apart, so each lets go of its own pedal with
  /// [release]. Ignored unless the game is being played.
  void press(RoverPedal pedal, [Object source = 'driver']) {
    if (phase != GamePhase.playing) return;
    release(source);
    (pedal == RoverPedal.gas ? _gas : _brake).add(source);
  }

  /// Takes [source]'s foot off the pedals.
  void release([Object source = 'driver']) {
    _gas.remove(source);
    _brake.remove(source);
  }

  @override
  bool handleKey(KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    final RoverPedal? pedal =
        isRightKey(key)
            ? RoverPedal.gas
            : isLeftKey(key)
            ? RoverPedal.brake
            : null;
    if (pedal == null) return false;
    if (event is KeyDownEvent) press(pedal, key);
    if (event is KeyUpEvent) release(key);
    return true;
  }

  // ---------------------------------------------------------------- world

  @override
  void build() {
    // Half the engine's usual gravity, for long floating jumps: this is a rover, after all. Two sub-steps, so
    // that a wheel coming down at 12 units per step is caught on the surface of the slab it lands on instead of
    // sinking half its radius into it. Four constraint iterations keep the springs of the rover and the pins
    // of a bridge from stretching under the load.
    _engine = Engine.create(
      EngineOptions(subSteps: 2, constraintIterations: 4, gravity: EngineGravityOptions(scale: 0.0005)),
    );
    course = RoverCourse(world: _engine.world, seed: rng.nextInt(1 << 31), sparse: preview)..extendTo(_buildAhead);
    rover = RoverVehicle(Vector(0, course.surfaceY(0)), accent: accent);
    _engine.world.add(rover.parts);
    // Let the rover sink into its springs now, so that it does not drop when the game starts.
    for (int i = 0; i < 45; i++) {
      _engine.update();
    }

    _engine.onCollisionStart(_onContacts);
    _engine.onCollisionActive(_onContacts);
    _engine.onAfterUpdate(() => camera.follow(rover, _engine.timing.lastDelta / 1000));

    battery = 1;
    coins = 0;
    ending = null;
    flippedFor = 0;
    _gas.clear();
    _brake.clear();
    _touched.clear();
    _rammed.clear();
    _furthest = 0;
    _stalledFor = 0;
    _sunkFor = 0;
    _input = 0;
    _airSteps = 0;
    _fallSpeed = 0;
    _step = 0;
    _holeAhead = false;
    _shownStats = '';
    fx.clear();
    camera.snapTo(rover);
  }

  /// Notes which wheels are on the ground and which pickups were touched. Runs inside the engine step, so it
  /// only takes notes: [tick] acts on them.
  void _onContacts(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      if (pair.isSensor) {
        // A pickup's filter lets it meet nothing but the rover, so there is no need to ask who touched it.
        final Object? data = pair.bodyA.userData ?? pair.bodyB.userData;
        if (data is RoverPickup && !_touched.contains(data)) _touched.add(data);
        continue;
      }
      if (pair.involves(rover.rearWheel)) rover.rearGrounded = true;
      if (pair.involves(rover.frontWheel)) rover.frontGrounded = true;
      if (pair.parentA.label == 'crate' && rover.owns(pair.parentB)) _rammed.add(pair.parentA);
      if (pair.parentB.label == 'crate' && rover.owns(pair.parentA)) _rammed.add(pair.parentB);
    }
  }

  @override
  void tick(double delta) {
    final double seconds = delta / 1000;
    _step++;

    _input = autoplay ? _autopilot() : throttle;
    final bool powered = battery > 0;
    final bool airborne = rover.isAirborne;
    if (powered) {
      final double effort = rover.drive(_input);
      if (airborne && _input != 0) rover.lean(_input);
      if (rover.rearGrounded && effort > 0.5 && _input > 0) _dust(rover.rearWheel, 1);
    } else {
      rover.drag();
    }
    battery = math.max(0, battery - (_idleDrain + _pedalDrain * (powered ? _input.abs() : 0)) * seconds);

    _feelLanding(airborne);
    // The engine sets these again during the step that follows.
    rover.rearGrounded = rover.frontGrounded = false;

    _collect();
    _rammed
      ..forEach(course.crack)
      ..clear();
    final Vector at = rover.position;
    course
      ..sweep()
      ..extendTo(at.x + _buildAhead)
      ..trimBefore(at.x - _keepBehind, floor: at.y + 900);
    fx.update(delta);

    _furthest = math.max(_furthest, at.x);
    _checkEnd(seconds);
    // The bar shows whole numbers: tell the page only when one of them has changed, a few times a second.
    if (_step % 10 == 0 || phase.isOver) _refreshBar();
  }

  /// Dust and a shake when the rover comes down hard.
  void _feelLanding(bool airborne) {
    if (airborne) {
      _airSteps++;
      _fallSpeed = rover.chassis.velocity.y;
      return;
    }
    if (_airSteps > 10 && _fallSpeed > 3.5) {
      final int strength = _fallSpeed.round();
      for (final Body wheel in rover.wheels) {
        _dust(wheel, strength);
      }
      if (!preview) fx.shake(math.min(7, _fallSpeed * 0.6));
    }
    _airSteps = 0;
  }

  void _dust(Body wheel, int amount) {
    if (amount == 1 && _step % 3 != 0) return;
    fx.burst(
      Vector(wheel.position.x - 6, wheel.position.y + RoverVehicle.wheelRadius - 2),
      const Color(0x99A8B3CF),
      count: preview ? amount : amount * 2,
      speed: 1.4 + amount * 0.25,
      life: 0.55,
      size: 3,
    );
  }

  void _collect() {
    for (final RoverPickup pickup in _touched) {
      final Vector at = pickup.body.position;
      course.collect(pickup);
      switch (pickup.kind) {
        case RoverPickupKind.coin:
          coins++;
          fx.burst(at, const Color(0xFFFBBF24), count: preview ? 4 : 8, speed: 2.2, life: 0.4);
          if (!preview) fx.popup(at, '+$coinValue', color: const Color(0xFFFDE68A), fontSize: 15);
        case RoverPickupKind.cell:
          battery = math.min(1, battery + cellCharge);
          fx.burst(at, const Color(0xFF34D399), count: preview ? 8 : 18, speed: 3.2, life: 0.6);
          if (!preview) fx.popup(at, '+${(cellCharge * 100).round()}%', color: const Color(0xFF6EE7B7), fontSize: 18);
      }
    }
    if (_touched.isNotEmpty) {
      _touched.clear();
      _refreshBar();
    }
  }

  void _checkEnd(double seconds) {
    flippedFor = rover.isOnItsBack ? flippedFor + seconds : 0;
    // Flat, and no longer getting anywhere: stopped, or rolling back down the hill it could not climb.
    final bool stuck = battery <= 0 && rover.speed < 0.5;
    _stalledFor = stuck ? _stalledFor + seconds : 0;
    // A wheel well below where the ground would be: falling into a hole, or hanging in one from the far edge.
    final bool sunk = rover.wheels.any((wheel) => wheel.position.y > course.surfaceY(wheel.position.x) + _sunkDepth);
    _sunkFor = sunk ? _sunkFor + seconds : 0;

    if (_sunkFor >= 1) {
      _finish(RoverEnding.fell);
    } else if (flippedFor >= flipLimit) {
      _finish(RoverEnding.flipped);
    } else if (_stalledFor >= 1.2) {
      _finish(RoverEnding.batteryFlat);
    }
  }

  void _finish(RoverEnding reason) {
    ending = reason;
    _gas.clear();
    _brake.clear();
    score = metres + coins * coinValue;
    lose();
  }

  void _refreshBar() {
    score = metres + coins * coinValue;
    final String shown = '${(battery * 100).ceil()} $kmh $coins';
    if (shown == _shownStats) return;
    _shownStats = shown;
    changed();
  }

  // ------------------------------------------------------------- autoplay

  /// Drives the way a careful player would: flat out, except that it lifts off when the nose is too high or a
  /// crest is coming up fast, and lines the rover up with the ground while it is in the air.
  double _autopilot() {
    final double x = rover.position.x, speed = rover.speed, tilt = rover.tilt;

    if (rover.isAirborne) {
      // Aim for the slope at the landing spot, and stop the turn before it gets there.
      final double landing = course.slopeAt(x + speed * 16);
      final double error = tilt - landing + rover.chassis.angularVelocity * 10;
      return error > 0.1
          ? 1
          : error < -0.1
          ? -1
          : 0;
    }

    // Look for ground a little way ahead, a few times a second: over a hole only speed helps.
    if (_step % 6 == 0) _holeAhead = !_hasGroundAt(x + 150) || !_hasGroundAt(x + 260);
    if (_holeAhead) return 1;

    final double slope = course.slopeAt(x);
    // The nose is well above the slope: a wheelie in the making. Lift off, and brake if it is far gone.
    final double rearing = slope - tilt;
    if (rearing > 0.45) return rearing > 0.8 ? -1 : 0;
    // A crest: the ground ahead falls away much more steeply than the ground under the wheels.
    final double falling = course.slopeAt(x + 130) - slope;
    if (falling > 0.42 && speed > 4.6) return speed > 5.4 ? -1 : 0;
    // Downhill at a good pace the slope does the work: coasting is what makes the battery last.
    if (slope > 0.12 && speed > 4) return 0;
    return 1;
  }

  /// Whether anything solid (ground, or the planks of a bridge) lies below the point [x]: a ray cast straight
  /// down from high above the surface to well below it hits something.
  bool _hasGroundAt(double x) {
    final double y = course.surfaceY(x);
    return Query.raycast(
          _engine.world.allBodies(),
          Vector(x, y - 300),
          Vector(x, y + 120),
          where: (body) => !body.isSensor && !rover.owns(body),
        ) !=
        null;
  }

  @override
  Widget buildStage(BuildContext context) => RoverStage(game: this);
}

/// The camera: the point of the world it looks at, how far it looks ahead and how far it is zoomed out.
///
/// It only holds numbers. The stage turns them into the view rectangle of its `PhysicsView` with [viewFor].
class RoverCamera {
  /// The point that is shown at the rover's place on screen.
  double x = 0, y = 0;

  /// How far the view is shifted in the direction of travel, as a share of its width.
  double lead = 0;

  /// 1 at a standstill, up to 1.22 at top speed.
  double zoomOut = 1;

  /// Puts the camera on [rover] at once (at the start of a run).
  void snapTo(RoverVehicle rover) {
    x = rover.position.x;
    y = rover.position.y;
    lead = 0;
    zoomOut = 1;
  }

  /// Moves the camera after a step of [seconds].
  void follow(RoverVehicle rover, double seconds) {
    final double pace = (rover.speed / RoverVehicle.topSpeed).clamp(-1.0, 1.0);
    // Horizontally the camera is locked to the rover; what eases is how far ahead it looks. Vertically it trails
    // the rover a little, which takes the bumps out of the picture, but never by more than a rover's length.
    x = rover.position.x;
    lead += (pace * 0.2 - lead) * _ease(seconds, 1.6);
    zoomOut += (1 + 0.22 * pace.abs() - zoomOut) * _ease(seconds, 1.2);
    y += (rover.position.y - y) * _ease(seconds, 5);
    y = y.clamp(rover.position.y - 110, rover.position.y + 110);
  }

  /// The share of a gap that is closed in [seconds] at [rate] per second, whatever the step length.
  static double _ease(double seconds, double rate) => 1 - math.exp(-seconds * rate);

  /// The world rectangle to show in a stage of [size]. It has the proportions of the stage, so the world fills
  /// it without bars: a tall phone sees less of the road ahead and more of the sky.
  Rect viewFor(Size size, {bool close = false}) {
    final double aspect = (size.width / math.max(size.height, 1)).clamp(0.4, 3.0);
    final double width = (close ? 430 : 600) * math.pow(aspect, 0.6) * zoomOut;
    final double height = width / aspect;
    return Rect.fromLTWH(x - (0.42 - lead) * width, y - 0.6 * height, width, height);
  }
}
