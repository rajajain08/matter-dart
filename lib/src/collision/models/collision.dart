import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// The result of a narrow-phase test between two bodies (or compound parts).
///
/// You normally reach a collision through a `Pair` in a collision event:
///
/// ```dart
/// engine.onCollisionStart((pairs) {
///   for (final pair in pairs) {
///     final hit = pair.collision;
///     print('${pair.bodyA.label} hit ${pair.bodyB.label}, depth ${hit.depth}');
///   }
/// });
/// ```
class Collision {
  /// Whether the two bodies overlap.
  bool collided;

  /// SAT bookkeeping: index of the separating axis that gave the least overlap.
  int? axisNumber;

  /// SAT bookkeeping: the body whose axis gave the least overlap.
  Body? axisBody;

  /// The first body (or part); always the one with the lower id.
  Body bodyA;

  /// The second body (or part).
  Body bodyB;

  /// The compound body [bodyA] belongs to (or [bodyA] itself).
  Body? parentA;

  /// The compound body [bodyB] belongs to (or [bodyB] itself).
  Body? parentB;

  /// How far the bodies overlap along [normal].
  double? depth;

  /// Unit collision normal. It points from [bodyB] towards [bodyA]: moving
  /// [bodyA] along it separates the bodies.
  Vector? normal;

  /// Unit vector perpendicular to [normal].
  Vector? tangent;

  /// [normal] scaled by [depth]: the minimum translation that separates the
  /// bodies.
  Vector? penetration;

  /// The contact points (one or two) in world space.
  List<Vector> supports;

  /// Whether this result reused the previous step's separating axis.
  bool reused;

  /// Whether the contact comes from exact circle maths (a single contact
  /// point on a circle's surface) rather than from polygon SAT.
  ///
  /// The solver uses the exact effective mass for friction at such contacts.
  bool isCircleContact;

  /// Solver bookkeeping, for a circle on a static polygon: the two ends of
  /// the face of the polygon that the circle lay on in the step before.
  ///
  /// A circle that is then found with its centre behind that face has been
  /// pressed or thrown into the body (or right through it) by its neighbours:
  /// it is put back out through the face it came in by, however deep it is.
  Vertex? faceStart;

  /// Solver bookkeeping: see [faceStart].
  Vertex? faceEnd;

  /// Solver bookkeeping, with [faceStart]: `true` when the circle was seen lying on that face from the front, having
  /// come to it from the front (and not, say, up through the floor that the face is buried in).
  bool faceFront = false;

  /// Solver bookkeeping: the pair this result belongs to, once it has one.
  Pair? pair;

  /// Solver bookkeeping, for circle contacts: whether the solver last left the contact with a load on it (the
  /// two bodies had to be held apart).
  bool carriedLoad = false;

  /// Creates a collision record.
  Collision({
    this.collided = false,
    this.axisNumber,
    this.axisBody,
    required this.bodyA,
    required this.bodyB,
    this.parentA,
    this.parentB,
    this.depth,
    this.normal,
    this.tangent,
    this.penetration,
    this.supports = const <Vector>[],
    this.reused = false,
    this.isCircleContact = false,
  });
}

/// Decides which bodies may collide with each other. Mirrors Matter.js
/// `body.collisionFilter`.
///
/// Two bodies in the same non-zero [group] always collide when the group is
/// positive and never collide when it is negative. Otherwise they collide
/// only if each body's [mask] includes the other's [category].
///
/// ```dart
/// // Bodies that never collide with each other (e.g. the links of a chain).
/// final group = Body.nextGroup(true);
/// final link = Bodies.rectangle(0, 0, 20, 40, BodyOptions(collisionFilter: CollisionFilter(group: group)));
///
/// // Category / mask: players collide with walls but not with other players.
/// const wall = 0x0001, player = 0x0002;
/// final hero = Bodies.circle(0, 0, 10, BodyOptions(collisionFilter: CollisionFilter(category: player, mask: wall)));
/// ```
class CollisionFilter {
  /// Engine bookkeeping: goes up whenever a filter is changed or a body is given another one. The broadphase,
  /// which leaves out pairs that can never collide, looks for bodies whose filter has changed only when this has.
  static int changes = 0;

  /// Collision group. Positive: always collide with the same group.
  /// Negative: never collide with the same group. 0: use [category]/[mask].
  int get group => _group;
  set group(int value) {
    _group = value;
    changes++;
  }

  int _group;

  /// Bit mask of the categories this body collides with.
  int get mask => _mask;
  set mask(int value) {
    _mask = value;
    changes++;
  }

  int _mask;

  /// The category bit this body belongs to (a power of two up to `2^31`).
  int get category => _category;
  set category(int value) {
    _category = value;
    changes++;
  }

  int _category;

  /// Creates a filter. The defaults collide with everything.
  CollisionFilter({int group = 0, int mask = 0xFFFFFFFF, int category = 0x0001})
    : _group = group,
      _mask = mask,
      _category = category;

  /// Returns an independent copy of this filter.
  CollisionFilter copy() => CollisionFilter(group: group, mask: mask, category: category);

  /// Whether a body with this filter may collide with one using [other].
  bool canCollideWith(CollisionFilter other) {
    if (group == other.group && group != 0) {
      return group > 0;
    }
    return (mask & other.category) != 0 && (other.mask & category) != 0;
  }
}
