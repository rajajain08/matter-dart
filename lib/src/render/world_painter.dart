import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../body/body.dart';
import '../body/support/models.dart';
import '../collision/models/pair.dart';
import '../constraint/constraint.dart';
import '../geometry/bounds.dart';
import '../geometry/vector.dart';
import '../utils/enums.dart';
import 'world_box.dart';

/// Maps between world coordinates (the engine's units) and the local
/// coordinates of the widget a world is drawn in.
///
/// [WorldPainter] and `PhysicsView` use it to draw; use the same transform to
/// turn pointer positions into world positions:
///
/// ```dart
/// final transform = WorldTransform.fit(size: size, worldWidth: 800, worldHeight: 600, fit: BoxFit.contain);
/// final worldPoint = transform.toWorld(details.localPosition);
/// final hits = Query.point(engine.world.allBodies(), worldPoint);
/// ```
class WorldTransform {
  /// Creates a transform from explicit scale and offset values.
  const WorldTransform({required this.scaleX, required this.scaleY, required this.offsetX, required this.offsetY});

  /// Computes the transform that shows the world rectangle starting at
  /// ([worldLeft], [worldTop]) with size [worldWidth] × [worldHeight] inside
  /// a widget of [size], scaled according to [fit] and centred.
  ///
  /// **Pass the [fit] the world is drawn with.** The default here is
  /// [BoxFit.fill], the default of [WorldPainter] and [WorldPaint], which
  /// stretches the world to the widget. `PhysicsView` defaults to
  /// [BoxFit.contain]: a transform for a `PhysicsView` made without `fit:
  /// BoxFit.contain` is wrong wherever the widget does not have the world's
  /// aspect ratio. (For pointer positions over a `PhysicsView` there is
  /// `PhysicsView.onPointerEvent`, which does the conversion.)
  factory WorldTransform.fit({
    required Size size,
    required double worldWidth,
    required double worldHeight,
    double worldLeft = 0,
    double worldTop = 0,
    BoxFit fit = BoxFit.fill,
  }) {
    if (worldWidth <= 0 || worldHeight <= 0 || size.isEmpty) {
      return WorldTransform(scaleX: 1, scaleY: 1, offsetX: -worldLeft, offsetY: -worldTop);
    }

    double scaleX = size.width / worldWidth;
    double scaleY = size.height / worldHeight;

    switch (fit) {
      case BoxFit.fill:
        break;
      case BoxFit.contain:
        scaleX = scaleY = math.min(scaleX, scaleY);
      case BoxFit.cover:
        scaleX = scaleY = math.max(scaleX, scaleY);
      case BoxFit.fitWidth:
        scaleY = scaleX;
      case BoxFit.fitHeight:
        scaleX = scaleY;
      case BoxFit.none:
        scaleX = scaleY = 1;
      case BoxFit.scaleDown:
        scaleX = scaleY = math.min(1, math.min(scaleX, scaleY));
    }

    final double offsetX = (size.width - worldWidth * scaleX) / 2 - worldLeft * scaleX;
    final double offsetY = (size.height - worldHeight * scaleY) / 2 - worldTop * scaleY;
    return WorldTransform(scaleX: scaleX, scaleY: scaleY, offsetX: offsetX, offsetY: offsetY);
  }

  /// Horizontal pixels per world unit.
  final double scaleX;

  /// Vertical pixels per world unit.
  final double scaleY;

  /// Local x coordinate of the world origin.
  final double offsetX;

  /// Local y coordinate of the world origin.
  final double offsetY;

  /// Converts a local widget position (e.g. `details.localPosition`) to a
  /// world position.
  Vector toWorld(Offset local) {
    return Vector((local.dx - offsetX) / scaleX, (local.dy - offsetY) / scaleY);
  }

  /// Converts a world position to a local widget position.
  Offset toLocal(Vector world) {
    return Offset(world.x * scaleX + offsetX, world.y * scaleY + offsetY);
  }
}

