import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/constraint/constraint.dart';
import 'package:matter_dart/src/core/events.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/utils/common.dart';

import 'support/models.dart';

/// A collection of bodies, constraints and other composites.
///
/// A composite can hold anything from a single body up to a whole world;
/// `engine.world` is itself a composite. Mirrors `Matter.Composite`
/// (`Composite.add(world, body)` becomes `world.add(body)`).
///
/// ```dart
/// final world = engine.world;
/// world.add(ball); // one object...
/// world.add([floor, rope, car]); // ...or several: bodies, constraints, composites
/// world.remove(ball);
///
/// for (final body in world.allBodies()) {
///   print(body.position);
/// }
/// ```
///
/// Composites fire `beforeAdd`, `afterAdd`, `beforeRemove` and `afterRemove`
/// events (see [Eventful.on]), each with the affected `object`.
class Composite extends MatterObject with Eventful {
  /// Creates an empty composite.
  Composite({String? label}) : label = label ?? 'Composite', super(type: 'composite');

  /// Unique identifier, assigned automatically.
  int id = ID.instance.nextID;

  /// A name for the composite.
  String label;

  /// Arbitrary application data attached to the composite.
  Object? userData;

  /// The composite this one was added to, if any.
  Composite? parent;

  /// Whether the composite's structure changed since the engine last looked.
  bool isModified = false;

  /// The bodies directly in this composite. Use [add] / [remove] to change it.
  List<Body> bodies = <Body>[];

  /// The child composites directly in this composite.
  List<Composite> composites = <Composite>[];

  /// The constraints directly in this composite.
  List<Constraint> constraints = <Constraint>[];

  /// Creates a new composite from [options].
  factory Composite.create([CompositeOptions? options]) {
    options ??= CompositeOptions();
    final Composite composite = Composite();

    composite
      ..id = options.id ?? composite.id
      ..label = options.label ?? composite.label
      ..parent = options.parent ?? composite.parent
      ..isModified = options.isModified ?? composite.isModified
      ..adopt(options);

    return composite;
  }

  /// Takes copies of the lists in [options], so that an options object can
  /// be reused without the composites created from it sharing their
  /// contents, and makes this composite the parent of the given children.
  void adopt(CompositeOptions options) {
    if (options.bodies != null) bodies = List<Body>.of(options.bodies!);
    if (options.constraints != null) constraints = List<Constraint>.of(options.constraints!);
    if (options.composites != null) {
      composites = List<Composite>.of(options.composites!);
      for (final Composite child in composites) {
        child.parent = this;
      }
    }
  }

  /// Sets the composite's `isModified` flag, optionally on its parents and
  /// children too. The engine uses the flag to know when to rebuild its
  /// broadphase.
  void setModified(bool isModified, [bool updateParents = false, bool updateChildren = false]) {
    this.isModified = isModified;

    if (updateParents && parent != null) {
      parent!.setModified(isModified, updateParents, updateChildren);
    }

    if (updateChildren) {
      for (int index = 0; index < composites.length; index++) {
        composites[index].setModified(isModified, updateParents, updateChildren);
      }
    }
  }

  /// Adds a body, constraint or composite, or a list of them.
  ///
  /// ```dart
  /// world.add(ball);
  /// world.add([floor, leftWall, rightWall]);
  /// ```
  ///
  /// Returns this composite so calls can be chained.
  Composite add(Object object) {
    if (object is Iterable) {
      for (final Object? item in object) {
        if (item != null) add(item);
      }
      return this;
    }

    if (object is! MatterObject) {
      throw ArgumentError.value(object, 'object', 'Expected a Body, Constraint, Composite or a list of them');
    }

    final Map<String, dynamic> event = {'object': object};
    trigger('beforeAdd', event);

    if (object is Body) {
      // Compound parts are owned by their parent body and are not added on their own.
      if (identical(object.parent, object)) addBody(object);
    } else if (object is Constraint) {
      addConstraint(object);
    } else if (object is Composite) {
      addComposite(object);
    }

    trigger('afterAdd', event);
    return this;
  }

  /// Removes a body, constraint or composite, or a list of them, from this
  /// composite.
  ///
  /// Only the objects held directly by this composite are looked at: a body
  /// that lives in a child composite (a coin in a `coins` composite added to
  /// the world, a link of a `Composites.chain`) is left where it is, and
  /// nothing is reported. Pass `true` for [deep] to search the child
  /// composites as well, as in Matter.js:
  ///
  /// ```dart
  /// world.remove(coin); // only if the coin was added to the world itself
  /// world.remove(coin, true); // wherever in the world the coin is
  /// ```
  ///
  /// Remove the constraints attached to a body along with it. A constraint
  /// whose body has left the world is skipped by the engine until the body
  /// comes back.
  ///
  /// Returns this composite so calls can be chained.
  Composite remove(Object object, [bool deep = false]) {
    if (object is Iterable) {
      // Copy first: the caller may pass one of this composite's own lists.
      for (final Object? item in List<Object?>.of(object)) {
        if (item != null) remove(item, deep);
      }
      return this;
    }

    if (object is! MatterObject) {
      throw ArgumentError.value(object, 'object', 'Expected a Body, Constraint, Composite or a list of them');
    }

    final Map<String, dynamic> event = {'object': object};
    trigger('beforeRemove', event);

    if (object is Body) {
      removeBody(object, deep);
    } else if (object is Constraint) {
      removeConstraint(object, deep);
    } else if (object is Composite) {
      removeComposite(object, deep);
    }

    trigger('afterRemove', event);
    return this;
  }

