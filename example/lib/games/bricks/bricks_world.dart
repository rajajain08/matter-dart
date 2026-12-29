import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:matter_dart/matter_dart.dart';

/// What a brick is made of: how many hits knock it loose, what that is worth, and its colour.
enum BrickKind {
  soft(hits: 1, points: 10, color: Color(0xFFC084FC)),
  firm(hits: 2, points: 25, color: Color(0xFF38BDF8)),
  tough(hits: 3, points: 45, color: Color(0xFFFBBF24)),

  /// Never comes loose. A level is cleared when only steel is left.
  steel(hits: 0, points: 0, color: Color(0xFF64748B));

  const BrickKind({required this.hits, required this.points, required this.color});

  final int hits;
  final int points;
  final Color color;

  bool get breakable => hits > 0;

  /// The kind a character of a [BrickLevel] row stands for, or null for a gap.
  static BrickKind? of(String symbol) => switch (symbol) {
    '1' => soft,
    '2' => firm,
    '3' => tough,
    '#' => steel,
    _ => null,
  };
}

/// What a capsule does for the player who catches it. [seconds] is how long it lasts; 0 means it acts at once.
enum CapsuleKind {
  wide('W', 'Wide paddle', Color(0xFF4ADE80), seconds: 12),
  multi('M', 'Multi-ball', Color(0xFFF472B6), seconds: 0),
  slow('S', 'Slow ball', Color(0xFF2DD4BF), seconds: 8),
  heavy('H', 'Heavy ball', Color(0xFFFB923C), seconds: 8);

  const CapsuleKind(this.letter, this.label, this.color, {required this.seconds});

  final String letter;
  final String label;
  final Color color;
  final double seconds;
}

/// One wall, as plain data: a row of [rows] per course of bricks, top first, one character per brick.
///
/// `1`, `2` and `3` are bricks that take that many hits, `#` is steel and anything else is a gap. Rows are written
/// for the eleven columns of a phone; on a wider field the wall stays centred, and a [spread] wall also carries its
/// pattern on to the sides.
@immutable
class BrickLevel {
  const BrickLevel(this.name, this.rows, {this.spread = false, this.capsules = 3});

  final String name;
  final List<String> rows;

  /// Whether the pattern repeats sideways on a field with more columns (a wall), or stays as it is (a shape).
  final bool spread;

  /// How many bricks hide a capsule.
  final int capsules;

  /// The brick at [row] and [column] of a field that is [columns] wide, or null for a gap.
  BrickKind? kindAt(int row, int column, int columns) {
    final String line = rows[row];
    int at = column - (columns - line.length) ~/ 2;
    if (at < 0 || at >= line.length) {
      if (!spread) return null;
      // Mirror about the edge column: stripes and alternating patterns carry on unbroken.
      at = at < 0 ? -at : 2 * (line.length - 1) - at;
      if (at < 0 || at >= line.length) return null;
    }
    return BrickKind.of(line[at]);
  }

  /// How many hits it takes to clear the wall on a field that is [columns] wide: a measure of its difficulty.
  int hitsToClear(int columns) {
    int hits = 0;
    for (int row = 0; row < rows.length; row++) {
      for (int column = 0; column < columns; column++) {
        hits += kindAt(row, column, columns)?.hits ?? 0;
      }
    }
    return hits;
  }
}

/// The five walls of the game, easiest first.
const List<BrickLevel> brickLevels = <BrickLevel>[
  BrickLevel('Courses', <String>['12121212121', '11111111111', '11111111111'], spread: true),
  BrickLevel('Pyramid', <String>[
    '.....1.....',
    '....111....',
    '...11211...',
    '..1122211..',
    '.112232211.',
    '11223332211',
  ]),
  BrickLevel(
    'Checkerboard',
    <String>['3.3.3.3.3.3', '.2.2.2.2.2.', '1.1.1.1.1.1', '.3.3.3.3.3.', '2.2.2.2.2.2', '.1.1.1.1.1.'],
    spread: true,
    capsules: 4,
  ),
  BrickLevel('Core', <String>[
    '...11111...',
    '..1222221..',
    '.1223#3221.',
    '.122###221.',
    '.1223#3221.',
    '..1222221..',
    '...11111...',
  ], capsules: 4),
  BrickLevel(
    'Overhang',
    <String>['32323232323', '22222222222', '11111111111', '2.2.2.2.2.2', '1.1.1.1.1.1', '1.1.1.1.1.1', '#.1.#.1.#.1'],
    spread: true,
    capsules: 5,
  ),
];

/// The small wall of the miniature on the home page.
const BrickLevel previewLevel = BrickLevel('Preview', <String>['222222222', '111111111', '111111111'], capsules: 2);

/// The collision categories of the game: every body belongs to one layer and lists, in its mask, the layers it
/// meets. This is what lets the ball fly straight through falling rubble.
abstract final class Layer {
  static const int wall = 0x0001;
  static const int brick = 0x0002;
  static const int paddle = 0x0004;
  static const int ball = 0x0008;
  static const int rubble = 0x0010;
  static const int capsule = 0x0020;
}

