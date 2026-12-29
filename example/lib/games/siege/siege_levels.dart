import 'package:matter_dart/matter_dart.dart';

import 'siege_world.dart';

/// One hand-built stronghold: a name, how many stones the player gets for it, and the function that lays it out.
class SiegeLevel {
  const SiegeLevel(this.name, {required this.stones, required this.build});

  /// Shown when the level builds in.
  final String name;

  /// Stones for this level. Unused ones are worth a bonus.
  final int stones;

  /// Lays the stronghold out on a [LevelBuilder].
  final void Function(LevelBuilder b) build;
}

/// Collects the pieces of a stronghold while a level is laid out.
///
/// Heights are measured up from the ground and x from the left edge of the world, so a design reads like a plan:
/// `b.block(wood, 600, 0, 40, 40)` is a wooden block standing on the ground with its left edge at x = 600, and
/// `b.crystal(620, 40)` stands a crystal on top of it. Pieces are listed bottom-up, which is the order they
/// appear in when the level builds in.
class LevelBuilder {
  /// The blocks, planks and ledges, in the order they were placed.
  final List<Body> pieces = <Body>[];

  /// The crystals, in the order they were placed.
  final List<Body> crystals = <Body>[];

  /// A [w] by [h] block with its lower left corner at x = [left], [up] above the ground.
  void block(BlockMaterial material, double left, double up, double w, double h) {
    pieces.add(material.block(left + w / 2, SiegeWorld.groundY - up - h / 2, w, h));
  }

  /// A fixed ledge of bedrock: part of the scenery, it never moves.
  void ledge(double left, double up, double w, double h) => pieces.add(SiegeWorld.ledge(left, up, w, h));

  /// A crystal standing with its base centred on x = [x], [up] above the ground.
  void crystal(double x, double up) => crystals.add(SiegeWorld.crystal(x, up));

  /// A wall of [columns] by [rows] blocks from `Composites.stack`, its lower left corner at x = [left], [up]
  /// above the ground. [material] chooses what each block is made of: `row` counts up from the bottom.
  void wall(
    double left,
    double up,
    int columns,
    int rows,
    double w,
    double h,
    BlockMaterial Function(int column, int row) material,
  ) {
    // Composites.stack wants the top left corner of the grid, and counts its rows from the top.
    final double top = SiegeWorld.groundY - up - rows * h;
    final Composite stack = Composites.stack(left, top, columns, rows, 0, 0, (x, y, column, row, lastBody, index) {
      return material(column, rows - 1 - row).block(x, y, w, h);
    });
    // The bottom row first, like everything else here.
    pieces.addAll(stack.bodies.reversed);
  }

  /// A pyramid from `Composites.pyramid` with [base] blocks in its bottom row (an odd number), its lower left
  /// corner at x = [left], [up] above the ground.
  void pyramid(BlockMaterial material, double left, double up, int base, double w, double h) {
    final int rows = (base + 1) ~/ 2;
    final double top = SiegeWorld.groundY - up - rows * h;
    // One row more than the pyramid has: Composites.pyramid, like Matter.js, leaves its first row empty.
    final Composite pyramid = Composites.pyramid(left, top, base, rows + 1, 0, 0, (x, y, column, row, lastBody, index) {
      return material.block(x, y, w, h);
    });
    pieces.addAll(pyramid.bodies.reversed);
  }
}

const BlockMaterial _wood = BlockMaterial.wood;
const BlockMaterial _granite = BlockMaterial.granite;

/// The strongholds, easiest first.
const List<SiegeLevel> siegeLevels = <SiegeLevel>[
  SiegeLevel('First stack', stones: 3, build: _firstStack),
  SiegeLevel('The bridge', stones: 3, build: _bridge),
  SiegeLevel('Twin towers', stones: 3, build: _twinTowers),
  SiegeLevel('Pyramid', stones: 3, build: _pyramid),
  SiegeLevel('Shelter', stones: 4, build: _shelter),
  SiegeLevel('The wall', stones: 4, build: _theWall),
  SiegeLevel('The spire', stones: 4, build: _spire),
];

/// Two loose columns of wooden blocks, a crystal on each: anything that touches them wins.
void _firstStack(LevelBuilder b) {
  b.wall(430, 0, 1, 3, 40, 40, (column, row) => _wood);
  b.crystal(450, 120);
  b.wall(570, 0, 1, 2, 40, 40, (column, row) => _wood);
  b.crystal(590, 80);
}

/// A plank on two posts. One crystal stands on the bridge, the other hides under it, where only the falling
/// plank (or a very flat shot) reaches.
void _bridge(LevelBuilder b) {
  b.block(_wood, 440, 0, 16, 90);
  b.block(_wood, 544, 0, 16, 90);
  b.block(_wood, 425, 90, 150, 14);
  b.crystal(500, 0);
  b.crystal(500, 104);
}

/// A pyramid of wooden blocks with a crystal on its tip and one on each shoulder. The right shoulder is in the
/// shadow of the tip: lob a stone over it, or push the tip onto it.
void _pyramid(LevelBuilder b) {
  b.pyramid(_wood, 420, 0, 5, 40, 36);
  b.crystal(480, 72);
  b.crystal(520, 108);
  b.crystal(560, 72);
}

/// A crystal under a heavy stone roof. A lob only bounces off the slab: knock a post out and let the roof do the
/// work.
void _shelter(LevelBuilder b) {
  b.block(_granite, 460, 0, 20, 72);
  b.block(_granite, 590, 0, 20, 72);
  b.block(_granite, 448, 72, 174, 18);
  b.crystal(535, 0);
  b.crystal(500, 90);
  b.crystal(570, 90);
}

/// Two towers of blocks joined by a long plank, with a crystal over each tower and one on the ground between
/// them: take a tower away and the plank does the rest.
void _twinTowers(LevelBuilder b) {
  b.wall(420, 0, 1, 4, 40, 36, (column, row) => _wood);
  b.wall(580, 0, 1, 4, 40, 36, (column, row) => _wood);
  b.block(_wood, 410, 144, 220, 14);
  b.crystal(520, 0);
  b.crystal(440, 158);
  b.crystal(600, 158);
}

/// A wall of heavy stone with one wooden block in it: the weak point. One crystal stands on the wall, one hides
/// behind it and one waits on a ledge beyond, for a stone lobbed over the top.
void _theWall(LevelBuilder b) {
  b.wall(440, 0, 1, 5, 44, 36, (column, row) => row == 2 ? _wood : _granite);
  b.crystal(462, 180);
  b.crystal(530, 0);
  b.ledge(600, 0, 70, 90);
  b.crystal(635, 90);
}

/// Four floors of thin posts and planks on a base of stone, behind a low stone wall with a crystal of its own.
/// The spire sways when it is touched and comes down all at once, but its base does not, and neither does the
/// crystal inside it.
void _spire(LevelBuilder b) {
  b.wall(400, 0, 1, 2, 36, 36, (column, row) => _granite);
  b.crystal(418, 72);
  for (int floor = 0; floor < 4; floor++) {
    final double up = floor * 68;
    final BlockMaterial posts = floor == 0 ? _granite : _wood;
    b.block(posts, 492, up, 12, 56);
    b.block(posts, 576, up, 12, 56);
    b.block(_wood, 480, up + 56, 120, 12);
  }
  b.crystal(540, 0);
  b.crystal(540, 136);
  b.crystal(540, 272);
}
