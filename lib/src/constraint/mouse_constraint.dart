import 'dart:math' as math;
import 'dart:ui';

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/composite.dart';
import 'package:matter_dart/src/collision/detector.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/collision/query.dart';
import 'package:matter_dart/src/constraint/constraint.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/utils/common.dart';

/// Lets a pointer (mouse or finger) grab bodies and drag or throw them.
///
/// `PhysicsView` uses one internally when `enableDrag` is true. Use the class
/// directly when you handle gestures yourself: feed it world-space positions
/// from your gesture callbacks.
///
/// ```dart
/// final mouse = MouseConstraint(engine.world);
///
/// GestureDetector(
///   onPanDown: (d) => mouse.startDrag(transform.toWorld(d.localPosition)),
///   onPanUpdate: (d) => mouse.updateDrag(transform.toWorld(d.localPosition)),
///   onPanEnd: (_) => mouse.endDrag(),
///   onPanCancel: mouse.endDrag,
/// )
/// ```
///
/// While dragging, a soft [Constraint] between the pointer and the grabbed
/// point on the body is added to the world; releasing removes it and the
/// body keeps its momentum. Mirrors `Matter.MouseConstraint`.
///
/// ## Walls stop a dragged body
///
/// The grip does not pull a body into a static body. With the pointer on
/// the far side of a wall, or outside the view altogether, the body comes up
/// to the wall (slowing down over the last stretch instead of hitting it),
/// stays against it for as long as it is held, and slides along it after the
/// pointer. In open space nothing changes: the grip pulls as hard as the
/// distance to the pointer asks for, however far that is.
///
/// Static bodies that the dragged body does not collide with (sensors, and
/// bodies its collision filter lets it pass) do not hold it back. As for
/// every fast body, a wall has to be at least [Body.maxVelocity] units thick
/// to be sure to stop a body that is thrown at it; the grip itself never
/// carries a body across a wall, however thin. Other moving bodies are
/// pushed aside by a dragged body as they always were.
///
/// If the dragged body is taken out of the world (collected, merged,
/// destroyed) the drag ends by itself: at once when it is removed with
/// `world.remove(...)`, otherwise at the next [updateDrag] or
/// [releaseIfBodyRemoved] call.
class MouseConstraint {
  /// Creates a pointer constraint for the bodies of [world].
  ///
  /// [stiffness] controls how tightly the body follows the pointer (0.1 is a
  /// slightly elastic grip, 1 is rigid) and [damping] how quickly it stops
  /// wobbling. Only bodies allowed by [collisionFilter] and by [canDrag] can
  /// be grabbed. By default the grip is drawn as a light green line, as in
  /// Matter.js.
  MouseConstraint(
    this.world, {
    double stiffness = 0.1,
    double damping = 0.1,
    double angularStiffness = 1,
    CollisionFilter? collisionFilter,
    ConstraintRenderOptions? render,
    this.canDrag,
  }) : collisionFilter = collisionFilter ?? CollisionFilter(),
       constraint = _DragConstraint(
         world,
         stiffness: stiffness,
         damping: damping,
         angularStiffness: angularStiffness,
         render: render ?? ConstraintRenderOptions(strokeStyle: const Color(0xFF90EE90), lineWidth: 3, anchors: false),
       );

  /// The world whose bodies can be dragged.
  final Composite world;

  /// The constraint that pulls the dragged body. It is only in the world
  /// while a drag is in progress.
  ///
  /// Its `worldPointA` is the pointer and its `worldPointB` the grabbed point
  /// on the body. Move the pointer with [updateDrag] rather than through
  /// `pointA`: near static bodies `pointA` is the spot the body is being
  /// pulled towards in the current step, which may be short of the pointer
  /// (see the class documentation).
  final Constraint constraint;

  /// Which bodies may be grabbed, using the usual collision filter rules.
  CollisionFilter collisionFilter;

  /// Decides, body by body, what may be grabbed. Return false to leave a body
  /// alone; a body underneath it can then be grabbed instead. Null (the
  /// default) allows every body that is not static. Static bodies can never
  /// be dragged.
  ///
  /// ```dart
  /// final mouse = MouseConstraint(engine.world, canDrag: (body) => body.label == 'piece');
  /// ```
  bool Function(Body body)? canDrag;

  /// Called when a body is grabbed.
  void Function(Body body)? onStartDrag;

  /// Called when the dragged body is released.
  void Function(Body body)? onEndDrag;

  Body? _body;

