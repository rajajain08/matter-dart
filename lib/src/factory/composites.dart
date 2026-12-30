import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/composite.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/collision/models/collision.dart';
import 'package:matter_dart/src/constraint/constraint.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/factory/bodies.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/utils/enums.dart';

/// Creates the body for one cell of a [Composites.stack] or
/// [Composites.pyramid] grid.
///
/// Create the body **centred** on ([x], [y]) and return it; the grid then
/// moves it so that its top-left corner sits on that point. Return null to
/// leave the cell empty.
///
/// - [x], [y]: where to create the body.
/// - [column], [row]: the cell being filled, both starting at 0. In a stack
///   row 0 is the top row; in a pyramid it is the base.
/// - [lastBody]: the body created by the previous non-empty cell, or null
///   for the first one.
/// - [index]: how many bodies have been created so far (0 for the first).
///
/// ```dart
/// Body? brick(double x, double y, int column, int row, Body? lastBody, int index) {
///   if (column == 2 && row == 0) return null; // a hole in the wall
///   return Bodies.rectangle(x, y, 40, 20);
/// }
/// ```
typedef StackCallback = Body? Function(double x, double y, int column, int row, Body? lastBody, int index);

/// Factory methods for ready-made arrangements of bodies and constraints:
/// walls, pyramids, ropes, bridges, cloth, soft bodies, a car and a Newton's
/// cradle. Mirrors `Matter.Composites`.
///
/// Every method returns a [Composite] that you add to the world like a
/// single body. Positional parameters are in the same order as in Matter.js;
/// where Matter.js takes a constraint `options` object, the Dart methods
/// take named parameters (`stiffness`, `length`, `damping`, ...).
///
/// ```dart
/// final engine = Engine.create();
///
/// // A wall of 6 x 4 boxes with its top-left corner at (280, 200).
/// final wall = Composites.stack(280, 200, 6, 4, 0, 0, (x, y, column, row, lastBody, index) {
///   return Bodies.rectangle(x, y, 40, 40);
/// });
///
/// // A car parked next to it.
/// final car = Composites.car(120, 330, 120, 30, 25);
///
/// final floor = Bodies.rectangle(400, 380, 800, 40, BodyOptions(isStatic: true));
/// engine.world.add([wall, car, floor]);
///
/// // The parts of a composite are ordinary bodies and constraints.
/// final Body topLeftBox = wall.bodies.first;
/// final Body chassis = car.bodies[0];
/// ```
///
/// What each method builds:
///
/// - [stack]: a grid of bodies (walls, piles, rows of planks).
/// - [pyramid]: a triangle of bodies.
/// - [chain]: links the bodies of a composite one after another (ropes,
///   bridges, chains).
/// - [mesh]: links the bodies of a grid to their neighbours (nets, cloth).
/// - [softBody]: a grid of particles joined by springs (jelly, cloth).
/// - [car]: a chassis on two wheels.
/// - [newtonsCradle]: a row of balls on strings.
/// - [walls]: the four walls of a box, which [resizeWalls] moves when the
///   box changes size.
abstract final class Composites {
  /// What [walls] made, for [resizeWalls] to find again.
  static final Expando<_Walls> _wallsOf = Expando<_Walls>('walls');

  /// Creates the walls of a box: static bodies just outside the rectangle
  /// from (0, 0) to ([width], [height]), so that the whole rectangle is free
  /// and nothing leaves it.
  ///
  /// - [thickness]: how thick each wall is. Keep it at `Body.maxVelocity`
  ///   (25) or more, so that the fastest body cannot get through.
  /// - [top], [bottom], [left], [right]: which sides to close. Leave one out
  ///   for an open top that bodies fall in through, or a floor alone.
  /// - [options]: the material and look of the walls (friction, bounce,
  ///   colour, label). They are always static.
  ///
  /// The walls reach past the corners by their thickness and overlap there,
  /// so there is no gap to slip through. The returned composite is labelled
  /// `'Walls'`; its bodies are labelled `'Wall Top'`, `'Wall Bottom'`,
  /// `'Wall Left'` and `'Wall Right'` unless [options] names them.
  ///
  /// ```dart
  /// // A closed box the size of the view.
  /// final walls = Composites.walls(400, 600);
  /// engine.world.add(walls);
  ///
  /// // A bucket: open at the top, with bouncy walls.
  /// final bucket = Composites.walls(400, 600, top: false, options: BodyOptions(restitution: 0.8));
  /// ```
  ///
  /// When the box has to change size, for example with the window, call
  /// [resizeWalls] instead of making new walls.
  static Composite walls(
    double width,
    double height, {
    double thickness = 50,
    bool top = true,
    bool bottom = true,
    bool left = true,
    bool right = true,
    BodyOptions? options,
  }) {
    final Composite composite = Composite(label: 'Walls');
    final _Walls made = _Walls(thickness);

    Body wall(String label) {
      final BodyOptions wallOptions = (options?.copy() ?? BodyOptions())..isStatic = true;
      wallOptions.label ??= label;
      // Placed and sized below, with the rest.
      final Body body = Bodies.rectangle(0, 0, 1, 1, wallOptions);
      composite.addBody(body);
      return body;
    }

    if (top) made.top = wall('Wall Top');
    if (bottom) made.bottom = wall('Wall Bottom');
    if (left) made.left = wall('Wall Left');
    if (right) made.right = wall('Wall Right');
    made.place(width, height);

    _wallsOf[composite] = made;
    return composite;
  }

