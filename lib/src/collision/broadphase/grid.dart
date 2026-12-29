import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/core/engine.dart';
import 'package:matter_dart/src/geometry/bounds.dart';

/// The collision broadphase: a uniform spatial hash grid.
///
/// Bodies are bucketed by the grid cells their bounds touch; only bodies
/// sharing a cell become candidate pairs for the (more expensive) narrow
/// phase. The engine drives it automatically.
///
/// Pick a bucket size close to the size of your typical body. The default of
/// 48 suits bodies between roughly 10 and 100 units across:
///
/// ```dart
/// final engine = Engine.create(EngineOptions(grid: Grid(bucketWidth: 96, bucketHeight: 96)));
/// ```
class Grid {
  // Limits of the packed bucket key: columns and rows are clamped to
  // +/- _cellLimit so the key stays an exact integer on the web too.
  static const int _cellLimit = 0xFFFFF; // 2^20 - 1
  static const int _cellOffset = 0x100000; // 2^20
  static const int _cellSpan = 0x200000; // 2^21

  // Broadphase pairs by Pair.keyOf.
  final Map<int, GridPair> _pairs = {};

  /// The candidate pairs found by the last [update].
  List<GridPair> pairsList = [];

  /// The bodies in each occupied grid cell, by packed cell key.
  final Map<int, List<Body>> buckets = {};

  /// Width of a grid cell in world units.
  final double bucketWidth;

  /// Height of a grid cell in world units.
  final double bucketHeight;

  /// Creates a grid with the given cell size.
  Grid({this.bucketWidth = 48, this.bucketHeight = 48});

  // Whether the next update has to rebuild every bucket whatever it is told. True for a new grid and after
  // [clear]: the bodies may still carry the region they had in another grid, or in this one before it was
  // emptied, and a body whose region "has not changed" would otherwise never be put into a bucket.
  bool _needsRebuild = true;

  // The value of [CollisionFilter.changes] when the bodies' filters were last compared with what the grid holds.
  int _filterChanges = -1;

  /// Re-buckets the [bodies] that moved to different cells and refreshes
  /// [pairsList]. With [forceUpdate] every body is re-bucketed.
  ///
  /// The first update of a grid, and the first one after [clear], always
  /// re-buckets every body.
  void update(List<Body> bodies, Engine engine, bool forceUpdate) {
    bool gridChanged = false;

    // A forced update rebuilds the grid from scratch.
    if (forceUpdate || _needsRebuild) {
      forceUpdate = true;
      _empty();
      _needsRebuild = false;
      gridChanged = true;
    }

    // Pairs that can never collide (their collision filters say so) are not kept at all, which is most of the
    // pairs of a cloth or a chain. So a body whose filter has changed since it was put in is taken out here, with
    // the pairs it had, and put back in below with the pairs it has now. This comes before anything else is
    // moved: the counts of its old pairs are only right as long as every body is where it was.
    // (Looked for only when some filter somewhere was changed, or everything is put in anew.)
    final int filterChanges = CollisionFilter.changes;
    final int bodiesToCheck = !forceUpdate && filterChanges != _filterChanges ? bodies.length : 0;
    _filterChanges = filterChanges;
    for (int index = 0; index < bodiesToCheck; index++) {
      final Body body = bodies[index];
      final CollisionFilter filter = body.collisionFilter;
      if (filter.group == body.gridGroup && filter.category == body.gridCategory && filter.mask == body.gridMask) {
        continue;
      }
      final Region? old = body.region;
      if (old != null) {
        for (int col = old.startCol; col <= old.endCol; col++) {
          for (int row = old.startRow; row <= old.endRow; row++) {
            final List<Body>? bucket = buckets[_key(col, row)];
            if (bucket != null) _bucketRemoveBody(bucket, body);
          }
        }
        body.region = null;
        gridChanged = true;
      }
    }

    for (int index = 0; index < bodies.length; index++) {
      final Body body = bodies[index];
      // (A sleeping body stays where it is; one that was just taken out is put back.)
      if (body.isSleeping && !forceUpdate && body.region != null) continue;

      final Bounds bounds = body.bounds;
      if (!bounds.isFinite) {
        if (forceUpdate) body.region = null;
        continue;
      }

      final int startCol = _cell(bounds.min.x / bucketWidth);
      final int endCol = _cell(bounds.max.x / bucketWidth);
      final int startRow = _cell(bounds.min.y / bucketHeight);
      final int endRow = _cell(bounds.max.y / bucketHeight);

      final Region? old = forceUpdate ? null : body.region;

      if (old == null) {
        // First time in the grid (or back in after its filter changed): note the filter it goes in with, and add
        // it to every cell of the new region.
        final CollisionFilter filter = body.collisionFilter;
        body
          ..gridGroup = filter.group
          ..gridCategory = filter.category
          ..gridMask = filter.mask;
        for (int col = startCol; col <= endCol; col++) {
          for (int row = startRow; row <= endRow; row++) {
            _bucketAddBody(_bucket(col, row), body);
          }
        }
      } else if (startCol != old.startCol || endCol != old.endCol || startRow != old.startRow || endRow != old.endRow) {
        // Leave the cells that are only in the old region...
        for (int col = old.startCol; col <= old.endCol; col++) {
          final bool colInNew = col >= startCol && col <= endCol;
          for (int row = old.startRow; row <= old.endRow; row++) {
            if (colInNew && row >= startRow && row <= endRow) continue;
            final List<Body>? bucket = buckets[_key(col, row)];
            if (bucket != null) _bucketRemoveBody(bucket, body);
          }
        }
        // ...and join the cells that are only in the new one.
        for (int col = startCol; col <= endCol; col++) {
          final bool colInOld = col >= old.startCol && col <= old.endCol;
          for (int row = startRow; row <= endRow; row++) {
            if (colInOld && row >= old.startRow && row <= old.endRow) continue;
            _bucketAddBody(_bucket(col, row), body);
          }
        }
      } else {
        continue;
      }

      body.region = Region(startCol: startCol, endCol: endCol, startRow: startRow, endRow: endRow);

      // Flag changes so we can update pairs.
      gridChanged = true;
    }

    // Update pairs list only if pairs changed (i.e. a body changed region).
    if (gridChanged) {
      pairsList = _createActivePairsList();
      if (buckets.length > _pruneAbove) _pruneEmptyBuckets();
    }
  }