/// The geometry of the playfield, and the factory of its bodies.
///
/// The field is laid out for the stage it is shown on ([BricksField.forStage]): eleven columns in a tall stage,
/// more of the same bricks in a wide one, so that the wall fills a phone and a desktop window alike.
@immutable
class BricksField {
  const BricksField._({
    required this.width,
    required this.height,
    required this.columns,
    required this.brickTop,
    required this.paddleY,
    required this.paddleWidth,
    required this.ballSpeed,
  });

  /// The field for a stage that is [aspect] times as wide as it is tall.
  ///
  /// A tall stage gets a field 360 units wide and as tall as the stage. The field is never less than 400 tall: a
  /// stage wider than that grows it sideways instead, with more columns (an odd number, which keeps a centred wall
  /// centred).
  factory BricksField.forStage(double aspect) {
    final double height = (360 / aspect).clamp(400.0, 760.0);
    final double width = height > 400 ? 360 : (height * aspect).clamp(360.0, 640.0);
    final int fit = ((width - 2 * wall) / 32).floor();
    final int columns = math.max(11, fit.isOdd ? fit : fit - 1);
    // From 0 on a wide screen to 1 on a phone. A tall field has room for a lower wall and a faster ball; a short
    // one leaves the ball less far to fall, so it is slower there.
    final double tall = ((height - 400) / 200).clamp(0.0, 1.0);
    return BricksField._(
      width: width,
      height: height,
      columns: columns,
      brickTop: 38 + 60 * tall,
      paddleY: height - 34 - 12 * tall,
      paddleWidth: 78 + 3.0 * (columns - 11),
      ballSpeed: 5.2 + 1.8 * tall,
    );
  }

  /// The small field of the miniature on the home page.
  static const BricksField preview = BricksField._(
    width: 300,
    height: 230,
    columns: 9,
    brickTop: 22,
    paddleY: 204,
    paddleWidth: 64,
    ballSpeed: 3.2,
  );

  /// How much of each wall is inside the field. The walls themselves are much thicker ([wallDepth]) and reach out
  /// of view: with no continuous collision detection, a thick wall is what a fast body cannot get through.
  static const double wall = 6;
  static const double wallDepth = 80;

  static const double brickHeight = 14;
  static const double rowPitch = 16;
  static const double brickGap = 2;
  static const double ballRadius = 6;
  static const double paddleHeight = 12;
  static const double capsuleWidth = 24;
  static const double capsuleHeight = 11;

  /// How fast a capsule sinks, in units per step. Nothing pulls on it: it keeps the velocity it is created with.
  static const double capsuleSpeed = 1.4;

  /// The gravity of rubble, in units per millisecond squared, and its air drag. Both are chosen for the game, not
  /// for realism: less than half the engine's default gravity and nearly three times its drag make rubble sink at
  /// about 4.5 units a step, slower than the ball. The ball is back at the paddle first, and the rubble it knocked
  /// loose arrives in the gap before its next return: time to step aside, and to step back.
  static const double rubbleGravity = 0.00045;
  static const double rubbleDrag = 0.028;

  /// The furthest the paddle moves in one step. It keeps a paddle that is dragged across the field from jumping
  /// over the rubble in its way.
  static const double paddleMaxStep = 24;

  final double width;
  final double height;

  /// Bricks per row.
  final int columns;

  /// Top edge of the first row of bricks.
  final double brickTop;

  /// Centre line of the paddle.
  final double paddleY;

  /// Width of the paddle before capsules and rubble change it.
  final double paddleWidth;

  /// Speed of the ball on the first level, in units per step.
  final double ballSpeed;

  /// Inner faces of the side walls.
  double get left => wall;
  double get right => width - wall;
  double get centre => width / 2;

  double get _pitch => (right - left) / columns;
  double get brickWidth => _pitch - brickGap;
  double get paddleTop => paddleY - paddleHeight / 2;

  /// How far the paddle travels per step while a key is held.
  double get keyStep => (right - left) / 48;

  /// Centre of the brick at [row] and [column].
  Vector brickCentre(int row, int column) {
    return Vector(left + _pitch * (column + 0.5), brickTop + rowPitch * row + brickHeight / 2);
  }

  /// The top and the two sides. The bottom is open: that is where balls are lost and rubble leaves.
  List<Body> walls() {
    BodyOptions options() {
      return BodyOptions(isStatic: true, label: 'wall', collisionFilter: CollisionFilter(category: Layer.wall));
    }

    // The sides reach below the field, so that rubble cannot slip out sideways under the paddle.
    const double below = 160;
    final double sideHeight = height + wallDepth + below;
    final double sideY = (below - wallDepth + height) / 2;
    return <Body>[
      Bodies.rectangle(centre, wall - wallDepth / 2, width + 2 * wallDepth, wallDepth, options()),
      Bodies.rectangle(left - wallDepth / 2, sideY, wallDepth, sideHeight, options()),
      Bodies.rectangle(right + wallDepth / 2, sideY, wallDepth, sideHeight, options()),
    ];
  }