/// Draws a world with a [WorldPainter], without you having to wrap a
/// [CustomPaint] yourself.
///
/// The widget only paints: something else has to step the engine and rebuild
/// this widget every frame. For a widget that does both (and handles
/// dragging), use `PhysicsView`.
///
/// ```dart
/// WorldPaint(
///   bodies: engine.world.allBodies(),
///   constraints: engine.world.allConstraints(),
///   worldWidth: 800,
///   worldHeight: 600,
/// )
/// ```
class WorldPaint extends StatelessWidget {
  /// Creates a world painting widget. See [WorldPainter] for the options.
  const WorldPaint({
    super.key,
    required this.bodies,
    required this.worldWidth,
    required this.worldHeight,
    this.worldLeft = 0,
    this.worldTop = 0,
    this.constraints = const <Constraint>[],
    this.highlightedBody,
    this.highlightColor = const Color(0xFFFFD166),
    this.defaultFillStyle,
    this.defaultStrokeStyle,
    this.constraintColor = const Color(0xFFFF5A3C),
    this.strokeWidth,
    this.shouldAlwaysRepaint = true,
    this.fit = BoxFit.fill,
    this.background,
    this.wireframes = false,
    this.showAngleIndicator = false,
    this.showVelocity = false,
    this.showBounds = false,
    this.showSleeping = true,
    this.showCollisions = false,
    this.pairs = const <Pair>[],
    this.child,
    this.size,
    this.foregroundPainter,
    this.isComplex = true,
    this.willChange = false,
  });

  /// The bodies to draw, usually `engine.world.allBodies()`.
  final List<Body> bodies;

  /// The constraints to draw, usually `engine.world.allConstraints()`.
  final List<Constraint> constraints;

  /// Width of the visible world, in world units.
  final double worldWidth;

  /// Height of the visible world, in world units.
  final double worldHeight;

  /// World x coordinate shown at the left edge. Change it to scroll the view.
  final double worldLeft;

  /// World y coordinate shown at the top edge. Change it to scroll the view.
  final double worldTop;

  /// A body to draw in [highlightColor] (e.g. the one being dragged).
  final Body? highlightedBody;

  /// Fill colour of [highlightedBody].
  final Color highlightColor;

  /// See [WorldPainter.defaultFillStyle].
  final Color? defaultFillStyle;

  /// See [WorldPainter.defaultStrokeStyle].
  final Color? defaultStrokeStyle;

  /// Colour of constraints without their own `render.strokeStyle`.
  final Color constraintColor;

  /// See [WorldPainter.strokeWidth].
  final double? strokeWidth;

  /// Whether the painter repaints on every rebuild. Leave true for a running
  /// simulation.
  final bool shouldAlwaysRepaint;

  /// How the world is scaled into the widget. See [WorldPainter.fit].
  final BoxFit fit;

  /// Colour painted behind the world, if any.
  final Color? background;

  /// See [WorldPainter.wireframes].
  final bool wireframes;

  /// See [WorldPainter.showAngleIndicator].
  final bool showAngleIndicator;

  /// See [WorldPainter.showVelocity].
  final bool showVelocity;

  /// See [WorldPainter.showBounds].
  final bool showBounds;

  /// See [WorldPainter.showSleeping].
  final bool showSleeping;

  /// See [WorldPainter.showCollisions].
  final bool showCollisions;

  /// See [WorldPainter.pairs].
  final List<Pair> pairs;

  /// An optional child painted above the world.
  final Widget? child;

  /// A fixed size for the widget.
  ///
  /// If null, the widget fills the space its parent offers (in an unbounded
  /// direction it uses the world size), or takes the size of its [child] if
  /// it has one.
  final Size? size;

  /// An optional painter drawn above the world.
  final CustomPainter? foregroundPainter;

  /// Forwarded to [CustomPaint.isComplex].
  final bool isComplex;