  // Bodies that travel far leave a trail of emptied cells behind them. Sweep
  // them out once in a while so the grid does not grow without bound.
  int _pruneAbove = 512;

  void _pruneEmptyBuckets() {
    buckets.removeWhere((key, bucket) => bucket.isEmpty);
    _pruneAbove = buckets.length * 2 + 512;
  }

  /// Empties the grid. The next [update] puts every body back in, so it is
  /// safe to call on the grid of a running engine.
  void clear() {
    _empty();
    _needsRebuild = true;
  }

  void _empty() {
    _pairs.clear();
    pairsList = [];
    buckets.clear();
    _pruneAbove = 512;
  }

  static int _cell(double value) {
    final int cell = value.floor();
    if (cell > _cellLimit) return _cellLimit;
    if (cell < -_cellLimit) return -_cellLimit;
    return cell;
  }

  static int _key(int column, int row) => (column + _cellOffset) * _cellSpan + (row + _cellOffset);

  List<Body> _bucket(int column, int row) {
    return buckets[_key(column, row)] ??= <Body>[];
  }

  /// Adds a body to a bucket.
  void _bucketAddBody(List<Body> bucket, Body body) {
    // Add new pairs. Pairs between two static bodies are tracked as well (and
    // skipped by the detector), so the counts stay right when a body is
    // switched between static and dynamic.
    for (int index = 0; index < bucket.length; index++) {
      final Body bodyB = bucket[index];
      if (identical(body, bodyB)) continue;

      // Keep track of the number of buckets the pair exists in.
      final int pairKey = Pair.keyOf(body, bodyB);
      final GridPair? pair = _pairs[pairKey];
      if (pair != null && pair.pairCount > 0) {
        // Already a pair in another cell: the two may collide.
        pair.pairCount++;
        continue;
      }

      // Two that can never collide (the test of Detector.canCollide, on the filter values the grid holds for
      // each body) are not made a pair. (Tested once per pair, not once per shared cell.)
      final int group = body.gridGroup;
      if (group == bodyB.gridGroup && group != 0) {
        if (group < 0) continue;
      } else if ((body.gridMask & bodyB.gridCategory) == 0 || (bodyB.gridMask & body.gridCategory) == 0) {
        continue;
      }
      if (pair != null) {
        // (An entry that had run out and was about to be dropped.)
        pair.pairCount = 1;
      } else {
        _pairs[pairKey] = GridPair(body, bodyB, 1);
      }
    }

    // Add to bodies (after pairs, otherwise pairs with self).
    bucket.add(body);
  }

  /// Removes a body from a bucket.
  void _bucketRemoveBody(List<Body> bucket, Body body) {
    if (!bucket.remove(body)) return;

    // Update pair counts.
    for (int index = 0; index < bucket.length; index++) {
      final GridPair? pair = _pairs[Pair.keyOf(body, bucket[index])];
      if (pair != null) pair.pairCount--;
    }
  }

  /// Generates a list of the active pairs in the grid.
  List<GridPair> _createActivePairsList() {
    final List<GridPair> pairs = [];
    _pairs.removeWhere((key, pair) {
      // A pair that exists in at least one bucket needs further collision
      // testing; one that shares no bucket any more is dropped.
      if (pair.pairCount > 0) {
        pairs.add(pair);
        return false;
      }
      return true;
    });
    return pairs;
  }
}

/// Two bodies that share at least one grid cell.
class GridPair {
  /// The first body.
  Body body1;

  /// The second body.
  Body body2;

  /// The number of grid cells both bodies currently share.
  int pairCount;

  /// Creates a broadphase pair.
  GridPair(this.body1, this.body2, this.pairCount);
}
