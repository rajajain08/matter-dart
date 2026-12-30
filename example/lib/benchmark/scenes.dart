/// The benchmark scenes, described as plain data.
///
/// Every harness builds its world from these descriptions: `matter_dart` (JIT test runner, release builds, web),
/// Matter.js under Node (through the JSON written by `benchmark/tool/export_scenes.dart`) and the other Dart engines
/// in `benchmark/compare/`. One description, so the engines simulate the same bodies in the same places.
///
/// This file imports nothing but `dart:math` and `dart:convert`, so that any Dart program can use it.
library;

import 'dart:convert';
import 'dart:math' as math;

/// The length of one benchmark frame in milliseconds (60 frames per second).
const double frameDelta = 1000 / 60;

/// Park-Miller "minimal standard" random numbers.
///
/// The state never leaves the range of integers a JavaScript number holds exactly (`state * 48271 < 2^47`), so the
/// sequence is the same in the Dart VM, in dart2js, in dart2wasm and in a line-by-line port to JavaScript.
class Lcg {
  /// Creates a generator. A [seed] that is a multiple of the modulus is replaced by 1.
  Lcg(int seed) : _state = seed % _modulus == 0 ? 1 : seed % _modulus;

  static const int _modulus = 2147483647;

  int _state;

  /// The next number, greater than 0 and less than 1.
  double nextDouble() {
    _state = _state * 48271 % _modulus;
    return _state / _modulus;
  }

  /// The next integer from 0 up to but not including [max].
  int nextInt(int max) => (nextDouble() * max).floor();
}

/// The shape of a [BodySpec].
enum BodyKind {
  /// A circle of [BodySpec.radius].
  circle,

  /// An axis-aligned rectangle of [BodySpec.width] by [BodySpec.height].
  box,

  /// A regular polygon with [BodySpec.sides] corners on a circle of [BodySpec.radius]; the first corner is at
  /// half a step past the positive x axis, as `Matter.Bodies.polygon` places it.
  polygon,

  /// One rigid body made of the rectangles in [BodySpec.parts].
  compound,
}

/// A rectangle of a compound body: its centre is ([dx], [dy]) away from [BodySpec.x], [BodySpec.y].
class PartSpec {
  /// Creates a part.
  const PartSpec(this.dx, this.dy, this.width, this.height);

  /// Horizontal offset of the part's centre.
  final double dx;

  /// Vertical offset of the part's centre.
  final double dy;

  /// Width of the part.
  final double width;

  /// Height of the part.
  final double height;
}

/// One body of a scene. Lengths are in world units (pixels), y grows downwards.
class BodySpec {
  /// A circle.
  const BodySpec.circle(
    this.x,
    this.y,
    this.radius, {
    this.friction,
    this.restitution,
    this.isStatic = false,
    this.group = 0,
    this.fixedRotation = false,
  }) : kind = BodyKind.circle,
       width = 0,
       height = 0,
       sides = 0,
       parts = const <PartSpec>[];

  /// A rectangle.
  const BodySpec.box(
    this.x,
    this.y,
    this.width,
    this.height, {
    this.friction,
    this.restitution,
    this.isStatic = false,
    this.group = 0,
  }) : kind = BodyKind.box,
       radius = 0,
       sides = 0,
       fixedRotation = false,
       parts = const <PartSpec>[];

  /// A regular polygon.
  const BodySpec.polygon(this.x, this.y, this.sides, this.radius, {this.friction, this.restitution})
    : kind = BodyKind.polygon,
      width = 0,
      height = 0,
      isStatic = false,
      group = 0,
      fixedRotation = false,
      parts = const <PartSpec>[];

  /// A rigid body made of several rectangles.
  const BodySpec.compound(this.x, this.y, this.parts, {this.friction, this.restitution})
    : kind = BodyKind.compound,
      radius = 0,
      width = 0,
      height = 0,
      sides = 0,
      isStatic = false,
      group = 0,
      fixedRotation = false;

