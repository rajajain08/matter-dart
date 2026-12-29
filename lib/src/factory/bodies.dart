import 'dart:math' as math;
import 'dart:typed_data' show Float64List;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show ShapeBorder;
import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/body/support/models.dart';
import 'package:matter_dart/src/geometry/decomp.dart';
import 'package:matter_dart/src/geometry/svg.dart';
import 'package:matter_dart/src/geometry/vector.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// Factory methods for the common rigid body shapes. Mirrors `Matter.Bodies`.
///
/// Every factory takes the position of the body's **centre** followed by its
/// size, then optional [BodyOptions]:
///
/// ```dart
/// final ball = Bodies.circle(200, 40, 24, BodyOptions(restitution: 0.8));
/// final box = Bodies.rectangle(100, 100, 60, 40);
/// final floor = Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true));
/// final hexagon = Bodies.polygon(300, 100, 6, 30);
/// final ramp = Bodies.trapezoid(250, 300, 120, 60, 0.5);
/// ```
///
/// Any other shape, including concave ones such as an "L", a star or a cup,
/// is made from a list of its corner points with [fromVertices]:
///
/// ```dart
/// final lShape = Bodies.fromVertices(200, 100, [
///   Vector(0, 0), Vector(40, 0), Vector(40, 80),
///   Vector(120, 80), Vector(120, 120), Vector(0, 120),
/// ]);
/// ```
abstract final class Bodies {
  /// Creates a rectangle centred on ([x], [y]).
  static Body rectangle(double x, double y, double width, double height, [BodyOptions? options]) {
    final vertices = _rectangleVertices(width, height);
    return _finalize(x, y, vertices, 'Rectangle Body', options);
  }

  /// Creates a trapezoid centred on ([x], [y]).
  ///
  /// [slope] is how much narrower the top is than the base: 0 gives a
  /// rectangle and 1 a triangle. A negative slope makes the top wider.
  static Body trapezoid(double x, double y, double width, double height, double slope, [BodyOptions? options]) {
    final vertices = _trapezoidVertices(width, height, slope);
    return _finalize(x, y, vertices, 'Trapezoid Body', options);
  }

  /// Creates a regular polygon with [sides] sides, inscribed in a circle of
  /// [radius] centred on ([x], [y]).
  ///
  /// With fewer than 3 sides a [circle] is returned instead.
  static Body polygon(double x, double y, int sides, double radius, [BodyOptions? options]) {
    if (sides < 3) {
      return circle(x, y, radius, options);
    }
    final vertices = _polygonVertices(sides, radius);
    return _finalize(x, y, vertices, 'Polygon Body', options);
  }

  /// Creates a circle of [radius] centred on ([x], [y]).
  ///
  /// The body collides and renders as a true circle. It also carries a coarse
  /// polygon outline in `vertices` for code that needs one; [maxSides] caps
  /// its number of sides (default 25).
  static Body circle(double x, double y, double radius, [BodyOptions? options, int? maxSides]) {
    int sides = math.max(4, math.min(maxSides ?? 25, (radius / 2.5).ceil()));
    if (sides.isOdd) sides += 1;

    final BodyOptions circleOptions = (options?.copy() ?? BodyOptions())..circleRadius = radius;
    final vertices = _polygonVertices(sides, radius);
    return _finalize(x, y, vertices, 'Circle Body', circleOptions);
  }

