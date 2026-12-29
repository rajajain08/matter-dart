import 'dart:collection';
import 'dart:math' as math;

import 'package:matter_dart/matter_dart.dart';

import 'puck_table.dart';

/// How well a [MalletPilot] plays.
class PilotSkill {
  const PilotSkill({
    required this.speed,
    required this.guard,
    required this.swing,
    required this.reaction,
    required this.foresight,
    required this.aimError,
    required this.daring,
    required this.roam,
  });

  /// The machine at [level], from 1 (easy) to [levels]. Fractions are allowed: the stand-in that plays the
  /// player's side in a preview is the machine of a slightly lower level.
  factory PilotSkill.level(double level) {
    final double t = ((level - 1) / (levels - 1)).clamp(-0.1, 1.0);
    double between(double easy, double hard) => easy + (hard - easy) * t;
    return PilotSkill(
      speed: between(4, 9),
      guard: between(2, 3.2),
      swing: between(3.6, 9),
      reaction: between(0.55, 0.30),
      foresight: between(0, 1).clamp(0, 1),
      aimError: between(22, 4),
      daring: between(5, 11),
      // Level 1 waits in the middle of its half; each level after it an eighth as far out as the one before.
      roam: 120 * math.pow(0.125, math.max(level - 1, 0)).toDouble(),
    );
  }

  /// The number of difficulty levels.
  static const int levels = 7;

  /// How fast the mallet gets into position for a shot, in units per step.
  final double speed;

  /// How fast it moves across its goal when it defends. Slower than a hard shot at every level: a shot across the
  /// table from close in beats even the best pilot, which is what keeps it beatable.
  final double guard;

  /// How fast it goes through the puck when it strikes. The puck leaves at up to twice that.
  final double swing;

  /// Seconds between something happening to the puck and the pilot acting on it.
  final double reaction;

  /// How well the pilot reads the game, from 0 to 1. In defence a pilot with none just keeps level with the puck;
  /// one with all of it waits near the middle of its goal and goes straight to where the puck will arrive, off
  /// the rails and all. In attack the one shoots straight at the other mallet, the other at the open side of the
  /// goal.
  final double foresight;

  /// How far wide of its mark, in units, a shot may be aimed, and how carelessly the mallet lines up for it.
  final double aimError;

  /// The fastest puck, in units per step, that the pilot steps out to strike. Anything faster it only blocks.
  final double daring;

  /// How far out of its goal, in units, the pilot waits for the puck, and half of how far wide of the posts it
  /// lets the puck draw it. Out there it has an open goal behind its back.
  final double roam;
}

/// Plays one mallet: guards its goal while the puck is far or fast, and steps out to strike when the puck is
/// within reach and slow enough.
///
/// It only says where the mallet should be next; the game puts it there:
///
/// ```dart
/// final pilot = MalletPilot(Side.machine, PilotSkill.level(3), rng);
/// mallet.setPosition(pilot.next(mallet.position, puck, opponent.position), true); // once per step
/// ```
class MalletPilot {
  MalletPilot(this.side, this.skill, this.rng);

  final Side side;
  final PilotSkill skill;
  final math.Random rng;

  static const double _puck = PuckTable.puckRadius;
  static const double _mallet = PuckTable.malletRadius;
  static const double _touching = _puck + _mallet;
  static const double _middle = PuckTable.width / 2;

  // A puck coming at the goal faster than this is a shot.
  static const double _shot = 6;

  // The puck as it was on each of the last few steps, oldest first. The pilot acts on the oldest one, so it is
  // always `skill.reaction` behind the game: right about a puck that glides, late for one that was just hit.
  final ListQueue<_Sighting?> _seen = ListQueue<_Sighting?>();

  // How the current attack is aimed: null until it has been decided.
  _Aim? _aim;

  // Steps spent on the current attack. One that drags on is called off for a moment: see [_target].
  int _attackSteps = 0;

  // How fast the mallet may go on this step: one of the three speeds of [skill].
  double _pace = 0;

  // How many more steps the swing has to run. Once begun it is carried through, hit or miss.
  int _swingSteps = 0;

  /// Where the mallet, now at [mallet], should be one step from now. [puck] is null while there is none on the
  /// table; [opponent] is where the other mallet is.
  Vector next(Vector mallet, Body? puck, Vector opponent) {
    _pace = skill.guard;
    final Vector step = _target(mallet, puck, opponent) - mallet;
    final double distance = step.magnitude();
    final Vector next = distance <= _pace ? mallet + step : mallet + step * (_pace / distance);

    // One reflex works on the puck as it is now, not as it was a moment ago: the mallet does not walk into it
    // from the side that would knock it into its own goal.
    if (puck != null) {
      final Vector knock = puck.position - next;
      if (knock.magnitude() < _touching + 1 && _intoOwnGoal(puck.position, knock)) return mallet;
    }
    return next;
  }