  /// The paddle: a static body, which the game moves by hand every step.
  Body paddle() {
    return Bodies.rectangle(
      centre,
      paddleY,
      paddleWidth,
      paddleHeight,
      BodyOptions(
        isStatic: true,
        label: 'paddle',
        collisionFilter: CollisionFilter(category: Layer.paddle, mask: Layer.ball | Layer.rubble | Layer.capsule),
      ),
    );
  }

  /// A brick of the wall. It starts static; the bounce, friction and drag given here are remembered and come into
  /// force when the game calls `setStatic(false)` on it.
  Brick brick(BrickKind kind, int row, int column) {
    final Vector at = brickCentre(row, column);
    return Brick(
      kind,
      Bodies.rectangle(
        at.x,
        at.y,
        brickWidth,
        brickHeight,
        BodyOptions(
          isStatic: true,
          label: 'brick',
          restitution: 0.25,
          friction: 0.4,
          frictionAir: rubbleDrag,
          collisionFilter: CollisionFilter(category: Layer.brick, mask: Layer.ball),
        ),
      ),
    );
  }

  /// The filter a brick changes to when it comes loose. The ball no longer meets it, and neither do the bricks
  /// still standing: it drops out of the wall behind them, instead of jamming in the gap it left. The side walls,
  /// the paddle and other rubble do.
  static CollisionFilter rubbleFilter() {
    return CollisionFilter(category: Layer.rubble, mask: Layer.wall | Layer.paddle | Layer.rubble);
  }

  /// A ball at [at] moving with [velocity] (units per step).
  ///
  /// Restitution 1 with no friction of any kind is a perfect bounce: it keeps all of its speed and never picks up
  /// spin (the infinite inertia rules that out altogether). It meets walls, bricks and the paddle, not rubble.
  BrickBall ball(Vector at, Vector velocity) {
    return BrickBall(
      Bodies.circle(
        at.x,
        at.y,
        ballRadius,
        BodyOptions(
          label: 'ball',
          restitution: 1,
          friction: 0,
          frictionStatic: 0,
          frictionAir: 0,
          inertia: double.infinity,
          velocity: velocity,
          collisionFilter: CollisionFilter(category: Layer.ball, mask: Layer.wall | Layer.brick | Layer.paddle),
        ),
      ),
    );
  }

  /// A capsule sinking from [at]: a sensor, so the paddle catches it (a collision event) without being pushed, and
  /// nothing else meets it at all.
  Capsule capsule(CapsuleKind kind, Vector at) {
    return Capsule(
      kind,
      Bodies.rectangle(
        at.x,
        at.y,
        capsuleWidth,
        capsuleHeight,
        BodyOptions(
          label: 'capsule',
          isSensor: true,
          frictionAir: 0,
          velocity: Vector(0, capsuleSpeed),
          collisionFilter: CollisionFilter(category: Layer.capsule, mask: Layer.paddle),
        ),
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BricksField && other.width == width && other.height == height && other.columns == columns;
  }

  @override
  int get hashCode => Object.hash(width, height, columns);
}

/// A brick: part of the wall at first, then a piece of rubble. It is the same body throughout, made dynamic when
/// it comes loose.
class Brick {
  Brick(this.kind, this.body) : hitsLeft = kind.hits {
    body.userData = this;
  }

  /// How long a brick lights up after a hit, in seconds.
  static const double flashSeconds = 0.14;

  final BrickKind kind;
  final Body body;

  /// Hits it still takes before it comes loose.
  int hitsLeft;

  /// The capsule it drops when it comes loose, if any.
  CapsuleKind? capsule;

  /// Whether it has left the wall.
  bool isLoose = false;

  /// Whether the paddle has dealt with it: it has landed on the paddle or been batted away. A piece of rubble
  /// does either once, then crumbles.
  bool isSpent = false;

  /// Seconds of flash left.
  double flash = 0;

  /// Seconds it has been lying still as rubble.
  double stillFor = 0;

  /// Seconds until it has crumbled away; infinite while it is whole.
  double crumbleIn = double.infinity;

  /// Hits taken so far: the number of cracks to draw.
  int get damage => kind.hits - hitsLeft;
}

/// A ball in flight.
class BrickBall {
  BrickBall(this.body) {
    body.userData = this;
  }

  final Body body;

  /// The surfaces it touched during the last step: the normal of each, pointing at the ball, and how squarely the
  /// ball came in (the share of its speed that was towards the surface; 0 for a contact that began earlier).
  final List<({Vector normal, double closing})> touching = <({Vector normal, double closing})>[];

  /// Its last few positions, oldest first: the trail.
  final List<Offset> trail = <Offset>[];

  /// Seconds since it last met the paddle or a brick that can break.
  double idle = 0;

  /// Whether it has dropped past the paddle. Such a ball is lost and meets nothing on its way out.
  bool isOut = false;
}

/// A capsule on its way down.
class Capsule {
  Capsule(this.kind, this.body) {
    body.userData = this;
  }

  final CapsuleKind kind;
  final Body body;
}