  /// The shape.
  final BodyKind kind;

  /// Centre of the shape. For a compound body, the point its parts are placed around (not its centre of mass).
  final double x;

  /// See [x].
  final double y;

  /// Radius of a circle, or of the circle a regular polygon's corners lie on.
  final double radius;

  /// Width of a box.
  final double width;

  /// Height of a box.
  final double height;

  /// Number of corners of a regular polygon.
  final int sides;

  /// The rectangles of a compound body.
  final List<PartSpec> parts;

  /// Friction coefficient, or null for the engine's default.
  final double? friction;

  /// Restitution, or null for the engine's default.
  final double? restitution;

  /// Whether the body never moves.
  final bool isStatic;

  /// Collision group. Bodies that share a negative group never collide with each other; 0 means no group.
  final int group;

  /// Whether the body is kept from rotating (cloth particles).
  final bool fixedRotation;

  /// The numbers that define the body, in a fixed order.
  List<double> get _numbers => <double>[
    kind.index.toDouble(),
    x,
    y,
    radius,
    width,
    height,
    sides.toDouble(),
    friction ?? -1,
    restitution ?? -1,
    isStatic ? 1 : 0,
    group.toDouble(),
    fixedRotation ? 1 : 0,
    for (final PartSpec part in parts) ...<double>[part.dx, part.dy, part.width, part.height],
  ];

  /// The body as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'x': x,
    'y': y,
    if (kind == BodyKind.circle || kind == BodyKind.polygon) 'radius': radius,
    if (kind == BodyKind.box) 'width': width,
    if (kind == BodyKind.box) 'height': height,
    if (kind == BodyKind.polygon) 'sides': sides,
    if (kind == BodyKind.compound)
      'parts': <Object?>[
        for (final PartSpec part in parts) <double>[part.dx, part.dy, part.width, part.height],
      ],
    if (friction != null) 'friction': friction,
    if (restitution != null) 'restitution': restitution,
    if (isStatic) 'isStatic': true,
    if (group != 0) 'group': group,
    if (fixedRotation) 'fixedRotation': true,
  };
}

/// A distance constraint between two bodies, or between a body and a fixed point.
class ConstraintSpec {
  /// Creates a constraint. [bodyA] and [bodyB] are indices into [SceneSpec.bodies]; -1 for [bodyA] pins [bodyB] to
  /// the world point ([ax], [ay]).
  const ConstraintSpec(
    this.bodyA,
    this.bodyB, {
    this.ax = 0,
    this.ay = 0,
    this.bx = 0,
    this.by = 0,
    required this.length,
    required this.stiffness,
  });

  /// Index of the first body, or -1 for a fixed world point.
  final int bodyA;

  /// Index of the second body.
  final int bodyB;

  /// Anchor on the first body, as an offset from its centre; a world position when [bodyA] is -1.
  final double ax;

  /// See [ax].
  final double ay;

  /// Anchor on the second body, as an offset from its centre.
  final double bx;

  /// See [bx].
  final double by;

  /// Rest length. 0 makes a pin joint.
  final double length;

  /// Stiffness from 0 to 1, with the meaning Matter.js gives it.
  final double stiffness;

  List<double> get _numbers => <double>[bodyA.toDouble(), bodyB.toDouble(), ax, ay, bx, by, length, stiffness];

  /// The constraint as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'bodyA': bodyA,
    'bodyB': bodyB,
    'ax': ax,
    'ay': ay,
    'bx': bx,
    'by': by,
    'length': length,
    'stiffness': stiffness,
  };
}

/// A benchmark scene: a closed box of [width] by [height] with [bodies] in it.
///
/// The world is built in the same order everywhere: [bodies] are created first, then the four [walls]; the walls are
/// added to the world before the bodies.
class SceneSpec {
  /// Creates a scene.
  const SceneSpec({
    required this.name,
    required this.description,
    required this.width,
    required this.height,
    required this.bodies,
    this.constraints = const <ConstraintSpec>[],
    this.sleeping = false,
    this.subSteps = 1,
    this.warmup = 240,
    this.steps = 240,
    this.legacy = false,
  });