  /// Creates a body from an arbitrary outline: a list of corner points that
  /// may be convex or **concave** (an "L", a star, an arrow, a cup, ...).
  ///
  /// List the corners of the outline in order, in either direction, in any
  /// coordinates you like: only the shape matters. The body is then placed
  /// so that its centre of mass is at ([x], [y]). Note that this is not the
  /// centre of the outline's bounding box: read `body.bounds` afterwards to
  /// see where the edges ended up.
  ///
  /// If the points are already where the body should be (terrain, the
  /// outline of a level, a shape traced on screen), use [fromWorldVertices]
  /// instead: it leaves the body exactly where its points are.
  ///
  /// ```dart
  /// // An "L" shape. It collides as an L: other bodies fit into its corner.
  /// final lShape = Bodies.fromVertices(200, 100, [
  ///   Vector(0, 0), Vector(40, 0), Vector(40, 80),
  ///   Vector(120, 80), Vector(120, 120), Vector(0, 120),
  /// ]);
  ///
  /// // A five-pointed star, with some options.
  /// final star = Bodies.fromVertices(
  ///   400,
  ///   100,
  ///   [
  ///     Vector(0, -100), Vector(26, -36), Vector(95, -31), Vector(43, 14), Vector(59, 81),
  ///     Vector(0, 45), Vector(-59, 81), Vector(-43, 14), Vector(-95, -31), Vector(-26, -36),
  ///   ],
  ///   BodyOptions(restitution: 0.4, label: 'star'),
  /// );
  ///
  /// // An arrow pointing left, from a path string of "x y" pairs.
  /// final arrow = Bodies.fromVertices(100, 100, Vertices.fromPath('40 0 40 20 100 20 100 80 40 80 40 100 0 50'));
  ///
  /// engine.world.add([lShape, star, arrow]);
  /// ```
  ///
  /// A convex outline becomes one ordinary body. A concave outline is cut
  /// into convex pieces (see [Decomp.quickDecomp]) and becomes a *compound*
  /// body: `body.parts[0]` is the body itself and `body.parts[1..]` are the
  /// pieces, which move together as one rigid body. Use the returned body
  /// like any other: add it to the world, set its velocity, attach
  /// constraints, make it static.
  ///
  /// ```dart
  /// // A static "U" shaped cup, and a ball that falls into it and stays there.
  /// final cup = Bodies.fromVertices(
  ///   200,
  ///   300,
  ///   [
  ///     Vector(0, 0), Vector(20, 0), Vector(20, 60), Vector(80, 60),
  ///     Vector(80, 0), Vector(100, 0), Vector(100, 80), Vector(0, 80),
  ///   ],
  ///   BodyOptions(isStatic: true),
  /// );
  /// final ball = Bodies.circle(cup.bounds.min.x + 50, cup.bounds.min.y - 60, 15);
  /// engine.world.add([cup, ball]);
  /// ```
  ///
  /// In a collision event the `bodyA` / `bodyB` of a `Pair` are the pieces
  /// that touched; `pair.parentA` / `pair.parentB` (or `piece.parent`) are the
  /// whole bodies. Every piece carries the body's `label` and `userData`.
  ///
  /// The optional arguments tune the clean-up of a concave outline:
  ///
  /// - [flagInternal] marks the edges shared by two pieces: the vertex such
  ///   an edge starts at gets [Vertex.isInternal], so a renderer can leave
  ///   those edges out of the outline.
  /// - [removeCollinear]: corners where the outline turns by less than this
  ///   angle (radians) are dropped. Negative to keep them all.
  /// - [minimumArea]: pieces smaller than this are dropped. 0 keeps them all.
  /// - [removeDuplicatePoints]: points closer than this (on both axes) to an
  ///   earlier point are dropped, including a repeated closing point.
  ///   Negative to keep them all.
  ///
  /// Things to know:
  ///
  /// - The outline must not cross itself and cannot have holes: such an
  ///   outline cannot be cut into convex pieces, and an [ArgumentError] says
  ///   so rather than hand back a body that is only part of the shape. For
  ///   several separate outlines in one body use [fromVertexSets].
  /// - Collisions are only as good as the pieces: avoid very thin slivers and
  ///   needle-sharp points, and simplify outlines with hundreds of points
  ///   before passing them in.
  /// - `options.chamfer` is not applied (as in Matter.js). To round the
  ///   corners of a convex outline pass it through [Vertices.chamfer] first.
  /// - `options.angle` rotates the finished body about ([x], [y]).
  ///   `options.mass` and `options.inertia` apply to the body as a whole.
  /// - The [vertices] list and the [options] are not modified.
  ///
  /// The body always has the area of the outline, less any piece left out
  /// for being smaller than [minimumArea].
  ///
  /// Throws an [ArgumentError] if no usable shape remains, for example when
  /// there are fewer than three distinct points or every piece is smaller
  /// than [minimumArea], and if the pieces a concave outline was cut into do
  /// not add up to its area (within 1%), which happens when its edges cross.
  ///
  /// To change the look of the body later, set `body.render`: the pieces of
  /// a concave body share it.
  static Body fromVertices(
    double x,
    double y,
    List<Vector> vertices, [
    BodyOptions? options,
    bool flagInternal = false,
    double removeCollinear = 0.01,
    double minimumArea = 10,
    double removeDuplicatePoints = 0.01,
  ]) {
    return fromVertexSets(
      x,
      y,
      <List<Vector>>[vertices],
      options,
      flagInternal,
      removeCollinear,
      minimumArea,
      removeDuplicatePoints,
    );
  }

