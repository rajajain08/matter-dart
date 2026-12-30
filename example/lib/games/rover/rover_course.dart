import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import 'rover_bodies.dart';

/// World units in one metre: the rover is a little over three metres long.
const double kUnitsPerMetre = 30;

/// What stands on a flat stretch of the course.
enum RoverFeatureKind { crates, seesaw, bridge, gap }

/// A flat stretch of the course with something built on it.
class RoverFeature {
  RoverFeature({
    required this.kind,
    required this.start,
    required this.end,
    required this.level,
    double? holeStart,
    double? holeEnd,
    this.drop = 0,
  }) : holeStart = holeStart ?? end,
       holeEnd = holeEnd ?? end;

  final RoverFeatureKind kind;

  /// The flat stretch, from [start] to [end].
  final double start, end;

  /// Surface height of the flat stretch.
  final double level;

  /// Where there is no ground at all. Both are [end] for a feature without a hole.
  final double holeStart, holeEnd;

  /// How much lower the far side of a gap is than the near side.
  final double drop;

  bool _built = false;

  bool get hasHole => holeEnd > holeStart;

  /// Whether [x] is over the hole.
  bool isOverHole(double x) => x > holeStart && x < holeEnd;

  /// The surface the feature wants at [x]. A gap ends in a lip that throws the rover up, and lands lower.
  double levelAt(double x) {
    if (kind != RoverFeatureKind.gap) return level;
    if (x > holeStart) return level + drop;
    final double t = ((x - (holeStart - _lipLength)) / _lipLength).clamp(0.0, 1.0);
    return level - _lipHeight * t * t;
  }

  static const double _lipLength = 96;
  static const double _lipHeight = 14;
}

/// One convex slab of ground, from one dip (or cliff) of the surface to the next.
class RoverGround {
  RoverGround(this.body, this.fill, this.edge, this.left, this.right);

  final Body body;

  /// The slab down to far below any view, for painting.
  final Path fill;

  /// The surface line of the slab.
  final Path edge;

  final double left, right;
}

/// A pickup that is planned but not built yet: [above] the ground at [x], or above [level] on a feature.
class _PickupPlan {
  const _PickupPlan(this.kind, this.x, this.above, this.level);

  final RoverPickupKind kind;
  final double x, above;
  final double? level;
}

/// The endless course: rolling hills that grow steeper and rougher, with a feature every so often.
///
/// Everything follows from the seed: the same seed gives the same hills, features and pickups however the rover
/// is driven. The course is built ahead of the rover with [extendTo] and taken apart behind it with [trimBefore],
/// so the world stays small however far the run goes.
///
/// ## Why the ground is made of overlapping slabs
///
/// A wheel that rolls from one static body onto the next catches on the corner where they meet, even when the two
/// surfaces line up exactly: it rests a hair inside the ground, so the next body's corner is in its way. So the
/// ground is cut only where the surface has a real dip. Each slab is convex and covers a whole crest; where two
/// slabs meet, each is pushed a little way into the other along its own surface (like roof shingles), which buries
/// both corners. The wheel then only ever meets the flat of the next slab.
class RoverCourse {
  RoverCourse({required this.world, required int seed, this.sparse = false, this.hillsOnly = false})
    : _rng = math.Random(seed) {
    _waves = <_Wave>[
      _Wave(_rng, length: 820, from: 20, to: 40, peaked: true),
      _Wave(_rng, length: 360, from: 4, to: 9.5, peaked: true),
      _Wave(_rng, length: 150, from: 0.4, to: 1.6),
      _Wave(_rng, length: 85, from: 0.2, to: 0.8),
    ];

    // The run starts at the foot of a cliff, so there is nowhere to go but forward.
    const double wallFace = _courseStart;
    final Body wall = Bodies.rectangle(
      wallFace - 400,
      -200,
      800,
      1400,
      BodyOptions(isStatic: true, label: 'ground', render: BodyRenderOptions(visible: false)),
    );
    world.add(wall);
    ground.add(
      RoverGround(
        wall,
        Path()..addRect(Rect.fromLTRB(wallFace - 2400, -900, wallFace, 6000)),
        Path()
          ..moveTo(wallFace, -900)
          ..lineTo(wallFace, 0),
        wallFace - 2400,
        wallFace,
      ),
    );
    _chain.add(Vector(_courseStart, surfaceY(_courseStart)));
    _cursor = _courseStart + step;
  }

  /// Spacing of the points the surface is sampled at.
  static const double step = 12;

  static const double _courseStart = -300;
  static const double _blend = 300;
  static const double _planAhead = 1800;