  /// Forwarded to [CustomPaint.willChange].
  final bool willChange;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      painter: WorldPainter(
        bodies: bodies,
        worldWidth: worldWidth,
        worldHeight: worldHeight,
        worldLeft: worldLeft,
        worldTop: worldTop,
        constraints: constraints,
        highlightedBody: highlightedBody,
        highlightColor: highlightColor,
        defaultFillStyle: defaultFillStyle,
        defaultStrokeStyle: defaultStrokeStyle,
        constraintColor: constraintColor,
        strokeWidth: strokeWidth,
        shouldAlwaysRepaint: shouldAlwaysRepaint,
        fit: fit,
        background: background,
        wireframes: wireframes,
        showAngleIndicator: showAngleIndicator,
        showVelocity: showVelocity,
        showBounds: showBounds,
        showSleeping: showSleeping,
        showCollisions: showCollisions,
        pairs: pairs,
      ),
      foregroundPainter: foregroundPainter,
      isComplex: isComplex,
      willChange: willChange,
      child: child,
    );
    if (size != null) {
      return SizedBox.fromSize(size: size!, child: paint);
    }
    if (child != null) return paint;

    // A CustomPaint without a child is as small as its parent allows, which under loose constraints (a Center, a
    // Stack, the body of a Scaffold) is nothing at all.
    return WorldBox(worldWidth: worldWidth, worldHeight: worldHeight, child: paint);
  }
}

/// A [CustomPainter] that draws bodies and constraints.
///
/// It is a ready-made renderer in the spirit of `Matter.Render`: good for
/// prototypes, debugging and simple games. For full control, write your own
/// painter and read `body.position`, `body.angle` and `body.vertices`.
///
/// The world rectangle from ([worldLeft], [worldTop]) with size [worldWidth]
/// × [worldHeight] is scaled into the canvas according to [fit]. Each body is
/// drawn with its `render` options ([BodyRenderOptions]): fill, stroke, line
/// width, opacity and visibility.
///
/// Prefer [WorldPaint] or `PhysicsView` in widget trees; use this class when
/// you need the painter itself, for example to pass a [repaint] listenable:
///
/// ```dart
/// CustomPaint(
///   painter: WorldPainter(
///     bodies: engine.world.allBodies(),
///     worldWidth: 800,
///     worldHeight: 600,
///     repaint: ticker, // any Listenable that fires each frame
///   ),
/// )
/// ```
class WorldPainter extends CustomPainter {
  /// Creates a world painter.
  WorldPainter({
    required this.bodies,
    required this.worldWidth,
    required this.worldHeight,
    this.worldLeft = 0,
    this.worldTop = 0,
    this.constraints = const <Constraint>[],
    this.highlightedBody,
    this.highlightColor = const Color(0xFFFFD166),
    this.defaultFillStyle,
    this.defaultStrokeStyle,
    this.constraintColor = const Color(0xFFFF5A3C),
    this.strokeWidth,
    this.shouldAlwaysRepaint = true,
    this.fit = BoxFit.fill,
    this.background,
    this.wireframes = false,
    this.showAngleIndicator = false,
    this.showVelocity = false,
    this.showBounds = false,
    this.showSleeping = true,
    this.showCollisions = false,
    this.pairs = const <Pair>[],
    super.repaint,
  });

  /// The bodies to draw.
  final List<Body> bodies;

  /// The constraints to draw.
  final List<Constraint> constraints;

  /// Width of the visible world, in world units.
  final double worldWidth;

  /// Height of the visible world, in world units.
  final double worldHeight;

  /// World x coordinate shown at the left edge. Change it to scroll.
  final double worldLeft;

  /// World y coordinate shown at the top edge. Change it to scroll.
  final double worldTop;

  /// A body to draw in [highlightColor] (e.g. the one being dragged).
  final Body? highlightedBody;

  /// Fill colour of [highlightedBody].
  final Color highlightColor;

  /// Fill colour for the bodies that were not given one.
  ///
  /// A body created without a `render.fillStyle` gets a colour of its own from a fixed palette (a dark one if it
  /// is static), and with this left null that is how it is drawn. Set it to draw all such bodies in one colour
  /// instead. Bodies with a fill colour of their own, given when they were made or set on `body.render` later,
  /// keep it.
  ///
  /// ```dart
  /// WorldPaint(bodies: bodies, worldWidth: 800, worldHeight: 600, defaultFillStyle: const Color(0xFF60A5FA))
  /// ```
  final Color? defaultFillStyle;

