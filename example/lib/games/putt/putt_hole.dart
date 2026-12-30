import 'dart:math' as math;

import 'package:matter_dart/matter_dart.dart';

import 'putt_course.dart';

/// Size of a hole's sheet in world units.
const double kHoleWidth = kColumns * kCell;
const double kHoleHeight = kRows * kCell;

/// Radius of the ball, and of the hole it has to drop into.
const double kBallRadius = 8;
const double kCupRadius = 12;

/// Thickness of the rail around a green.
const double kRail = 15;

/// What can happen to the ball during a step.
enum HoleEventKind { wall, bumper, splash, lipOut, holed }

/// Something that happened to the ball, for the game to score and to decorate.
class HoleEvent {
  const HoleEvent(this.kind, this.at, {this.speed = 0});

  final HoleEventKind kind;

  /// Where it happened.
  final Vector at;

  /// For a hit: how fast the ball and the thing closed in on each other, in units per step.
  final double speed;
}

/// A sliding door: the bar, the middle of its travel and how far it goes to either side.
class PuttGate {
  PuttGate(this.bar, this.home, this.travel);

  final Body bar;
  final Vector home;
  final double travel;
}

/// A windmill: the hub in the middle and the blade that turns on it.
class PuttWindmill {
  PuttWindmill(this.spec, this.hub, this.blade);

  final WindmillSpec spec;
  final Body hub;
  final Body blade;
}

/// One hole, alive: a small zero-gravity world of its own built from a [HoleSpec], and the rules of the green.
///
/// The object is complete without any widget. Whoever drives it calls [step] and then `engine.update()` once per
/// frame; the game does that for the hole being played, and autoplay does it on a second copy to try putts out.
///
/// ```dart
/// final hole = PuttHole(kCourse.first);
/// hole.strike(-math.pi / 2, 0.6); // straight up the green
/// while (!hole.atRest && !hole.holed) {
///   hole.step();
///   hole.engine.update();
/// }
/// ```
class PuttHole {
  PuttHole(this.spec)
    // Two sub-steps: the fastest putt moves 7 units between collision checks, less than the ball's radius, so it
    // can never skip over the face of a rail or a blade.
    //
    // A slow ball has to bounce off a rail too. By default the solver takes a contact that closes at less than two
    // units a step for a resting one and gives it no bounce, which is what lets piles settle under gravity; here it
    // would make a gentle bank shot stick to the rail. `restingThreshold` (the square of that speed) moves the
    // limit for this engine alone.
    : engine = Engine.create(EngineOptions(subSteps: 2, restingThreshold: _restingSpeed * _restingSpeed)),
      tee = Vector(spec.tee.$1 * kCell, spec.tee.$2 * kCell),
      cup = Vector(spec.cup.$1 * kCell, spec.cup.$2 * kCell) {
    // A green seen from above: nothing pulls the ball anywhere.
    engine.gravity.y = 0;
    lie = tee.clone();

    final BodyOptions fixed = BodyOptions(isStatic: true);
    _buildRails(fixed);
    for (final WallSpec wall in spec.walls) {
      walls.add(Bodies.rectangle(wall.x * kCell, wall.y * kCell, wall.width * kCell, wall.height * kCell, fixed));
    }
    for (final BumperSpec bumper in spec.bumpers) {
      // A restitution above 1 gives back more speed than came in: that is the whole bumper.
      final BodyOptions springy = BodyOptions(isStatic: true, restitution: _bumperKick);
      bumpers.add(Bodies.circle(bumper.x * kCell, bumper.y * kCell, bumper.radius * kCell, springy));
      bumperGlow.add(0);
    }
    for (final ZoneSpec zone in spec.zones) {
      // A sensor reports the ball but does not stop it. It is a little smaller than the patch that is drawn, so
      // that the rule only applies once most of the ball is over the patch.
      zones.add(
        Bodies.rectangle(
          zone.x * kCell,
          zone.y * kCell,
          zone.width * kCell - 10,
          zone.height * kCell - 10,
          BodyOptions(isStatic: true, isSensor: true, chamfer: ChamferOptions(radius: <double>[8]), userData: zone),
        ),
      );
    }
    for (final GateSpec gate in spec.gates) {
      final Vector home = Vector(gate.x * kCell, gate.y * kCell);
      gates.add(PuttGate(Bodies.rectangle(home.x, home.y, gate.width * kCell, 16, fixed), home, gate.travel * kCell));
    }
    for (final WindmillSpec mill in spec.windmills) {
      final double x = mill.x * kCell, y = mill.y * kCell;
      final Body blade = Bodies.rectangle(x, y, mill.radius * kCell * 2, 12, fixed);
      windmills.add(PuttWindmill(mill, Bodies.circle(x, y, 9, fixed), blade));
    }
    // The cup is a sensor too, reaching a little past the hole itself: see [_cupRules].
    cupZone = Bodies.circle(cup.x, cup.y, _cupReach - kBallRadius, BodyOptions(isStatic: true, isSensor: true));
    // No friction against the rails, so that a bank shot leaves at the angle the aim line promises.
    ball = Bodies.circle(tee.x, tee.y, kBallRadius, BodyOptions(restitution: _bounce, friction: 0, label: 'ball'));

    solids = <Body>[...rails, ...walls, ...bumpers, for (final PuttWindmill mill in windmills) mill.hub];
    obstacles = <Body>[
      ...solids,
      for (final PuttGate gate in gates) gate.bar,
      for (final PuttWindmill mill in windmills) mill.blade,
    ];
    engine.world.add(<Body>[...zones, cupZone, ...obstacles, ball]);
    engine.onCollisionStart(_onContact);
    engine.onCollisionEnd(_onParted);
    _setClock(0);
  }