  /// A crest corner is kept once the surface has turned this far (2°). Anything straighter becomes one longer
  /// edge, as long as that edge stays within [_tolerance] of the true surface.
  static const double _crestStep = 0.035;
  static const double _tolerance = 0.75;

  /// A dip this sharp (3°) always cuts the ground; a shallower one only where the tolerance demands it.
  static const double _dipKink = 0.052;

  /// How deep below its neighbour's surface the end corner of a slab is buried, and the least distance it
  /// reaches into the neighbour to get there. A resting wheel sinks about 0.15 into the ground.
  static const double _burial = 0.6, _minReach = 6;

  static const double _groundDepth = 170;

  // A crate takes the blow for a few steps, so that it carries the rover's momentum away, before it breaks up.
  static const int _crackSteps = 4;
  static const int _splinterSteps = 80;

  final Composite world;

  /// Fewer loose bodies, for the miniature on the home page.
  final bool sparse;

  /// Nothing but the hills: no features and no pickups. For looking at (and testing) the ground by itself.
  final bool hillsOnly;

  final math.Random _rng;
  late final List<_Wave> _waves;

  /// The slabs in the world, left to right.
  final List<RoverGround> ground = <RoverGround>[];

  /// The pickups in the world that have not been collected.
  final List<RoverPickup> pickups = <RoverPickup>[];

  /// The features near the rover, left to right.
  final List<RoverFeature> features = <RoverFeature>[];

  // What stands on the course, with the x at which each thing is behind the rover for good.
  final List<(RoverProp, double)> _props = <(RoverProp, double)>[];
  final List<_PickupPlan> _planned = <_PickupPlan>[];

  // Crates that have been hit, with the steps left until they break up, and the splinters of those that have.
  final Map<Body, int> _cracked = <Body, int>{};
  final Map<Body, int> _splinters = <Body, int>{};

  // The surface points of the slab being built.
  final List<Vector> _chain = <Vector>[];

  // How far that slab reaches back into the one before it; null if it starts at a cliff.
  double? _startReach;
  double _cursor = 0;
  double _solidTo = _courseStart;

  // The plan: features and pickups are laid out further ahead than the ground is built.
  double _plannedTo = 600;
  double _nextCell = 85 * kUnitsPerMetre;
  int _cellCount = 0;
  int _featureCount = 0;
  int _coinGroups = 0;
  RoverFeatureKind? _lastKind;
  final List<RoverFeatureKind> _bag = <RoverFeatureKind>[];

  /// The ground is built as far as this x.
  double get builtTo => _solidTo;

  /// The ground still exists back to this x.
  double get builtFrom => ground.isEmpty ? _solidTo : ground.first.left;

  /// From 0 at the start to 1 after 700 m: scales the hills, the gaps and the distance between cells.
  static double difficultyAt(double x) => (x / (700 * kUnitsPerMetre)).clamp(0.0, 1.0);

  /// Height of the surface at [x] (y points down, so hills have smaller values). Over a hole this is the level
  /// the ground would have had.
  double surfaceY(double x) {
    _planTo(x + _planAhead);
    double y = _hills(x);
    for (final RoverFeature feature in features) {
      if (x < feature.start - _blend) break;
      if (x > feature.end + _blend) continue;
      final double weight = _ease((x - (feature.start - _blend)) / _blend) * _ease((feature.end + _blend - x) / _blend);
      y += (feature.levelAt(x) - y) * weight;
    }
    return y;
  }

  /// Slope of the surface at [x] as an angle: negative uphill (for a rover driving right), positive downhill.
  double slopeAt(double x) => math.atan2(surfaceY(x + 20) - surfaceY(x - 20), 40);

  /// Whether there is no ground at [x].
  bool isOverHole(double x) => features.any((feature) => feature.isOverHole(x));

  /// Builds ground, features and pickups until the course reaches [x].
  void extendTo(double x) {
    while (_solidTo < x) {
      _advance();
    }
    _populate();
  }

  /// Removes everything that lies wholly to the left of [x], and loose bodies that fell below [floor].
  void trimBefore(double x, {required double floor}) {
    while (ground.isNotEmpty && ground.first.right < x) {
      world.remove(ground.removeAt(0).body);
    }
    pickups.removeWhere((pickup) {
      if (pickup.body.position.x >= x) return false;
      world.remove(pickup.body);
      return true;
    });
    _props.removeWhere((entry) {
      final (RoverProp prop, double end) = entry;
      if (end < x) {
        world
          ..remove(prop.constraints)
          ..remove(prop.bodies);
        prop.bodies.forEach(_cracked.remove);
        return true;
      }
      // A crate that has gone over a cliff is of no further interest.
      prop.bodies.removeWhere((body) {
        if (body.isStatic || body.position.y < floor) return false;
        world.remove(body);
        _cracked.remove(body);
        return true;
      });
      return false;
    });
    features.removeWhere((feature) => feature.end + _blend < x - 600);
  }