  /// Outline colour for the bodies that were not given one (`render.strokeStyle`). Null keeps the colour they
  /// got by default. See [defaultFillStyle].
  final Color? defaultStrokeStyle;

  /// Colour of constraints without their own `render.strokeStyle`.
  final Color constraintColor;

  /// Outline width, in world units, for the bodies that were not given one (`render.lineWidth`).
  ///
  /// By default a body has no outline (a static one a thin one, if it was not given a fill colour either), and
  /// with this left null that is how it is drawn. Set it to outline every such body. A body made with a
  /// `lineWidth` of its own, 0 included, keeps it.
  final double? strokeWidth;

  /// Whether [shouldRepaint] always returns true. Leave true for a running
  /// simulation, where the same body list is mutated in place.
  final bool shouldAlwaysRepaint;

  /// How the world rectangle is scaled into the canvas.
  ///
  /// [BoxFit.fill] (the default) stretches to the canvas, so give the widget
  /// the world's aspect ratio. [BoxFit.contain] keeps the aspect ratio and
  /// letterboxes; [BoxFit.cover] keeps it and crops.
  final BoxFit fit;

  /// Colour painted behind the world rectangle, if any.
  final Color? background;

  /// Draw outlines only, ignoring fill colours.
  final bool wireframes;

  /// Draw a line from each body's centre showing its rotation.
  final bool showAngleIndicator;

  /// Draw each body's velocity as a line from its centre.
  final bool showVelocity;

  /// Draw each body's axis-aligned bounding box.
  final bool showBounds;

  /// Draw sleeping bodies half transparent.
  final bool showSleeping;

  /// Draw the contact points and normals of [pairs].
  final bool showCollisions;

  /// The collision pairs to visualise when [showCollisions] is on, usually
  /// `engine.pairs.list`.
  final List<Pair> pairs;

  static const Color _fallbackFill = Color(0xFF888888);
  static const Color _fallbackStroke = Color(0xFFCCCCCC);