  /// Moves the walls made by [walls] to stand around the rectangle from
  /// (0, 0) to ([width], [height]). The bodies stay the same bodies, so
  /// whatever refers to them (collision callbacks, constraints) goes on
  /// working. Their inner faces are on the new rectangle; where the box has
  /// become smaller the walls are thicker by as much, never thinner than
  /// they were made.
  ///
  /// If the walls are in a world, the bodies in that world are looked after
  /// as well: sleeping ones are woken, since what they rested on may have
  /// moved. With [keepBodiesInside], when the box has become narrower or
  /// lower the bodies in it are moved together in proportion (a body in the
  /// middle stays in the middle), and any that a wall would still cut
  /// through or leave outside is moved into the box, on the sides that have
  /// a wall. They keep their velocity.
  ///
  /// ```dart
  /// // Keep the box the size of the widget.
  /// LayoutBuilder(
  ///   builder: (context, constraints) {
  ///     Composites.resizeWalls(walls, constraints.maxWidth, constraints.maxHeight);
  ///     return PhysicsView(
  ///       engine: engine,
  ///       worldWidth: constraints.maxWidth,
  ///       worldHeight: constraints.maxHeight,
  ///     );
  ///   },
  /// )
  /// ```
  ///
  /// Returns [walls]. Throws an [ArgumentError] if the composite was not
  /// made by [Composites.walls].
  static Composite resizeWalls(Composite walls, double width, double height, {bool keepBodiesInside = true}) {
    final _Walls? made = _wallsOf[walls];
    if (made == null) {
      throw ArgumentError.value(walls, 'walls', 'Not a composite made by Composites.walls');
    }
    final double oldWidth = made.width, oldHeight = made.height;
    made.place(width, height);

    Composite root = walls;
    while (root.parent != null) {
      root = root.parent!;
    }
    if (identical(root, walls)) return walls;

    for (final Body body in root.allBodies()) {
      if (body.isStatic) continue;
      if (body.isSleeping) Sleeping.set(body, false);
      if (!keepBodiesInside) continue;

      // The outline, not the bounds: those reach ahead by the body's velocity.
      double minX = double.infinity,
          minY = double.infinity,
          maxX = double.negativeInfinity,
          maxY = double.negativeInfinity;
      for (int i = body.parts.length > 1 ? 1 : 0; i < body.parts.length; i++) {
        final Body part = body.parts[i];
        final double? radius = part.circleRadius;
        if (radius != null) {
          minX = math.min(minX, part.position.x - radius);
          maxX = math.max(maxX, part.position.x + radius);
          minY = math.min(minY, part.position.y - radius);
          maxY = math.max(maxY, part.position.y + radius);
          continue;
        }
        for (final Vector vertex in part.vertices) {
          minX = math.min(minX, vertex.x);
          maxX = math.max(maxX, vertex.x);
          minY = math.min(minY, vertex.y);
          maxY = math.max(maxY, vertex.y);
        }
      }

      // Where the box has become smaller, what was in it moves together in proportion, like the contents of a
      // window: each body keeps its place among the others. (Only pushing in the ones left outside would heap
      // them all on the new edge, one on top of another.)
      double dx = 0, dy = 0;
      final double x = body.position.x, y = body.position.y;
      if (width < oldWidth && oldWidth > 0 && x >= 0 && x <= oldWidth) dx = x * width / oldWidth - x;
      if (height < oldHeight && oldHeight > 0 && y >= 0 && y <= oldHeight) dy = y * height / oldHeight - y;
      // And whatever a wall would still cut through goes inside it.
      if (made.right != null && maxX + dx > width) dx = width - maxX;
      if (made.left != null && minX + dx < 0) dx = -minX;
      if (made.bottom != null && maxY + dy > height) dy = height - maxY;
      if (made.top != null && minY + dy < 0) dy = -minY;
      if (dx != 0 || dy != 0) body.translate(Vector(dx, dy));
    }
    return walls;
  }