  /// Fastest a ball may travel, in units per step: the speed of a putt at full power.
  static const double maxSpeed = 14;

  /// Speed of the gentlest putt.
  static const double _minSpeed = 1.2;

  /// A ball crossing the hole slower than this drops in; a faster one skips over.
  static const double dropSpeed = 2.8;

  // Rolling resistance: the speed lost per step is `_roll + _drag * speed`. See [_resistance].
  static const double _drag = 0.012;
  static const double _roll = 0.03;

  /// How many times harder sand brakes than grass.
  static const double _sandGrip = 4.5;

  /// Share of its speed the ball keeps in a bounce off a rail.
  static const double _bounce = 0.75;

  /// The ball bounces off whatever it meets faster than this, in units per step.
  static const double _restingSpeed = 0.1;

  /// Restitution of a charged bumper.
  static const double _bumperKick = 1.5;

  // Accelerations, in the units of gravity (0.001 is the engine's default gravity).
  //
  // A slope of length 1 pulls two and a half times as hard as the grass holds a ball back ([_roll] is 0.00011 in
  // these units), so a ball cannot come to rest on a slope.
  static const double _slopePull = 0.00027;
  static const double _rimPull = 0.0005;
  static const double _lipPull = 0.0011;

  /// From this far away a slow ball is drawn towards the cup.
  static const double _cupReach = 22;

  // The ball is at rest once it has been slower than this for this many steps.
  static const double _restSpeed = 0.05;
  static const int _restSteps = 10;

  final HoleSpec spec;
  final Engine engine;
  final Vector tee;
  final Vector cup;

  late final Body ball;
  late final Body cupZone;
  final List<Body> rails = <Body>[];
  final List<Body> walls = <Body>[];
  final List<Body> bumpers = <Body>[];
  final List<Body> zones = <Body>[];
  final List<PuttGate> gates = <PuttGate>[];
  final List<PuttWindmill> windmills = <PuttWindmill>[];

  /// Everything fixed that the ball bounces off.
  late final List<Body> solids;

  /// [solids] and the moving parts.
  late final List<Body> obstacles;

  /// How brightly each of the [bumpers] is lit, from 1 (just hit) down to 0. A lit bumper has spent its kick.
  final List<double> bumperGlow = <double>[];

  /// What happened since the list was last cleared. The game reads and clears it every step.
  final List<HoleEvent> events = <HoleEvent>[];

