import 'dart:collection';
import 'dart:math' as math;

import 'package:matter_dart/matter_dart.dart';

import 'putt_course.dart';
import 'putt_hole.dart';

/// A putt: which way and how hard.
typedef Putt = ({double angle, double power});

/// Autoplay's player. It owns a second copy of the hole, tries a fan of putts on it and picks the one that ends
/// nearest the cup, then checks that its favourites still do well when they are hit a little wrong.
///
/// Trying a putt means simulating it to the end, so the work is spread over many frames: call [think] with a
/// budget of steps every frame until it returns true (or until time is up: then [settle]).
///
/// ```dart
/// // The putt will be made a second from now: doors and blades will have moved on by then.
/// final caddie = PuttCaddie(kCourse.first, quick: false)..study(hole.ball.position, hole.clock + 60);
/// while (!caddie.think(200)) {}
/// hole.strike(caddie.choice!.angle, caddie.choice!.power); // when hole.clock has got there
/// ```
class PuttCaddie {
  PuttCaddie(HoleSpec spec, {required this.quick}) : _trial = PuttHole(spec) {
    _inTheWay = <Body>[
      ..._trial.solids,
      for (final Body zone in _trial.zones)
        if ((zone.userData! as ZoneSpec).kind == ZoneKind.water) zone,
    ];
    _mapGreen();
  }

  /// Whether to settle for fewer trial putts (the miniature on the home page).
  final bool quick;

  final PuttHole _trial;

  /// What a putt has to go round: everything solid that stays where it is, and the water.
  late final List<Body> _inTheWay;

  // The map of the green: for every square of a fine grid, how many squares a ball has to cross to reach the cup
  // going round the walls and the water, or -1 for a square it cannot be on.
  static const double _square = 15;
  static const int _columns = 24, _rows = 40;
  final List<int> _squaresToCup = List<int>.filled(_columns * _rows, -1);

  /// A trial putt is given up after this many steps (ten seconds).
  static const int _patience = 600;

  /// What a putt into the water is counted as leaving: worse than anything on the green.
  static const double _wet = 5000;

  /// A favourite that leaves more than this on average has found the water when hit slightly wrong.
  static const double _risky = 1000;

  // Trial putts still to make, the putts tried so far, and the one being tried right now.
  final Queue<_Trial> _trials = Queue<_Trial>();
  final List<_Candidate> _candidates = <_Candidate>[];
  _Trial? _trying;
  int _trialSteps = 0;

  Vector? _lie;
  int _time = 0;
  int _closerLooks = 0;
  int _doubleChecks = 0;
  bool _decided = false;

  /// Where the ball lay when [study] was last called, or null after [forget].
  Vector? get lie => _lie;

  /// The putt to make, once [think] has returned true or [settle] has been called.
  Putt? get choice => _decided ? _candidates.first.putt : null;

  /// Starts thinking about a putt from [lie], to be made when the hole's clock reaches [time].
  void study(Vector lie, int time) {
    _lie = lie.clone();
    _time = time;
    _trying = null;
    _decided = false;
    _closerLooks = quick ? 1 : 2;
    _doubleChecks = quick ? 2 : 4;
    _candidates.clear();
    _trials.clear();

    // First the obvious putts: straight at the cup if it is in view, dying at the hole or a little firmer.
    final Vector cup = _trial.cup;
    if (Query.raycast(_inTheWay, lie, cup) == null) {
      final double angle = Vector.angle(lie, cup);
      final double distance = Vector.distance(lie, cup);
      _trials.add(_Trial((angle: angle, power: PuttHole.powerFor(distance + 25))));
      _trials.add(_Trial((angle: angle, power: PuttHole.powerFor(distance + 70))));
    }
    // Then a fan either side of the way round to the cup, at several strengths. The wide ones find the banks.
    final double bearing = _bearing(lie);
    final List<double> fan =
        quick
            ? const <double>[0, -7, 7, -16, 16, -28, 28, -45, 45]
            : const <double>[0, -4, 4, -8, 8, -13, 13, -19, 19, -27, 27, -37, 37, -50, 50, -65, 65];
    final List<double> powers = quick ? const <double>[0.3, 0.55, 0.85] : const <double>[0.3, 0.5, 0.7, 0.9];
    for (final double power in powers) {
      for (final double degrees in fan) {
        _trials.add(_Trial((angle: bearing + degrees * math.pi / 180, power: power)));
      }
    }
  }