  Vector _target(Vector mallet, Body? puck, Vector opponent) {
    final _Sighting? sighting = _look(puck);
    if (sighting == null) return _standDown();

    final Vector at = sighting.position;
    final Vector velocity = sighting.velocity;
    final double depth = side.depthOf(at.y);
    // How fast it is coming at this side's end of the table.
    final double closing = -velocity.y * side.forward;
    final bool withinReach = depth < PuckTable.length / 2 + _puck;

    if (!withinReach || velocity.magnitude() > skill.daring) {
      _standDown();
      return _guard(at, velocity, depth, closing);
    }
    // Getting in the way of a shot is defending too, and no quicker than the rest of it.
    if (closing < _shot) _pace = skill.speed;

    // An attack that has gone on for four seconds is going nowhere (the puck is wedged in a corner, say): back off
    // for one second and come at it again.
    _attackSteps++;
    if (_attackSteps > 300) _standDown();
    if (_attackSteps > 240) return PuckTable.guardPosition(side);
    return _attack(mallet, at, velocity, opponent);
  }

  /// Records the puck and returns what the pilot is aware of: the sighting that is one reaction time old, moved
  /// on to now as if nothing had touched the puck since.
  _Sighting? _look(Body? puck) {
    _seen.addLast(puck == null ? null : _Sighting(puck.position.clone(), puck.velocity.clone()));
    final int delay = (skill.reaction * 60).round();
    while (_seen.length > delay + 1) {
      _seen.removeFirst();
    }
    final _Sighting? old = _seen.first;
    if (old == null) return null;
    final double steps = (_seen.length - 1).toDouble();
    return _Sighting(_ahead(old.position, old.velocity, steps), old.velocity);
  }

  Vector _standDown() {
    _aim = null;
    _attackSteps = 0;
    _swingSteps = 0;
    return PuckTable.guardPosition(side);
  }

  /// Stands between the puck and the goal.
  Vector _guard(Vector at, Vector velocity, double depth, double closing) {
    final double guardDepth = PuckTable.guardDepth + skill.roam;
    // A pilot with no foresight keeps level with the puck, which leaves the far post open to a shot across the
    // table. One with more stays nearer the middle...
    double x = _middle + (at.x - _middle) * (1 - 0.6 * skill.foresight);
    if (closing > 0.5 && depth > guardDepth) {
      // ...and goes to where the puck is going to cross the line it guards.
      final double crossing = _ahead(at, velocity, (depth - guardDepth) / closing).x;
      x += (crossing - x) * skill.foresight;
    }
    // There is nothing to defend wide of the posts, but a pilot that roams goes there all the same.
    final double astray = math.min(skill.roam / 2, 80);
    return Vector(x.clamp(PuckTable.postLeft - astray, PuckTable.postRight + astray), side.yAt(guardDepth));
  }