  /// Steps since the hole was built. Every moving part is a function of it.
  int clock = 0;

  /// Whether the ball lies still and may be struck.
  bool atRest = true;

  /// Whether the ball is in the cup.
  bool holed = false;

  /// Where the ball was last struck from. Water sends it back here.
  late Vector lie;

  /// Where the ball was when it dropped into the cup, and for how many steps it has been in there.
  Vector? droppedFrom;
  int stepsInCup = 0;

  // The patches the ball is on right now, kept up to date by the collision events.
  final Set<Body> _zones = <Body>{};
  bool _nearCup = false;
  bool _skippedCup = false;
  int _still = _restSteps;

  /// The speed of a putt of [power] (0 to 1), in units per step.
  static double speedFor(double power) => _minSpeed + (maxSpeed - _minSpeed) * power.clamp(0.0, 1.0);

  /// How far a ball rolls on grass before it stops when it starts at [speed].
  ///
  /// The ball loses `_roll + _drag * speed` every step; this is that deceleration integrated until the ball stops.
  static double rollDistance(double speed) {
    return speed / _drag - _roll / (_drag * _drag) * math.log(1 + _drag * speed / _roll);
  }

  /// The power of the putt that rolls [distance] on grass (1 if not even a full putt gets that far).
  static double powerFor(double distance) {
    double low = 0, high = 1;
    for (int i = 0; i < 12; i++) {
      final double middle = (low + high) / 2;
      if (rollDistance(speedFor(middle)) < distance) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return high;
  }

  /// Putts: sends the ball off at [angle] (radians, 0 is along +x) with [power] from 0 to 1.
  void strike(double angle, double power) {
    final double speed = speedFor(power);
    lie = ball.position.clone();
    ball.setVelocity(Vector(math.cos(angle) * speed, math.sin(angle) * speed));
    // The resistance set while the ball lay still would stop it dead in its first step.
    ball.frictionAir = _resistance(speed);
    atRest = false;
    _still = 0;
  }

  /// The rules of the green for one step. Call it right before `engine.update()`.
  void step() {
    clock++;
    _moveParts();
    for (int i = 0; i < bumpers.length; i++) {
      // A bumper that has just fired needs half a second to charge again. Until then it is an ordinary obstacle,
      // so a ball caught between two bumpers runs out of energy instead of gaining it for ever.
      bumperGlow[i] = math.max(0, bumperGlow[i] - 1 / 30);
      bumpers[i].restitution = bumperGlow[i] > 0 ? 0 : _bumperKick;
    }
    if (holed) {
      stepsInCup++;
      return;
    }

    if (_isOn(ZoneKind.water)) {
      _splash();
      return;
    }
    if (_nearCup && _cupRules()) return;
    for (final Body zone in _zones) {
      final ZoneSpec patch = zone.userData! as ZoneSpec;
      // A constant push for as long as the ball is on the slope: its path curves away downhill.
      if (patch.kind == ZoneKind.slope) {
        Forces.accelerate(ball, Vector(patch.pushX * _slopePull, patch.pushY * _slopePull));
      }
    }

    final double speed = ball.speed;
    if (speed > maxSpeed) ball.setSpeed(maxSpeed);
    ball.frictionAir = _resistance(speed);

    if (speed >= _restSpeed) {
      _still = 0;
      atRest = false;
    } else if (++_still == _restSteps) {
      ball.setVelocity(Vector(0, 0));
      atRest = true;
    }
  }

  /// The `frictionAir` of a ball rolling at [speed] over whatever it is on.
  ///
  /// `frictionAir` alone is a drag in proportion to the speed, and a ball slowed like that creeps on for ever.
  /// Adding a share that grows as the ball slows down makes the loss per step `_roll + _drag * speed`: a rolling
  /// ball that comes to a definite stop.
  double _resistance(double speed) {
    double grip = _isOn(ZoneKind.sand) ? _sandGrip : 1;
    // Skipping over the hole costs speed as well.
    if (_skippedCup) grip *= 3;
    return (_drag + _roll / math.max(speed, _roll)) * grip;
  }

  /// Whether the ball is on a patch of [kind] right now.
  bool _isOn(ZoneKind kind) => _zones.any((Body zone) => (zone.userData! as ZoneSpec).kind == kind);

  /// The cup. A ball that is over the hole and slow enough drops in. A faster one skips over, bent off its line
  /// by the far lip. And a slow ball that is about to miss narrowly is drawn in, as on a real green, where the
  /// ground falls away towards the hole. Returns true if the ball dropped.
  bool _cupRules() {
    final bool overHole = Vector.distance(ball.position, cup) < kCupRadius;
    final bool slow = ball.speed < dropSpeed;
    if (overHole && slow) {
      _drop();
      return true;
    }
    if (overHole) {
      _skippedCup = true;
      Forces.attract(ball, cup, strength: _lipPull);
    } else if (slow) {
      // Stronger the nearer the ball is to the hole, nothing at the edge of the cup's reach.
      Forces.attract(ball, cup, strength: _rimPull, radius: _cupReach);
    }
    return false;
  }

  void _drop() {
    holed = true;
    stepsInCup = 0;
    droppedFrom = ball.position.clone();
    ball.setPosition(cup.clone());
    ball.setVelocity(Vector(0, 0));
    // A sleeping body is left alone by the engine: nothing can knock the ball out of the cup again.
    Sleeping.set(ball, true);
    events.add(HoleEvent(HoleEventKind.holed, cup));
  }

  void _splash() {
    events.add(HoleEvent(HoleEventKind.splash, ball.position.clone()));
    ball.setPosition(lie.clone());
    ball.setVelocity(Vector(0, 0));
    atRest = false;
    _still = 0;
  }

  /// The ball has started to touch something: a sensor it has rolled onto, or something solid it has run into.
  void _onContact(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      if (!pair.involves(ball)) continue;
      final Body other = pair.other(ball)!;
      if (identical(other, cupZone)) {
        _nearCup = true;
      } else if (other.isSensor) {
        _zones.add(other);
      } else {
        // How fast the two close in on each other along the contact normal (a door or a blade is moving too).
        final Vector normal = pair.collision.normal!;
        final Vector approach = ball.velocity - other.velocity;
        final double closing = (approach.x * normal.x + approach.y * normal.y).abs();
        final int bumper = bumpers.indexOf(other);
        if (bumper >= 0) bumperGlow[bumper] = 1;
        final HoleEventKind kind = bumper >= 0 ? HoleEventKind.bumper : HoleEventKind.wall;
        events.add(HoleEvent(kind, pair.collision.supports.first.clone(), speed: closing));
      }
    }
  }