  /// Creates a grid of [columns] by [rows] bodies, calling [callback] once
  /// per cell to create each body. Mirrors `Matter.Composites.stack`.
  ///
  /// - [x], [y]: the top-left corner of the grid (not the centre of the
  ///   first body).
  /// - [columns], [rows]: the size of the grid, in cells.
  /// - [columnGap], [rowGap]: empty space left between neighbouring bodies.
  /// - [callback]: creates the body for a cell, or returns null to skip it.
  ///   See [StackCallback].
  ///
  /// Cells are filled row by row, left to right. The grid is laid out from
  /// each body's `bounds`, so bodies never overlap whatever their shape or
  /// rotation: each body starts where the previous one's bounds end (plus
  /// [columnGap]) and each row is as tall as its tallest body (plus
  /// [rowGap]). A skipped cell only advances by [columnGap].
  ///
  /// The returned composite is labelled `'Stack'`; its `bodies` are in the
  /// order they were created.
  ///
  /// ```dart
  /// // A wall of 6 x 4 boxes. Its top-left corner is at (280, 200), so with 40 x 40 boxes
  /// // it is 240 wide and its bottom edge rests on a floor whose top is at y = 360.
  /// final wall = Composites.stack(280, 200, 6, 4, 0, 0, (x, y, column, row, lastBody, index) {
  ///   return Bodies.rectangle(x, y, 40, 40);
  /// });
  /// final floor = Bodies.rectangle(400, 380, 800, 40, BodyOptions(isStatic: true));
  /// engine.world.add([wall, floor]);
  ///
  /// // A loose pile of mixed shapes, 10 units apart.
  /// final pile = Composites.stack(100, 0, 5, 3, 10, 10, (x, y, column, row, lastBody, index) {
  ///   return index.isEven ? Bodies.circle(x, y, 15) : Bodies.polygon(x, y, 5, 20);
  /// });
  /// engine.world.add(pile);
  /// ```
  static Composite stack(
    double x,
    double y,
    int columns,
    int rows,
    double columnGap,
    double rowGap,
    StackCallback callback,
  ) {
    final Composite stack = Composite(label: 'Stack');
    double currentX = x;
    double currentY = y;
    Body? lastBody;
    int index = 0;

    for (int row = 0; row < rows; row++) {
      double maxHeight = 0;

      for (int column = 0; column < columns; column++) {
        final Body? body = callback(currentX, currentY, column, row, lastBody, index);

        if (body != null) {
          final double bodyHeight = body.bounds.max.y - body.bounds.min.y;
          final double bodyWidth = body.bounds.max.x - body.bounds.min.x;

          if (bodyHeight > maxHeight) maxHeight = bodyHeight;

          // The body was created centred on the cell's corner: move it into the cell.
          body.translate(Vector(bodyWidth * 0.5, bodyHeight * 0.5));

          currentX = body.bounds.max.x + columnGap;

          stack.addBody(body);

          lastBody = body;
          index += 1;
        } else {
          currentX += columnGap;
        }
      }

      currentY += maxHeight + rowGap;
      currentX = x;
    }

    return stack;
  }