  /// Listens to the world while a drag is in progress.
  void _onWorldRemove(Map<String, dynamic> event) => releaseIfBodyRemoved();

  /// The body currently being dragged, or null.
  Body? get body => _body;

  /// Whether a body is currently being dragged.
  bool get isDragging => _body != null;

  /// Returns the topmost dynamic body under the world-space [point] that may
  /// be grabbed, or null.
  Body? bodyAt(Vector point) {
    final List<Body> hits = Query.point(world.allBodies(), point);
    final bool Function(Body body)? allowed = canDrag;
    // Later bodies are drawn on top, so prefer them.
    for (int i = hits.length - 1; i >= 0; i--) {
      final Body candidate = hits[i];
      if (candidate.isStatic) continue;
      if (!Detector.canCollide(candidate.collisionFilter, collisionFilter)) continue;
      if (allowed != null && !allowed(candidate)) continue;
      return candidate;
    }
    return null;
  }

  /// Tries to grab the body under the world-space [point].
  ///
  /// Returns true if a body was grabbed.
  bool startDrag(Vector point) {
    if (_body != null) endDrag();

    final Body? target = bodyAt(point);
    if (target == null) return false;

    constraint
      ..pointA = Vector(point.x, point.y)
      ..bodyB = target
      ..pointB = Vector(point.x - target.position.x, point.y - target.position.y)
      ..angleB = target.angle;

    _body = target;
    Sleeping.set(target, false);
    world.addConstraint(constraint);
    world.on('afterRemove', _onWorldRemove);
    onStartDrag?.call(target);
    return true;
  }

  /// Moves the grip to the world-space [point]. Does nothing unless a drag
  /// is in progress.
  void updateDrag(Vector point) {
    if (releaseIfBodyRemoved()) return;
    final Body? target = _body;
    if (target == null) return;
    constraint.pointA = point;
    Sleeping.set(target, false);
  }

  /// Ends the drag if the dragged body is no longer in [world], and returns
  /// whether it did.
  ///
  /// A grip on a body that has left the world would keep pulling at it
  /// unseen. Removing the body with `world.remove(...)` is noticed at once;
  /// call this once per step if bodies can also leave in other ways (a child
  /// composite's `remove`, `clear`, `removeBody`). `PhysicsView` does.
  bool releaseIfBodyRemoved() {
    final Body? target = _body;
    if (target == null || _holds(world, target)) return false;
    endDrag();
    return true;
  }

  static bool _holds(Composite composite, Body body) {
    final List<Body> bodies = composite.bodies;
    for (int i = 0; i < bodies.length; i++) {
      if (identical(bodies[i], body)) return true;
    }
    final List<Composite> children = composite.composites;
    for (int i = 0; i < children.length; i++) {
      if (_holds(children[i], body)) return true;
    }
    return false;
  }

  /// Releases the dragged body, if any. It keeps the velocity it had.
  void endDrag() {
    final Body? target = _body;
    if (target == null) return;
    world.off('afterRemove', _onWorldRemove);
    world.removeConstraint(constraint, true);
    constraint.bodyB = null;
    _body = null;
    if (!_holds(world, target)) {
      // It left the world mid-drag: do not let the pull it was under come back with it.
      target.constraintImpulse
        ..x = 0
        ..y = 0
        ..angle = 0;
    }
    onEndDrag?.call(target);
  }
}

/// The constraint a [MouseConstraint] pulls with: a soft link from the pointer to the grabbed point of the body,
/// which will not pull the body into a static body.
///
/// The solver moves a body straight to where its constraints want it, with no regard for what is in between. With
/// the pointer on the far side of a wall, an ordinary constraint puts the body deeper into the wall on every step
/// than the collision solver can push it out again, until it comes out on the far side. The solver cannot be told
/// to mind the wall, but it reads [pointA] afresh for every pass. So when a static body is in the way, this class
/// works out how far the pass may move the body, and answers with the spot that makes the pass move it just that
/// far: up to the wall, and along it.
class _DragConstraint extends Constraint {
  _DragConstraint(
    this._world, {
    required double super.stiffness,
    required super.damping,
    required super.angularStiffness,
    required ConstraintRenderOptions super.render,
  }) : super(label: 'Mouse Constraint', pointA: Vector(0, 0), pointB: Vector(0, 0), length: 0.01);

  /// The share of a pass's movement that the solver repeats at the start of the next pass (its warm start).
  static const double _warmStart = 0.4;

