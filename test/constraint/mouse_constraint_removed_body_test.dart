import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  group('MouseConstraint when the dragged body leaves the world', () {
    ({Engine engine, Body box, MouseConstraint mouse}) dragging() {
      final engine = Engine.create()..gravity.y = 0;
      final box = Bodies.rectangle(100, 100, 40, 40);
      engine.world.add(box);
      final mouse = MouseConstraint(engine.world);
      expect(mouse.startDrag(Vector(100, 100)), isTrue);
      mouse.updateDrag(Vector(300, 200));
      for (int i = 0; i < 5; i++) {
        engine.update();
      }
      return (engine: engine, box: box, mouse: mouse);
    }

    test('world.remove(body) ends the drag at once and takes the grip out of the world', () {
      final scene = dragging();
      final List<Body> released = [];
      scene.mouse.onEndDrag = released.add;

      scene.engine.world.remove(scene.box);

      expect(scene.mouse.isDragging, isFalse);
      expect(scene.mouse.body, isNull);
      expect(released, [scene.box]);
      expect(scene.engine.world.allConstraints(), isEmpty);
    });

    test('the removed body is not pulled about while it is gone, and comes back in one piece', () {
      final scene = dragging();
      final Body box = scene.box;

      scene.engine.world.remove(box);
      final Vector whereItLeft = Vector(box.position.x, box.position.y);
      for (int i = 0; i < 60; i++) {
        scene.engine.update();
      }

      expect(box.position.x, whereItLeft.x);
      expect(box.position.y, whereItLeft.y);
      expect(box.constraintImpulse.x, 0);
      expect(box.constraintImpulse.y, 0);
      expect(box.constraintImpulse.angle, 0);
      // The outline is still where the body is (the grip used to drag the position away from the vertices).
      expect(Vector.distance(Vertices.centre(box.vertices), box.position), lessThan(1e-6));

      // Put back, it carries on from where it was without a jump.
      box.setVelocity(Vector(0, 0));
      scene.engine.world.add(box);
      scene.engine.update();
      expect(Vector.distance(box.position, whereItLeft), lessThan(1e-6));
    });

    test('removing something else leaves the drag alone', () {
      final scene = dragging();
      final other = Bodies.rectangle(400, 400, 20, 20);
      scene.engine.world.add(other);

      scene.engine.world.remove(other);

      expect(scene.mouse.isDragging, isTrue);
      expect(scene.engine.world.allConstraints(), [scene.mouse.constraint]);
    });

    test('removing the composite that holds the body ends the drag', () {
      final engine = Engine.create()..gravity.y = 0;
      final group = Composite.create();
      final box = Bodies.rectangle(100, 100, 40, 40);
      group.add(box);
      engine.world.add(group);
      final mouse = MouseConstraint(engine.world)..startDrag(Vector(100, 100));
      expect(mouse.isDragging, isTrue);

      engine.world.remove(group);

      expect(mouse.isDragging, isFalse);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('a removal the world does not announce is caught by releaseIfBodyRemoved and by updateDrag', () {
      final engine = Engine.create()..gravity.y = 0;
      final group = Composite.create();
      final boxA = Bodies.rectangle(100, 100, 40, 40);
      final boxB = Bodies.rectangle(300, 100, 40, 40);
      group.add([boxA, boxB]);
      engine.world.add(group);
      final mouse = MouseConstraint(engine.world);

      mouse.startDrag(Vector(100, 100));
      group.remove(boxA); // the child composite fires the event, not the world
      expect(mouse.isDragging, isTrue);
      expect(mouse.releaseIfBodyRemoved(), isTrue);
      expect(mouse.isDragging, isFalse);
      expect(mouse.releaseIfBodyRemoved(), isFalse);

      mouse.startDrag(Vector(300, 100));
      group.clear();
      mouse.updateDrag(Vector(320, 120));
      expect(mouse.isDragging, isFalse);
      expect(engine.world.allConstraints(), isEmpty);
    });

    test('the world listener is gone once the drag is over', () {
      final scene = dragging();
      expect(scene.engine.world.hasListeners('afterRemove'), isTrue);

      scene.mouse.endDrag();

      expect(scene.engine.world.hasListeners('afterRemove'), isFalse);
    });
  });
}