  /// Joins the bodies of [composite] one after another with constraints,
  /// turning a row of bodies into a rope, chain or bridge. Mirrors
  /// `Matter.Composites.chain`.
  ///
  /// Each body in `composite.bodies` is linked to the next one. The anchor
  /// points are given as a fraction of each body's size (the width and
  /// height of its `bounds`), measured from its centre: `0` is the centre,
  /// `0.5` the right or bottom edge and `-0.5` the left or top edge.
  ///
  /// - [xOffsetA], [yOffsetA]: the anchor on the earlier body of each pair.
  /// - [xOffsetB], [yOffsetB]: the anchor on the later body of each pair.
  /// - [stiffness], [length], [damping], [angularStiffness], [render]: passed
  ///   to every [Constraint] created. When [length] is omitted each link
  ///   keeps the distance its two anchors start at.
  ///
  /// The constraints are added to [composite] itself, `' Chain'` is appended
  /// to its label, and the same composite is returned.
  ///
  /// ```dart
  /// // A rope bridge: 15 overlapping planks linked near their ends, pinned to the world at both sides.
  /// final group = Body.nextGroup(true); // bodies sharing a negative group never collide with each other
  /// final bridge = Composites.stack(160, 290, 15, 1, 0, 0, (x, y, column, row, lastBody, index) {
  ///   return Bodies.rectangle(
  ///     x - 20,
  ///     y,
  ///     53,
  ///     20,
  ///     BodyOptions(
  ///       collisionFilter: CollisionFilter(group: group),
  ///       chamfer: ChamferOptions(radius: [5]),
  ///       density: 0.005,
  ///       frictionAir: 0.05,
  ///     ),
  ///   );
  /// });
  /// // Right-hand part of each plank to the left-hand part of the next one.
  /// Composites.chain(bridge, 0.3, 0, -0.3, 0, stiffness: 0.99, length: 0.0001);
  ///
  /// engine.world.add([
  ///   bridge,
  ///   Constraint(pointA: Vector(140, 300), bodyB: bridge.bodies.first, pointB: Vector(-25, 0), length: 2, stiffness: 0.9),
  ///   Constraint(pointA: Vector(660, 300), bodyB: bridge.bodies.last, pointB: Vector(25, 0), length: 2, stiffness: 0.9),
  /// ]);
  ///
  /// // A rope of 8 links hanging from the point (305, 50): a single column, linked bottom edge to top edge.
  /// final rope = Composites.stack(300, 50, 1, 8, 0, 5, (x, y, column, row, lastBody, index) {
  ///   return Bodies.rectangle(x, y, 10, 30);
  /// });
  /// Composites.chain(rope, 0, 0.5, 0, -0.5);
  /// engine.world.add([
  ///   rope,
  ///   Constraint(pointA: Vector(305, 50), bodyB: rope.bodies.first, pointB: Vector(0, -15), length: 0),
  /// ]);
  /// ```
  static Composite chain(
    Composite composite,
    double xOffsetA,
    double yOffsetA,
    double xOffsetB,
    double yOffsetB, {
    double? stiffness,
    double? length,
    double damping = 0,
    double angularStiffness = 0,
    ConstraintRenderOptions? render,
  }) {
    final List<Body> bodies = composite.bodies;

    for (int i = 1; i < bodies.length; i++) {
      final Body bodyA = bodies[i - 1];
      final Body bodyB = bodies[i];
      final double bodyAHeight = bodyA.bounds.max.y - bodyA.bounds.min.y;
      final double bodyAWidth = bodyA.bounds.max.x - bodyA.bounds.min.x;
      final double bodyBHeight = bodyB.bounds.max.y - bodyB.bounds.min.y;
      final double bodyBWidth = bodyB.bounds.max.x - bodyB.bounds.min.x;

      composite.addConstraint(
        Constraint(
          bodyA: bodyA,
          pointA: Vector(bodyAWidth * xOffsetA, bodyAHeight * yOffsetA),
          bodyB: bodyB,
          pointB: Vector(bodyBWidth * xOffsetB, bodyBHeight * yOffsetB),
          stiffness: stiffness,
          length: length,
          damping: damping,
          angularStiffness: angularStiffness,
          render: _copyRender(render),
        ),
      );
    }

    composite.label += ' Chain';

    return composite;
  }