  /// Gets to the far side of the puck from where the shot is to go, then drives through it.
  Vector _attack(Vector mallet, Vector at, Vector velocity, Vector opponent) {
    final bool midSwing = _swingSteps > 0;

    // Go for where the puck will be by the time the mallet gets to it. (The further away that is, the longer it
    // takes: a few rounds of guessing settle it.)
    final double pace = midSwing ? skill.swing : skill.speed;
    Vector puck = at;
    for (int round = 0; round < 3; round++) {
      final double gap = math.max(Vector.distance(mallet, puck) - _touching, 0);
      puck = _ahead(at, velocity, math.min(gap / pace, 40));
    }
    final Vector push = puck - mallet;

    // A swing, once begun, is carried through.
    if (midSwing) {
      _swingSteps--;
      if (_swingSteps == 0) _aim = null;
      _pace = skill.swing;
      return puck + push.normalise() * 90;
    }

    final Vector shot;
    if (side.depthOf(puck.y) > _mallet + 6) {
      // The puck keeps whatever speed it has across the line of the blow. Allow for that: knock it along the
      // difference between the way it is to go, at the speed it will leave with, and the way it is going.
      final Vector aim = (Vector(_mark(opponent), side.other.goalY) - puck).normalise();
      shot = (aim * (2 * skill.swing - Vector.dot(velocity, aim)) - velocity).normalise();
    } else if ((puck.x - _middle).abs() > PuckTable.goalWidth / 2 + _puck) {
      // The puck is against this side's own end wall, where no mallet gets behind it. Sweep it along the wall,
      // away from the goal: the rounded corner turns it back up the table.
      shot = Vector((puck.x - _middle).sign, side.forward * 0.3).normalise();
    } else {
      // Against the wall and in front of the goal: whatever touches it now knocks it in. Hands off.
      return mallet;
    }

    // Swing once the mallet is where the blow has to come from: at the stand-off point, or anywhere near on the
    // line through it and the puck.
    final Vector standOff = PuckTable.reach(side, puck - shot * (_touching + 4));
    final double tolerance = 1 + skill.aimError * 0.12;
    final bool onLine =
        Vector.dot(push, shot) > 0 && Vector.cross(push, shot).abs() < tolerance && push.magnitude() < 90;
    if ((onLine || Vector.distance(mallet, standOff) < tolerance) && !_intoOwnGoal(puck, push)) {
      _swingSteps = 18;
      _pace = skill.swing;
      return puck + push.normalise() * 90;
    }

    // Go to the stand-off point, unless the puck is in the way. The nearest the straight path comes to the puck:
    final Vector path = standOff - mallet;
    final double along = Vector.dot(push, path) / math.max(path.magnitudeSquared(), 1e-9);
    final Vector nearest = mallet + path * along.clamp(0.0, 1.0);
    final Vector gap = nearest - puck;
    if (along <= 0 || along >= 1 || gap.magnitude() >= _touching) return standOff;

    // Round it, then: head for a point beside the puck, on the side the path already passes. Planned again
    // every step, this takes the mallet round the puck in an arc.
    Vector aside = gap.magnitude() > 1e-6 ? gap.normalise() : Vector(puck.x < _middle ? 1 : -1, 0);
    Vector beside = puck + aside * (_touching + 10);
    if (Vector.distance(PuckTable.reach(side, beside), beside) > 1) {
      // A rail is in the way on that side.
      aside = -aside;
      beside = puck + aside * (_touching + 10);
    }
    return beside;
  }

  /// The point on the far goal line to shoot at. A pilot with foresight goes for a spot just inside the post that
  /// was further from the [opponent]'s mallet when the attack began; one without shoots at the mallet itself,
  /// wherever it has got to. Either may be off by the aiming error, and one shot in three is at the mirror image of
  /// that point in a side rail, which sends it off that rail.
  double _mark(Vector opponent) {
    final _Aim aim =
        _aim ??= _Aim(
          openSide: (opponent.x - _middle).abs() < 6 ? (rng.nextBool() ? 1 : -1) : -(opponent.x - _middle).sign,
          error: (rng.nextDouble() * 2 - 1) * skill.aimError,
          rail: rng.nextDouble() > 0.33 ? 0 : (rng.nextBool() ? 1 : -1),
        );
    final double gap = _middle + aim.openSide * (PuckTable.goalWidth / 2 - _puck - 8);
    final double x = opponent.x + (gap - opponent.x) * skill.foresight + aim.error;
    return switch (aim.rail) {
      -1 => 2 * _puck - x,
      1 => 2 * (PuckTable.width - _puck) - x,
      _ => x,
    };
  }

  /// Whether a puck at [puck] knocked along [knock] would end up in this side's own goal: straight in, or by
  /// being run along the end wall into the mouth.
  bool _intoOwnGoal(Vector puck, Vector knock) {
    final double retreat = -knock.y * side.forward;
    if (retreat <= 0) return false;
    final double depth = side.depthOf(puck.y);
    final double x = puck.x + knock.x * (depth / retreat);
    if (x > PuckTable.postLeft - _puck && x < PuckTable.postRight + _puck) return true;
    final bool towardsMouth = (_middle - puck.x) * knock.x > 0;
    return towardsMouth && depth < _touching && retreat < knock.x.abs();
  }

  /// Where a puck at [from] moving at [velocity] is [steps] steps later, bouncing off the side rails and stopping
  /// at the ends.
  static Vector _ahead(Vector from, Vector velocity, double steps) {
    const double low = _puck, span = PuckTable.width - 2 * _puck;
    // Reflections off two parallel rails fold the line into a zigzag.
    double x = (from.x + velocity.x * steps - low) % (2 * span);
    if (x > span) x = 2 * span - x;
    return Vector(low + x, (from.y + velocity.y * steps).clamp(_puck, PuckTable.length - _puck));
  }
}

/// What a pilot decides once for a whole attack: which side of the goal is open, how far off its aim will be, and
/// whether to play the shot off the left rail (-1), the right one (1) or neither (0).
class _Aim {
  const _Aim({required this.openSide, required this.error, required this.rail});

  final double openSide;
  final double error;
  final int rail;
}

/// The puck at one moment.
class _Sighting {
  const _Sighting(this.position, this.velocity);

  final Vector position;
  final Vector velocity;
}
