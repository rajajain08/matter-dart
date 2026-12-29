import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF43F5E);
const List<Color> _neon = <Color>[_accent, Color(0xFF22D3EE), Color(0xFFFACC15), Color(0xFFA78BFA)];

/// Drawing a world yourself. The built-in painter is switched off and the
/// scene paints every body from its public state: `vertices` for polygons,
/// `position`, `circleRadius` and `angle` for circles. Here that becomes
/// glowing neon outlines that leave ghost trails as they drift.
final Demo customPainterDemo = Demo(
  slug: 'custom-painter',
  name: 'Custom Painter',
  description: 'Bodies drawn by the scene itself as neon outlines with ghost trails',
  category: DemoCategory.rendering,
  icon: Icons.brush_rounded,
  accent: _accent,
  sourceFile: 'custom_painter_demo.dart',
  hint: 'Tap to push the shapes apart. Drag one and let go to throw it',
  uses: [
    'Body.vertices',
    'Body.circleRadius',
    'Body.position',
    'Body.angle',
    'PhysicsView.renderBodies',
    'Body.setSpeed',
  ],
  gravity: EngineGravityOptions(x: 0, y: 0),
  renderBodies: false,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _push,
  overlayPainter: _paint,
);

const String _label = 'shape';

/// The speed, per step, the shapes are gently steered back to.
const double _cruise = 2.6;

/// How many ghost outlines trail behind each shape, and how many steps apart.
const int _ghosts = 6;
const int _ghostEvery = 3;

void _build(Composite world, math.Random rng) {
  // One shape in each of a random choice of grid cells, so that none start overlapping.
  const double cell = 82;
  final int columns = (WorldDimensions.innerWidth / cell).floor();
  final int rows = (WorldDimensions.innerHeight / cell).floor();
  final List<int> cells = List<int>.generate(columns * rows, (i) => i)..shuffle(rng);
  final int count = (cells.length * 0.55).round();

  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.centerX + (cells[i] % columns - (columns - 1) / 2) * cell;
    final double y = WorldDimensions.centerY + (cells[i] ~/ columns - (rows - 1) / 2) * cell;
    final double size = 16 + rng.nextDouble() * 14;
    final double heading = rng.nextDouble() * 2 * math.pi;
    final options = BodyOptions(
      label: _label,
      // Perfectly elastic and frictionless, in empty space: nothing stops.
      restitution: 1,
      friction: 0,
      frictionAir: 0,
      velocity: Vector(math.cos(heading), math.sin(heading)) * _cruise,
      angularVelocity: (rng.nextDouble() - 0.5) * 0.06,
      // The painter below reads the colour back from here.
      render: BodyRenderOptions(fillStyle: _neon[i % _neon.length]),
    );
    world.add(switch (i % 3) {
      0 => Bodies.circle(x, y, size, options),
      1 => Bodies.rectangle(x, y, size * 2, size * 1.5, options),
      _ => Bodies.polygon(x, y, 3 + rng.nextInt(4), size * 1.2, options),
    });
  }
}

void _setup(DemoContext ctx) {
  ctx.data['ghosts'] = <Body, List<Path>>{};
}

void _update(DemoContext ctx, double delta) {
  final ghosts = ctx.data['ghosts']! as Map<Body, List<Path>>;

  for (final body in ctx.world.bodies) {
    if (body.label != _label) continue;

    // Collisions between polygons are not perfectly elastic, so nudge every
    // shape (except one in the user's hand) back towards its cruising speed.
    if (!identical(body, ctx.draggedBody)) body.setSpeed(body.speed + (_cruise - body.speed) * 0.02);

    if (ctx.stepCount % _ghostEvery == 0) {
      final List<Path> trail = ghosts.putIfAbsent(body, () => <Path>[]);
      trail.add(_outline(body));
      if (trail.length > _ghosts) trail.removeAt(0);
    }
  }
}

void _push(DemoContext ctx, Vector position) {
  Forces.explosion(ctx.world.bodies, position, radius: 220, speed: 8);
}

/// The outline of [body] in world coordinates.
Path _outline(Body body) {
  final Offset centre = Offset(body.position.x, body.position.y);
  final double? radius = body.circleRadius;
  if (radius != null) {
    // A true circle: its vertices are only a rough polygon, so draw it from
    // its radius, with a spoke that shows the rotation.
    return Path()
      ..addOval(Rect.fromCircle(center: centre, radius: radius))
      ..moveTo(centre.dx, centre.dy)
      ..relativeLineTo(math.cos(body.angle) * radius, math.sin(body.angle) * radius);
  }
  // `vertices` are the corners in world space, already moved and rotated.
  return Path()..addPolygon([for (final vertex in body.vertices) Offset(vertex.x, vertex.y)], true);
}

void _paint(DemoContext ctx, Canvas canvas) {
  final ghosts = ctx.data['ghosts']! as Map<Body, List<Path>>;
  final stroke =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;

  // The enclosure: its bodies are not painted either, so outline the space inside it.
  final WorldLayout layout = ctx.layout;
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTRB(layout.innerLeft, layout.innerTop, layout.innerRight, layout.innerBottom),
      const Radius.circular(3),
    ),
    stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x4DFFFFFF),
  );

  for (final body in ctx.world.bodies) {
    if (body.label != _label) continue;
    final Color color = identical(body, ctx.draggedBody) ? Colors.white : body.render.fillStyle!;

    // Older ghosts are fainter.
    final List<Path> trail = ghosts[body] ?? const <Path>[];
    for (int i = 0; i < trail.length; i++) {
      canvas.drawPath(
        trail[i],
        stroke
          ..strokeWidth = 1
          ..color = color.withValues(alpha: 0.4 * (i + 1) / trail.length),
      );
    }

    // A wide faint stroke under a narrow bright one reads as a glow, without a blur filter.
    final Path outline = _outline(body);
    canvas.drawPath(outline, Paint()..color = color.withValues(alpha: 0.1));
    for (final (double width, double alpha) in const [(11.0, 0.12), (6.0, 0.28), (2.0, 1.0)]) {
      canvas.drawPath(
        outline,
        stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: alpha),
      );
    }
  }
}