  /// Joins the bodies of a grid to their neighbours with constraints, making
  /// a net, a cloth or a braced block. Mirrors `Matter.Composites.mesh`.
  ///
  /// [composite] must hold a full grid of at least `columns * rows` bodies
  /// in row order, which is what [stack] produces when its callback never
  /// returns null. Each body is linked, centre to centre, to the body on
  /// its left and the body above it.
  ///
  /// - [columns], [rows]: the size of the grid. Use the values given to
  ///   [stack].
  /// - [crossBrace]: also link each body to its two diagonal neighbours in
  ///   the row above. This stops the grid shearing, so it holds its shape.
  /// - [stiffness], [length], [damping], [render]: passed to every
  ///   [Constraint] created. When [length] is omitted each link keeps the
  ///   distance its two bodies start at.
  ///
  /// The constraints are added to [composite] itself, `' Mesh'` is appended
  /// to its label, and the same composite is returned. Throws an
  /// [ArgumentError] if the composite has fewer than `columns * rows`
  /// bodies.
  ///
  /// ```dart
  /// // A net of 10 x 6 small balls hanging from its top row.
  /// final group = Body.nextGroup(true); // the balls of the net do not collide with each other
  /// final net = Composites.stack(200, 100, 10, 6, 10, 10, (x, y, column, row, lastBody, index) {
  ///   return Bodies.circle(
  ///     x,
  ///     y,
  ///     5,
  ///     BodyOptions(isStatic: row == 0, collisionFilter: CollisionFilter(group: group)),
  ///   );
  /// });
  /// Composites.mesh(net, 10, 6, false, stiffness: 0.6);
  /// engine.world.add(net);
  /// ```
  static Composite mesh(
    Composite composite,
    int columns,
    int rows,
    bool crossBrace, {
    double? stiffness,
    double? length,
    double damping = 0,
    ConstraintRenderOptions? render,
  }) {
    final List<Body> bodies = composite.bodies;

    if (columns > 0 && rows > 0 && bodies.length < columns * rows) {
      throw ArgumentError(
        'Composites.mesh needs columns * rows = ${columns * rows} bodies in the composite, '
        'but it has ${bodies.length}.',
      );
    }

    void link(Body bodyA, Body bodyB) {
      composite.addConstraint(
        Constraint(
          bodyA: bodyA,
          bodyB: bodyB,
          stiffness: stiffness,
          length: length,
          damping: damping,
          render: _copyRender(render),
        ),
      );
    }

    for (int row = 0; row < rows; row++) {
      for (int col = 1; col < columns; col++) {
        link(bodies[(col - 1) + (row * columns)], bodies[col + (row * columns)]);
      }

      if (row > 0) {
        for (int col = 0; col < columns; col++) {
          final Body bodyB = bodies[col + (row * columns)];
          link(bodies[col + ((row - 1) * columns)], bodyB);

          if (crossBrace && col > 0) {
            link(bodies[(col - 1) + ((row - 1) * columns)], bodyB);
          }

          if (crossBrace && col < columns - 1) {
            link(bodies[(col + 1) + ((row - 1) * columns)], bodyB);
          }
        }
      }
    }

    composite.label += ' Mesh';

    return composite;
  }

  /// Creates a triangle of bodies, widest at the bottom, calling [callback]
  /// to create each body. Mirrors `Matter.Composites.pyramid`.
  ///
  /// - [x], [y]: the top-left corner of the area the pyramid is built in:
  ///   the left end of its base, level with its top.
  /// - [columns]: the number of bodies in the base row.
  /// - [rows]: the number of rows to lay out. Pass more than `columns / 2`
  ///   for a complete pyramid (see below).
  /// - [columnGap], [rowGap]: empty space left between neighbouring bodies.
  /// - [callback]: creates each body, as for [stack]. The `row` it receives
  ///   counts **up from the base** (0 is the bottom row). Every body should
  ///   have the same width.
  ///
  /// Each row has two bodies fewer than the row below it. As in Matter.js,
  /// with `n = min(rows, ceil(columns / 2))` the row at index `r` from the
  /// top (starting at 0) gets `columns - 2 * (n - r)` bodies, and none if
  /// that is not positive. So:
  ///
  /// - `rows > columns / 2` gives the complete pyramid: rows of 1, 3, 5, ...
  ///   [columns] bodies for an odd number of columns, or 2, 4, 6, ...
  ///   [columns] for an even one. The first row is always left empty, so
  ///   the tip sits [rowGap] below [y].
  /// - fewer rows give a pyramid with its top cut off whose base has
  ///   `columns - 2` bodies. Prefer the complete form: as in Matter.js, a
  ///   cut-off pyramid with an odd number of columns puts its first body two
  ///   body widths too far to the right.
  ///
  /// The returned composite is labelled `'Stack'`, like the one from
  /// [stack], and its `bodies` run from the tip down to the base.
  ///
  /// ```dart
  /// // A pyramid with a base of 15 boxes: 8 rows of 1, 3, 5, ... 15 boxes, 64 in total.
  /// // It is 600 wide and 320 tall, so its base rests on a floor whose top is at y = 580.
  /// final pyramid = Composites.pyramid(100, 260, 15, 10, 0, 0, (x, y, column, row, lastBody, index) {
  ///   return Bodies.rectangle(x, y, 40, 40);
  /// });
  /// final floor = Bodies.rectangle(400, 600, 800, 40, BodyOptions(isStatic: true));
  /// engine.world.add([pyramid, floor]);
  /// ```
  static Composite pyramid(
    double x,
    double y,
    int columns,
    int rows,
    double columnGap,
    double rowGap,
    StackCallback callback,
  ) {
    return stack(x, y, columns, rows, columnGap, rowGap, (stackX, stackY, column, row, lastBody, index) {
      final int actualRows = math.min(rows, (columns / 2).ceil());
      final double lastBodyWidth = lastBody != null ? lastBody.bounds.max.x - lastBody.bounds.min.x : 0;

      if (row > actualRows) return null;

      // Reverse the row order: the callback counts rows from the base.
      final int reversedRow = actualRows - row;

      final int start = reversedRow;
      final int end = columns - 1 - reversedRow;

      if (column < start || column > end) return null;

      // Retroactively fix the first body's position, since its width was unknown.
      if (index == 1 && lastBody != null) {
        lastBody.translate(Vector((column + (columns % 2 == 1 ? 1 : -1)) * lastBodyWidth, 0));
      }

      final double xOffset = lastBody != null ? column * lastBodyWidth : 0;

      return callback(x + xOffset + column * columnGap, stackY, column, reversedRow, lastBody, index);
    });
  }