  /// Adds a child composite. Does nothing if it is already a child.
  void addComposite(Composite composite) {
    if (composites.contains(composite)) return;
    composites.add(composite);
    composite.parent = this;
    setModified(true, true, false);
  }

  /// Removes a child composite, optionally searching children recursively.
  void removeComposite(Composite composite, [bool deep = false]) {
    final int position = composites.indexWhere((item) => item.id == composite.id);
    if (position != -1) {
      removeCompositeAt(position);
    }

    if (deep) {
      for (int index = 0; index < composites.length; index++) {
        composites[index].removeComposite(composite, true);
      }
    }
  }

  /// Removes the child composite at [position] in [composites].
  void removeCompositeAt(int position) {
    final Composite removed = composites.removeAt(position);
    if (identical(removed.parent, this)) removed.parent = null;
    setModified(true, true, false);
  }

  /// Adds a body to this composite. Does nothing if it is already in it (a
  /// body listed twice would be simulated twice per step).
  void addBody(Body body) {
    if (bodies.contains(body)) return;
    bodies.add(body);
    setModified(true, true, false);
  }

  /// Removes a body, optionally searching child composites recursively.
  void removeBody(Body body, [bool deep = false]) {
    final int position = bodies.indexWhere((item) => item.id == body.id);
    if (position != -1) {
      removeBodyAt(position);
    }

    if (deep) {
      for (int index = 0; index < composites.length; index++) {
        composites[index].removeBody(body, true);
      }
    }
  }

  /// Removes the body at [position] in [bodies].
  void removeBodyAt(int position) {
    bodies.removeAt(position);
    setModified(true, true, false);
  }

  /// Adds a constraint to this composite. Does nothing if it is already in
  /// it.
  void addConstraint(Constraint constraint) {
    if (constraints.contains(constraint)) return;
    constraints.add(constraint);
    setModified(true, true, false);
  }

  /// Removes a constraint, optionally searching child composites recursively.
  ///
  /// The bodies it held are let go completely: nothing of the constraint's
  /// pull is left on them.
  void removeConstraint(Constraint constraint, [bool deep = false]) {
    final int position = constraints.indexWhere((item) => item.id == constraint.id);
    if (position != -1) {
      removeConstraintAt(position);
    }

    if (deep) {
      for (int index = 0; index < composites.length; index++) {
        composites[index].removeConstraint(constraint, true);
      }
    }
  }

  /// Removes the constraint at [position] in [constraints].
  void removeConstraintAt(int position) {
    _release(constraints.removeAt(position));
    setModified(true, true, false);
  }

  /// Forgets what the solver had in store for the bodies of a constraint that is being removed. The correction it
  /// was warming up for the next step would otherwise stay on them, fading for seconds, and every remaining
  /// constraint pass would wake them on the strength of it.
  static void _release(Constraint constraint) {
    constraint.bodyA?.constraintImpulse
      ?..x = 0
      ..y = 0
      ..angle = 0;
    constraint.bodyB?.constraintImpulse
      ?..x = 0
      ..y = 0
      ..angle = 0;
  }

  /// Removes every body, constraint and child composite.
  ///
  /// With [keepStatic] the static bodies (walls, floors) stay, wherever they
  /// are: child composites are emptied in the same way, and those that still
  /// hold a static body are kept in place. (Matter.js drops the child
  /// composites, and the walls inside them, whatever it is told.)
  ///
  /// Without [keepStatic] the child composites are detached; with [deep] they
  /// are emptied as well, so that nothing is left in a composite you still
  /// hold a reference to.
  ///
  /// ```dart
  /// world.clear(true); // restart the level, keep the walls
  /// ```
  void clear([bool keepStatic = false, bool deep = false]) {
    constraints.forEach(_release);

    if (keepStatic) {
      bodies.retainWhere((body) => body.isStatic);
      constraints.clear();
      composites.removeWhere((Composite child) {
        child.clear(true, true);
        if (child._holdsBodies) return false;
        if (identical(child.parent, this)) child.parent = null;
        return true;
      });
      setModified(true, true, false);
      return;
    }

    if (deep) {
      for (int index = 0; index < composites.length; index++) {
        composites[index].clear(false, true);
      }
    }

    bodies.clear();
    constraints.clear();
    for (final Composite child in composites) {
      if (identical(child.parent, this)) child.parent = null;
    }
    composites.clear();
    setModified(true, true, false);
  }