  /// The ball no longer touches something: it has rolled off a patch, or past the cup.
  void _onParted(List<Pair> pairs) {
    for (final Pair pair in pairs) {
      if (!pair.involves(ball)) continue;
      final Body other = pair.other(ball)!;
      if (identical(other, cupZone)) {
        if (_skippedCup && !holed) events.add(HoleEvent(HoleEventKind.lipOut, ball.position.clone()));
        _nearCup = false;
        _skippedCup = false;
      } else {
        _zones.remove(other);
      }
    }
  }

  /// Moves the doors and the blades to where they belong at [clock].
  ///
  /// They are static bodies: nothing pushes them, they are simply put in their next place every step. Passing
  /// `true` to `setPosition` and `setAngle` makes that move their velocity for the coming update, so a door shoves
  /// the ball aside and a blade bats it away instead of merely overlapping it. With [jump] they are put there
  /// with no velocity at all: a teleport.
  void _moveParts({bool jump = false}) {
    final double phase = 2 * math.pi * clock / spec.cycle;
    for (final PuttGate gate in gates) {
      if (jump) gate.bar.setVelocity(Vector(0, 0));
      gate.bar.setPosition(Vector(gate.home.x + gate.travel * math.sin(phase), gate.home.y), !jump);
    }
    for (final PuttWindmill mill in windmills) {
      if (jump) mill.blade.setAngularVelocity(0);
      mill.blade.setAngle(phase * mill.spec.turns, !jump);
    }
  }