  /// Short name, used as the key in every table.
  final String name;

  /// What the scene contains, in a few words.
  final String description;

  /// Inner width of the box.
  final double width;

  /// Inner height of the box.
  final double height;

  /// The bodies, in creation order.
  final List<BodySpec> bodies;

  /// The constraints, in creation order.
  final List<ConstraintSpec> constraints;

  /// Whether resting bodies may fall asleep.
  final bool sleeping;

  /// Number of equal solver steps one frame is cut into.
  final int subSteps;

  /// Frames simulated before the stopwatch starts.
  final int warmup;

  /// Frames that are timed.
  final int steps;

  /// Whether this is one of the six scenes of the original benchmark, whose bodies start out overlapping at
  /// positions drawn from `dart:math`'s `Random`.
  final bool legacy;

  /// The four static walls that close the box: floor, ceiling, left, right. The same layout the original benchmark
  /// used, 50 units thick.
  List<BodySpec> get walls => <BodySpec>[
    BodySpec.box(width / 2, height + 25, width + 100, 50, isStatic: true),
    BodySpec.box(width / 2, -25, width + 100, 50, isStatic: true),
    BodySpec.box(-25, height / 2, 50, height, isStatic: true),
    BodySpec.box(width + 25, height / 2, 50, height, isStatic: true),
  ];

  /// Number of bodies that can move.
  int get dynamicCount {
    int count = 0;
    for (final BodySpec body in bodies) {
      if (!body.isStatic) count++;
    }
    return count;
  }

  /// A number that changes when anything in the scene changes. Harnesses print it so that a report can prove two
  /// engines were given the same scene.
  String get checksum {
    double sum = width * 3 + height * 7 + (sleeping ? 11 : 0) + subSteps * 13;
    int index = 0;
    void add(List<double> numbers) {
      for (final double value in numbers) {
        index++;
        sum += value * (1 + index % 17);
      }
    }

    for (final BodySpec body in bodies) {
      add(body._numbers);
    }
    for (final ConstraintSpec constraint in constraints) {
      add(constraint._numbers);
    }
    return sum.toStringAsFixed(3);
  }

  /// The scene as JSON, for harnesses written in other languages.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'description': description,
    'width': width,
    'height': height,
    'sleeping': sleeping,
    'subSteps': subSteps,
    'warmup': warmup,
    'steps': steps,
    'legacy': legacy,
    'checksum': checksum,
    'bodies': <Object?>[for (final BodySpec body in bodies) body.toJson()],
    'walls': <Object?>[for (final BodySpec wall in walls) wall.toJson()],
    'constraints': <Object?>[for (final ConstraintSpec constraint in constraints) constraint.toJson()],
  };
}

// ---------------------------------------------------------------------------------------------------------------
// The six scenes of the original benchmark. Their bodies, materials, order and random draws are unchanged, so that
// numbers measured with earlier versions of the package stay comparable.
// ---------------------------------------------------------------------------------------------------------------

const double _legacyWidth = 1000;
const double _legacyHeight = 700;

List<BodySpec> _legacyCircles(int n, math.Random rng) => List<BodySpec>.generate(n, (int i) {
  final double r = 6 + rng.nextDouble() * 8;
  final double x = 40 + rng.nextDouble() * (_legacyWidth - 80);
  final double y = 40 + rng.nextDouble() * (_legacyHeight - 200);
  return BodySpec.circle(x, y, r, restitution: 0.4, friction: 0.05);
});

List<BodySpec> _legacyPolygons(int n, math.Random rng) => List<BodySpec>.generate(n, (int i) {
  final double x = 40 + rng.nextDouble() * (_legacyWidth - 80);
  final double y = 40 + rng.nextDouble() * (_legacyHeight - 200);
  final double s = 14 + rng.nextDouble() * 18;
  return i.isEven
      ? BodySpec.box(x, y, s, s, friction: 0.3)
      : BodySpec.polygon(x, y, 3 + rng.nextInt(5), s / 2, friction: 0.3);
});