  /// A body that overlaps a wall and moves into it faster than this, in units per step, has just hit it. (Resting
  /// on a wall it moves into it by what gravity adds in one step, a fraction of a unit; sliding and turning, its
  /// corners dig in by a unit or two.)
  static const double _impactSpeed = 4;

  final Composite _world;

  /// Where the pointer is, in world space.
  final Vector _pointer = Vector(0, 0);

  /// The spot handed to the solver while a wall is in the way.
  final Vector _anchor = Vector(0, 0);

  /// The static bodies near the dragged body's way, refilled for every pass.
  final List<Body> _walls = <Body>[];

  /// Set when [pointA] has just answered for a body near a wall: the damping is then part of that answer, and
  /// the solver, which asks for [damping] next, is told there is none.
  bool _dampingApplied = false;

  // Results of [_separate] and [_project].
  double _gap = 0, _outX = 0, _outY = 0, _min = 0, _max = 0;

  @override
  set pointA(Vector value) {
    _pointer
      ..x = value.x
      ..y = value.y;
  }

  @override
  Vector get pointA {
    _dampingApplied = false;
    final Body? body = bodyB;
    if (body == null || body.isStatic || body.isSensor) return _pointer;

    final Vector grip = pointB;
    final double gripX = body.position.x + grip.x, gripY = body.position.y + grip.y;
    final double dx = _pointer.x - gripX, dy = _pointer.y - gripY;
    final double distance = math.sqrt(dx * dx + dy * dy);
    if (!(distance > length)) return _pointer;

    // How far the solver is about to move the body towards the pointer: `pull * (distance - length)`, where the
    // pull is the stiffness scaled by the length of this step relative to 1/60 s (see Constraint.solve).
    final double bodyScale = body.timeScale;
    double scale = (bodyScale > 0 ? body.deltaTime / bodyScale : body.deltaTime) / Common.baseDelta;
    if (scale > 1) scale = 1;
    final double rigidity = stiffness;
    final double pull = (rigidity >= 1 || length == 0) ? rigidity * scale : rigidity * scale * scale;
    if (!(pull > 0)) return _pointer;
    // Less the damping of the body's movement along the pull. The solver damps by shifting the body's previous
    // position, which is also what the collision detector goes by to tell which side of a wall a fast body came
    // from. Near a wall the damping is therefore taken off the step here, and the solver's own is turned off.
    final double along =
        ((body.position.x - body.positionPrev.x) * dx + (body.position.y - body.positionPrev.y) * dy) / distance;
    double move = pull * (distance - length) - super.damping * scale * along;
    if (move > distance) move = distance;
    double stepX = dx / distance * move, stepY = dy / distance * move;

    // What the constraints have moved the body by in this solver pass so far (the warm start included). The solver
    // moves a body's position at once but its outline only at the end of the pass, so this is also how far the
    // outline is behind. A plain circle is tested by its position: there it is the position that is ahead.
    final double passX = body.constraintImpulse.x, passY = body.constraintImpulse.y;
    if (!_findWalls(body, gripX, gripY, stepX, stepY, passX, passY, grip)) return _pointer;

    final bool byPosition = body.circleRadius != null && body.parts.length == 1;
    final double startX = byPosition ? -passX : 0, startY = byPosition ? -passY : 0;
    // The gap the pull leaves between the body and a wall. With no gap at all the body would come to rest inside
    // the wall by a rounding error, and the engine can only tell which side a fast body came in by if it was
    // outside the step before.
    final double margin = math.max(body.slop, 0.01);

    bool limited = false;
    final List<Body> parts = body.parts;
    final double movedX = body.position.x - body.positionPrev.x, movedY = body.position.y - body.positionPrev.y;
    // Twice, so that in a corner the cut made for one wall does not undo the cut made for the other.
    for (int round = 0; round < 2; round++) {
      for (int w = 0; w < _walls.length; w++) {
        final List<Body> wallParts = _walls[w].parts;
        for (int i = parts.length > 1 ? 1 : 0; i < parts.length; i++) {
          for (int j = wallParts.length > 1 ? 1 : 0; j < wallParts.length; j++) {
            // Where the two were when this pass began.
            _separate(parts[i], wallParts[j], startX, startY);
            double allowed = _gap - margin;
            if (allowed < 0) allowed = 0;
            if (_gap < 0) {
              // Already overlapping, and the shallowest way out may be the far side. If the body was still
              // outside one step ago, it came in by the side it was then facing: no further in from there.
              final double gap = _gap, outX = _outX, outY = _outY;
              _separate(parts[i], wallParts[j], startX - body.velocity.x, startY - body.velocity.y);
              if (_gap < 0) {
                _outX = outX;
                _outY = outY;
              }
              _gap = gap;
              if (round == 0 && -(movedX * _outX + movedY * _outY) > _impactSpeed) {
                // It is in the wall and still has the speed it went in with: the collision solver is about to
                // stop it, and can only do that properly if the body is where the collision was detected. Take
                // back what the constraints have moved it by in this pass, and leave it at that (but for what
                // the other walls ask for, in this round and the next).
                stepX = -passX;
                stepY = -passY;
                limited = true;
                continue;
              }
            }
            // Counted over the whole pass, so that a warm start into the wall is taken back.
            final double passInward = -(passX * _outX + passY * _outY);
            allowed -= passInward;
            // Nor may the body be left moving towards the wall faster than it can stop: the movement made now is
            // its velocity in the next step. It may close half of what is left of the gap, so that it comes up to
            // a wall slowing down instead of hitting it, and a body that arrives fast is braked.
            if (_gap > 0) {
              final double closing = -(movedX * _outX + movedY * _outY);
              final double braked = (_gap - passInward - margin - closing) / 2;
              if (braked < allowed) allowed = braked;
            }

            final double inward = -(stepX * _outX + stepY * _outY);
            if (inward > allowed) {
              stepX += _outX * (inward - allowed);
              stepY += _outY * (inward - allowed);
              limited = true;
            }
          }
        }
      }
      if (!limited) break;
    }

    // The solver moves the body by `pull * (distance to pointA - length)` towards pointA: put pointA where that
    // comes to the step that is left.
    _dampingApplied = true;
    final double step = math.sqrt(stepX * stepX + stepY * stepY);
    final double reach = step / pull + length;
    if (step > 1e-12) {
      _anchor
        ..x = gripX + stepX / step * reach
        ..y = gripY + stepY / step * reach;
    } else {
      _anchor
        ..x = gripX + dx / distance * length
        ..y = gripY + dy / distance * length;
    }
    return _anchor;
  }