  bool get _holdsBodies {
    if (bodies.isNotEmpty) return true;
    for (int index = 0; index < composites.length; index++) {
      if (composites[index]._holdsBodies) return true;
    }
    return false;
  }

  /// Returns every body in this composite and its children, recursively.
  ///
  /// The returned list is a fresh copy.
  List<Body> allBodies() {
    if (composites.isEmpty) return List<Body>.of(bodies);
    final List<Body> result = List<Body>.of(bodies);

    for (int index = 0; index < composites.length; index++) {
      result.addAll(composites[index].allBodies());
    }

    return result;
  }

  /// Returns every constraint in this composite and its children, recursively.
  List<Constraint> allConstraints() {
    if (composites.isEmpty) return List<Constraint>.of(constraints);
    final List<Constraint> result = List<Constraint>.of(constraints);

    for (int index = 0; index < composites.length; index++) {
      result.addAll(composites[index].allConstraints());
    }

    return result;
  }

  /// Returns every child composite, recursively.
  List<Composite> allComposites() {
    final List<Composite> result = List<Composite>.of(composites);

    for (int index = 0; index < composites.length; index++) {
      result.addAll(composites[index].allComposites());
    }

    return result;
  }

  /// Searches this composite recursively for the object with the given [id]
  /// and [type] (`'body'`, `'constraint'` or `'composite'`). Returns null if
  /// not found.
  ///
  /// ```dart
  /// final Body? body = world.get<Body>(42, 'body');
  /// ```
  T? get<T>(int id, String type) {
    switch (type) {
      case 'body':
        for (final body in allBodies()) {
          if (body.id == id) return body as T;
        }
        return null;

      case 'constraint':
        for (final constraint in allConstraints()) {
          if (constraint.id == id) return constraint as T;
        }
        return null;

      case 'composite':
        for (final composite in allComposites()) {
          if (composite.id == id) return composite as T;
        }
        return null;

      default:
        return null;
    }
  }

  /// Moves the given object(s) from this composite to [composite].
  void move(Object objects, Composite composite) {
    // Copy first: the caller may pass one of this composite's own lists,
    // which removing would empty.
    final Object items = objects is Iterable ? List<Object?>.of(objects) : objects;
    remove(items);
    composite.add(items);
  }

  /// Assigns new ids to every object in the composite, recursively.
  void rebase() {
    for (final body in allBodies()) {
      body.id = ID.instance.nextID;
    }
    for (final constraint in allConstraints()) {
      constraint.id = ID.instance.nextID;
    }
    for (final composite in allComposites()) {
      composite.id = ID.instance.nextID;
    }

    setModified(true, true, false);
  }

  /// Moves every body by [translation] without changing velocities.
  void translate(Vector translation, [bool recursive = true]) {
    final List<Body> targets = recursive ? allBodies() : bodies;

    for (int index = 0; index < targets.length; index++) {
      targets[index].translate(translation);
    }

    setModified(true, true, false);
  }

  /// Rotates every body by [rotation] radians about [point] without changing
  /// angular velocities.
  void rotate(double rotation, Vector point, [bool recursive = true]) {
    final double cos = math.cos(rotation), sin = math.sin(rotation);
    final List<Body> targets = recursive ? allBodies() : bodies;

    for (int index = 0; index < targets.length; index++) {
      final Body body = targets[index];
      final double dx = body.position.x - point.x;
      final double dy = body.position.y - point.y;

      body.setPosition(Vector(point.x + (dx * cos - dy * sin), point.y + (dx * sin + dy * cos)));
      body.rotate(rotation);
    }

    setModified(true, true, false);
  }

  /// Scales every body (size, spacing, mass and inertia) from [point].
  void scale(double scaleX, double scaleY, Vector point, [bool recursive = true]) {
    final List<Body> targets = recursive ? allBodies() : bodies;

    for (int index = 0; index < targets.length; index++) {
      final Body body = targets[index];
      final double dx = body.position.x - point.x;
      final double dy = body.position.y - point.y;

      body.setPosition(Vector(point.x + dx * scaleX, point.y + dy * scaleY));
      body.scale(scaleX, scaleY);
    }

    setModified(true, true, false);
  }

  /// Returns the union of the bounds of all of the composite's bodies.
  ///
  /// A composite without bodies has empty bounds that contain no point and
  /// overlap nothing (`isFinite` is false).
  Bounds bounds() {
    final List<Body> targets = allBodies();
    if (targets.isEmpty) {
      return Bounds(
        min: Vector(double.infinity, double.infinity),
        max: Vector(double.negativeInfinity, double.negativeInfinity),
      );
    }
    final List<Vector> corners = <Vector>[];

    for (int index = 0; index < targets.length; index++) {
      final Bounds bodyBounds = targets[index].bounds;
      corners
        ..add(bodyBounds.min)
        ..add(bodyBounds.max);
    }

    return Bounds.fromVertices(corners);
  }

  @override
  String toString() => 'Composite(id: $id, label: $label, bodies: ${bodies.length})';
}
