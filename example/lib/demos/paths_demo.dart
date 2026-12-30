import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF472B6);
const Color _steel = Color(0xFF475569);

/// Bodies from Flutter paths: anything a `Path`, a `ShapeBorder` or SVG path
/// data can describe becomes a rigid body. Curves are followed with short
/// straight edges and concave shapes are cut into convex pieces, all inside
/// the factory.
///
/// The bowl is a static body made with `Bodies.fromPath`, which leaves the
/// body exactly where the path is drawn: the thin line painted on top of it
/// is the original path.
final Demo pathsDemo = Demo(
  slug: 'paths',
  name: 'Paths & SVG',
  description: 'Hearts, stars, moons and a curved bowl made from Flutter paths and SVG path data',
  category: DemoCategory.shapes,
  icon: Icons.gesture_rounded,
  accent: _accent,
  sourceFile: 'paths_demo.dart',
  hint: 'Tap to drop the next shape; drag them around the bowl',
  uses: ['Bodies.fromSvgPath', 'Bodies.fromPath', 'Bodies.fromShapeBorder', 'Svg.parsePath', 'Vertices.outlines'],
  build: _build,
  onSetup: _setup,
  onTap: _onTap,
  overlayPainter: _paintBowlPath,
);

/// SVG path data, as copied from the `d` attribute of a `<path>`.
const String _heart = 'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z';
const String _moon = 'M30 0 A30 30 0 1 0 30 60 A40 40 0 0 1 30 0 Z';
const String _cloud = 'M20 50 A20 20 0 0 1 24 12 A24 24 0 0 1 68 14 A18 18 0 0 1 82 50 Z';
const String _bolt = 'M30 0 L0 44 L22 44 L10 80 L50 30 L28 30 Z';

/// A gear, drawn the way any custom painter would draw it.
Path _gearPath({int teeth = 8, double inner = 20, double outer = 29}) {
  final Path path = Path();
  final int corners = teeth * 4;
  for (int i = 0; i < corners; i++) {
    // Two corners on the outer circle, then two on the inner one.
    final double radius = i % 4 < 2 ? outer : inner;
    final double angle = (i + 0.5) * 2 * math.pi / corners;
    final double x = radius * math.cos(angle), y = radius * math.sin(angle);
    i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
  }
  return path..close();
}

/// A soft blob out of two Bézier curves.
Path _blobPath() {
  return Path()
    ..moveTo(20, 0)
    ..cubicTo(60, -18, 86, 28, 58, 52)
    ..quadraticBezierTo(14, 70, 0, 34)
    ..quadraticBezierTo(-4, 8, 20, 0)
    ..close();
}

/// The shapes that rain down, each from a different source.
const int _kinds = 8;

Body _shape(math.Random rng, int kind, double x, double y) {
  final options = BodyOptions(
    angle: rng.nextDouble() * 2 * math.pi,
    angularVelocity: (rng.nextDouble() - 0.5) * 0.1,
    restitution: 0.3,
    friction: 0.2,
    render: solid(shade(_accent, 0.5 - (kind % 4) * 0.2)),
  );
  final Vector at = Vector(x, y);
  switch (kind % _kinds) {
    case 0:
      return Bodies.fromSvgPath(x, y, _heart, scale: 0.55, options: options);
    case 1:
      return Bodies.fromPath(
        const StarBorder(points: 5, innerRadiusRatio: 0.5).getOuterPath(const Rect.fromLTWH(0, 0, 62, 62)),
        position: at,
        options: options,
      );
    case 2:
      return Bodies.fromSvgPath(x, y, _moon, options: options);
    case 3:
      return Bodies.fromPath(_gearPath(), position: at, options: options);
    case 4:
      return Bodies.fromSvgPath(x, y, _cloud, scale: 0.8, options: options);
    case 5:
      return Bodies.fromPath(
        const StadiumBorder().getOuterPath(const Rect.fromLTWH(0, 0, 76, 30)),
        position: at,
        options: options,
      );
    case 6:
      return Bodies.fromSvgPath(x, y, _bolt, scale: 0.9, options: options);
    default:
      return Bodies.fromPath(_blobPath(), position: at, options: options);
  }
}

/// The curved floor of the bowl, from the left wall to the right wall, in world coordinates.
Path _bowlCurve(WorldLayout layout) {
  final double rim = layout.innerBottom - (layout.isWide ? 210 : 150);
  return Path()
    ..moveTo(layout.innerLeft, rim)
    ..cubicTo(
      layout.innerLeft + 30,
      layout.innerBottom + 40,
      layout.innerRight - 30,
      layout.innerBottom + 40,
      layout.innerRight,
      rim,
    );
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  // Close the curve along the floor to give the bowl a body.
  final Path bowl =
      _bowlCurve(layout)
        ..lineTo(layout.innerRight, layout.innerBottom)
        ..lineTo(layout.innerLeft, layout.innerBottom)
        ..close();
  // Without a position the body is placed where the path is: the bowl's rim meets the side walls exactly.
  world.add(Bodies.fromPath(bowl, options: BodyOptions(isStatic: true, friction: 0.3, render: solid(_steel))));
}

void _setup(DemoContext ctx) {
  final int maxShapes = ctx.isPreview ? 10 : ctx.layout.scaledBodyCount(14, max: 30);
  final shapes = <Body>[];
  int dropped = 0;

  void drop(double x, double y) {
    final Body shape = _shape(ctx.rng, dropped++, x, y);
    shapes.add(shape);
    ctx.world.add(shape);
    if (shapes.length > maxShapes) ctx.world.remove(shapes.removeAt(0));
  }

  double randomX() => ctx.layout.innerLeft + 60 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - 120);

  // Open with one of each already falling, spread over the width and two heights.
  for (int i = 0; i < _kinds; i++) {
    final double x = ctx.layout.innerLeft + ctx.layout.innerWidth * (i + 0.5) / _kinds;
    drop(x, ctx.layout.innerTop + (i.isEven ? 60 : 170));
  }
  ctx.every(ctx.layout.isWide ? 0.7 : 1.1, () => drop(randomX(), ctx.layout.innerTop + 50));
  ctx.data['drop'] = drop;
}

void _onTap(DemoContext ctx, Vector position) {
  (ctx.data['drop']! as void Function(double, double))(position.x, position.y);
}

/// The curve the bowl was made from, drawn on top of the body made from it.
void _paintBowlPath(DemoContext ctx, Canvas canvas) {
  canvas.drawPath(
    _bowlCurve(ctx.layout),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = shade(_accent, 0.2),
  );
}