  /// Creates a Newton's cradle: a row of [number] balls, each hanging on a
  /// string from a fixed point. Mirrors `Matter.Composites.newtonsCradle`.
  ///
  /// - [x], [y]: where the first (left-most) string is fixed to the world.
  /// - [number]: how many balls.
  /// - [size]: the radius of each ball. Neighbouring balls and strings are
  ///   `1.9 * size` apart, a little less than a diameter, so the balls press
  ///   lightly against each other at rest.
  /// - [length]: the length of each string, from its fixed point to the
  ///   centre of its ball.
  ///
  /// The balls are perfectly bouncy (`restitution` 1), frictionless, nearly
  /// free of air resistance and cannot rotate. The returned composite is
  /// labelled `'Newtons Cradle'`; `bodies[i]` hangs on `constraints[i]`,
  /// whose `pointA` is the fixed world point.
  ///
  /// ```dart
  /// final cradle = Composites.newtonsCradle(280, 100, 5, 30, 200);
  /// engine.world.add(cradle);
  ///
  /// // Lift the first ball up and to the left and let it go.
  /// cradle.bodies.first.translate(Vector(-180, -100));
  /// ```
  static Composite newtonsCradle(double x, double y, int number, double size, double length) {
    final Composite newtonsCradle = Composite(label: 'Newtons Cradle');

    for (int i = 0; i < number; i++) {
      const double separation = 1.9;
      final Body circle = Bodies.circle(
        x + i * (size * separation),
        y + length,
        size,
        BodyOptions(inertia: double.infinity, restitution: 1, friction: 0, frictionAir: 0.0001, slop: 1),
      );
      final Constraint constraint = Constraint(pointA: Vector(x + i * (size * separation), y), bodyB: circle);

      newtonsCradle.addBody(circle);
      newtonsCradle.addConstraint(constraint);
    }

    return newtonsCradle;
  }