  /// Puts the moving parts where they are at [time], moving as they do when they get there: a jump to where they
  /// were one step earlier, and from there the ordinary move of a step.
  void _setClock(int time) {
    clock = time - 1;
    _moveParts(jump: true);
    clock = time;
    _moveParts();
  }

  /// Puts the ball at rest on [spot] and everything else as it is in the step in which [clock] becomes [time],
  /// ready for a [strike]. Autoplay uses it to try one putt after another on its copy of the hole.
  void rewind(Vector spot, int time) {
    Sleeping.set(ball, false);
    ball.setPosition(spot.clone());
    ball.setVelocity(Vector(0, 0));
    lie = spot.clone();
    holed = false;
    atRest = true;
    _still = _restSteps;
    bumperGlow.fillRange(0, bumperGlow.length, 0);
    // The step before, with the ball at rest: this lets the engine report which patches the ball now lies on.
    _setClock(time - 1);
    engine.update();
    events.clear();
    clock = time;
    _moveParts();
  }

  /// The line a putt at [angle] sets off on: from the ball to the first thing in its way, and a short way on
  /// along the bounce. This is the dotted aim line. It says nothing about how far the ball will roll.
  List<Vector> sightLine(double angle) {
    Vector from = ball.position.clone();
    Vector heading = Vector(math.cos(angle), math.sin(angle));
    // Longer than any green, then just enough to show which way the bounce goes.
    double reach = kHoleWidth + kHoleHeight;
    final List<Vector> line = <Vector>[from];
    for (int leg = 0; leg < 2; leg++) {
      final Vector to = from + heading * reach;
      final RaycastHit? hit = Query.raycast(obstacles, from, to);
      if (hit == null) {
        line.add(to);
        break;
      }
      // The ball's centre stops one radius short of the surface, more when it comes in at a slant.
      final double into = -(heading.x * hit.normal.x + heading.y * hit.normal.y);
      final double run = math.max(0, hit.fraction * reach - kBallRadius / math.max(into, 0.2));
      from = from + heading * run;
      line.add(from);
      // The bounce keeps the motion along the surface and returns a share of the motion into it.
      final double restitution = math.max(_bounce, hit.body.restitution);
      heading = (heading + hit.normal * ((1 + restitution) * into)).normalise();
      reach = 70;
    }
    return line;
  }

  /// Builds a rail along every edge of the green's outline, on its outer side.
  void _buildRails(BodyOptions fixed) {
    final List<Vector> corners = <Vector>[
      for (final (double x, double y) in spec.outline) Vector(x * kCell, y * kCell),
    ];
    final int count = corners.length;
    // The sign of the area tells which way round the corners are listed, and so which side is outside.
    double area = 0;
    for (int i = 0; i < count; i++) {
      area += Vector.cross(corners[i], corners[(i + 1) % count]);
    }
    final double winding = area > 0 ? 1 : -1;

    for (int i = 0; i < count; i++) {
      final Vector a = corners[i], b = corners[(i + 1) % count];
      final Vector along = (b - a).normalise();
      final Vector before = (a - corners[(i - 1 + count) % count]).normalise();
      final Vector after = (corners[(i + 2) % count] - b).normalise();
      final Vector outward = Vector(along.y * winding, -along.x * winding);
      // Where the green turns a corner outwards the two rails leave a notch between them: run each of them on
      // past the corner to fill it. On an inward corner they already overlap.
      final double extraA = Vector.cross(before, along) * winding > 0 ? kRail : 0;
      final double extraB = Vector.cross(along, after) * winding > 0 ? kRail : 0;
      final Vector centre = (a + b) * 0.5 + outward * (kRail / 2) + along * ((extraB - extraA) / 2);
      final Body rail = Bodies.rectangle(centre.x, centre.y, Vector.distance(a, b) + extraA + extraB, kRail, fixed);
      // A rail is a rectangle turned to lie along its edge.
      rails.add(rail..setAngle(math.atan2(along.y, along.x)));
    }
  }
}