List<BodySpec> _legacyPyramid(int rows) {
  const double size = 30;
  final List<BodySpec> out = <BodySpec>[];
  for (int row = 0; row < rows; row++) {
    final int count = rows - row;
    final double startX = _legacyWidth / 2 - (count - 1) * size / 2;
    for (int i = 0; i < count; i++) {
      out.add(BodySpec.box(startX + i * size, _legacyHeight - size / 2 - row * size, size, size, friction: 0.6));
    }
  }
  return out;
}

SceneSpec _legacy(String name, String description, List<BodySpec> bodies, {bool sleeping = false}) => SceneSpec(
  name: name,
  description: description,
  width: _legacyWidth,
  height: _legacyHeight,
  bodies: bodies,
  sleeping: sleeping,
  warmup: 60,
  steps: 300,
  legacy: true,
);

/// The six scenes of the original `benchmark/engine_benchmark.dart`, in their original order.
List<SceneSpec> legacyScenes() => <SceneSpec>[
  _legacy('circles-300', '300 circles dropped into a box', _legacyCircles(300, math.Random(1))),
  _legacy('circles-800', '800 circles dropped into a box', _legacyCircles(800, math.Random(2))),
  _legacy('polygons-300', '300 squares and 3 to 7 sided polygons', _legacyPolygons(300, math.Random(3))),
  _legacy('mixed-600', '300 circles and 300 polygons', <BodySpec>[
    ..._legacyCircles(300, math.Random(4)),
    ..._legacyPolygons(300, math.Random(5)),
  ]),
  _legacy('pyramid-15', 'A pyramid of 120 boxes, 15 rows', _legacyPyramid(15)),
  _legacy('circles-800-sleeping', '800 circles, sleeping enabled', _legacyCircles(800, math.Random(6)), sleeping: true),
];

// ---------------------------------------------------------------------------------------------------------------
// Scale and breadth scenes. Positions come from [Lcg]; nothing overlaps at the start.
// ---------------------------------------------------------------------------------------------------------------

/// What a [rain] scene is made of.
enum RainKind {
  /// Circles with a radius of 6 to 14.
  circles,

  /// Squares and regular polygons with 3 to 7 sides, 14 to 32 across.
  polygons,

  /// Circles and polygons alternating.
  mixed,
}

/// [n] bodies on a jittered grid that fills a box from top to bottom, about 37 % full, and collapses into a pile.
///
/// The box grows with [n] (its sides keep a ratio of about 10 to 7), so the pile has the same proportions at every
/// size. Circles get restitution 0.4 and friction 0.05, polygons friction 0.3: the materials of the original scenes.
SceneSpec rain(RainKind kind, int n, {int seed = 1, bool sleeping = false, int subSteps = 1, String? name}) {
  final Lcg rng = Lcg(seed);
  final double cell = kind == RainKind.circles ? 30 : 34;
  const double margin = 20;
  final int columns = math.max(1, math.sqrt(n * 10 / 7).floor());
  final int rows = (n / columns).ceil();
  final List<BodySpec> bodies = <BodySpec>[];

  for (int i = 0; i < n; i++) {
    final double cx = margin + (i % columns + 0.5) * cell;
    final double cy = margin + (i ~/ columns + 0.5) * cell;
    final bool circle = kind == RainKind.circles || (kind == RainKind.mixed && i.isEven);
    if (circle) {
      final double r = 6 + rng.nextDouble() * 8;
      final double x = cx + (rng.nextDouble() - 0.5) * (cell - 2 * r);
      final double y = cy + (rng.nextDouble() - 0.5) * (cell - 2 * r);
      bodies.add(BodySpec.circle(x, y, r, restitution: 0.4, friction: 0.05));
    } else {
      final double s = 14 + rng.nextDouble() * 18;
      final double x = cx + (rng.nextDouble() - 0.5) * (cell - s);
      final double y = cy + (rng.nextDouble() - 0.5) * (cell - s);
      final int shape = rng.nextInt(10);
      bodies.add(
        shape < 5
            ? BodySpec.box(x, y, s, s, friction: 0.3)
            : BodySpec.polygon(x, y, 3 + shape - 5, s / 2, friction: 0.3),
      );
    }
  }

  final String label = switch (kind) {
    RainKind.circles => '$n circles',
    RainKind.polygons => '$n squares and 3 to 7 sided polygons',
    RainKind.mixed => '${(n + 1) ~/ 2} circles and ${n ~/ 2} polygons',
  };
  return SceneSpec(
    name: name ?? '${kind.name}-$n',
    description:
        '$label${sleeping ? ', sleeping enabled' : ''}'
        '${subSteps > 1 ? ', $subSteps solver steps per frame' : ''}',
    width: columns * cell + 2 * margin,
    height: rows * cell + 2 * margin,
    bodies: bodies,
    sleeping: sleeping,
    subSteps: subSteps,
  );
}