  /// Collects in [_walls] the static bodies that [body] collides with and that lie in the space it could cross in
  /// this solver pass and at the start of the next: from where the pass began, by ([passX], [passY]) to where it
  /// is, on by ([stepX], [stepY]), and on again by the warm start that would follow. Returns whether there are
  /// any.
  bool _findWalls(
    Body body,
    double gripX,
    double gripY,
    double stepX,
    double stepY,
    double passX,
    double passY,
    Vector grip,
  ) {
    _walls.clear();
    final Bounds bounds = body.bounds;
    final double halfWidth = (bounds.max.x - bounds.min.x) / 2, halfHeight = (bounds.max.y - bounds.min.y) / 2;
    final double offCentreX = body.position.x - (bounds.min.x + halfWidth);
    final double offCentreY = body.position.y - (bounds.min.y + halfHeight);
    // No point of the body is further than this from the grabbed point, however the body is turned. The bounds
    // may be a solver pass behind the position, and include the body's velocity: both only make this larger.
    final double radius =
        math.sqrt(grip.x * grip.x + grip.y * grip.y) +
        math.sqrt(offCentreX * offCentreX + offCentreY * offCentreY) +
        math.sqrt(halfWidth * halfWidth + halfHeight * halfHeight) +
        1;
    // Plus how far the body can travel by itself in the step after this one.
    final double speed = Body.maxVelocity.isFinite ? Body.maxVelocity : 0;
    final double endX = gripX + stepX, endY = gripY + stepY;
    final double warmX = endX + (passX + stepX) * _warmStart, warmY = endY + (passY + stepY) * _warmStart;
    final double beganX = gripX - passX, beganY = gripY - passY;
    final double reach = radius + speed;
    final double left = math.min(math.min(beganX, gripX), math.min(endX, warmX)) - reach;
    final double right = math.max(math.max(beganX, gripX), math.max(endX, warmX)) + reach;
    final double top = math.min(math.min(beganY, gripY), math.min(endY, warmY)) - reach;
    final double bottom = math.max(math.max(beganY, gripY), math.max(endY, warmY)) + reach;

    final List<Body> bodies = _world.allBodies();
    for (int i = 0; i < bodies.length; i++) {
      final Body other = bodies[i];
      if (!other.isStatic || other.isSensor) continue;
      final Bounds wall = other.bounds;
      if (wall.min.x > right || wall.max.x < left || wall.min.y > bottom || wall.max.y < top) continue;
      if (Detector.canCollide(other.collisionFilter, body.collisionFilter)) _walls.add(other);
    }
    return _walls.isNotEmpty;
  }