  /// Creates one compound body from several outlines, each convex or concave.
  ///
  /// Works like [fromVertices] (see there for the optional arguments and the
  /// rules outlines must follow), but takes a list of outlines that share one
  /// coordinate system. Their arrangement relative to each other is kept, and
  /// the combined centre of mass is placed at ([x], [y]). This is the way to
  /// build bodies whose shape comes in several pieces, such as the paths of
  /// an SVG drawing, or to overlap shapes by hand.
  ///
  /// ```dart
  /// // A hammer: a long handle with a head across its top, as one rigid body.
  /// final hammer = Bodies.fromVertexSets(200, 100, [
  ///   [Vector(40, 0), Vector(60, 0), Vector(60, 160), Vector(40, 160)], // handle
  ///   [Vector(0, 0), Vector(100, 0), Vector(100, 40), Vector(0, 40)], // head
  /// ], BodyOptions(density: 0.002, label: 'hammer'));
  ///
  /// print(hammer.parts.length); // 3: the hammer itself, then handle and head
  /// engine.world.add(hammer);
  /// ```
  ///
  /// The outlines may overlap or leave gaps; they are not merged. Mass, area
  /// and inertia are the sums over all pieces, so overlapping regions count
  /// twice.
  ///
  /// Unlike Matter.js, convex outlines keep their place relative to the other
  /// outlines instead of all being centred on ([x], [y]), and a static body
  /// is positioned exactly like a dynamic one.
  static Body fromVertexSets(
    double x,
    double y,
    List<List<Vector>> vertexSets, [
    BodyOptions? options,
    bool flagInternal = false,
    double removeCollinear = 0.01,
    double minimumArea = 10,
    double removeDuplicatePoints = 0.01,
  ]) {
    return _fromOutlines(
      vertexSets,
      Vector(x, y),
      options,
      flagInternal,
      removeCollinear,
      minimumArea,
      removeDuplicatePoints,
    );
  }

  /// Creates a body from an outline whose points are in world coordinates,
  /// and leaves it exactly where those points are.
  ///
  /// [fromVertices] takes the shape from its points and puts the body's
  /// centre of mass where you say. This takes the place from the points as
  /// well, which is what you want when they were worked out in the world to
  /// begin with: terrain, the walls of a level, a shape the user drew.
  ///
  /// ```dart
  /// // Hills: the ground under a height function, as one static body.
  /// double height(double x) => 420 + 40 * math.sin(x / 90);
  /// final ground = Bodies.fromWorldVertices([
  ///   for (double x = 0; x <= 800; x += 20) Vector(x, height(x)),
  ///   Vector(800, 600), // down to the bottom of the world
  ///   Vector(0, 600), // and back
  /// ], BodyOptions(isStatic: true, friction: 0.8));
  /// engine.world.add(ground);
  ///
  /// // A ball dropped on it lands on the surface the function describes.
  /// engine.world.add(Bodies.circle(300, height(300) - 100, 12));
  /// ```
  ///
  /// The outline may be convex or concave and follows the rules of
  /// [fromVertices], which also explains the optional arguments. The body's
  /// `position` is its centre of mass, wherever that falls. `options.angle`
  /// turns the finished body about that point; without it the corners of the
  /// body are the points given. For several outlines in one body use
  /// [fromWorldVertexSets], and for a Flutter `Path` [fromPath].
  static Body fromWorldVertices(
    List<Vector> vertices, [
    BodyOptions? options,
    bool flagInternal = false,
    double removeCollinear = 0.01,
    double minimumArea = 10,
    double removeDuplicatePoints = 0.01,
  ]) {
    return _fromOutlines(
      <List<Vector>>[vertices],
      null,
      options,
      flagInternal,
      removeCollinear,
      minimumArea,
      removeDuplicatePoints,
    );
  }