/// A cloth of [columns] by [rows] particles joined to their neighbours, pinned along its top row and released at a
/// slant so that it swings. Particles do not collide with each other: the scene measures the constraint solver.
SceneSpec cloth(int columns, int rows) {
  const double spacing = 12;
  const double radius = 4;
  const double stiffness = 0.2;
  final double width = (columns - 1) * spacing + rows * spacing * 0.5 + 240;
  // Tall enough that the cloth, which stretches to about twice its length when released, never reaches the floor.
  final double height = rows * spacing * 2.2 + 100;
  const double left = 120;
  const double top = 40;
  final List<BodySpec> bodies = <BodySpec>[];
  final List<ConstraintSpec> constraints = <ConstraintSpec>[];

  for (int row = 0; row < rows; row++) {
    for (int column = 0; column < columns; column++) {
      bodies.add(
        BodySpec.circle(
          left + column * spacing + row * spacing * 0.5,
          top + row * spacing * 0.75,
          radius,
          friction: 0.00001,
          isStatic: row == 0,
          group: -1,
          fixedRotation: true,
        ),
      );
    }
  }
  // Each link keeps the distance its two particles start at.
  final double slanted = spacing * math.sqrt(0.5 * 0.5 + 0.75 * 0.75);
  for (int row = 0; row < rows; row++) {
    for (int column = 0; column < columns; column++) {
      final int index = row * columns + column;
      if (column > 0) constraints.add(ConstraintSpec(index - 1, index, length: spacing, stiffness: stiffness));
      if (row > 0) constraints.add(ConstraintSpec(index - columns, index, length: slanted, stiffness: stiffness));
    }
  }

  return SceneSpec(
    name: 'cloth-${columns}x$rows',
    description: 'A cloth of ${columns * rows} particles and ${constraints.length} constraints',
    width: width,
    height: height,
    bodies: bodies,
    constraints: constraints,
  );
}

/// [count] chains of [links] plates each, pinned at one end and released horizontally so that they swing down. The
/// plates do not collide with each other.
SceneSpec chains(int count, int links) {
  const double linkLength = 30;
  const double linkThickness = 10;
  const double stiffness = 0.9;
  final double reach = links * linkLength;
  final double width = 2 * reach + count * 12 + 80;
  final double height = reach + 120;
  final List<BodySpec> bodies = <BodySpec>[];
  final List<ConstraintSpec> constraints = <ConstraintSpec>[];

  for (int chain = 0; chain < count; chain++) {
    final double anchorX = reach + 40 + chain * 12;
    const double anchorY = 40;
    for (int link = 0; link < links; link++) {
      final int index = bodies.length;
      bodies.add(
        BodySpec.box(
          anchorX + linkLength / 2 + link * linkLength,
          anchorY,
          linkLength,
          linkThickness,
          friction: 0.1,
          group: -1,
        ),
      );
      constraints.add(
        link == 0
            ? ConstraintSpec(-1, index, ax: anchorX, ay: anchorY, bx: -linkLength / 2, length: 0, stiffness: stiffness)
            : ConstraintSpec(
              index - 1,
              index,
              ax: linkLength / 2,
              bx: -linkLength / 2,
              length: 0,
              stiffness: stiffness,
            ),
      );
    }
  }

  return SceneSpec(
    name: 'chains-${count}x$links',
    description: '$count chains of $links links, ${constraints.length} pin joints',
    width: width,
    height: height,
    bodies: bodies,
    constraints: constraints,
  );
}