  /// Takes [pickup] out of the world.
  void collect(RoverPickup pickup) {
    if (pickups.remove(pickup)) world.remove(pickup.body);
  }

  /// Tells the course that the rover has run into [crate]: it breaks up a moment later.
  void crack(Body crate) => _cracked.putIfAbsent(crate, () => _crackSteps);

  /// Breaks up the crates whose time has come and clears away old splinters. Call once per step.
  void sweep() {
    for (final Body crate in _cracked.keys.toList()) {
      final int left = _cracked[crate]! - 1;
      if (left > 0) {
        _cracked[crate] = left;
        continue;
      }
      _cracked.remove(crate);
      _shatter(crate);
    }
    for (final Body splinter in _splinters.keys.toList()) {
      final int left = _splinters[splinter]! - 1;
      if (left > 0) {
        _splinters[splinter] = left;
        // Fade out over the last third of a second.
        splinter.render.opacity = math.min(1, left / 20);
        continue;
      }
      _splinters.remove(splinter);
      world.remove(splinter);
    }
  }

  void _shatter(Body crate) {
    for (final (RoverProp prop, _) in _props) {
      prop.bodies.remove(crate);
    }
    world.remove(crate);
    for (final Body board in RoverProp.splinters(crate, count: sparse ? 2 : 3)) {
      _splinters[board] = _splinterSteps;
      world.add(board);
    }
  }

  // ---------------------------------------------------------------- shape

  double _hills(double x) {
    final double difficulty = difficultyAt(x);
    double y = 0;
    for (final _Wave wave in _waves) {
      y -= wave.at(x, difficulty);
    }
    // Flat at the start, so the rover has room to get going.
    return y * _ease((x - 150) / 500);
  }

  /// The height a flat stretch from [from] to [to] should have to sit naturally in the hills: their average.
  double _level(double from, double to) {
    double sum = 0;
    int count = 0;
    for (double x = from; x <= to; x += 4 * step) {
      sum += _hills(x);
      count++;
    }
    return sum / count;
  }