  /// Creates one compound body from several outlines in world coordinates,
  /// and leaves it exactly where their points are.
  ///
  /// This is [fromVertexSets] without the move to a given position: see
  /// [fromWorldVertices] for when to use it, and [fromVertexSets] for how
  /// the outlines are combined.
  ///
  /// ```dart
  /// // Two platforms that are one body, where they were drawn.
  /// final platforms = Bodies.fromWorldVertexSets([
  ///   [Vector(100, 300), Vector(260, 300), Vector(260, 320), Vector(100, 320)],
  ///   [Vector(340, 240), Vector(500, 240), Vector(500, 260), Vector(340, 260)],
  /// ], BodyOptions(isStatic: true));
  /// ```
  static Body fromWorldVertexSets(
    List<List<Vector>> vertexSets, [
    BodyOptions? options,
    bool flagInternal = false,
    double removeCollinear = 0.01,
    double minimumArea = 10,
    double removeDuplicatePoints = 0.01,
  ]) {
    return _fromOutlines(vertexSets, null, options, flagInternal, removeCollinear, minimumArea, removeDuplicatePoints);
  }

  /// Builds the body for [fromVertexSets] and its relatives. With a [position] the body's centre of mass is put
  /// there; without one the body stays where its outlines are.
  static Body _fromOutlines(
    List<List<Vector>> vertexSets,
    Vector? position,
    BodyOptions? options,
    bool flagInternal,
    double removeCollinear,
    double minimumArea,
    double removeDuplicatePoints,
  ) {
    // The convex shapes that will make up the body.
    final List<List<Vertex>> shapes = <List<Vertex>>[];

    for (final List<Vector> vertexSet in vertexSets) {
      // Work on copies: the caller's lists and points stay untouched.
      final List<Vector> points = <Vector>[for (final Vector point in vertexSet) Vector(point.x, point.y)];

      // A repeated point would give the body a zero-length edge, whose collision axis has no direction. It also
      // has to be out of the way before the outline is tested for being convex: a turn is judged by three points
      // in a row, and where two of them are the same point there is no turn to see. An "L" that started at its
      // inner corner and ended there again passed for convex.
      final List<Vector> distinct = List<Vector>.of(points);
      Decomp.removeDuplicatePoints(distinct, removeDuplicatePoints);

      if (Vertices.isConvex(distinct) == true) {
        if (distinct.length < 3 || !(Vertices.area(distinct) > 0)) continue;

        shapes.add(Vertices.clockwiseSort(Vertices.create(distinct)));
      } else {
        // Concave: simplify, then decompose into convex chunks (Bayazit).
        _orient(points);
        Decomp.removeCollinearPoints(points, removeCollinear);
        Decomp.removeDuplicatePoints(points, removeDuplicatePoints);

        final double outlineArea = Vertices.area(points);
        double covered = 0;
        for (final List<Vector> chunk in Decomp.quickDecomp(points)) {
          // Skip degenerate and small chunks.
          final double area = Vertices.area(chunk);
          covered += area;
          if (!(area > 0) || (minimumArea > 0 && area < minimumArea)) continue;

          shapes.add(Vertices.create(chunk));
        }

        // A body that is only part of its outline (or more than it) would be worse than no body: it looks right
        // in the code and wrong on screen.
        if ((covered - outlineArea).abs() > outlineArea * 0.01) {
          throw ArgumentError.value(
            vertexSets,
            'vertexSets',
            'An outline could not be cut into convex pieces: the pieces cover an area of '
                '${covered.toStringAsFixed(1)}, the outline one of ${outlineArea.toStringAsFixed(1)}. Its edges '
                'probably cross each other (check with Decomp.isSimple), or it goes round a hole',
          );
        }
      }
    }

    if (shapes.isEmpty) {
      throw ArgumentError.value(
        vertexSets,
        'vertexSets',
        'No usable shape: every outline needs at least three distinct points that are not on one line, '
            'and pieces smaller than minimumArea ($minimumArea) are dropped',
      );
    }

    final BodyOptions merged = options?.copy() ?? BodyOptions();
    // The geometry comes from the outlines, and is never a true circle.
    merged
      ..parts = null
      ..circleRadius = null;

    // A single convex shape is an ordinary body. Its vertices are moved to lie about its position, so putting
    // that where their centre of mass already is leaves them where they are.
    if (shapes.length == 1) {
      merged
        ..position = position ?? Vertices.centre(shapes.first)
        ..vertices = shapes.first;
      return Body.create(merged);
    }

    // Otherwise each shape becomes a part of a compound body. Parts get the
    // material and look of the body; its dynamic state (mass overrides,
    // angle, velocity, static, sleeping) belongs to the parent alone.
    final List<Body> parts = <Body>[
      for (final List<Vertex> shape in shapes)
        Body.create(
          BodyOptions(
            position: Vertices.centre(shape),
            vertices: shape,
            label: merged.label,
            userData: merged.userData,
            isSensor: merged.isSensor,
            density: merged.density,
            restitution: merged.restitution,
            friction: merged.friction,
            frictionStatic: merged.frictionStatic,
            frictionAir: merged.frictionAir,
            collisionFilter: merged.collisionFilter,
            slop: merged.slop,
            timeScale: merged.timeScale,
            sleepThreshold: merged.sleepThreshold,
            render: merged.render,
          ),
        ),
    ];

    if (flagInternal) _flagInternalEdges(parts);

    // Create the parent body that contains the parts. It sits wherever the
    // outlines put it and is not rotated yet.
    final double angle = merged.angle ?? 0;
    merged
      ..parts = parts
      ..vertices = null
      ..position = null
      ..positionPrev = null
      ..angle = null
      ..anglePrev = null
      ..bounds = null
      ..axes = null
      ..area = null
      ..parent = null;
    final Body body = Body.create(merged);

    // Move it so that body.position, the centre of mass, is where it was asked for (if it was), then turn the
    // whole body about that point.
    if (position != null) body.setPosition(position);
    if (angle != 0) body.setAngle(angle);

    // The pieces are drawn, not the body: let them look to the body for how. Left to their own defaults each
    // would get a colour of its own, and with copies of the body's look, changing `body.render` later would
    // change nothing on screen.
    for (int index = 1; index < body.parts.length; index++) {
      body.parts[index].render = body.render;
    }

    return body;
  }

