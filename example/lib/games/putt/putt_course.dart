import 'package:flutter/foundation.dart';

/// Side of one grid square in world units.
///
/// Every hole is sketched on squared paper, [kColumns] squares wide and [kRows] tall, with the tee at the bottom
/// and the cup at the top. All coordinates in a [HoleSpec] are in squares: `(6, 17)` is the middle of the
/// bottom end.
const double kCell = 30;

/// Width of a hole's sheet of squared paper, in squares.
const int kColumns = 12;

/// Height of a hole's sheet of squared paper, in squares.
const int kRows = 20;

/// A hole is abandoned ("picked up") at this many strokes and scored as such.
const int kStrokeLimit = 8;

/// What a patch of the green does to a ball that rolls over it.
enum ZoneKind {
  /// Slows the ball down hard.
  sand,

  /// Costs a stroke and sends the ball back to where it was struck from.
  water,

  /// Pushes the ball steadily in one direction.
  slope,
}

/// A rounded rectangular patch of the green with a rule of its own, centred on ([x], [y]).
@immutable
class ZoneSpec {
  const ZoneSpec.sand(this.x, this.y, this.width, this.height) : kind = ZoneKind.sand, pushX = 0, pushY = 0;

  const ZoneSpec.water(this.x, this.y, this.width, this.height) : kind = ZoneKind.water, pushX = 0, pushY = 0;

  /// A slope that pushes the ball towards ([pushX], [pushY]); a length of 1 is a firm slope.
  const ZoneSpec.slope(this.x, this.y, this.width, this.height, {required this.pushX, required this.pushY})
    : kind = ZoneKind.slope;

  final ZoneKind kind;
  final double x, y, width, height;
  final double pushX, pushY;
}

/// A wall inside the green: a rectangle centred on ([x], [y]).
@immutable
class WallSpec {
  const WallSpec(this.x, this.y, this.width, this.height);

  final double x, y, width, height;
}

/// A round bumper that kicks the ball away.
@immutable
class BumperSpec {
  const BumperSpec(this.x, this.y, {this.radius = 0.75});

  final double x, y, radius;
}

/// A door [width] wide that slides sideways, [travel] to either side of ([x], [y]) and back once per
/// [HoleSpec.cycle].
@immutable
class GateSpec {
  const GateSpec(this.x, this.y, {required this.width, required this.travel});

  final double x, y, width, travel;
}

/// A blade reaching [radius] to either side of ([x], [y]) that turns about it, [turns] times per [HoleSpec.cycle]
/// (negative for anticlockwise).
@immutable
class WindmillSpec {
  const WindmillSpec(this.x, this.y, {required this.radius, this.turns = 1});

  final double x, y, radius;
  final int turns;
}

/// One hole of the course as plain data: the outline of the green, where the ball starts and has to go, and what
/// is in the way. `PuttHole` turns it into bodies.
@immutable
class HoleSpec {
  const HoleSpec({
    required this.name,
    required this.par,
    required this.tee,
    required this.cup,
    required this.outline,
    this.walls = const <WallSpec>[],
    this.bumpers = const <BumperSpec>[],
    this.zones = const <ZoneSpec>[],
    this.gates = const <GateSpec>[],
    this.windmills = const <WindmillSpec>[],
    this.cycle = 240,
  });

  final String name;

  /// The number of strokes a good player needs.
  final int par;

  /// Where the ball starts.
  final (double, double) tee;

  /// Where it has to go.
  final (double, double) cup;

  /// The corners of the green, in order, on whole or half squares. A rail is built along every edge, so the green
  /// may have any shape, including concave ones and edges at an angle.
  final List<(double, double)> outline;

  final List<WallSpec> walls;
  final List<BumperSpec> bumpers;
  final List<ZoneSpec> zones;
  final List<GateSpec> gates;
  final List<WindmillSpec> windmills;

  /// Steps after which every moving part of the hole is back where it started (240 steps are four seconds).
  final int cycle;
}