  /// Finds the direction in which the convex shapes [part] (of the dragged body, taken to be moved by [lagX],
  /// [lagY] from where it is stored) and [wall] are furthest apart: the separating axis test of the collision
  /// detector, kept going to the end. [_gap] is that distance, negative if they overlap (it is then how deep), and
  /// ([_outX], [_outY]) the direction, pointing from the wall to the part.
  void _separate(Body part, Body wall, double lagX, double lagY) {
    final double? partRadius = part.circleRadius, wallRadius = wall.circleRadius;
    final double partX = part.position.x + lagX, partY = part.position.y + lagY;
    _gap = double.negativeInfinity;

    if (partRadius != null && wallRadius != null) {
      _tryAxis(partX - wall.position.x, partY - wall.position.y, part, wall, lagX, lagY);
      return;
    }
    if (wallRadius == null) {
      final List<Vector> axes = wall.axes;
      for (int i = 0; i < axes.length; i++) {
        _tryAxis(axes[i].x, axes[i].y, part, wall, lagX, lagY);
      }
    }
    if (partRadius == null) {
      final List<Vector> axes = part.axes;
      for (int i = 0; i < axes.length; i++) {
        _tryAxis(axes[i].x, axes[i].y, part, wall, lagX, lagY);
      }
    }
    // A circle is also kept off the other shape's corners: the axis from the nearest corner to its centre.
    if (partRadius != null) {
      final Vector corner = _nearestVertex(wall.vertices, partX, partY);
      _tryAxis(partX - corner.x, partY - corner.y, part, wall, lagX, lagY);
    } else if (wallRadius != null) {
      final Vector corner = _nearestVertex(part.vertices, wall.position.x - lagX, wall.position.y - lagY);
      _tryAxis(corner.x + lagX - wall.position.x, corner.y + lagY - wall.position.y, part, wall, lagX, lagY);
    }
  }

  static Vector _nearestVertex(List<Vector> vertices, double x, double y) {
    Vector nearest = vertices[0];
    double best = double.infinity;
    for (int i = 0; i < vertices.length; i++) {
      final double vx = vertices[i].x - x, vy = vertices[i].y - y;
      final double squared = vx * vx + vy * vy;
      if (squared < best) {
        best = squared;
        nearest = vertices[i];
      }
    }
    return nearest;
  }

  /// Measures how far apart [part] and [wall] are along the axis ([x], [y]) and keeps the result if it is the
  /// widest gap so far.
  void _tryAxis(double x, double y, Body part, Body wall, double lagX, double lagY) {
    final double axisLength = math.sqrt(x * x + y * y);
    if (!(axisLength > 1e-9)) return;
    x /= axisLength;
    y /= axisLength;

    _project(wall, x, y);
    final double wallMin = _min, wallMax = _max;
    _project(part, x, y);
    final double lag = lagX * x + lagY * y;
    final double partMin = _min + lag, partMax = _max + lag;

    // The part lies beyond the wall in the direction of the axis, or against it.
    if (partMin - wallMax > _gap) {
      _gap = partMin - wallMax;
      _outX = x;
      _outY = y;
    }
    if (wallMin - partMax > _gap) {
      _gap = wallMin - partMax;
      _outX = -x;
      _outY = -y;
    }
  }

  /// Sets [_min] and [_max] to the extent of [shape] along the unit axis ([x], [y]).
  void _project(Body shape, double x, double y) {
    final double? radius = shape.circleRadius;
    if (radius != null) {
      final double centre = shape.position.x * x + shape.position.y * y;
      _min = centre - radius;
      _max = centre + radius;
      return;
    }
    final List<Vector> vertices = shape.vertices;
    double min = double.infinity, max = double.negativeInfinity;
    for (int i = 0; i < vertices.length; i++) {
      final double dot = vertices[i].x * x + vertices[i].y * y;
      if (dot < min) min = dot;
      if (dot > max) max = dot;
    }
    _min = min;
    _max = max;
  }

  @override
  double get damping {
    if (_dampingApplied) {
      _dampingApplied = false;
      return 0;
    }
    return super.damping;
  }

  /// The pointer, wherever [pointA] is at the moment: the grip is drawn from the pointer to the body.
  @override
  Vector get worldPointA => Vector(_pointer.x, _pointer.y);
}