/// The four concave outlines of the compound scene, each cut into rectangles that fit a 36 by 36 square.
const List<List<PartSpec>> _compoundShapes = <List<PartSpec>>[
  // L
  <PartSpec>[PartSpec(-12, 0, 12, 36), PartSpec(6, 12, 24, 12)],
  // T
  <PartSpec>[PartSpec(0, -12, 36, 12), PartSpec(0, 6, 12, 24)],
  // Plus
  <PartSpec>[PartSpec(0, 0, 12, 36), PartSpec(-12, 0, 12, 12), PartSpec(12, 0, 12, 12)],
  // U
  <PartSpec>[PartSpec(0, 12, 36, 12), PartSpec(-12, -6, 12, 24), PartSpec(12, -6, 12, 24)],
];

/// [n] concave bodies (L, T, plus and U shapes), each one rigid body made of two or three rectangles.
SceneSpec compounds(int n, {int seed = 7}) {
  final Lcg rng = Lcg(seed);
  const double cell = 46;
  const double margin = 20;
  final int columns = math.max(1, math.sqrt(n * 10 / 7).floor());
  final int rows = (n / columns).ceil();
  final List<BodySpec> bodies = <BodySpec>[];

  for (int i = 0; i < n; i++) {
    final double x = margin + (i % columns + 0.5) * cell + (rng.nextDouble() - 0.5) * 8;
    final double y = margin + (i ~/ columns + 0.5) * cell + (rng.nextDouble() - 0.5) * 8;
    bodies.add(BodySpec.compound(x, y, _compoundShapes[rng.nextInt(_compoundShapes.length)], friction: 0.3));
  }

  return SceneSpec(
    name: 'compound-$n',
    description: '$n concave bodies (L, T, plus, U) made of 2 or 3 parts',
    width: columns * cell + 2 * margin,
    height: rows * cell + 2 * margin,
    bodies: bodies,
  );
}

/// The scenes added for scale and breadth.
List<SceneSpec> scaleScenes() => <SceneSpec>[
  rain(RainKind.circles, 1000, seed: 11),
  rain(RainKind.circles, 2000, seed: 12),
  rain(RainKind.circles, 5000, seed: 13),
  rain(RainKind.polygons, 1000, seed: 14),
  rain(RainKind.polygons, 2000, seed: 15),
  rain(RainKind.mixed, 2000, seed: 16, sleeping: true, name: 'pile-2000-sleeping'),
  rain(RainKind.circles, 1000, seed: 11, subSteps: 4, name: 'circles-1000-substeps4'),
  compounds(300),
  cloth(40, 25),
  chains(25, 20),
];

/// Every scene: the six original ones, then the scale and breadth scenes.
List<SceneSpec> allScenes() => <SceneSpec>[...legacyScenes(), ...scaleScenes()];

/// A short list for smoke tests and slow platforms.
List<SceneSpec> quickScenes() {
  const Set<String> names = <String>{'circles-800', 'polygons-300', 'circles-2000', 'polygons-1000', 'cloth-40x25'};
  return allScenes().where((SceneSpec scene) => names.contains(scene.name)).toList();
}

/// Every scene as one JSON document.
String scenesToJson(List<SceneSpec> scenes) => jsonEncode(<String, Object?>{
  'frameDelta': frameDelta,
  'scenes': <Object?>[for (final SceneSpec scene in scenes) scene.toJson()],
});