  /// Brings the points of [polygon] into the order the decomposition works in, reversing the list if needed.
  ///
  /// This decides the way poly-decomp.js does, by the turn at the bottom right corner, which for an outline whose
  /// closing point repeats that corner is the wrong way round ([Decomp.makeCCW] goes by the area and gets it
  /// right). It does no harm here, because [Decomp.quickDecomp] takes either direction, and is kept so that every
  /// outline goes on being cut into the pieces it always was.
  static void _orient(List<Vector> polygon) {
    final int length = polygon.length;
    if (length < 3) return;

    int corner = 0;
    for (int i = 1; i < length; i++) {
      if (polygon[i].y < polygon[corner].y || (polygon[i].y == polygon[corner].y && polygon[i].x > polygon[corner].x)) {
        corner = i;
      }
    }
    final Vector a = polygon[(corner - 1 + length) % length], b = polygon[corner], c = polygon[(corner + 1) % length];
    if ((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y) > 0) return;
    for (int i = 0, j = length - 1; i < j; i++, j--) {
      final Vector swap = polygon[i];
      polygon[i] = polygon[j];
      polygon[j] = swap;
    }
  }

  /// Creates a body in the shape of a Flutter [path], exactly where the path is drawn.
  ///
  /// ```dart
  /// // A rounded bar and a blob, as bodies that match what `canvas.drawPath` would paint.
  /// final bar = Bodies.fromPath(Path()..addRRect(RRect.fromLTRBR(40, 300, 240, 330, const Radius.circular(15))));
  /// final blob = Bodies.fromPath(
  ///   Path()
  ///     ..moveTo(100, 40)
  ///     ..cubicTo(160, 20, 190, 80, 150, 110)
  ///     ..quadraticBezierTo(90, 130, 80, 80)
  ///     ..close(),
  ///   options: BodyOptions(restitution: 0.4),
  /// );
  /// engine.world.add([bar, blob]);
  /// ```
  ///
  /// Any path works: ovals, rounded rectangles, arcs, Bézier curves, text outlines, several contours at once.
  /// Curves are followed with straight edges that stay within [tolerance] world units of the path, and concave
  /// shapes are cut into convex pieces as in [fromVertices], so the result may be a compound body. Holes are
  /// filled (see [Vertices.outlines]).
  ///
  /// The body's outline coincides with the path. Pass [position] to put its centre of mass somewhere else
  /// instead, as the other factories do. `options.angle` then turns the body about its centre of mass.
  ///
  /// Throws an [ArgumentError] if the path has no outline with an area (an empty path, or only open lines).
  static Body fromPath(ui.Path path, {BodyOptions? options, Vector? position, double tolerance = 0.5}) {
    final List<List<Vector>> outlines = Vertices.outlines(path, tolerance: tolerance);
    if (outlines.isEmpty) {
      throw ArgumentError.value(path, 'path', 'The path has no closed outline with an area to make a body from');
    }

    return _fromOutlines(outlines, position, options, false, 0.01, 10, 0.01);
  }