  /// The transform this painter uses for a canvas of [size].
  WorldTransform transformFor(Size size) {
    return WorldTransform.fit(
      size: size,
      worldWidth: worldWidth,
      worldHeight: worldHeight,
      worldLeft: worldLeft,
      worldTop: worldTop,
      fit: fit,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final WorldTransform transform = transformFor(size);
    canvas.save();
    canvas.translate(transform.offsetX, transform.offsetY);
    canvas.scale(transform.scaleX, transform.scaleY);

    if (background != null) {
      canvas.drawRect(Rect.fromLTWH(worldLeft, worldTop, worldWidth, worldHeight), Paint()..color = background!);
    }

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()..style = PaintingStyle.stroke;
    final Color? plainFill = defaultFillStyle, plainStroke = defaultStrokeStyle;
    final double? plainWidth = strokeWidth;

    for (final body in bodies) {
      if (!body.render.visible) continue;

      final bool isHighlighted = highlightedBody != null && identical(body, highlightedBody);
      final double sleepFade = (showSleeping && body.isSleeping) ? 0.5 : 1.0;

      // A compound body is drawn as its parts; parts[0] is only their hull.
      final bool isCompound = body.parts.length > 1;
      final int firstPart = isCompound ? 1 : 0;

      // Neighbouring polygon parts of a compound body that share their paints are collected and drawn as one path.
      // Filling them one by one would leave hairline seams where two anti-aliased edges meet, which is every
      // internal edge of a decomposed concave body.
      Path? batchFill;
      Path? batchOutline;
      Color batchFillColor = _fallbackFill;
      Color batchStrokeColor = _fallbackStroke;
      double batchLineWidth = 0;

      for (int k = firstPart; k < body.parts.length; k++) {
        final Body part = body.parts[k];
        if (part.vertices.isEmpty || !part.render.visible) continue;

        final BodyRenderOptions look = part.render;
        // What the part was given for want of a look of its own. (The pieces of a body made from an outline share
        // the body's.) Where it still has that, the painter's own defaults take over, if it was given any.
        final BodyRenderOptions? byDefault = identical(look, body.render) ? body.defaultRender : part.defaultRender;

        final double opacity = (look.opacity * sleepFade).clamp(0.0, 1.0);
        Color fill = look.fillStyle ?? plainFill ?? _fallbackFill;
        if (plainFill != null && byDefault?.fillStyle != null && look.fillStyle == byDefault!.fillStyle) {
          fill = plainFill;
        }
        if (isHighlighted) fill = highlightColor;
        Color stroke = look.strokeStyle ?? plainStroke ?? _fallbackStroke;
        if (plainStroke != null && byDefault?.strokeStyle != null && look.strokeStyle == byDefault!.strokeStyle) {
          stroke = plainStroke;
        }
        double lineWidth = look.lineWidth ?? plainWidth ?? 1;
        if (plainWidth != null && byDefault?.lineWidth != null && look.lineWidth == byDefault!.lineWidth) {
          lineWidth = plainWidth;
        }
        if (wireframes && lineWidth <= 0) lineWidth = 1;

        final Color fillColor = opacity < 1 ? fill.withValues(alpha: fill.a * opacity) : fill;
        final Color strokeColor = opacity < 1 ? stroke.withValues(alpha: stroke.a * opacity) : stroke;
        final double? r = part.circleRadius;
        final bool isCircle = r != null && r > 0;

        if (batchFill != null &&
            (isCircle ||
                fillColor != batchFillColor ||
                strokeColor != batchStrokeColor ||
                lineWidth != batchLineWidth)) {
          _drawBatch(
            canvas,
            batchFill,
            batchOutline,
            fillPaint,
            strokePaint,
            batchFillColor,
            batchStrokeColor,
            batchLineWidth,
          );
          batchFill = null;
          batchOutline = null;
        }

        fillPaint.color = fillColor;
        strokePaint
          ..color = strokeColor
          ..strokeWidth = lineWidth;

        // Bodies with a circleRadius are true circles.
        if (isCircle) {
          final center = Offset(part.position.x, part.position.y);
          if (!wireframes) canvas.drawCircle(center, r, fillPaint);
          if (lineWidth > 0) {
            canvas.drawCircle(center, r, strokePaint);
            if (!showAngleIndicator) {
              // Orientation tick so rotation is visible.
              final tip = Offset(
                part.position.x + r * 0.9 * math.cos(part.angle),
                part.position.y + r * 0.9 * math.sin(part.angle),
              );
              canvas.drawLine(center, tip, strokePaint);
            }
          }
          continue;
        }

        final vertices = part.vertices;
        final Path path = isCompound ? (batchFill ??= Path()) : Path();
        path.moveTo(vertices.first.x, vertices.first.y);
        bool hasInternalEdges = vertices.first.isInternal;
        for (var i = 1; i < vertices.length; i++) {
          path.lineTo(vertices[i].x, vertices[i].y);
          if (vertices[i].isInternal) hasInternalEdges = true;
        }
        path.close();

        if (isCompound) {
          batchFillColor = fillColor;
          batchStrokeColor = strokeColor;
          batchLineWidth = lineWidth;
          if (lineWidth > 0) {
            // Leave out the edges this part shares with a neighbouring part,
            // so that a decomposed concave body shows only its true outline.
            final Path outline = batchOutline ??= Path();
            for (var i = 0; i < vertices.length; i++) {
              if (hasInternalEdges && vertices[i].isInternal) continue;
              final next = vertices[(i + 1) % vertices.length];
              outline
                ..moveTo(vertices[i].x, vertices[i].y)
                ..lineTo(next.x, next.y);
            }
          }
          continue;
        }

        if (!wireframes) canvas.drawPath(path, fillPaint);
        if (lineWidth > 0) canvas.drawPath(path, strokePaint);
      }

      if (batchFill != null) {
        _drawBatch(
          canvas,
          batchFill,
          batchOutline,
          fillPaint,
          strokePaint,
          batchFillColor,
          batchStrokeColor,
          batchLineWidth,
        );
      }
    }

    _paintConstraints(canvas);
    if (showBounds || showAngleIndicator || showVelocity) _paintBodyDebug(canvas);
    if (showCollisions) _paintCollisions(canvas);

    canvas.restore();
  }

  /// Draws the collected polygon parts of one compound body: one fill for all of them, then their outline.
  void _drawBatch(
    Canvas canvas,
    Path fill,
    Path? outline,
    Paint fillPaint,
    Paint strokePaint,
    Color fillColor,
    Color strokeColor,
    double lineWidth,
  ) {
    if (!wireframes) {
      fillPaint.color = fillColor;
      canvas.drawPath(fill, fillPaint);
    }
    if (outline != null && lineWidth > 0) {
      strokePaint
        ..color = strokeColor
        ..strokeWidth = lineWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(outline, strokePaint);
      strokePaint.strokeCap = StrokeCap.butt;
    }
  }

  void _paintConstraints(Canvas canvas) {
    final constraintPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final anchorPaint = Paint()..style = PaintingStyle.fill;

    for (final c in constraints) {
      final ConstraintRenderOptions render = c.render;
      if (!render.visible || render.type == ConstraintRenderType.none) continue;

      // Anchors are stored as offsets already rotated with their body, so the
      // world position is simply body position + offset.
      final Vector a = c.worldPointA;
      final Vector b = c.worldPointB;
      final Color color = render.strokeStyle ?? constraintColor;
      constraintPaint
        ..color = color
        ..strokeWidth = render.lineWidth;
      anchorPaint.color = color;

      final Offset start = Offset(a.x, a.y);
      final Offset end = Offset(b.x, b.y);

      switch (render.type) {
        case ConstraintRenderType.pin:
          canvas.drawCircle(start, math.max(3, render.lineWidth * 1.5), anchorPaint);
        case ConstraintRenderType.spring:
          canvas.drawPath(_springPath(start, end), constraintPaint);
        case ConstraintRenderType.line:
        case ConstraintRenderType.none:
          final double? full = c.maxLength;
          if (full != null && c.minLength == null && c.isSlack) {
            canvas.drawPath(_slackPath(start, end, full), constraintPaint);
          } else {
            canvas.drawLine(start, end, constraintPaint);
          }
      }

      if (render.anchors) {
        canvas.drawCircle(start, 3, anchorPaint);
        canvas.drawCircle(end, 3, anchorPaint);
      }
    }
  }

  /// A curve of the given [length] hanging from [start] to [end]: how a rope that is longer than the gap between
  /// its ends is drawn. It hangs towards the bottom of the screen.
  Path _slackPath(Offset start, Offset end, double length) {
    final Path path = Path()..moveTo(start.dx, start.dy);
    final double chord = (end - start).distance;
    final Offset middle = (start + end) / 2;

    // The curve is a parabola with its control point straight below the middle. The lower that point, the longer
    // the curve; it is as long as the rope somewhere between the chord itself and twice the depth of a V of that
    // length. Halving the range a dozen times finds the place to well under a pixel.
    double lengthAt(double drop) {
      final Offset control = middle + Offset(0, drop);
      double sum = 0;
      Offset last = start;
      for (int i = 1; i <= 12; i++) {
        final double t = i / 12, u = 1 - t;
        final Offset point = start * (u * u) + control * (2 * u * t) + end * (t * t);
        sum += (point - last).distance;
        last = point;
      }
      return sum;
    }

    double low = 0, high = math.sqrt(math.max(0, length * length - chord * chord));
    for (int i = 0; i < 12; i++) {
      final double drop = (low + high) / 2;
      if (lengthAt(drop) < length) {
        low = drop;
      } else {
        high = drop;
      }
    }
    final double drop = (low + high) / 2;
    path.quadraticBezierTo(middle.dx, middle.dy + drop, end.dx, end.dy);
    return path;
  }

  /// A zig-zag from [start] to [end].
  Path _springPath(Offset start, Offset end) {
    final Offset delta = end - start;
    final double length = delta.distance;
    final Path path = Path()..moveTo(start.dx, start.dy);
    if (length < 1e-6) return path;

    final Offset normal = Offset(-delta.dy, delta.dx) / length;
    final int coils = (length / 5).ceil().clamp(12, 20);

    for (int i = 1; i < coils; i++) {
      final double offset = i.isEven ? 1 : -1;
      final Offset point = start + delta * (i / coils) + normal * (offset * 4);
      path.lineTo(point.dx, point.dy);
    }
    path.lineTo(end.dx, end.dy);
    return path;
  }

  void _paintBodyDebug(Canvas canvas) {
    final boundsPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x66FFFFFF);
    final anglePaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xCCCD5C5C);
    final velocityPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF6495ED);

    for (final body in bodies) {
      if (!body.render.visible) continue;

      if (showBounds) {
        final int firstPart = body.parts.length > 1 ? 1 : 0;
        for (int k = firstPart; k < body.parts.length; k++) {
          final Bounds b = body.parts[k].bounds;
          if (b.isFinite) canvas.drawRect(Rect.fromLTRB(b.min.x, b.min.y, b.max.x, b.max.y), boundsPaint);
        }
      }

      if (showAngleIndicator && !body.isStatic) {
        final double reach = body.circleRadius ?? math.min(body.bounds.width, body.bounds.height) / 2;
        canvas.drawLine(
          Offset(body.position.x, body.position.y),
          Offset(body.position.x + reach * math.cos(body.angle), body.position.y + reach * math.sin(body.angle)),
          anglePaint,
        );
      }

      if (showVelocity && !body.isStatic) {
        canvas.drawLine(
          Offset(body.position.x, body.position.y),
          Offset(body.position.x + body.velocity.x * 2, body.position.y + body.velocity.y * 2),
          velocityPaint,
        );
      }
    }
  }

  void _paintCollisions(Canvas canvas) {
    final contactPaint =
        Paint()
          ..style = PaintingStyle.fill
          ..color = const Color(0xB3FFFFFF);
    final normalPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xB3FFA500);

    for (final pair in pairs) {
      if (!pair.isActive) continue;
      final Vector? normal = pair.collision.normal;

      for (final contact in pair.activeContacts) {
        final Offset point = Offset(contact.vertex.x, contact.vertex.y);
        canvas.drawRect(Rect.fromCenter(center: point, width: 3.5, height: 3.5), contactPaint);
        if (normal != null) {
          canvas.drawLine(point, point - Offset(normal.x * 8, normal.y * 8), normalPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant WorldPainter oldDelegate) =>
      shouldAlwaysRepaint ||
      oldDelegate.bodies != bodies ||
      oldDelegate.constraints != constraints ||
      oldDelegate.pairs != pairs ||
      oldDelegate.highlightedBody != highlightedBody ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.worldWidth != worldWidth ||
      oldDelegate.worldHeight != worldHeight ||
      oldDelegate.worldLeft != worldLeft ||
      oldDelegate.worldTop != worldTop ||
      oldDelegate.fit != fit ||
      oldDelegate.background != background ||
      oldDelegate.defaultFillStyle != defaultFillStyle ||
      oldDelegate.defaultStrokeStyle != defaultStrokeStyle ||
      oldDelegate.constraintColor != constraintColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.wireframes != wireframes ||
      oldDelegate.showAngleIndicator != showAngleIndicator ||
      oldDelegate.showVelocity != showVelocity ||
      oldDelegate.showBounds != showBounds ||
      oldDelegate.showSleeping != showSleeping ||
      oldDelegate.showCollisions != showCollisions;
}

/// Conversions between engine vectors and Flutter offsets.
extension VectorToOffset on Vector {
  /// This vector as a Flutter [Offset].
  Offset toOffset() => Offset(x, y);
}

/// Conversions between Flutter offsets and engine vectors.
extension OffsetToVector on Offset {
  /// This offset as an engine [Vector].
  Vector toVector() => Vector(dx, dy);
}

/// Conversions between engine bounds and Flutter rectangles.
extension BoundsToRect on Bounds {
  /// These bounds as a Flutter [Rect].
  Rect toRect() => Rect.fromLTRB(min.x, min.y, max.x, max.y);
}