  static double _ease(double t) {
    final double c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  // ----------------------------------------------------------------- plan

  /// Lays out features and pickups up to [x]. This is the only place the course draws random numbers, and it
  /// works strictly from left to right, which is what makes the course the same for every driver.
  void _planTo(double x) {
    while (_plannedTo < x && !hillsOnly) {
      final double difficulty = difficultyAt(_plannedTo);
      final double open = _snap(1500 + _rng.nextDouble() * 800 - 500 * difficulty);
      final double featureAt = _plannedTo + open;

      // Coins along the open road: a row on the ground, then an arc in the air behind a crest that only a rover
      // with some speed will reach, and so on.
      double coinAt = _plannedTo + 180 + _rng.nextDouble() * 160;
      while (coinAt < featureAt - _blend - 260) {
        if ((_coinGroups++).isEven) {
          final int count = 3 + _rng.nextInt(2);
          for (int i = 0; i < count; i++) {
            _plan(RoverPickupKind.coin, coinAt + i * 38, 34);
          }
        } else {
          final double crest = _crestNear(coinAt);
          for (int i = 0; i < 3; i++) {
            _plan(RoverPickupKind.coin, crest + 46 + i * 44, i == 1 ? 98 : 84);
          }
        }
        coinAt += 1300 + _rng.nextDouble() * 900;
      }

      final RoverFeature feature = _planFeature(featureAt, difficulty);
      features.add(feature);
      _plannedTo = feature.end;

      // Battery cells come at a distance that grows with every cell: sooner or later the battery loses.
      while (_nextCell < _plannedTo) {
        double at = _nextCell;
        if (at > feature.start - 60) at = feature.end + 190;
        _plan(RoverPickupKind.cell, at, 40);
        _cellCount++;
        _nextCell = at + (105 + 15 * _cellCount) * kUnitsPerMetre;
      }
    }
  }

  RoverFeature _planFeature(double at, double difficulty) {
    // Every kind once, in a new order each round. The first round goes from the gentlest to the hardest.
    if (_bag.isEmpty) {
      _bag.addAll(RoverFeatureKind.values.reversed);
      if (_featureCount > 0) {
        _bag.shuffle(_rng);
        if (_bag.last == _lastKind) _bag.insert(0, _bag.removeLast());
      }
    }
    final RoverFeatureKind kind = _lastKind = _bag.removeLast();
    _featureCount++;

    final RoverFeature feature;
    switch (kind) {
      case RoverFeatureKind.crates:
        feature = RoverFeature(kind: kind, start: at, end: at + 264, level: _level(at, at + 264));
        for (int i = 0; i < 3; i++) {
          _plan(RoverPickupKind.coin, at + 300 + i * 38, 34, level: feature.level);
        }
      case RoverFeatureKind.seesaw:
        feature = RoverFeature(kind: kind, start: at, end: at + 360, level: _level(at, at + 360));
        for (int i = -1; i <= 1; i++) {
          _plan(RoverPickupKind.coin, at + 200 + i * 44, 84 - i * i * 14, level: feature.level);
        }
      case RoverFeatureKind.bridge:
        final double span = 252 + 36.0 * _rng.nextInt(3);
        feature = RoverFeature(
          kind: kind,
          start: at,
          end: at + 72 + span + 72,
          level: _level(at, at + 144 + span),
          holeStart: at + 72,
          holeEnd: at + 72 + span,
        );
        for (double x = feature.holeStart + 54; x < feature.holeEnd - 30; x += 72) {
          _plan(RoverPickupKind.coin, x, 38, level: feature.level);
        }
      case RoverFeatureKind.gap:
        final double width = 120 + step * (5 * difficulty).round() + step * _rng.nextInt(2);
        feature = RoverFeature(
          kind: kind,
          start: at,
          end: at + 216 + width + 252,
          level: _level(at, at + 468 + width),
          holeStart: at + 216,
          holeEnd: at + 216 + width,
          drop: 30,
        );
        // An arc of coins along the jump.
        for (int i = 0; i < 3; i++) {
          final double t = (i + 0.5) / 3;
          _plan(RoverPickupKind.coin, feature.holeStart - 10 + t * (width + 40), 70 - 60 * t * t, level: feature.level);
        }
    }
    return feature;
  }

  /// Plans a pickup at [x], [above] the ground (or above [level], on a feature).
  void _plan(RoverPickupKind kind, double x, double above, {double? level}) {
    _planned.add(_PickupPlan(kind, x, above, level));
  }

  /// The highest point of the hills within 220 units of [x].
  double _crestNear(double x) {
    double best = x;
    for (double at = x - 220; at <= x + 220; at += step) {
      if (_hills(at) < _hills(best)) best = at;
    }
    return best;
  }

  double _snap(double x) => (x / step).roundToDouble() * step;

  // ---------------------------------------------------------------- build

  /// Takes one more sample of the surface.
  void _advance() {
    final double x = _cursor;
    final Vector point = Vector(x, surfaceY(x));

    for (final RoverFeature feature in features) {
      if (!feature.hasHole || feature.holeStart != x) continue;
      // The edge of a hole: finish the slab with a cliff and carry on from the far side.
      _sample(point);
      _closeSlab();
      _chain
        ..clear()
        ..add(Vector(feature.holeEnd, surfaceY(feature.holeEnd + 0.001)));
      _startReach = null;
      _solidTo = feature.holeEnd;
      _cursor = feature.holeEnd + step;
      return;
    }

    _sample(point);
    _cursor = x + step;
  }

  /// Adds [point] to the surface of the slab being built, tidying the corner before it.
  void _sample(Vector point) {
    while (_chain.length >= 2) {
      final Vector a = _chain[_chain.length - 2], b = _chain.last;
      final double bend = _bend(a, b, point);
      if (bend >= _crestStep) break; // The corner of a crest: keep it, the slab stays convex.
      if (bend > -_dipKink && _follows(a, point)) {
        // Nearly straight: drop the corner and let one longer edge stand in for the two.
        _chain.removeLast();
        continue;
      }
      if (bend < 0) {
        // A dip: the slab ends here and the next one starts from the same point. Each reaches into the other far
        // enough to bury its corner, which for a shallow dip is further.
        final double bury = _burial / math.sin(-bend);
        _closeSlab(endReach: bury.clamp(_minReach, 0.8 * step));
        _startReach = bury.clamp(_minReach, 0.8 * (b - a).magnitude());
        _chain
          ..clear()
          ..add(b);
      }
      break;
    }
    _chain.add(point);
  }

  /// How far the path a-b-c turns at b, in radians: positive over a crest, negative in a dip.
  static double _bend(Vector a, Vector b, Vector c) {
    final double abx = b.x - a.x, aby = b.y - a.y, bcx = c.x - b.x, bcy = c.y - b.y;
    return math.atan2(abx * bcy - aby * bcx, abx * bcx + aby * bcy);
  }

  /// Whether a straight edge from [a] to [b] stays within [_tolerance] of the surface it stands in for.
  bool _follows(Vector a, Vector b) {
    for (double t = 0.25; t < 1; t += 0.25) {
      final double x = a.x + (b.x - a.x) * t;
      if ((surfaceY(x) - (a.y + (b.y - a.y) * t)).abs() > _tolerance) return false;
    }
    return true;
  }

  /// Turns the collected surface points into a static body. [endReach] is how far the slab reaches into the next
  /// one; null if it ends at a cliff.
  void _closeSlab({double? endReach}) {
    final List<Vector> shape = List<Vector>.of(_chain);
    // Shingle the slab into its neighbours (see the class comment). A cliff edge stays where it is.
    final double? startReach = _startReach;
    if (startReach != null) shape[0] = _pushed(_chain[1], _chain[0], startReach);
    if (endReach != null) shape[shape.length - 1] = _pushed(_chain[_chain.length - 2], _chain.last, endReach);

    double floor = shape.first.y;
    for (final Vector point in shape) {
      floor = math.max(floor, point.y);
    }
    floor += _groundDepth;
    final double left = shape.first.x, right = shape.last.x;

    final Path fill = Path()..moveTo(left, shape.first.y);
    for (int i = 1; i < shape.length; i++) {
      fill.lineTo(shape[i].x, shape[i].y);
    }
    fill
      ..lineTo(right, floor + 6000)
      ..lineTo(left, floor + 6000)
      ..close();
    final Path edge = Path()..moveTo(_chain.first.x, _chain.first.y);
    for (int i = 1; i < _chain.length; i++) {
      edge.lineTo(_chain[i].x, _chain[i].y);
    }

    shape
      ..add(Vector(right, floor))
      ..add(Vector(left, floor));
    // fromVertices puts the centre of mass at the point it is given, so giving it the outline's own centre leaves
    // every corner exactly where it was computed.
    final Vector centre = Vertices.centre(shape);
    final Body body = Bodies.fromVertices(
      centre.x,
      centre.y,
      shape,
      BodyOptions(isStatic: true, label: 'ground', render: BodyRenderOptions(visible: false)),
    );
    world.add(body);
    ground.add(RoverGround(body, fill, edge, _chain.first.x, _chain.last.x));
    _solidTo = _chain.last.x;
  }

  /// The point [reach] beyond [to], on the line from [from] to [to].
  static Vector _pushed(Vector from, Vector to, double reach) => to + (to - from).normalise() * reach;

  /// Builds what was planned on the ground that now exists. Loose bodies must not be created over ground that
  /// is still to come, or they would fall through the world.
  void _populate() {
    for (final RoverFeature feature in features) {
      if (feature._built || feature.end > _solidTo) continue;
      feature._built = true;
      final RoverProp? prop = switch (feature.kind) {
        RoverFeatureKind.crates => RoverProp.crates(feature.start + 150, feature.level, rows: sparse ? 2 : 3),
        RoverFeatureKind.seesaw => RoverProp.seesaw(feature.start + 190, feature.level),
        RoverFeatureKind.bridge => RoverProp.bridge(feature.holeStart, feature.holeEnd, feature.level),
        RoverFeatureKind.gap => null,
      };
      if (prop == null) continue;
      _props.add((prop, feature.end));
      world
        ..add(prop.bodies)
        ..add(prop.constraints);
    }

    _planned.removeWhere((plan) {
      if (plan.x > _solidTo - 60) return false;
      final RoverPickup pickup = RoverPickup(plan.kind, plan.x, (plan.level ?? surfaceY(plan.x)) - plan.above);
      pickups.add(pickup);
      world.add(pickup.body);
      return true;
    });
  }
}

/// One wave of the hills. Its height grows with the difficulty, from [from] to [to].
class _Wave {
  _Wave(math.Random rng, {required double length, required this.from, required this.to, this.peaked = false})
    : _frequency = 2 * math.pi / (length * (0.9 + rng.nextDouble() * 0.2)),
      _phase = rng.nextDouble() * 2 * math.pi;

  final double from, to;

  /// A peaked wave has sharp crests and broad, flat valleys: the crests are what throws the rover into the air.
  final bool peaked;
  final double _frequency;
  final double _phase;

  double at(double x, double difficulty) {
    final double angle = x * _frequency + _phase;
    final double shape = peaked ? math.cos(angle) + 0.25 * math.cos(2 * angle) : math.sin(angle);
    return (from + (to - from) * difficulty) * shape;
  }
}