  /// Drops whatever was being thought about (the ball has been struck, or has been moved).
  void forget() {
    _lie = null;
    _decided = false;
  }

  /// Stops thinking: the best putt found so far becomes the [choice], if any putt has been tried to the end.
  void settle() {
    if (_candidates.isEmpty) return;
    _rank();
    _decided = true;
  }

  /// Simulates trial putts for at most [budget] steps. Returns true once the [choice] is made.
  bool think(int budget) {
    if (_decided) return true;
    final Vector lie = _lie!;
    while (budget > 0) {
      _Trial? trial = _trying;
      if (trial == null) {
        if (_trials.isEmpty && !_thinkOfMore()) {
          settle();
          return true;
        }
        trial = _trying = _trials.removeFirst();
        _trial.rewind(lie, _time);
        _trial.strike(trial.putt.angle, trial.putt.power);
        _trialSteps = 0;
      }

      bool wet = false;
      bool over = false;
      while (budget > 0 && !over) {
        _trial.engine.update();
        _trial.step();
        budget--;
        _trialSteps++;
        wet = _trial.events.any((HoleEvent event) => event.kind == HoleEventKind.splash);
        _trial.events.clear();
        over = wet || _trial.holed || _trial.atRest || _trialSteps >= _patience;
      }
      if (!over) return false;

      _trying = null;
      final double left = _trial.holed ? 0 : (wet ? _wet : _left(_trial.ball.position));
      final _Candidate? checked = trial.check;
      if (checked == null) {
        _candidates.add(_Candidate(trial.putt, left));
      } else {
        checked.add(left);
      }
    }
    return false;
  }

  /// Puts the best candidate first: those that have been double-checked before the rest, and among equals the
  /// one that leaves least.
  void _rank() {
    _candidates.sort((_Candidate a, _Candidate b) {
      if (a.isChecked != b.isChecked) return a.isChecked ? -1 : 1;
      return a.expected.compareTo(b.expected);
    });
  }

  /// Queues more trial putts when the list has run out. Returns false when there is nothing more worth trying.
  bool _thinkOfMore() {
    if (_candidates.isEmpty) return false;
    _rank();
    if (_closerLooks > 0) {
      // Small variations of the best putt so far, finer on the second look.
      final Putt best = _candidates.first.putt;
      final bool coarse = quick || _closerLooks == 2;
      final double turn = (coarse ? 3 : 1.2) * math.pi / 180;
      final double push = coarse ? 0.08 : 0.035;
      _closerLooks--;
      for (final (double a, double p) in const <(double, double)>[(-1, 0), (1, 0), (0, -1), (0, 1)]) {
        _trials.add(_Trial((angle: best.angle + a * turn, power: (best.power + p * push).clamp(0.08, 1.0))));
      }
      return true;
    }
    // Nobody hits a putt exactly as meant. Try the three favourites again a little off line and off pace, and let
    // what they leave on average decide: a putt that needs perfect pace loses to a safer one. If even the best of
    // them finds the water that way, do the same with the next three.
    final _Candidate best = _candidates.first;
    if (_doubleChecks > 0 && (!best.isChecked || best.expected > _risky)) {
      _doubleChecks--;
      final List<_Candidate> next = _candidates.where((_Candidate c) => !c.isChecked).take(3).toList();
      for (final _Candidate candidate in next) {
        for (final double off in const <double>[-1, 1]) {
          final Putt putt = (
            angle: candidate.putt.angle + off * 0.025,
            power: (candidate.putt.power * (1 + off * 0.11)).clamp(0.0, 1.0),
          );
          _trials.add(_Trial(putt, check: candidate));
        }
      }
      return next.isNotEmpty;
    }
    return false;
  }