  /// Creates a body from SVG path data (the `d` attribute of a `<path>`), with its centre of mass at ([x], [y]).
  ///
  /// ```dart
  /// // A heart drawn in a vector editor, made twice as large.
  /// final heart = Bodies.fromSvgPath(
  ///   200,
  ///   120,
  ///   'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z',
  ///   scale: 2,
  /// );
  /// ```
  ///
  /// [scale] multiplies the path's coordinates: icons are often drawn in a 24 x 24 box, which is tiny in world
  /// units. [tolerance] is how far, in world units, the body's straight edges may stray from the curves.
  /// See [fromPath] for how the shape is built and [Svg] for what path data is understood.
  ///
  /// Throws a [FormatException] if [data] is not valid path data, and an [ArgumentError] if it has no outline
  /// with an area.
  static Body fromSvgPath(
    double x,
    double y,
    String data, {
    BodyOptions? options,
    double scale = 1,
    double tolerance = 0.5,
  }) {
    ui.Path path = Svg.parsePath(data);
    if (scale != 1) {
      // Scale the path itself, so that the tolerance is measured in world units.
      path = path.transform(
        (Float64List(16)
          ..[0] = scale
          ..[5] = scale
          ..[10] = 1
          ..[15] = 1),
      );
    }
    return fromPath(path, options: options, position: Vector(x, y), tolerance: tolerance);
  }

  /// Creates a body in the shape of a Flutter [ShapeBorder] filling [rect]: `StadiumBorder`, `StarBorder`,
  /// `RoundedRectangleBorder`, `BeveledRectangleBorder`, `CircleBorder`, `ContinuousRectangleBorder`...
  ///
  /// ```dart
  /// final star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(100, 40, 80, 80));
  /// final pill = Bodies.fromShapeBorder(const StadiumBorder(), const Rect.fromLTWH(40, 200, 120, 40));
  /// ```
  ///
  /// The body matches a widget decorated with the same border and laid out in [rect] (in world units), which
  /// makes it the natural partner of a `BodyWidget`. For a plain circle prefer [circle]: it collides as a true
  /// circle instead of a polygon.
  ///
  /// See [fromPath] for [tolerance] and the shape rules.
  static Body fromShapeBorder(
    ShapeBorder border,
    ui.Rect rect, {
    BodyOptions? options,
    ui.TextDirection? textDirection,
    double tolerance = 0.5,
  }) {
    return fromPath(border.getOuterPath(rect, textDirection: textDirection), options: options, tolerance: tolerance);
  }

