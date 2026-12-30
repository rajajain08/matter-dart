import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void _expectTransform(
  WorldTransform transform, {
  required double scaleX,
  required double scaleY,
  required double offsetX,
  required double offsetY,
  String? reason,
}) {
  expect(transform.scaleX, closeTo(scaleX, 1e-9), reason: '${reason ?? ''} scaleX');
  expect(transform.scaleY, closeTo(scaleY, 1e-9), reason: '${reason ?? ''} scaleY');
  expect(transform.offsetX, closeTo(offsetX, 1e-9), reason: '${reason ?? ''} offsetX');
  expect(transform.offsetY, closeTo(offsetY, 1e-9), reason: '${reason ?? ''} offsetY');
}

void main() {
  group('WorldTransform.fit, an 800 x 600 world in a 400 x 400 widget', () {
    WorldTransform fit(BoxFit boxFit) {
      return WorldTransform.fit(size: const Size(400, 400), worldWidth: 800, worldHeight: 600, fit: boxFit);
    }

    test('fill stretches each axis separately and has no offset', () {
      _expectTransform(fit(BoxFit.fill), scaleX: 0.5, scaleY: 400 / 600, offsetX: 0, offsetY: 0);
    });

    test('contain uses the smaller scale and letterboxes top and bottom', () {
      // 800 x 600 at half size is 400 x 300, centred vertically: 50 above and below.
      _expectTransform(fit(BoxFit.contain), scaleX: 0.5, scaleY: 0.5, offsetX: 0, offsetY: 50);
    });

    test('cover uses the larger scale and crops left and right', () {
      // At scale 2/3 the world is 533.3 x 400: 66.7 hangs off each side.
      _expectTransform(fit(BoxFit.cover), scaleX: 2 / 3, scaleY: 2 / 3, offsetX: -200 / 3, offsetY: 0);
    });

    test('fitWidth matches the width exactly', () {
      _expectTransform(fit(BoxFit.fitWidth), scaleX: 0.5, scaleY: 0.5, offsetX: 0, offsetY: 50);
    });

    test('fitHeight matches the height exactly', () {
      _expectTransform(fit(BoxFit.fitHeight), scaleX: 2 / 3, scaleY: 2 / 3, offsetX: -200 / 3, offsetY: 0);
    });

    test('none keeps one world unit per pixel and centres the world', () {
      _expectTransform(fit(BoxFit.none), scaleX: 1, scaleY: 1, offsetX: -200, offsetY: -100);
    });

    test('scaleDown shrinks like contain when the world is larger than the widget', () {
      _expectTransform(fit(BoxFit.scaleDown), scaleX: 0.5, scaleY: 0.5, offsetX: 0, offsetY: 50);
    });

    test('the default fit is fill', () {
      final transform = WorldTransform.fit(size: const Size(400, 400), worldWidth: 800, worldHeight: 600);
      _expectTransform(transform, scaleX: 0.5, scaleY: 400 / 600, offsetX: 0, offsetY: 0);
    });
  });

  group('WorldTransform.fit, an 800 x 600 world in a 2000 x 900 widget', () {
    WorldTransform fit(BoxFit boxFit) {
      return WorldTransform.fit(size: const Size(2000, 900), worldWidth: 800, worldHeight: 600, fit: boxFit);
    }

    test('fill', () {
      _expectTransform(fit(BoxFit.fill), scaleX: 2.5, scaleY: 1.5, offsetX: 0, offsetY: 0);
    });

    test('contain pillarboxes left and right', () {
      // 800 x 600 at 1.5 is 1200 x 900: 400 spare on each side.
      _expectTransform(fit(BoxFit.contain), scaleX: 1.5, scaleY: 1.5, offsetX: 400, offsetY: 0);
    });

    test('cover crops top and bottom', () {
      // 800 x 600 at 2.5 is 2000 x 1500: 300 hangs off the top and the bottom.
      _expectTransform(fit(BoxFit.cover), scaleX: 2.5, scaleY: 2.5, offsetX: 0, offsetY: -300);
    });

    test('fitWidth and fitHeight', () {
      _expectTransform(fit(BoxFit.fitWidth), scaleX: 2.5, scaleY: 2.5, offsetX: 0, offsetY: -300);
      _expectTransform(fit(BoxFit.fitHeight), scaleX: 1.5, scaleY: 1.5, offsetX: 400, offsetY: 0);
    });

    test('none centres the unscaled world', () {
      _expectTransform(fit(BoxFit.none), scaleX: 1, scaleY: 1, offsetX: 600, offsetY: 150);
    });

    test('scaleDown never enlarges: it behaves like none when the world already fits', () {
      _expectTransform(fit(BoxFit.scaleDown), scaleX: 1, scaleY: 1, offsetX: 600, offsetY: 150);
    });
  });

  group('WorldTransform.fit agrees with Flutter\'s own applyBoxFit', () {
    test('for every BoxFit and a range of world and widget shapes', () {
      const worlds = [Size(800, 600), Size(300, 900), Size(100, 100), Size(1234.5, 77.25)];
      const widgets = [Size(400, 400), Size(2000, 900), Size(50, 700), Size(333.3, 111.1)];

      for (final boxFit in BoxFit.values) {
        for (final world in worlds) {
          for (final widget in widgets) {
            final String where = '$boxFit, world $world in widget $widget:';
            final transform = WorldTransform.fit(
              size: widget,
              worldWidth: world.width,
              worldHeight: world.height,
              fit: boxFit,
            );

            // Flutter maps a centred `source` part of the world onto a centred `destination` part of the widget.
            final FittedSizes fitted = applyBoxFit(boxFit, world, widget);
            expect(
              transform.scaleX,
              closeTo(fitted.destination.width / fitted.source.width, 1e-9),
              reason: '$where scaleX',
            );
            expect(
              transform.scaleY,
              closeTo(fitted.destination.height / fitted.source.height, 1e-9),
              reason: '$where scaleY',
            );

            // The centre of the world always lands on the centre of the widget.
            final Offset centre = transform.toLocal(Vector(world.width / 2, world.height / 2));
            expect(centre.dx, closeTo(widget.width / 2, 1e-9), reason: '$where centre x');
            expect(centre.dy, closeTo(widget.height / 2, 1e-9), reason: '$where centre y');
          }
        }
      }
    });
  });

  group('worldLeft / worldTop', () {
    test('the world rectangle starting at (worldLeft, worldTop) is what gets fitted', () {
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        worldLeft: 100,
        worldTop: -50,
        fit: BoxFit.contain,
      );

      _expectTransform(transform, scaleX: 0.5, scaleY: 0.5, offsetX: -50, offsetY: 75);
      // The top-left of the visible world maps to the top-left of the letterboxed area...
      final Offset topLeft = transform.toLocal(Vector(100, -50));
      expect(topLeft.dx, closeTo(0, 1e-9));
      expect(topLeft.dy, closeTo(50, 1e-9));
      // ...its bottom-right to the bottom-right...
      final Offset bottomRight = transform.toLocal(Vector(900, 550));
      expect(bottomRight.dx, closeTo(400, 1e-9));
      expect(bottomRight.dy, closeTo(350, 1e-9));
      // ...and the world origin is off to the side.
      final Offset origin = transform.toLocal(Vector(0, 0));
      expect(origin.dx, closeTo(-50, 1e-9));
      expect(origin.dy, closeTo(75, 1e-9));
    });

    test('scrolling the world by (dx, dy) moves everything by -(dx, dy) * scale on screen', () {
      WorldTransform at(double left, double top) {
        return WorldTransform.fit(
          size: const Size(400, 300),
          worldWidth: 800,
          worldHeight: 600,
          worldLeft: left,
          worldTop: top,
        );
      }

      final Vector point = Vector(250, 125);
      final Offset before = at(0, 0).toLocal(point);
      final Offset after = at(60, -20).toLocal(point);

      expect(after.dx - before.dx, closeTo(-60 * 0.5, 1e-9));
      expect(after.dy - before.dy, closeTo(20 * 0.5, 1e-9));
    });

    test('with every BoxFit the centre of the offset world rectangle is at the centre of the widget', () {
      for (final boxFit in BoxFit.values) {
        final transform = WorldTransform.fit(
          size: const Size(640, 360),
          worldWidth: 300,
          worldHeight: 500,
          worldLeft: 1000,
          worldTop: 2000,
          fit: boxFit,
        );
        final Offset centre = transform.toLocal(Vector(1150, 2250));
        expect(centre.dx, closeTo(320, 1e-9), reason: '$boxFit');
        expect(centre.dy, closeTo(180, 1e-9), reason: '$boxFit');
      }
    });
  });

  group('toWorld / toLocal', () {
    test('toLocal scales then offsets; toWorld is its exact inverse', () {
      const transform = WorldTransform(scaleX: 2, scaleY: 0.5, offsetX: 10, offsetY: -20);

      final Offset local = transform.toLocal(Vector(30, 40));
      expect(local.dx, 70);
      expect(local.dy, 0);

      final Vector world = transform.toWorld(const Offset(70, 0));
      expect(world.x, 30);
      expect(world.y, 40);
    });

    test('toWorld(toLocal(p)) returns p for every BoxFit, including scrolled and non-uniform transforms', () {
      final random = math.Random(8);
      for (final boxFit in BoxFit.values) {
        final transform = WorldTransform.fit(
          size: const Size(413, 297),
          worldWidth: 800,
          worldHeight: 350,
          worldLeft: -120,
          worldTop: 45,
          fit: boxFit,
        );
        for (int i = 0; i < 50; i++) {
          final point = Vector(random.nextDouble() * 4000 - 2000, random.nextDouble() * 4000 - 2000);

          final Vector back = transform.toWorld(transform.toLocal(point));

          expect(back.x, closeTo(point.x, 1e-9), reason: '$boxFit');
          expect(back.y, closeTo(point.y, 1e-9), reason: '$boxFit');
        }
      }
    });

    test('toLocal(toWorld(o)) returns o', () {
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.cover,
      );
      const offset = Offset(123.25, 377.5);

      final Offset back = transform.toLocal(transform.toWorld(offset));

      expect(back.dx, closeTo(offset.dx, 1e-9));
      expect(back.dy, closeTo(offset.dy, 1e-9));
    });

    test('the centre of the widget is the centre of the world for an 800 x 600 world contained in 400 x 400', () {
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.contain,
      );

      final Vector centre = transform.toWorld(const Offset(200, 200));
      expect(centre.x, closeTo(400, 1e-9));
      expect(centre.y, closeTo(300, 1e-9));

      // A point in the top letterbox band is above the world (negative y).
      final Vector above = transform.toWorld(const Offset(200, 25));
      expect(above.x, closeTo(400, 1e-9));
      expect(above.y, closeTo(-50, 1e-9));
    });
  });

  group('degenerate input', () {
    bool isFiniteTransform(WorldTransform transform) {
      return transform.scaleX.isFinite &&
          transform.scaleY.isFinite &&
          transform.offsetX.isFinite &&
          transform.offsetY.isFinite &&
          transform.scaleX != 0 &&
          transform.scaleY != 0;
    }

    test('an empty widget size gives a usable identity-scale transform for every BoxFit', () {
      for (final boxFit in BoxFit.values) {
        for (final size in const [Size.zero, Size(0, 300), Size(400, 0), Size(-10, 50)]) {
          final transform = WorldTransform.fit(size: size, worldWidth: 800, worldHeight: 600, fit: boxFit);

          expect(isFiniteTransform(transform), isTrue, reason: '$boxFit in $size');
          final Vector world = transform.toWorld(const Offset(10, 20));
          expect(world.x.isFinite && world.y.isFinite, isTrue, reason: '$boxFit in $size');
          final Offset local = transform.toLocal(Vector(10, 20));
          expect(local.dx.isFinite && local.dy.isFinite, isTrue, reason: '$boxFit in $size');
        }
      }
    });

    test('a world with zero or negative width or height gives a usable transform for every BoxFit', () {
      for (final boxFit in BoxFit.values) {
        for (final world in const [Size(0, 600), Size(800, 0), Size(0, 0), Size(-5, 600), Size(800, -1)]) {
          final transform = WorldTransform.fit(
            size: const Size(400, 400),
            worldWidth: world.width,
            worldHeight: world.height,
            fit: boxFit,
          );

          expect(isFiniteTransform(transform), isTrue, reason: '$boxFit, world $world');
          final Vector point = transform.toWorld(const Offset(10, 20));
          expect(point.x.isFinite && point.y.isFinite, isTrue, reason: '$boxFit, world $world');
        }
      }
    });

    test('the fallback transform still honours worldLeft / worldTop', () {
      final transform = WorldTransform.fit(
        size: Size.zero,
        worldWidth: 800,
        worldHeight: 600,
        worldLeft: 30,
        worldTop: 40,
      );

      _expectTransform(transform, scaleX: 1, scaleY: 1, offsetX: -30, offsetY: -40);
      final Vector world = transform.toWorld(Offset.zero);
      expect(world.x, 30);
      expect(world.y, 40);
    });

    test('a very small widget still gives finite, invertible numbers', () {
      final transform = WorldTransform.fit(
        size: const Size(0.001, 0.001),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.contain,
      );

      expect(isFiniteTransform(transform), isTrue);
      final Vector back = transform.toWorld(transform.toLocal(Vector(400, 300)));
      expect(back.x, closeTo(400, 1e-6));
      expect(back.y, closeTo(300, 1e-6));
    });
  });

  group('conversion extensions', () {
    test('Vector.toOffset and Offset.toVector convert both ways', () {
      final Offset offset = Vector(3.5, -2).toOffset();
      expect(offset, const Offset(3.5, -2));

      final Vector vector = const Offset(7, 8.25).toVector();
      expect(vector.x, 7);
      expect(vector.y, 8.25);
    });

    test('Bounds.toRect keeps the four edges', () {
      final Rect rect = Bounds.fromLTRB(10, 20, 110, 70).toRect();
      expect(rect, const Rect.fromLTRB(10, 20, 110, 70));

      final box = Bodies.rectangle(100, 50, 40, 20);
      expect(box.bounds.toRect(), const Rect.fromLTRB(80, 40, 120, 60));
    });
  });

  group('bodyMatrix', () {
    test('centres an unrotated child on the body', () {
      final body = Bodies.rectangle(200, 150, 80, 40);
      const transform = WorldTransform(scaleX: 1, scaleY: 1, offsetX: 0, offsetY: 0);

      final Matrix4 matrix = bodyMatrix(body, const Size(80, 40), transform);

      final Offset topLeft = MatrixUtils.transformPoint(matrix, Offset.zero);
      final Offset centre = MatrixUtils.transformPoint(matrix, const Offset(40, 20));
      expect(topLeft.dx, closeTo(160, 1e-9));
      expect(topLeft.dy, closeTo(130, 1e-9));
      expect(centre.dx, closeTo(200, 1e-9));
      expect(centre.dy, closeTo(150, 1e-9));
    });

    test('rotates the child with the body: its corners land on the body\'s vertices', () {
      final body = Bodies.rectangle(200, 150, 80, 40, BodyOptions(angle: 0.6));
      final transform = WorldTransform.fit(
        size: const Size(400, 400),
        worldWidth: 800,
        worldHeight: 600,
        fit: BoxFit.contain,
      );

      final Matrix4 matrix = bodyMatrix(body, const Size(80, 40), transform);

      // The child's own corners, in the same clockwise order as the body's vertices.
      const corners = [Offset(0, 0), Offset(80, 0), Offset(80, 40), Offset(0, 40)];
      for (int i = 0; i < 4; i++) {
        final Offset painted = MatrixUtils.transformPoint(matrix, corners[i]);
        final Offset expected = transform.toLocal(body.vertices[i]);
        expect(painted.dx, closeTo(expected.dx, 1e-9), reason: 'corner $i x');
        expect(painted.dy, closeTo(expected.dy, 1e-9), reason: 'corner $i y');
      }
    });

    test('applies a non-uniform world scale after the rotation', () {
      final body = Bodies.rectangle(100, 100, 60, 60, BodyOptions(angle: math.pi / 2));
      const transform = WorldTransform(scaleX: 2, scaleY: 0.5, offsetX: 5, offsetY: 7);

      final Matrix4 matrix = bodyMatrix(body, const Size(60, 60), transform);

      for (int i = 0; i < 4; i++) {
        const corners = [Offset(0, 0), Offset(60, 0), Offset(60, 60), Offset(0, 60)];
        final Offset painted = MatrixUtils.transformPoint(matrix, corners[i]);
        final Offset expected = transform.toLocal(body.vertices[i]);
        expect(painted.dx, closeTo(expected.dx, 1e-9), reason: 'corner $i x');
        expect(painted.dy, closeTo(expected.dy, 1e-9), reason: 'corner $i y');
      }
    });
  });
}