  /// How far a ball at [spot] still is from the cup: the straight distance if the cup is in view, otherwise the
  /// way round the walls plus something for being out of sight.
  double _left(Vector spot) {
    if (Query.raycast(_inTheWay, spot, _trial.cup) == null) return Vector.distance(spot, _trial.cup);
    final int square = _mappedSquareAt(spot);
    return square < 0 ? 4000 : _squaresToCup[square] * _square + 60;
  }

  /// The direction to set off in from [spot]: towards the furthest point of the way to the cup that is in view.
  double _bearing(Vector spot) {
    int square = _mappedSquareAt(spot);
    Vector target = _trial.cup;
    if (square < 0) return Vector.angle(spot, target);
    // Walk down the map to the cup, remembering the last square that can be seen from the ball.
    while (_squaresToCup[square] > 0) {
      final int column = square % _columns, row = square ~/ _columns;
      for (final (int dc, int dr) in _neighbours) {
        final int next = _squareAt(column + dc, row + dr);
        if (next >= 0 && _squaresToCup[next] >= 0 && _squaresToCup[next] < _squaresToCup[square]) {
          square = next;
          break;
        }
      }
      final Vector centre = Vector((square % _columns + 0.5) * _square, (square ~/ _columns + 0.5) * _square);
      if (Query.raycast(_inTheWay, spot, centre) == null) target = centre;
    }
    return Vector.angle(spot, target);
  }

  static const List<(int, int)> _neighbours = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

  int _squareAt(int column, int row) {
    return column < 0 || column >= _columns || row < 0 || row >= _rows ? -1 : row * _columns + column;
  }

  /// The mapped square under [spot], or the best one next to it (a ball against a rail is in a square whose
  /// centre is inside the rail). -1 if there is none.
  int _mappedSquareAt(Vector spot) {
    final int column = spot.x ~/ _square, row = spot.y ~/ _square;
    int best = -1;
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        final int square = _squareAt(column + dc, row + dr);
        if (square < 0 || _squaresToCup[square] < 0) continue;
        if (best < 0 || _squaresToCup[square] < _squaresToCup[best]) best = square;
      }
    }
    return best;
  }

  /// Fills in [_squaresToCup] by flooding outwards from the cup, square by square, through every square whose
  /// centre is not inside something in the way. (It cannot leak out of the green: a rail is as thick as a square.)
  void _mapGreen() {
    final Queue<int> frontier = Queue<int>();
    final int start = _squareAt(_trial.cup.x ~/ _square, _trial.cup.y ~/ _square);
    _squaresToCup[start] = 0;
    frontier.add(start);
    while (frontier.isNotEmpty) {
      final int square = frontier.removeFirst();
      final int column = square % _columns, row = square ~/ _columns;
      for (final (int dc, int dr) in _neighbours) {
        final int next = _squareAt(column + dc, row + dr);
        if (next < 0 || _squaresToCup[next] >= 0) continue;
        final Vector centre = Vector((column + dc + 0.5) * _square, (row + dr + 0.5) * _square);
        if (Query.point(_inTheWay, centre).isNotEmpty) continue;
        _squaresToCup[next] = _squaresToCup[square] + 1;
        frontier.add(next);
      }
    }
  }
}

/// A putt the caddie has tried, and how far from the cup it left the ball: once as meant, and perhaps a few more
/// times hit slightly wrong.
class _Candidate {
  _Candidate(this.putt, this._total);

  final Putt putt;
  double _total;
  int _count = 1;

  /// The distance left on average over every time the putt was tried.
  double get expected => _total / _count;

  /// Whether the putt has also been tried hit slightly wrong.
  bool get isChecked => _count > 1;

  void add(double left) {
    _total += left;
    _count++;
  }
}

/// A trial putt waiting to be made. With [check] it is a slightly wrong version of that candidate's putt.
class _Trial {
  _Trial(this.putt, {this.check});

  final Putt putt;
  final _Candidate? check;
}