/// The nine holes, each introducing one idea.
const List<HoleSpec> kCourse = <HoleSpec>[
  // 1. Nothing in the way: learn the pull and the power.
  HoleSpec(
    name: 'First Putt',
    par: 2,
    tee: (6, 16.5),
    cup: (6, 4.5),
    outline: [(3.5, 19), (8.5, 19), (10, 17.5), (10, 4), (6, 1), (2, 4), (2, 17.5)],
  ),

  // 2. The cup is round the corner: bank the ball off the angled rail.
  HoleSpec(
    name: 'Dogleg',
    par: 2,
    tee: (3.5, 16.5),
    cup: (9.5, 3.5),
    outline: [(1, 19), (6, 19), (6, 6), (11, 6), (11, 1), (6, 1), (1, 6)],
  ),

  // 3. Bumpers kick the ball harder than it came in.
  HoleSpec(
    name: 'Pinball',
    par: 3,
    tee: (6, 17),
    cup: (6, 3),
    outline: [(2.5, 19), (9.5, 19), (11, 17.5), (11, 2.5), (9.5, 1), (2.5, 1), (1, 2.5), (1, 17.5)],
    bumpers: [BumperSpec(6, 12), BumperSpec(3.4, 8.6), BumperSpec(8.6, 8.6), BumperSpec(6, 6)],
  ),

  // 4. Sand across the straight line; a clean strip along the right rail.
  HoleSpec(
    name: 'Bunker',
    par: 3,
    tee: (4.5, 17.5),
    cup: (4.5, 3.2),
    outline: [(3, 19), (9, 19), (11, 16), (11, 4), (8.5, 1), (3.5, 1), (1, 4), (1, 16)],
    zones: [ZoneSpec.sand(4.75, 10, 6.5, 5.5), ZoneSpec.sand(8.7, 3.9, 2.2, 2.2)],
  ),

  // 5. A door slides across the only gap in the wall: time the putt. The straight line from tee to cup runs
  // through the gap at a slant.
  HoleSpec(
    name: 'Sliding Door',
    par: 3,
    tee: (8.5, 17),
    cup: (3.5, 3),
    outline: [(3, 19), (9, 19), (10.5, 17.5), (10.5, 2.5), (9, 1), (3, 1), (1.5, 2.5), (1.5, 17.5)],
    walls: [WallSpec(3.25, 10, 3.5, 1), WallSpec(8.75, 10, 3.5, 1)],
    gates: [GateSpec(6, 10.85, width: 2.2, travel: 2.4)],
    cycle: 200,
  ),

  // 6. A blade sweeps the middle of the green and bats away whatever it catches. The lanes it cannot reach are
  // sand.
  HoleSpec(
    name: 'Windmill',
    par: 3,
    tee: (6, 17.5),
    cup: (6, 3),
    outline: [(3.5, 19), (8.5, 19), (10, 17.5), (10, 2.5), (8.5, 1), (3.5, 1), (2, 2.5), (2, 17.5)],
    zones: [ZoneSpec.sand(2.6, 10, 1.2, 7.5), ZoneSpec.sand(9.4, 10, 1.2, 7.5)],
    windmills: [WindmillSpec(6, 10, radius: 3.15)],
    cycle: 300,
  ),

  // 7. Water costs a stroke. The dry way is the bridge on the right, and then back across.
  HoleSpec(
    name: 'Pond',
    par: 3,
    tee: (3.5, 17),
    cup: (3.5, 3.5),
    outline: [(2.5, 19), (9.5, 19), (11, 17.5), (11, 2.5), (9.5, 1), (2.5, 1), (1, 2.5), (1, 17.5)],
    zones: [ZoneSpec.water(3.75, 10.25, 5.5, 4.5), ZoneSpec.water(10, 10.25, 2, 4.5)],
  ),

  // 8. The middle of the green tilts towards a ditch: aim uphill of the cup.
  HoleSpec(
    name: 'Sidehill',
    par: 3,
    tee: (4, 17.5),
    cup: (4, 3),
    outline: [(3, 19), (9, 19), (10.5, 17.5), (10.5, 2.5), (9, 1), (3, 1), (1.5, 2.5), (1.5, 17.5)],
    zones: [ZoneSpec.slope(5.4, 10, 7.8, 7, pushX: 1, pushY: 0), ZoneSpec.water(9.9, 10, 1.2, 7)],
  ),

  // 9. Up one lane, round the bend off the angled rails, and down the other past everything at once.
  HoleSpec(
    name: 'Grand Tour',
    par: 4,
    tee: (3.25, 17.5),
    cup: (8.2, 17),
    outline: [(1, 19), (11, 19), (11, 4), (8, 1), (4, 1), (1, 4)],
    walls: [WallSpec(6, 12, 1, 14)],
    bumpers: [BumperSpec(6, 2.4, radius: 0.6)],
    zones: [ZoneSpec.sand(2.1, 10.5, 2.2, 4), ZoneSpec.water(10.2, 16.4, 1.6, 3.6)],
    windmills: [WindmillSpec(8.75, 9.5, radius: 1.5)],
  ),
];

/// Par of the whole course.
final int kCoursePar = kCourse.fold<int>(0, (int sum, HoleSpec hole) => sum + hole.par);