  /// Marks the vertices of edges that two [parts] share (coincident edges)
  /// as internal.
  static void _flagInternalEdges(List<Body> parts) {
    const double coincidentMaxDist = 5;

    for (int i = 0; i < parts.length; i++) {
      final Body partA = parts[i];

      for (int j = i + 1; j < parts.length; j++) {
        final Body partB = parts[j];
        if (!partA.bounds.overlaps(partB.bounds)) continue;

        final List<Vertex> pav = partA.vertices;
        final List<Vertex> pbv = partB.vertices;

        // Iterate the vertices of both parts.
        for (int k = 0; k < pav.length; k++) {
          for (int z = 0; z < pbv.length; z++) {
            // Find the distances between the vertices.
            final double da = Vector.sub(pav[(k + 1) % pav.length], pbv[z]).magnitudeSquared();
            final double db = Vector.sub(pav[k], pbv[(z + 1) % pbv.length]).magnitudeSquared();

            // If both vertices are very close, consider the edge coincident (internal).
            if (da < coincidentMaxDist && db < coincidentMaxDist) {
              pav[k].isInternal = true;
              pbv[z].isInternal = true;
            }
          }
        }
      }
    }
  }

  // --- vertex generators ---------------------------------------------------

  static List<Vertex> _rectangleVertices(double width, double height) {
    return [
      Vertex(x: 0, y: 0, index: 0),
      Vertex(x: width, y: 0, index: 1),
      Vertex(x: width, y: height, index: 2),
      Vertex(x: 0, y: height, index: 3),
    ];
  }

  static List<Vertex> _trapezoidVertices(double width, double height, double slope) {
    slope = slope * 0.5;
    final double roof = (1 - (slope * 2)) * width;
    final double x1 = width * slope;
    final double x2 = x1 + roof;
    final double x3 = x2 + x1;

    if (slope < 0.5) {
      return [
        Vertex(index: 0, x: 0, y: 0),
        Vertex(index: 1, x: x1, y: -height),
        Vertex(index: 2, x: x2, y: -height),
        Vertex(index: 3, x: x3, y: 0),
      ];
    }
    return [Vertex(index: 0, x: 0, y: 0), Vertex(index: 1, x: x2, y: -height), Vertex(index: 2, x: x3, y: 0)];
  }

  static List<Vertex> _polygonVertices(int sides, double radius) {
    final double theta = 2 * math.pi / sides;
    final double offset = theta * 0.5;
    return List.generate(sides, (i) {
      final double angle = offset + i * theta;
      return Vertex(index: i, x: math.cos(angle) * radius, y: math.sin(angle) * radius);
    });
  }

  // --- shared finalization -------------------------------------------------

  /// Builds a body from generated [vertices] without modifying the caller's
  /// [options].
  static Body _finalize(double x, double y, List<Vertex> vertices, String label, BodyOptions? options) {
    final BodyOptions merged = options?.copy() ?? BodyOptions();
    merged.label ??= label;
    merged.position = Vector(x, y);
    merged.vertices = _applyChamfer(vertices, merged.chamfer);
    return Body.create(merged);
  }

  static List<Vertex> _applyChamfer(List<Vertex> vertices, ChamferOptions? chamfer) {
    if (chamfer == null) return vertices;
    return Vertices.chamfer(
      vertices,
      radius: chamfer.radius ?? const [8],
      quality: chamfer.quality ?? -1,
      qualityMin: chamfer.qualityMin ?? 2,
      qualityMax: chamfer.qualityMax ?? 14,
    );
  }
}