  /// Creates a simple car: a rounded rectangular chassis on two round wheels
  /// that turn freely on axles. Mirrors `Matter.Composites.car`.
  ///
  /// - [x], [y]: the centre of the chassis. The wheel centres are at the
  ///   same height.
  /// - [width], [height]: the size of the chassis. The wheels sit 20 units
  ///   in from each end, so [width] should be more than 40.
  /// - [wheelSize]: the radius of each wheel. Make it larger than half of
  ///   [height] so that the wheels, not the chassis, touch the ground.
  ///
  /// The returned composite is labelled `'Car'` and holds:
  ///
  /// - `bodies[0]`: the chassis, `bodies[1]`: the rear (left) wheel,
  ///   `bodies[2]`: the front (right) wheel.
  /// - `constraints[0]` and `constraints[1]`: the rear and front axles, each
  ///   a pin joint from a wheel (`bodyA`) to the chassis (`bodyB`).
  ///
  /// The three bodies share a new non-colliding group (see
  /// [Body.nextGroup]), so the wheels pass through the chassis but the car
  /// still collides with everything else, including other cars.
  ///
  /// ```dart
  /// // A car rolling down a ramp that slopes down to the right.
  /// final car = Composites.car(150, 100, 150, 30, 30);
  /// final ramp = Bodies.rectangle(400, 300, 800, 20, BodyOptions(isStatic: true, angle: 0.15));
  /// engine.world.add([car, ramp]);
  ///
  /// final Body chassis = car.bodies[0];
  /// final Body rearWheel = car.bodies[1];
  /// final Body frontWheel = car.bodies[2];
  ///
  /// // To drive it, turn a wheel a little before every step (positive torque drives to the right).
  /// engine.onBeforeUpdate(() => rearWheel.torque += 0.05);
  /// ```
  static Composite car(double x, double y, double width, double height, double wheelSize) {
    final int group = Body.nextGroup(true);
    const double wheelBase = 20;
    final double wheelAOffset = -width * 0.5 + wheelBase;
    final double wheelBOffset = width * 0.5 - wheelBase;
    const double wheelYOffset = 0;

    final Composite car = Composite(label: 'Car');
    final Body body = Bodies.rectangle(
      x,
      y,
      width,
      height,
      BodyOptions(
        collisionFilter: CollisionFilter(group: group),
        chamfer: ChamferOptions(radius: [height * 0.5]),
        density: 0.0002,
      ),
    );

    final Body wheelA = Bodies.circle(
      x + wheelAOffset,
      y + wheelYOffset,
      wheelSize,
      BodyOptions(collisionFilter: CollisionFilter(group: group), friction: 0.8),
    );

    final Body wheelB = Bodies.circle(
      x + wheelBOffset,
      y + wheelYOffset,
      wheelSize,
      BodyOptions(collisionFilter: CollisionFilter(group: group), friction: 0.8),
    );

    final Constraint axelA = Constraint(
      bodyB: body,
      pointB: Vector(wheelAOffset, wheelYOffset),
      bodyA: wheelA,
      stiffness: 1,
      length: 0,
    );

    final Constraint axelB = Constraint(
      bodyB: body,
      pointB: Vector(wheelBOffset, wheelYOffset),
      bodyA: wheelB,
      stiffness: 1,
      length: 0,
    );

    car.addBody(body);
    car.addBody(wheelA);
    car.addBody(wheelB);
    car.addConstraint(axelA);
    car.addConstraint(axelB);

    return car;
  }

