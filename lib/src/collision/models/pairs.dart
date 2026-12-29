import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/detector.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/models/pair.dart';

/// The engine's set of collision pairs, updated every step.
///
/// Also tracks which pairs started, continued or stopped colliding, which is
/// what the `collisionStart`, `collisionActive` and `collisionEnd` engine
/// events report.
class Pairs {
  /// How long, in simulated milliseconds, an inactive pair is kept before
  /// being discarded.
  double pairMaxIdleLife;

  /// Every known pair, by [Pair.key].
  Map<int, Pair> table;

  /// Every known pair, active or recently active.
  List<Pair> list;

  /// Pairs that began colliding during the last step (the last sub-step of
  /// the last update).
  List<Pair> collisionStart;

  /// Pairs that kept colliding during the last step.
  List<Pair> collisionActive;

  /// Pairs that stopped colliding during the last step. A pair whose bodies
  /// fell asleep has not stopped colliding: see [Pair.isSuspended].
  List<Pair> collisionEnd;

  /// Creates a pair set. All collections default to empty.
  Pairs({
    Map<int, Pair>? table,
    List<Pair>? list,
    List<Pair>? collisionStart,
    List<Pair>? collisionActive,
    List<Pair>? collisionEnd,
    this.pairMaxIdleLife = 1000,
  }) : table = table ?? <int, Pair>{},
       list = list ?? <Pair>[],
       collisionStart = collisionStart ?? <Pair>[],
       collisionActive = collisionActive ?? <Pair>[],
       collisionEnd = collisionEnd ?? <Pair>[];

  /// Creates an empty pair set.
  factory Pairs.create() => Pairs();

  /// Updates the pairs from this step's [collisions].
  ///
  /// A pair that is not among the [collisions] ends, and is reported in
  /// [collisionEnd], unless one of its bodies is asleep: a sleeping body is
  /// not moved, so whether the two still touch is not known (and not tested
  /// at all when neither can move). Such a pair is put on hold
  /// ([Pair.isSuspended]) and taken up again, without a new [collisionStart],
  /// when it collides once more. It ends when both bodies are awake and apart.
  ///
  /// [stepStamp] is the engine's stamp for the step in progress
  /// (`Body.stepStamp`); with it, a pair whose body has left the world is
  /// ended rather than kept on hold.
  void update(List<Collision> collisions, double timeStamp, [int? stepStamp]) {
    collisionStart.clear();
    collisionEnd.clear();
    collisionActive.clear();

    for (int i = 0; i < list.length; i++) {
      list[i].confirmedActive = false;
    }

    for (int i = 0; i < collisions.length; i++) {
      final Collision collision = collisions[i];
      if (!collision.collided) continue;

      final int pairKey = Pair.keyOf(collision.bodyA, collision.bodyB);
      Pair? pair = table[pairKey];

      if (pair != null) {
        // Pair already exists (but may or may not be active).
        if (pair.isActive) {
          collisionActive.add(pair);
          pair.update(collision, timeStamp);
        } else if (pair.isSuspended) {
          // The contact was on hold while a body slept: it carries on where it was.
          pair.isSuspended = false;
          pair.update(collision, timeStamp);
          collisionActive.add(pair);
        } else {
          // Pair exists but was inactive, so a collision has just started again.
          pair.update(collision, timeStamp);
          pair.startContact();
          collisionStart.add(pair);
        }

        pair.confirmedActive = true;
      } else {
        // Pair did not exist, create a new pair.
        pair = Pair(collision, timeStamp);
        pair.update(collision, timeStamp);
        pair.startContact();
        pair.confirmedActive = true;
        table[pairKey] = pair;

        collisionStart.add(pair);
        list.add(pair);
      }
    }

    // Deactivate previously active pairs that are no longer colliding.
    for (int i = 0; i < list.length; i++) {
      final Pair pair = list[i];
      if (pair.confirmedActive) continue;

      if (pair.isActive) {
        pair.setActive(false, timeStamp);
        if (_isOnHold(pair, stepStamp)) {
          pair.isSuspended = true;
        } else {
          collisionEnd.add(pair);
        }
      } else if (pair.isSuspended && !_isOnHold(pair, stepStamp)) {
        pair.isSuspended = false;
        collisionEnd.add(pair);
      }
    }
  }

  /// Whether a pair that did not collide this step may still be in contact: one of its bodies is asleep (so it was
  /// not moved, and perhaps not tested), both are still in the world, and the other is not a static body on the
  /// move (which is tested, and has therefore moved away).
  static bool _isOnHold(Pair pair, int? stepStamp) {
    final Body bodyA = pair.parentA, bodyB = pair.parentB;
    final bool sleepsA = bodyA.isSleeping, sleepsB = bodyB.isSleeping;
    if (!sleepsA && !sleepsB) return false;
    if (stepStamp != null && (bodyA.stepStamp != stepStamp || bodyB.stepStamp != stepStamp)) return false;
    // Two that may no longer collide at all (a collision filter was changed) are not in contact.
    if (!Detector.canCollide(bodyA.collisionFilter, bodyB.collisionFilter)) return false;
    final Body other = sleepsA ? bodyB : bodyA;
    return !(other.isStatic && other.isMoving);
  }

  /// Discards pairs that have been inactive for longer than [pairMaxIdleLife].
  ///
  /// A pair on hold ([Pair.isSuspended]) is kept for as long as its sleeping
  /// body stays in the world; pass the engine's [stepStamp] for that check.
  void removeOld(double timeStamp, [int? stepStamp]) {
    int kept = 0;
    for (int i = 0; i < list.length; i++) {
      final Pair pair = list[i];

      if (pair.isSuspended &&
          (stepStamp == null || (pair.parentA.stepStamp == stepStamp && pair.parentB.stepStamp == stepStamp))) {
        // The contact is taken up again when the sleeper wakes.
        pair.timeUpdated = timeStamp;
      } else if (timeStamp - pair.timeUpdated > pairMaxIdleLife) {
        table.remove(pair.key);
        continue;
      }

      list[kept++] = pair;
    }
    list.length = kept;
  }

  /// Removes every pair.
  void clear() {
    table.clear();
    list.clear();
    collisionStart.clear();
    collisionActive.clear();
    collisionEnd.clear();
  }
}
