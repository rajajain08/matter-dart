import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Reference numbers marked "Matter.js" were produced with Matter.js 0.17.1
/// (`Matter.Composite.*`) and are expected to match to 1e-9.
const double _eps = 1e-9;

void _expectVector(Vector actual, double x, double y, {double tolerance = _eps}) {
  expect(actual.x, closeTo(x, tolerance), reason: 'x of $actual, expected ($x, $y)');
  expect(actual.y, closeTo(y, tolerance), reason: 'y of $actual, expected ($x, $y)');
}

void _expectPoints(List<Vector> actual, List<double> expectedFlat, {double tolerance = _eps}) {
  expect(actual.length, expectedFlat.length ~/ 2, reason: 'number of points in $actual');
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i].x, closeTo(expectedFlat[2 * i], tolerance), reason: 'x of point $i (${actual[i]})');
    expect(actual[i].y, closeTo(expectedFlat[2 * i + 1], tolerance), reason: 'y of point $i (${actual[i]})');
  }
}

void _expectBounds(Bounds bounds, double left, double top, double right, double bottom, {double tolerance = _eps}) {
  expect(bounds.min.x, closeTo(left, tolerance), reason: 'min.x of $bounds');
  expect(bounds.min.y, closeTo(top, tolerance), reason: 'min.y of $bounds');
  expect(bounds.max.x, closeTo(right, tolerance), reason: 'max.x of $bounds');
  expect(bounds.max.y, closeTo(bottom, tolerance), reason: 'max.y of $bounds');
}

Body _box([double x = 0, double y = 0, BodyOptions? options]) => Bodies.rectangle(x, y, 40, 40, options);

/// The scene used for every Matter.js transform reference: two bodies in the
/// root composite and a third in a nested child composite.
class _Scene {
  _Scene() {
    child.add(c);
    root.add([a, b, child]);
    root.setModified(false, false, true);
  }

  final Composite root = Composite(label: 'root');
  final Composite child = Composite(label: 'child');
  final Body a = Bodies.rectangle(100, 200, 80, 40);
  final Body b = Bodies.rectangle(300, 100, 50, 50, BodyOptions(angle: 0.3));
  final Body c = Bodies.rectangle(400, 300, 60, 20);
}

/// A three-level tree: root > middle > leaf, plus a sibling of middle.
class _Tree {
  _Tree() {
    middle.add(leaf);
    root.add([middle, sibling]);
    root.setModified(false, false, true);
  }

  final Composite root = Composite(label: 'root');
  final Composite middle = Composite(label: 'middle');
  final Composite leaf = Composite(label: 'leaf');
  final Composite sibling = Composite(label: 'sibling');
}