  /// Creates a soft body: a grid of round particles joined to their
  /// neighbours by springs. With cross braces it behaves like a block of
  /// jelly, without them like cloth. Mirrors `Matter.Composites.softBody`.
  ///
  /// It is a [stack] of circles joined with [mesh].
  ///
  /// - [x], [y]: the top-left corner of the grid.
  /// - [columns], [rows]: the number of particles across and down.
  /// - [columnGap], [rowGap]: empty space between neighbouring particles.
  /// - [crossBrace]: also join diagonal neighbours, so the body resists
  ///   shearing and keeps its shape. Use true for jelly, false for cloth.
  /// - [particleRadius]: the radius of each particle.
  /// - [particleOptions]: options for every particle. Particles cannot
  ///   rotate (`inertia` is infinite) unless these options set an inertia.
  /// - [stiffness]: how firm the springs are. Default 0.2.
  /// - [damping]: how quickly the wobble dies down. Default 0.
  /// - [render]: how the springs are drawn. The default is a plain line
  ///   without anchor dots; options that leave out `type` or `anchors` keep
  ///   that default for the one left out, so
  ///   `ConstraintRenderOptions(strokeStyle: red)` only changes the colour.
  ///
  /// The returned composite is labelled `'Soft Body'`. Its `bodies` are the
  /// particles in row order, so `bodies[column + row * columns]` is the
  /// particle in a given cell.
  ///
  /// Because matter_dart circles are true circles, each particle takes up
  /// exactly `2 * particleRadius`, so particle centres are
  /// `2 * particleRadius + columnGap` apart. (Matter.js measures its
  /// many-sided polygon instead, which is up to 5% narrower.)
  ///
  /// ```dart
  /// // A block of jelly: 5 x 5 particles of radius 18, cross braced.
  /// final jelly = Composites.softBody(
  ///   250,
  ///   100,
  ///   5,
  ///   5,
  ///   0,
  ///   0,
  ///   true,
  ///   18,
  ///   particleOptions: BodyOptions(friction: 0.05, frictionStatic: 0.1),
  /// );
  ///
  /// // A cloth: 20 x 12 particles, no cross braces, softer springs, pinned along its top row.
  /// final group = Body.nextGroup(true); // cloth particles do not collide with each other
  /// final cloth = Composites.softBody(
  ///   200,
  ///   200,
  ///   20,
  ///   12,
  ///   5,
  ///   5,
  ///   false,
  ///   8,
  ///   particleOptions: BodyOptions(friction: 0.00001, collisionFilter: CollisionFilter(group: group)),
  ///   stiffness: 0.06,
  /// );
  /// for (int column = 0; column < 20; column++) {
  ///   cloth.bodies[column].setStatic(true);
  /// }
  ///
  /// engine.world.add([jelly, cloth]);
  /// ```
  static Composite softBody(
    double x,
    double y,
    int columns,
    int rows,
    double columnGap,
    double rowGap,
    bool crossBrace,
    double particleRadius, {
    BodyOptions? particleOptions,
    double? stiffness,
    double damping = 0,
    ConstraintRenderOptions? render,
  }) {
    final BodyOptions options = particleOptions?.copy() ?? BodyOptions();
    options.inertia ??= double.infinity;

    // As in Matter.js, the caller's options are laid over the defaults: what they leave out stays a plain line
    // without anchor dots.
    final ConstraintRenderOptions meshRender = _copyRender(render) ?? ConstraintRenderOptions();
    if (!meshRender.hasExplicitType) meshRender.type = ConstraintRenderType.line;
    if (!meshRender.hasExplicitAnchors) meshRender.anchors = false;

    Body particle(double stackX, double stackY, int column, int row, Body? lastBody, int index) {
      return Bodies.circle(stackX, stackY, particleRadius, options);
    }

    final Composite softBody = stack(x, y, columns, rows, columnGap, rowGap, particle);

    mesh(softBody, columns, rows, crossBrace, stiffness: stiffness ?? 0.2, damping: damping, render: meshRender);

    softBody.label = 'Soft Body';

    return softBody;
  }

  /// Returns an independent copy of [render], or null if there is none.
  ///
  /// Each constraint gets its own render options, as in Matter.js, so that
  /// changing or auto-configuring one constraint never affects the others
  /// or the caller's object.
  static ConstraintRenderOptions? _copyRender(ConstraintRenderOptions? render) => render?.copy();
}

/// The walls made by [Composites.walls], by side.
class _Walls {
  _Walls(this.thickness);

  final double thickness;
  Body? top, bottom, left, right;

  /// The rectangle the walls stand around at the moment, and the largest it has been.
  double width = 0, height = 0, _widest = 0, _tallest = 0;

  /// Puts the walls around the rectangle from (0, 0) to ([width], [height]).
  void place(double width, double height) {
    this.width = width;
    this.height = height;
    if (width > _widest) _widest = width;
    if (height > _tallest) _tallest = height;
    // The walls never get thinner than they were made, and when the box shrinks they grow into the space it
    // leaves: bodies that are squeezed together press deep into a wall for a moment, and a wall holds what has
    // not got past its middle.
    final double tx = thickness + (_widest - width), ty = thickness + (_tallest - height);
    // Each reaches past both corners, where it overlaps its neighbours.
    _fit(top, width / 2, -ty / 2, width + 2 * tx, ty);
    _fit(bottom, width / 2, height + ty / 2, width + 2 * tx, ty);
    _fit(left, -tx / 2, height / 2, tx, height + 2 * ty);
    _fit(right, width + tx / 2, height / 2, tx, height + 2 * ty);
  }

  static void _fit(Body? wall, double x, double y, double width, double height) {
    if (wall == null) return;
    double minX = double.infinity,
        minY = double.infinity,
        maxX = double.negativeInfinity,
        maxY = double.negativeInfinity;
    for (final Vector vertex in wall.vertices) {
      minX = math.min(minX, vertex.x);
      maxX = math.max(maxX, vertex.x);
      minY = math.min(minY, vertex.y);
      maxY = math.max(maxY, vertex.y);
    }
    final double scaleX = width / (maxX - minX), scaleY = height / (maxY - minY);
    if (scaleX != 1 || scaleY != 1) wall.scale(scaleX, scaleY);
    wall.setPosition(Vector(x, y));
  }
}