void main() {
  group('Composite construction', () {
    test('a new composite is empty, unmodified and has no parent', () {
      final composite = Composite();

      expect(composite.label, 'Composite');
      expect(composite.type, 'composite');
      expect(composite.bodies, isEmpty);
      expect(composite.constraints, isEmpty);
      expect(composite.composites, isEmpty);
      expect(composite.parent, isNull);
      expect(composite.isModified, isFalse);
      expect(composite.userData, isNull);
    });

    test('takes an optional label', () {
      expect(Composite(label: 'Bridge').label, 'Bridge');
    });

    test('every composite gets its own id and its own lists', () {
      final a = Composite();
      final b = Composite();

      expect(b.id, isNot(a.id));
      a.add(_box());
      expect(b.bodies, isEmpty);
    });

    test('Composite.create() without options behaves like the constructor', () {
      final composite = Composite.create();

      expect(composite.label, 'Composite');
      expect(composite.bodies, isEmpty);
      expect(composite.isModified, isFalse);
      expect(composite.parent, isNull);
    });

    test('Composite.create() applies the given options', () {
      final body = _box();
      final child = Composite();
      final constraint = Constraint(bodyA: body, pointB: Vector(0, 0));
      final parent = Composite();

      final composite = Composite.create(
        CompositeOptions(
          id: 987654,
          label: 'Car',
          parent: parent,
          isModified: true,
          bodies: [body],
          composites: [child],
          constraints: [constraint],
        ),
      );

      expect(composite.id, 987654);
      expect(composite.label, 'Car');
      expect(identical(composite.parent, parent), isTrue);
      expect(composite.isModified, isTrue);
      expect(composite.bodies, [body]);
      expect(composite.composites, [child]);
      expect(composite.constraints, [constraint]);
    });

    test('toString() names the composite and counts its bodies', () {
      final composite = Composite(label: 'Pile')..add([_box(), _box()]);
      expect(composite.toString(), 'Composite(id: ${composite.id}, label: Pile, bodies: 2)');
    });

    test('two composites created from the same CompositeOptions do not share their lists', () {
      final body = _box();
      final callerList = <Body>[body];
      final options = CompositeOptions(bodies: callerList);
      final first = Composite.create(options);
      final second = Composite.create(options);

      first.add(_box(100));

      expect(first.bodies, hasLength(2));
      expect(second.bodies, [body], reason: 'adding to one composite must not add to the other');
      expect(callerList, [body], reason: 'the list given in the options must not be modified');
      expect(World.create(options).bodies, isNot(same(callerList)));
    });
  });

  group('Composite.add', () {
    test('a single body goes into bodies and the composite is returned', () {
      final composite = Composite();
      final body = _box();

      final result = composite.add(body);

      expect(identical(result, composite), isTrue);
      expect(composite.bodies, [body]);
      expect(composite.constraints, isEmpty);
      expect(composite.composites, isEmpty);
    });

    test('a single constraint goes into constraints', () {
      final composite = Composite();
      final constraint = Constraint(bodyA: _box(), pointB: Vector(0, 0));

      final result = composite.add(constraint);

      expect(identical(result, composite), isTrue);
      expect(composite.constraints, [constraint]);
      expect(composite.bodies, isEmpty);
    });

    test('a single composite goes into composites and gets this composite as its parent', () {
      final composite = Composite();
      final child = Composite();

      final result = composite.add(child);

      expect(identical(result, composite), isTrue);
      expect(composite.composites, [child]);
      expect(identical(child.parent, composite), isTrue);
    });

    test('a list of mixed types is sorted into the right collections, keeping order', () {
      final composite = Composite();
      final a = _box();
      final b = _box(100);
      final constraint = Constraint(bodyA: a, bodyB: b);
      final child = Composite();

      final result = composite.add([a, constraint, child, b]);

      expect(identical(result, composite), isTrue);
      expect(composite.bodies, [a, b]);
      expect(composite.constraints, [constraint]);
      expect(composite.composites, [child]);
      expect(identical(child.parent, composite), isTrue);
    });

    test('nested lists are flattened', () {
      final composite = Composite();
      final a = _box();
      final b = _box(100);
      final c = _box(200);
      final constraint = Constraint(bodyA: a, bodyB: b);

      composite.add([
        a,
        [
          b,
          [c, constraint],
        ],
      ]);

      expect(composite.bodies, [a, b, c]);
      expect(composite.constraints, [constraint]);
    });

    test('any Iterable is accepted, not just a List', () {
      final a = _box();
      final b = _box(100);
      final c = _box(200);

      final fromSet = Composite()..add(<Body>{a, b});
      final fromLazy = Composite()..add([a, b, c].where((body) => body != b));

      expect(fromSet.bodies, [a, b]);
      expect(fromLazy.bodies, [a, c]);
    });

    test('null entries in a list are skipped', () {
      final composite = Composite();
      final a = _box();

      composite.add(<Body?>[null, a, null]);

      expect(composite.bodies, [a]);
    });

    test('an empty list adds nothing and does not flag the composite as modified', () {
      final composite = Composite();

      final result = composite.add(<Body>[]);

      expect(identical(result, composite), isTrue);
      expect(composite.bodies, isEmpty);
      expect(composite.isModified, isFalse);
    });

    test('calls can be chained', () {
      final a = _box();
      final b = _box(100);
      final constraint = Constraint(bodyA: a, bodyB: b);

      final composite = Composite().add(a).add(b).add(constraint);

      expect(composite.bodies, [a, b]);
      expect(composite.constraints, [constraint]);
    });

    test('adding the same body twice does not make the engine simulate it twice', () {
      final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
      final body = _box(0, 0, BodyOptions(frictionAir: 0));
      engine.world.add(body);
      engine.world.add(body);
      body.setVelocity(Vector(3, 0));

      engine.update();

      expect(engine.world.allBodies(), [body]);
      _expectVector(body.position, 3, 0);
    });

    test('a non-MatterObject throws ArgumentError', () {
      final composite = Composite();

      expect(() => composite.add('a string'), throwsArgumentError);
      expect(() => composite.add(42), throwsArgumentError);
      expect(() => composite.add(Vector(1, 2)), throwsArgumentError);
      expect(() => composite.add(BodyOptions()), throwsArgumentError);
      expect(composite.bodies, isEmpty);
      expect(composite.isModified, isFalse);
    });

    test('a non-MatterObject inside a list throws ArgumentError', () {
      final composite = Composite();

      expect(() => composite.add(<Object>[_box(), 'oops']), throwsArgumentError);
      expect(
        () => composite.add([
          [42],
        ]),
        throwsArgumentError,
      );
    });

    test('bodies added to the engine world are simulated', () {
      final engine = Engine();
      final body = _box(0, 0);

      engine.world.add(body);
      engine.update();

      expect(body.position.y, greaterThan(0));
    });
  });

  group('Composite.remove', () {
    test('a single body is removed, the rest stay, and the composite is returned', () {
      final a = _box();
      final b = _box(100);
      final c = _box(200);
      final composite = Composite()..add([a, b, c]);

      final result = composite.remove(b);

      expect(identical(result, composite), isTrue);
      expect(composite.bodies, [a, c]);
    });

    test('a single constraint is removed', () {
      final a = _box();
      final b = _box(100);
      final first = Constraint(bodyA: a, bodyB: b);
      final second = Constraint(bodyA: b, bodyB: a);
      final composite = Composite()..add([a, b, first, second]);

      composite.remove(first);

      expect(composite.constraints, [second]);
      expect(composite.bodies, [a, b]);
    });

    test('a child composite is removed and loses its parent', () {
      final child = Composite();
      final other = Composite();
      final composite = Composite()..add([child, other]);

      composite.remove(child);

      expect(composite.composites, [other]);
      expect(child.parent, isNull);
      expect(identical(other.parent, composite), isTrue);
    });

    test('removing a child composite keeps the child\'s own contents', () {
      final body = _box();
      final child = Composite()..add(body);
      final composite = Composite()..add(child);

      composite.remove(child);

      expect(child.bodies, [body]);
    });

    test('a list of mixed types is removed', () {
      final a = _box();
      final b = _box(100);
      final c = _box(200);
      final constraint = Constraint(bodyA: a, bodyB: b);
      final child = Composite();
      final composite = Composite()..add([a, b, c, constraint, child]);

      composite.remove([a, constraint, child, c]);

      expect(composite.bodies, [b]);
      expect(composite.constraints, isEmpty);
      expect(composite.composites, isEmpty);
    });

    test('nested lists are flattened', () {
      final a = _box();
      final b = _box(100);
      final c = _box(200);
      final composite = Composite()..add([a, b, c]);

      composite.remove([
        a,
        [
          [c],
        ],
      ]);

      expect(composite.bodies, [b]);
    });

    test('passing the composite\'s own bodies list removes every body', () {
      final composite = Composite()..add([_box(), _box(100), _box(200), _box(300)]);

      composite.remove(composite.bodies);

      expect(composite.bodies, isEmpty);
    });

    test('passing the composite\'s own constraints and composites lists empties them', () {
      final a = _box();
      final b = _box(100);
      final composite =
          Composite()
            ..add([a, b, Constraint(bodyA: a, bodyB: b), Constraint(bodyA: b, bodyB: a), Composite(), Composite()]);

      composite.remove(composite.constraints);
      composite.remove(composite.composites);

      expect(composite.constraints, isEmpty);
      expect(composite.composites, isEmpty);
      expect(composite.bodies, [a, b]);
    });

    test('an object that is not a member is ignored without flagging the composite', () {
      final a = _box();
      final composite = Composite()..add(a);
      composite.setModified(false);

      composite.remove(_box(500));
      composite.remove(Composite());
      composite.remove(Constraint(bodyA: a, pointB: Vector(0, 0)));

      expect(composite.bodies, [a]);
      expect(composite.isModified, isFalse);
    });

    test('without deep, objects inside child composites are left alone', () {
      final body = _box();
      final constraint = Constraint(bodyA: body, pointB: Vector(0, 0));
      final grandchild = Composite();
      final child = Composite()..add([body, constraint, grandchild]);
      final composite = Composite()..add(child);

      composite.remove([body, constraint, grandchild]);

      expect(child.bodies, [body]);
      expect(child.constraints, [constraint]);
      expect(child.composites, [grandchild]);
    });

    test('with deep, a body is removed from a nested child composite', () {
      final tree = _Tree();
      final body = _box();
      final keep = _box(100);
      tree.leaf.add([body, keep]);

      final result = tree.root.remove(body, true);

      expect(identical(result, tree.root), isTrue);
      expect(tree.leaf.bodies, [keep]);
    });

    test('with deep, a constraint is removed from a nested child composite', () {
      final tree = _Tree();
      final body = _box();
      final constraint = Constraint(bodyA: body, pointB: Vector(0, 0));
      final keep = Constraint(bodyA: body, pointB: Vector(50, 50));
      tree.leaf.add([body, constraint, keep]);

      tree.root.remove(constraint, true);

      expect(tree.leaf.constraints, [keep]);
      expect(tree.leaf.bodies, [body]);
    });

    test('with deep, a list is removed wherever its items live', () {
      final tree = _Tree();
      final inRoot = _box();
      final inMiddle = _box(100);
      final inLeaf = _box(200);
      tree.root.add(inRoot);
      tree.middle.add(inMiddle);
      tree.leaf.add(inLeaf);

      tree.root.remove([inRoot, inMiddle, inLeaf], true);

      expect(tree.root.allBodies(), isEmpty);
    });

    test('a non-MatterObject throws ArgumentError', () {
      final composite = Composite()..add(_box());

      expect(() => composite.remove('a string'), throwsArgumentError);
      expect(() => composite.remove(<Object>[42]), throwsArgumentError);
      expect(composite.bodies, hasLength(1));
    });
  });

  group('Composite.addComposite / removeComposite', () {
    test('addComposite sets the parent and flags the composite as modified', () {
      final composite = Composite();
      final child = Composite();

      composite.addComposite(child);

      expect(composite.composites, [child]);
      expect(identical(child.parent, composite), isTrue);
      expect(composite.isModified, isTrue);
    });

    test('removeComposite removes a direct child and clears its parent', () {
      final tree = _Tree();

      tree.root.removeComposite(tree.sibling);

      expect(tree.root.composites, [tree.middle]);
      expect(tree.sibling.parent, isNull);
      expect(identical(tree.middle.parent, tree.root), isTrue);
    });

    test('removeComposite without deep does not reach into children', () {
      final tree = _Tree();

      tree.root.removeComposite(tree.leaf);

      expect(tree.middle.composites, [tree.leaf]);
      expect(identical(tree.leaf.parent, tree.middle), isTrue);
      expect(tree.root.composites, [tree.middle, tree.sibling]);
    });

    test('removeComposite with deep removes a nested grandchild and nothing else', () {
      final tree = _Tree();
      final cousin = Composite(label: 'cousin');
      tree.sibling.add(cousin);

      tree.root.removeComposite(tree.leaf, true);

      expect(tree.middle.composites, isEmpty);
      expect(tree.leaf.parent, isNull);
      expect(tree.root.composites, [tree.middle, tree.sibling], reason: 'unrelated children must stay');
      expect(tree.sibling.composites, [cousin]);
      expect(identical(tree.middle.parent, tree.root), isTrue);
      expect(identical(cousin.parent, tree.sibling), isTrue);
    });

    test('remove(composite, true) is the same deep removal', () {
      final tree = _Tree();

      tree.root.remove(tree.leaf, true);

      expect(tree.middle.composites, isEmpty);
      expect(tree.root.composites, [tree.middle, tree.sibling]);
      expect(tree.root.allComposites(), [tree.middle, tree.sibling]);
    });

    test('removeComposite of a non-member changes nothing', () {
      final tree = _Tree();
      final stranger = Composite();

      tree.root.removeComposite(stranger, true);

      expect(tree.root.allComposites(), [tree.middle, tree.sibling, tree.leaf]);
      expect(tree.root.isModified, isFalse);
    });
  });

  group('Composite.clear', () {
    late Composite composite;
    late Composite child;
    late Body dynamicBody;
    late Body staticBody;
    late Body childDynamic;
    late Body childStatic;

    setUp(() {
      dynamicBody = _box();
      staticBody = _box(100, 0, BodyOptions(isStatic: true));
      childDynamic = _box(200);
      childStatic = _box(300, 0, BodyOptions(isStatic: true));
      child = Composite()..add([childDynamic, childStatic, Constraint(bodyA: childDynamic, pointB: Vector(0, 0))]);
      composite = Composite()..add([dynamicBody, staticBody, Constraint(bodyA: dynamicBody, bodyB: staticBody), child]);
      composite.setModified(false, false, true);
    });

    test('clear() removes every body (static ones too), constraint and child composite', () {
      composite.clear();

      expect(composite.bodies, isEmpty);
      expect(composite.constraints, isEmpty);
      expect(composite.composites, isEmpty);
      expect(composite.allBodies(), isEmpty);
      expect(composite.isModified, isTrue);
    });

    test('clear() is shallow: a removed child composite keeps its own contents', () {
      composite.clear();

      expect(child.bodies, [childDynamic, childStatic]);
      expect(child.constraints, hasLength(1));
    });

    test('clear(true) keeps static bodies, wherever they are, and removes everything else', () {
      composite.clear(true);

      expect(composite.bodies, [staticBody]);
      expect(composite.constraints, isEmpty);
      // The child composite still holds a static body, so it stays (Matter.js 0.17.1 drops it and the body in it).
      expect(composite.composites, [child]);
      expect(child.bodies, [childStatic]);
      expect(child.constraints, isEmpty);
      expect(composite.allBodies(), [staticBody, childStatic]);
    });

    test('clear(false, true) also empties the child composites', () {
      composite.clear(false, true);

      expect(composite.bodies, isEmpty);
      expect(composite.composites, isEmpty);
      expect(child.bodies, isEmpty);
      expect(child.constraints, isEmpty);
      expect(child.isModified, isTrue);
    });

    test('clear(true, true) keeps the static bodies of the child composites too', () {
      composite.clear(true, true);

      expect(composite.bodies, [staticBody]);
      expect(child.bodies, [childStatic]);
      expect(child.constraints, isEmpty);
    });

    test('clear() on an empty composite is harmless', () {
      final empty = Composite();

      empty.clear();
      empty.clear(true, true);

      expect(empty.bodies, isEmpty);
    });

    test('the composite can be refilled after clear()', () {
      composite.clear();
      final body = _box();

      composite.add(body);

      expect(composite.allBodies(), [body]);
    });

    test('clear() detaches the removed child composites', () {
      composite.clear();

      expect(child.parent, isNull);
    });
  });

  group('Composite.allBodies / allConstraints / allComposites', () {
    test('allBodies() lists own bodies first, then those of each child, depth first', () {
      final tree = _Tree();
      final inRoot = _box();
      final inMiddle = _box(100);
      final inLeaf = _box(200);
      final inSibling = _box(300);
      tree.sibling.add(inSibling);
      tree.leaf.add(inLeaf);
      tree.middle.add(inMiddle);
      tree.root.add(inRoot);

      expect(tree.root.allBodies(), [inRoot, inMiddle, inLeaf, inSibling]);
      expect(tree.middle.allBodies(), [inMiddle, inLeaf]);
      expect(tree.leaf.allBodies(), [inLeaf]);
    });

    test('allConstraints() recurses the same way', () {
      final tree = _Tree();
      final body = _box();
      final inRoot = Constraint(bodyA: body, pointB: Vector(0, 0));
      final inMiddle = Constraint(bodyA: body, pointB: Vector(1, 0));
      final inLeaf = Constraint(bodyA: body, pointB: Vector(2, 0));
      final inSibling = Constraint(bodyA: body, pointB: Vector(3, 0));
      tree.sibling.add(inSibling);
      tree.leaf.add(inLeaf);
      tree.middle.add(inMiddle);
      tree.root.add(inRoot);

      expect(tree.root.allConstraints(), [inRoot, inMiddle, inLeaf, inSibling]);
      expect(tree.middle.allConstraints(), [inMiddle, inLeaf]);
    });

    test('allComposites() lists direct children first, then their descendants', () {
      final tree = _Tree();

      expect(tree.root.allComposites(), [tree.middle, tree.sibling, tree.leaf]);
      expect(tree.middle.allComposites(), [tree.leaf]);
      expect(tree.leaf.allComposites(), isEmpty);
    });

    test('all three are empty for an empty composite', () {
      final composite = Composite();

      expect(composite.allBodies(), isEmpty);
      expect(composite.allConstraints(), isEmpty);
      expect(composite.allComposites(), isEmpty);
    });

    test('the returned lists are copies: changing them does not change the composite', () {
      final body = _box();
      final constraint = Constraint(bodyA: body, pointB: Vector(0, 0));
      final child = Composite();
      final flat = Composite()..add([body, constraint]);
      final nested = Composite()..add([body, constraint, child]);

      for (final composite in [flat, nested]) {
        final bodies = composite.allBodies();
        final constraints = composite.allConstraints();
        final composites = composite.allComposites();

        expect(identical(bodies, composite.bodies), isFalse);
        expect(identical(constraints, composite.constraints), isFalse);
        expect(identical(composites, composite.composites), isFalse);

        bodies.clear();
        constraints.clear();
        composites.add(Composite());

        expect(composite.bodies, [body]);
        expect(composite.constraints, [constraint]);
        expect(composite.composites.length, identical(composite, nested) ? 1 : 0);
      }
    });

    test('bodies can be removed while iterating over allBodies()', () {
      final composite = Composite()..add([_box(), _box(100), _box(200)]);

      for (final body in composite.allBodies()) {
        composite.remove(body);
      }

      expect(composite.bodies, isEmpty);
    });
  });

  group('Composite.get', () {
    test('finds a body by id, including in nested composites', () {
      final tree = _Tree();
      final inRoot = _box();
      final inLeaf = _box(100);
      tree.root.add(inRoot);
      tree.leaf.add(inLeaf);

      expect(identical(tree.root.get<Body>(inRoot.id, 'body'), inRoot), isTrue);
      expect(identical(tree.root.get<Body>(inLeaf.id, 'body'), inLeaf), isTrue);
    });

    test('finds a constraint by id, including in nested composites', () {
      final tree = _Tree();
      final body = _box();
      final inRoot = Constraint(bodyA: body, pointB: Vector(0, 0));
      final inLeaf = Constraint(bodyA: body, pointB: Vector(1, 0));
      tree.root.add(inRoot);
      tree.leaf.add(inLeaf);

      expect(identical(tree.root.get<Constraint>(inRoot.id, 'constraint'), inRoot), isTrue);
      expect(identical(tree.root.get<Constraint>(inLeaf.id, 'constraint'), inLeaf), isTrue);
    });

    test('finds a composite by id, including nested ones', () {
      final tree = _Tree();

      expect(identical(tree.root.get<Composite>(tree.middle.id, 'composite'), tree.middle), isTrue);
      expect(identical(tree.root.get<Composite>(tree.leaf.id, 'composite'), tree.leaf), isTrue);
    });

    test('returns null for an id that is not in the composite', () {
      final tree = _Tree();
      final outside = _box();
      tree.root.add(_box());

      expect(tree.root.get<Body>(outside.id, 'body'), isNull);
      expect(tree.root.get<Body>(-1, 'body'), isNull);
      expect(tree.root.get<Constraint>(123456789, 'constraint'), isNull);
      expect(tree.root.get<Composite>(123456789, 'composite'), isNull);
    });

    test('only searches the collection named by the type', () {
      final tree = _Tree();
      final body = _box();
      tree.root.add(body);

      expect(tree.root.get<Constraint>(body.id, 'constraint'), isNull);
      expect(tree.root.get<Composite>(body.id, 'composite'), isNull);
      expect(tree.root.get<Body>(tree.middle.id, 'body'), isNull);
    });

    test('returns null for an unknown type name', () {
      final body = _box();
      final composite = Composite()..add(body);

      expect(composite.get<Body>(body.id, 'bodies'), isNull);
      expect(composite.get<Object>(body.id, ''), isNull);
    });

    test('does not find the composite itself', () {
      final composite = Composite();
      expect(composite.get<Composite>(composite.id, 'composite'), isNull);
    });
  });

  group('Composite.move', () {
    test('moves a single body to another composite', () {
      final a = _box();
      final b = _box(100);
      final from = Composite()..add([a, b]);
      final to = Composite();

      from.move(a, to);

      expect(from.bodies, [b]);
      expect(to.bodies, [a]);
    });

    test('moves a list of mixed objects and re-parents a moved composite', () {
      final a = _box();
      final b = _box(100);
      final constraint = Constraint(bodyA: a, bodyB: b);
      final child = Composite();
      final from = Composite()..add([a, b, constraint, child]);
      final to = Composite();

      from.move([a, constraint, child], to);

      expect(from.bodies, [b]);
      expect(from.constraints, isEmpty);
      expect(from.composites, isEmpty);
      expect(to.bodies, [a]);
      expect(to.constraints, [constraint]);
      expect(to.composites, [child]);
      expect(identical(child.parent, to), isTrue);
    });

    test('flags both composites as modified', () {
      final a = _box();
      final from = Composite()..add(a);
      final to = Composite();
      from.setModified(false);

      from.move(a, to);

      expect(from.isModified, isTrue);
      expect(to.isModified, isTrue);
    });

    test('passing the source composite\'s own bodies list moves every body', () {
      final a = _box();
      final b = _box(100);
      final from = Composite()..add([a, b]);
      final to = Composite();

      from.move(from.bodies, to);

      expect(from.bodies, isEmpty);
      expect(to.bodies, [a, b]);
    });
  });

  group('Composite.rebase', () {
    test('gives every body, constraint and child composite a new unique id', () {
      final tree = _Tree();
      final a = _box();
      final b = _box(100);
      final constraint = Constraint(bodyA: a, bodyB: b);
      tree.root.add([a, constraint]);
      tree.leaf.add(b);

      final objects = <MatterObject>[a, b, constraint, tree.middle, tree.leaf, tree.sibling];
      int idOf(MatterObject object) {
        if (object is Body) return object.id;
        if (object is Constraint) return object.id;
        return (object as Composite).id;
      }

      final before = [for (final object in objects) idOf(object)];
      final highest = before.reduce((x, y) => x > y ? x : y);

      tree.root.rebase();

      final after = [for (final object in objects) idOf(object)];
      expect(after.toSet(), hasLength(objects.length), reason: 'new ids must be unique: $after');
      for (var i = 0; i < objects.length; i++) {
        expect(after[i], isNot(before[i]));
        expect(after[i], greaterThan(highest), reason: 'ids must be fresh, not recycled');
      }
    });

    test('keeps the composite\'s own id and its structure', () {
      final tree = _Tree();
      final body = _box();
      tree.leaf.add(body);
      final ownId = tree.root.id;

      tree.root.rebase();

      expect(tree.root.id, ownId);
      expect(tree.root.allComposites(), [tree.middle, tree.sibling, tree.leaf]);
      expect(tree.root.allBodies(), [body]);
    });

    test('objects are found by their new id and no longer by their old one', () {
      final body = _box();
      final composite = Composite()..add(body);
      final oldId = body.id;

      composite.rebase();

      expect(identical(composite.get<Body>(body.id, 'body'), body), isTrue);
      expect(composite.get<Body>(oldId, 'body'), isNull);
    });

    test('flags the composite as modified', () {
      final composite = Composite()..add(_box());
      composite.setModified(false);

      composite.rebase();

      expect(composite.isModified, isTrue);
    });

    test('ids assigned after a rebase do not collide with the rebased ones', () {
      final body = _box();
      final composite = Composite()..add(body);

      composite.rebase();
      final fresh = _box();

      expect(fresh.id, isNot(body.id));
      expect(fresh.id, greaterThan(body.id));
    });
  });

  group('Composite.translate', () {
    test('moves every body, including those in child composites (Matter.js values)', () {
      final scene = _Scene();

      scene.root.translate(Vector(25, -15));

      // Matter.js: Composite.translate(root, {x: 25, y: -15}, true)
      _expectVector(scene.a.position, 125, 185);
      _expectVector(scene.b.position, 325, 85);
      _expectVector(scene.c.position, 425, 285);
      _expectPoints(scene.a.vertices, [85, 165, 165, 165, 165, 205, 85, 205]);
      _expectPoints(scene.b.vertices, [
        // x, y pairs
        308.50459293839333, 53.728582605326366, 356.2714173946736, 68.50459293839334,
        341.49540706160667, 116.27141739467365, 293.7285826053264, 101.49540706160666,
      ]);
      _expectPoints(scene.c.vertices, [395, 275, 455, 275, 455, 295, 395, 295]);
      _expectBounds(scene.a.bounds, 85, 165, 165, 205);
      _expectBounds(scene.b.bounds, 293.7285826053264, 53.728582605326366, 356.2714173946736, 116.27141739467365);
      _expectBounds(scene.c.bounds, 395, 275, 455, 295);
      expect(scene.b.angle, 0.3);
    });

    test('with recursive: false leaves child composites where they are (Matter.js values)', () {
      final scene = _Scene();

      scene.root.translate(Vector(25, -15), false);

      // Matter.js: Composite.translate(root, {x: 25, y: -15}, false)
      _expectVector(scene.a.position, 125, 185);
      _expectVector(scene.b.position, 325, 85);
      _expectVector(scene.c.position, 400, 300, tolerance: 0);
      _expectPoints(scene.c.vertices, [370, 290, 430, 290, 430, 310, 370, 310], tolerance: 0);
    });

    test('keeps the velocity of moving bodies (Matter.js values)', () {
      final body = Bodies.rectangle(100, 200, 80, 40);
      body.setVelocity(Vector(2, 1));
      final composite = Composite()..add(body);

      composite.translate(Vector(25, -15));

      // Matter.js: Body.setVelocity(a, {x: 2, y: 1}); Composite.translate(root, {x: 25, y: -15}, true)
      _expectVector(body.position, 125, 185);
      _expectVector(body.positionPrev, 123, 184);
      _expectVector(body.velocity, 2, 1);
      _expectBounds(body.bounds, 85, 165, 167, 206);
    });

    test('flags the composite as modified and leaves the translation vector alone', () {
      final scene = _Scene();
      final delta = Vector(25, -15);

      scene.root.translate(delta);

      expect(scene.root.isModified, isTrue);
      _expectVector(delta, 25, -15, tolerance: 0);
    });
  });

  group('Composite.rotate', () {
    test('orbits every body about the point and turns it by the same angle (Matter.js values)', () {
      final scene = _Scene();

      scene.root.rotate(0.6, Vector(200, 150));

      // Matter.js: Composite.rotate(root, 0.6, {x: 200, y: 150}, true)
      _expectVector(scene.a.position, 89.2343148392804, 134.80253340598037);
      _expectVector(scene.b.position, 310.7656851607196, 165.19746659401963);
      _expectVector(scene.c.position, 280.37075197268035, 386.7288369154588);
      expect(scene.a.angle, closeTo(0.6, 1e-12));
      expect(scene.b.angle, closeTo(0.8999999999999999, 1e-12));
      expect(scene.c.angle, closeTo(0.6, 1e-12));
      _expectPoints(scene.a.vertices, [
        // x, y pairs
        67.51373971079397, 95.71012217198539, 133.54058890356822, 140.8815200435882,
        110.9548899677668, 173.89494463997534, 44.92804077499256, 128.72354676837253,
      ]);
      _expectPoints(scene.b.vertices, [
        // x, y pairs
        314.8086086946401, 130.07404464656594, 345.8891071081733, 169.2403901279401,
        306.7227616267991, 200.32088854147332, 275.64226321326595, 161.15454306009917,
      ]);
      _expectPoints(scene.c.vertices, [
        // x, y pairs
        261.2571082593404, 361.53620656451096, 310.77724515392106, 395.4147549682131,
        299.4843956860203, 411.9214672664067, 249.96425879143965, 378.04291886270454,
      ]);
      _expectBounds(scene.a.bounds, 44.92804077499256, 95.71012217198539, 133.54058890356822, 173.89494463997534);
      _expectBounds(scene.c.bounds, 249.96425879143965, 361.53620656451096, 310.77724515392106, 411.9214672664067);
    });

    test('does not give the bodies any linear or angular velocity', () {
      final scene = _Scene();

      scene.root.rotate(0.6, Vector(200, 150));

      for (final body in [scene.a, scene.b, scene.c]) {
        _expectVector(body.positionPrev, body.position.x, body.position.y, tolerance: 1e-12);
        expect(body.anglePrev, closeTo(body.angle, 1e-12));
      }
    });

    test('with recursive: false leaves child composites where they are (Matter.js values)', () {
      final scene = _Scene();

      scene.root.rotate(0.6, Vector(200, 150), false);

      // Matter.js: Composite.rotate(root, 0.6, {x: 200, y: 150}, false)
      _expectVector(scene.a.position, 89.2343148392804, 134.80253340598037);
      expect(scene.a.angle, closeTo(0.6, 1e-12));
      _expectVector(scene.c.position, 400, 300, tolerance: 0);
      expect(scene.c.angle, 0);
    });

    test('keeps every body at the same distance from the pivot and preserves mass', () {
      final scene = _Scene();
      final pivot = Vector(200, 150);
      final before = [for (final body in scene.root.allBodies()) Vector.distance(body.position, pivot)];

      scene.root.rotate(2.5, pivot);

      final bodies = scene.root.allBodies();
      for (var i = 0; i < bodies.length; i++) {
        expect(Vector.distance(bodies[i].position, pivot), closeTo(before[i], _eps));
      }
      expect(scene.a.mass, closeTo(3.2, _eps));
      expect(scene.root.isModified, isTrue);
      _expectVector(pivot, 200, 150, tolerance: 0);
    });
  });

  group('Composite.scale', () {
    test('scales sizes, spacing, mass and inertia from the point (Matter.js values)', () {
      final scene = _Scene();

      scene.root.scale(1.5, 0.75, Vector(200, 150));

      // Matter.js: Composite.scale(root, 1.5, 0.75, {x: 200, y: 150}, true)
      _expectVector(scene.a.position, 50, 187.5);
      _expectVector(scene.b.position, 350, 112.5);
      _expectVector(scene.c.position, 500, 262.5);
      _expectPoints(scene.a.vertices, [-10, 172.5, 110, 172.5, 110, 202.5, -10, 202.5]);
      _expectPoints(scene.b.vertices, [
        // x, y pairs
        325.25688940759, 89.04643695399477, 396.90712609201046, 100.12844470379501,
        374.74311059241, 135.95356304600523, 303.09287390798954, 124.871555296205,
      ]);
      _expectPoints(scene.c.vertices, [455, 255, 545, 255, 545, 270, 455, 270]);

      expect(scene.a.area, closeTo(3600, 1e-8));
      expect(scene.b.area, closeTo(2812.499999999999, 1e-8));
      expect(scene.c.area, closeTo(1350, 1e-8));
      expect(scene.a.mass, closeTo(3.6, 1e-11));
      expect(scene.b.mass, closeTo(2.812499999999999, 1e-11));
      expect(scene.c.mass, closeTo(1.35, 1e-11));
      expect(scene.a.inertia, closeTo(18360, 1e-7));
      expect(scene.b.inertia, closeTo(6591.796874999998, 1e-7));
      expect(scene.c.inertia, closeTo(3746.25, 1e-7));

      _expectBounds(scene.a.bounds, -10, 172.5, 110, 202.5);
      _expectBounds(scene.b.bounds, 303.09287390798954, 89.04643695399477, 396.90712609201046, 135.95356304600523);
      _expectBounds(scene.c.bounds, 455, 255, 545, 270);
    });

    test('uniform scaling from the origin doubles positions and quadruples areas (Matter.js values)', () {
      final scene = _Scene();

      scene.root.scale(2, 2, Vector(0, 0));

      // Matter.js: Composite.scale(root, 2, 2, {x: 0, y: 0}, true)
      _expectVector(scene.a.position, 200, 400);
      _expectVector(scene.b.position, 600, 200);
      _expectVector(scene.c.position, 800, 600);
      expect(scene.a.area, closeTo(12800, 1e-8));
      expect(scene.b.area, closeTo(10000, 1e-8));
      expect(scene.c.area, closeTo(4800, 1e-8));
      expect(scene.a.inertia, closeTo(136533.33333333334, 1e-6));
      expect(scene.b.inertia, closeTo(66666.66666666642, 1e-6));
      expect(scene.c.inertia, closeTo(25599.999999999996, 1e-6));
      _expectPoints(scene.a.vertices, [120, 360, 280, 360, 280, 440, 120, 440]);
      _expectBounds(scene.c.bounds, 740, 580, 860, 620);
    });

    test('does not give the bodies any velocity', () {
      final scene = _Scene();

      scene.root.scale(1.5, 0.75, Vector(200, 150));

      for (final body in [scene.a, scene.b, scene.c]) {
        _expectVector(body.positionPrev, body.position.x, body.position.y, tolerance: 1e-12);
      }
    });

    test('with recursive: false leaves child composites untouched', () {
      final scene = _Scene();

      scene.root.scale(2, 2, Vector(0, 0), false);

      _expectVector(scene.a.position, 200, 400);
      _expectVector(scene.c.position, 400, 300, tolerance: 0);
      expect(scene.c.area, closeTo(1200, _eps));
    });

    test('a circle in a uniformly scaled composite stays a circle with the scaled radius', () {
      final circle = Bodies.circle(100, 50, 20);
      final composite = Composite()..add(circle);

      composite.scale(1.5, 1.5, Vector(0, 0));

      expect(circle.isCircle, isTrue);
      expect(circle.circleRadius, closeTo(30, 1e-12));
      _expectVector(circle.position, 150, 75);
      _expectBounds(circle.bounds, 120, 45, 180, 105);
    });

    test('flags the composite as modified and leaves the point alone', () {
      final scene = _Scene();
      final point = Vector(200, 150);

      scene.root.scale(1.5, 0.75, point);

      expect(scene.root.isModified, isTrue);
      _expectVector(point, 200, 150, tolerance: 0);
    });
  });

  group('Composite.bounds', () {
    test('is the union of the bounds of every body, nested ones included (Matter.js values)', () {
      final scene = _Scene();

      // Matter.js: Composite.bounds(root)
      _expectBounds(scene.root.bounds(), 60, 68.72858260532637, 430, 310);
      _expectBounds(scene.child.bounds(), 370, 290, 430, 310);
    });

    test('follows the bodies after translate, rotate and scale (Matter.js values)', () {
      // Matter.js: Composite.bounds(root) after Composite.translate(root, {x: 25, y: -15}, true)
      final translated = _Scene()..root.translate(Vector(25, -15));
      _expectBounds(translated.root.bounds(), 85, 53.728582605326366, 455, 295);

      // Matter.js: ...after Composite.rotate(root, 0.6, {x: 200, y: 150}, true)
      final rotated = _Scene()..root.rotate(0.6, Vector(200, 150));
      _expectBounds(rotated.root.bounds(), 44.92804077499256, 95.71012217198539, 345.8891071081733, 411.9214672664067);

      // Matter.js: ...after Composite.scale(root, 1.5, 0.75, {x: 200, y: 150}, true)
      final scaled = _Scene()..root.scale(1.5, 0.75, Vector(200, 150));
      _expectBounds(scaled.root.bounds(), -10, 89.04643695399477, 545, 270);
    });

    test('of a single body equals that body\'s bounds without aliasing them', () {
      final body = Bodies.rectangle(100, 200, 80, 40);
      final composite = Composite()..add(body);

      final bounds = composite.bounds();
      _expectBounds(bounds, 60, 180, 140, 220);

      bounds.min.x = -999;
      bounds.max.y = 999;
      _expectBounds(body.bounds, 60, 180, 140, 220);
    });

    test('uses the exact extent of circles', () {
      final composite = Composite()..add([Bodies.circle(0, 0, 10), Bodies.circle(100, 50, 25)]);

      _expectBounds(composite.bounds(), -10, -10, 125, 75, tolerance: 0);
    });

    test('returns a fresh object on every call', () {
      final scene = _Scene();
      expect(identical(scene.root.bounds(), scene.root.bounds()), isFalse);
    });

    test('of an empty composite contains no point and overlaps nothing', () {
      final bounds = Composite().bounds();

      // Matter.js: Composite.bounds(Composite.create()) -> min (Infinity, Infinity), max (-Infinity, -Infinity),
      // and Bounds.contains(bounds, {x: 0, y: 0}) -> false
      expect(bounds.contains(Vector(0, 0)), isFalse);
      expect(bounds.overlaps(Bounds.fromLTRB(-10, -10, 10, 10)), isFalse);
    });
  });

  group('Composite.isModified', () {
    test('adding a body flags the composite and all of its ancestors', () {
      final tree = _Tree();

      tree.leaf.add(_box());

      expect(tree.leaf.isModified, isTrue);
      expect(tree.middle.isModified, isTrue);
      expect(tree.root.isModified, isTrue);
      expect(tree.sibling.isModified, isFalse, reason: 'siblings are not affected');
    });

    test('adding to a parent does not flag its children', () {
      final tree = _Tree();

      tree.root.add(_box());

      expect(tree.root.isModified, isTrue);
      expect(tree.middle.isModified, isFalse);
      expect(tree.leaf.isModified, isFalse);
    });

    test('adding a constraint or a composite propagates the same way', () {
      final withConstraint = _Tree();
      withConstraint.leaf.add(Constraint(bodyA: _box(), pointB: Vector(0, 0)));
      expect(withConstraint.root.isModified, isTrue);

      final withComposite = _Tree();
      withComposite.leaf.add(Composite());
      expect(withComposite.leaf.isModified, isTrue);
      expect(withComposite.root.isModified, isTrue);
    });

    test('removing a body, constraint or composite flags the composite and its ancestors', () {
      final tree = _Tree();
      final body = _box();
      final constraint = Constraint(bodyA: body, pointB: Vector(0, 0));
      final extra = Composite();
      tree.leaf.add([body, constraint, extra]);

      for (final MatterObject object in [body, constraint, extra]) {
        tree.root.setModified(false, false, true);

        tree.leaf.remove(object);

        expect(tree.leaf.isModified, isTrue, reason: 'removing a ${object.type}');
        expect(tree.middle.isModified, isTrue, reason: 'removing a ${object.type}');
        expect(tree.root.isModified, isTrue, reason: 'removing a ${object.type}');
        expect(tree.sibling.isModified, isFalse, reason: 'removing a ${object.type}');
      }
    });

    test('a deep remove flags the composite that actually held the object', () {
      final tree = _Tree();
      final body = _box();
      tree.leaf.add(body);
      tree.root.setModified(false, false, true);

      tree.root.remove(body, true);

      expect(tree.leaf.isModified, isTrue);
      expect(tree.root.isModified, isTrue);
    });

    test('setModified(value) changes only the composite itself', () {
      final tree = _Tree();

      tree.middle.setModified(true);

      expect(tree.middle.isModified, isTrue);
      expect(tree.root.isModified, isFalse);
      expect(tree.leaf.isModified, isFalse);
    });

    test('setModified(value, true) also updates every ancestor', () {
      final tree = _Tree();

      tree.leaf.setModified(true, true);

      expect(tree.leaf.isModified, isTrue);
      expect(tree.middle.isModified, isTrue);
      expect(tree.root.isModified, isTrue);
      expect(tree.sibling.isModified, isFalse);
    });

    test('setModified(value, false, true) also updates every descendant', () {
      final tree = _Tree();

      tree.root.setModified(true, false, true);

      expect(tree.root.isModified, isTrue);
      expect(tree.middle.isModified, isTrue);
      expect(tree.leaf.isModified, isTrue);
      expect(tree.sibling.isModified, isTrue);

      tree.middle.setModified(false, false, true);

      expect(tree.middle.isModified, isFalse);
      expect(tree.leaf.isModified, isFalse);
      expect(tree.root.isModified, isTrue, reason: 'ancestors are untouched without updateParents');
      expect(tree.sibling.isModified, isTrue);
    });

    test('the engine clears the flag once it has processed the change', () {
      final engine = Engine();
      final child = Composite();
      engine.world.add(child);
      child.add(_box());
      expect(engine.world.isModified, isTrue);

      engine.update();

      expect(engine.world.isModified, isFalse);
      expect(child.isModified, isFalse);
    });
  });

  group('Composite events', () {
    test('add fires beforeAdd then afterAdd with the object, the event name and the source', () {
      final composite = Composite();
      final body = _box();
      final log = <String>[];
      final events = <Map<String, dynamic>>[];
      composite.on('beforeAdd', (event) {
        log.add('beforeAdd (in composite: ${composite.bodies.contains(body)})');
        events.add(event);
      });
      composite.on('afterAdd', (event) {
        log.add('afterAdd (in composite: ${composite.bodies.contains(body)})');
        events.add(event);
      });

      composite.add(body);

      expect(log, ['beforeAdd (in composite: false)', 'afterAdd (in composite: true)']);
      expect(identical(events[0]['object'], body), isTrue);
      expect(identical(events[1]['object'], body), isTrue);
      expect(events[0]['name'], 'beforeAdd');
      expect(events[1]['name'], 'afterAdd');
      expect(identical(events[0]['source'], composite), isTrue);
      expect(identical(events[1]['source'], composite), isTrue);
    });

    test('remove fires beforeRemove then afterRemove with the object', () {
      final body = _box();
      final composite = Composite()..add(body);
      final log = <String>[];
      final events = <Map<String, dynamic>>[];
      composite.on('beforeRemove', (event) {
        log.add('beforeRemove (in composite: ${composite.bodies.contains(body)})');
        events.add(event);
      });
      composite.on('afterRemove', (event) {
        log.add('afterRemove (in composite: ${composite.bodies.contains(body)})');
        events.add(event);
      });

      composite.remove(body);

      expect(log, ['beforeRemove (in composite: true)', 'afterRemove (in composite: false)']);
      expect(identical(events[0]['object'], body), isTrue);
      expect(identical(events[1]['object'], body), isTrue);
      expect(events[0]['name'], 'beforeRemove');
      expect(events[1]['name'], 'afterRemove');
      expect(identical(events[1]['source'], composite), isTrue);
    });

    test('the payload is the constraint or the composite when those are added or removed', () {
      final composite = Composite();
      final constraint = Constraint(bodyA: _box(), pointB: Vector(0, 0));
      final child = Composite();
      final seen = <String>[];
      final objects = <Object?>[];
      composite.on('afterAdd afterRemove', (event) {
        seen.add(event['name'] as String);
        objects.add(event['object']);
      });

      composite.add(constraint);
      composite.add(child);
      composite.remove(constraint);
      composite.remove(child);

      expect(seen, ['afterAdd', 'afterAdd', 'afterRemove', 'afterRemove']);
      expect(identical(objects[0], constraint), isTrue);
      expect(identical(objects[1], child), isTrue);
      expect(identical(objects[2], constraint), isTrue);
      expect(identical(objects[3], child), isTrue);
    });

    test('adding a list reports every object once, each as its own event', () {
      final composite = Composite();
      final a = _box();
      final b = _box(100);
      final constraint = Constraint(bodyA: a, bodyB: b);
      final before = <Object?>[];
      final after = <Object?>[];
      composite.on('beforeAdd', (event) => before.add(event['object']));
      composite.on('afterAdd', (event) => after.add(event['object']));

      composite.add([
        a,
        [b, constraint],
      ]);

      expect(before, [a, b, constraint]);
      expect(after, [a, b, constraint]);
    });

    test('removing a list reports every object once, each as its own event', () {
      final a = _box();
      final b = _box(100);
      final composite = Composite()..add([a, b]);
      final before = <Object?>[];
      final after = <Object?>[];
      composite.on('beforeRemove', (event) => before.add(event['object']));
      composite.on('afterRemove', (event) => after.add(event['object']));

      composite.remove([a, b]);

      expect(before, [a, b]);
      expect(after, [a, b]);
    });

    test('events fire on the composite that was called, not on its parent', () {
      final tree = _Tree();
      var onRoot = 0;
      var onLeaf = 0;
      tree.root.on('beforeAdd afterAdd', (event) => onRoot++);
      tree.leaf.on('beforeAdd afterAdd', (event) => onLeaf++);

      tree.leaf.add(_box());

      expect(onLeaf, 2);
      expect(onRoot, 0);
    });

    test('move fires the remove events on the source and the add events on the destination', () {
      final body = _box();
      final from = Composite()..add(body);
      final to = Composite();
      final log = <String>[];
      from.on('beforeRemove afterRemove beforeAdd afterAdd', (event) => log.add('from:${event['name']}'));
      to.on('beforeRemove afterRemove beforeAdd afterAdd', (event) => log.add('to:${event['name']}'));

      from.move(body, to);

      expect(log, ['from:beforeRemove', 'from:afterRemove', 'to:beforeAdd', 'to:afterAdd']);
    });

    test('a listener removed with off() is no longer called', () {
      final composite = Composite();
      var calls = 0;
      void listener(Map<String, dynamic> event) => calls++;
      composite.on('afterAdd', listener);
      composite.add(_box());
      expect(calls, 1);

      composite.off('afterAdd', listener);
      composite.add(_box());

      expect(calls, 1);
      expect(composite.hasListeners('afterAdd'), isFalse);
    });

    test('a listener may add another object without disturbing the first add', () {
      final composite = Composite();
      final first = _box();
      final second = _box(100);
      composite.on('afterAdd', (event) {
        if (identical(event['object'], first)) composite.add(second);
      });

      composite.add(first);

      expect(composite.bodies, [first, second]);
    });
  });

  group('World', () {
    test('World() is a Composite labelled "World"', () {
      final world = World();

      expect(world, isA<Composite>());
      expect(world.label, 'World');
      expect(world.type, 'composite');
      expect(world.bodies, isEmpty);
      expect(world.constraints, isEmpty);
      expect(world.composites, isEmpty);
      expect(world.parent, isNull);
      expect(world.isModified, isFalse);
    });

    test('World.create() is a World labelled "World"', () {
      final world = World.create();

      expect(world, isA<World>());
      expect(world, isA<Composite>());
      expect(world.label, 'World');
      expect(world.bodies, isEmpty);
    });

    test('World.create() applies the given options', () {
      final body = _box();
      final world = World.create(CompositeOptions(id: 424242, label: 'Level 1', bodies: [body], isModified: true));

      expect(world.id, 424242);
      expect(world.label, 'Level 1');
      expect(world.bodies, [body]);
      expect(world.isModified, isTrue);
    });

    test('behaves like any other composite', () {
      final world = World();
      final body = _box();
      final child = Composite();

      final result = world.add([body, child]);

      expect(identical(result, world), isTrue);
      expect(world.allBodies(), [body]);
      expect(identical(child.parent, world), isTrue);
      expect(identical(world.get<Body>(body.id, 'body'), body), isTrue);

      world.clear();
      expect(world.allBodies(), isEmpty);
    });

    test('can be handed to an engine, which then simulates its bodies', () {
      final world = World();
      final body = _box();
      world.add(body);
      final engine = Engine(world: world);

      engine.update();

      expect(identical(engine.world, world), isTrue);
      expect(body.position.y, greaterThan(0));
    });

    test('the world an engine creates for itself is a Composite labelled "World"', () {
      final engine = Engine.create();

      expect(engine.world, isA<Composite>());
      expect(engine.world.label, 'World');
      expect(engine.world.allBodies(), isEmpty);
    });
  });
}
