import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF38BDF8);
const Color _wood = Color(0xFFD9A066);
const Color _stone = Color(0xFF94A3B8);
const Color _cork = Color(0xFFFDE68A);

/// Floating and sinking: one call to `Forces.buoyancy` per body and step pushes the submerged part of each body
/// up with the weight of the water it displaces, so how high a body rides depends only on its density. Cork
/// floats high, wood half under, stone goes to the bottom, and the boat carries whatever lands on its deck until
/// it is overloaded.
final Demo buoyancyDemo = Demo(
  slug: 'buoyancy',
  name: 'Buoyancy',
  description: 'Cork, wood and stone in water: what floats depends on density alone',
  category: DemoCategory.forces,
  icon: Icons.water_rounded,
  accent: _accent,
  sourceFile: 'buoyancy_demo.dart',
  hint: 'Push things under and let go, or drop stones onto the boat',
  uses: ['Forces.buoyancy', 'BodyOptions.density', 'Engine.onBeforeUpdate', 'Bodies.fromVertices'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _float,
  onTap: _dropStone,
  overlayPainter: _paintWater,
);

/// The water fills the lower part of the stage.
double _surface(WorldLayout layout) => layout.innerTop + layout.innerHeight * 0.5;

/// Density of the water, in the units of `BodyOptions.density`: anything lighter floats.
const double _water = 0.002;

Body _block(double x, double y, double size, double density, Color color, String label) {
  return Bodies.rectangle(
    x,
    y,
    size,
    size,
    BodyOptions(density: density, friction: 0.4, restitution: 0.1, label: label, render: solid(color)),
  );
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final double surface = _surface(layout);
  final double span = layout.innerWidth;
  double at(double fraction) => layout.innerLeft + span * fraction;

  world.add([
    // A quarter, a half and four fifths of the water's density: that much of each block ends up under water.
    _block(at(0.12), surface - 60, 46, _water * 0.25, _cork, 'cork'),
    _block(at(0.30), surface - 60, 46, _water * 0.5, _wood, 'wood'),
    _block(at(0.88), surface - 60, 46, _water * 0.8, shade(_wood, -0.35), 'wet wood'),
    // Twice the water's density: it sinks.
    _block(at(0.72), surface - 120, 40, _water * 2, _stone, 'stone'),
    // A boat: a hull that is wide on deck and narrow at the keel, light enough to carry cargo.
    Bodies.fromVertices(at(0.52), surface - 30, [
      Vector(0, 0),
      Vector(150, 0),
      Vector(122, 40),
      Vector(28, 40),
    ], BodyOptions(density: _water * 0.3, friction: 0.6, label: 'boat', render: solid(shade(_accent, 0.35)))),
  ]);
}

void _setup(DemoContext ctx) {
  final stones = <Body>[];
  ctx.data['stones'] = stones;
  ctx.data['ripples'] = <_Ripple>[];

  // A stone falls from the sky every few seconds; the oldest are taken out so the bottom does not fill up.
  void drop(double x, double y) {
    final double size = 16 + ctx.rng.nextDouble() * 14;
    final Body stone = Bodies.polygon(
      x,
      y,
      5 + ctx.rng.nextInt(3),
      size / 2,
      BodyOptions(density: _water * 2.2, friction: 0.5, label: 'stone', render: solid(_stone)),
    );
    stones.add(stone);
    ctx.world.add(stone);
    if (stones.length > (ctx.isPreview ? 6 : 12)) ctx.world.remove(stones.removeAt(0));
  }

  ctx.data['drop'] = drop;
  ctx.every(2.2, () {
    drop(ctx.layout.innerLeft + 40 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - 80), ctx.layout.innerTop + 30);
  }, delay: 0.6);
}

void _dropStone(DemoContext ctx, Vector position) {
  (ctx.data['drop']! as void Function(double, double))(position.x, position.y);
}

void _float(DemoContext ctx, double delta) {
  final double surface = _surface(ctx.layout);
  final ripples = ctx.data['ripples']! as List<_Ripple>;

  for (final Body body in ctx.world.allBodies()) {
    final bool wasDry = body.bounds.max.y - body.velocity.y <= surface;
    final double submerged = Forces.buoyancy(body, surfaceY: surface, fluidDensity: _water);
    // A ring where something has just hit the water.
    if (wasDry && submerged > 0 && body.velocity.y > 2 && ripples.length < 12) {
      ripples.add(_Ripple(body.position.x, ctx.elapsed, body.velocity.y));
    }
  }
  ripples.removeWhere((ripple) => ctx.elapsed - ripple.start > 1.2);
}

/// A splash: where and when something entered the water, and how fast.
class _Ripple {
  _Ripple(this.x, this.start, this.speed);

  final double x;
  final double start;
  final double speed;
}

void _paintWater(DemoContext ctx, Canvas canvas) {
  final WorldLayout layout = ctx.layout;
  final double surface = _surface(layout);

  // The water is drawn over the bodies, so what is under it looks submerged. Its surface is a slow wave.
  final Path water = Path()..moveTo(layout.innerLeft, layout.innerBottom);
  for (double x = layout.innerLeft; x <= layout.innerRight; x += 12) {
    water.lineTo(x, surface + 2.5 * math.sin(x * 0.035 + ctx.elapsed * 1.8));
  }
  water
    ..lineTo(layout.innerRight, surface)
    ..lineTo(layout.innerRight, layout.innerBottom)
    ..close();
  canvas.drawPath(water, Paint()..color = _accent.withValues(alpha: 0.22));
  canvas.drawLine(
    Offset(layout.innerLeft, surface),
    Offset(layout.innerRight, surface),
    Paint()
      ..color = _accent.withValues(alpha: 0.55)
      ..strokeWidth = 1.2,
  );

  for (final _Ripple ripple in ctx.data['ripples']! as List<_Ripple>) {
    final double age = (ctx.elapsed - ripple.start) / 1.2;
    final double reach = (14 + ripple.speed * 5) * age;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(ripple.x, surface), width: reach * 2, height: reach * 0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.5 * (1 - age)),
    );
  }

  if (ctx.isPreview) return;
  for (final Body body in ctx.world.bodies) {
    if (body.label == 'stone' || body.label == 'boat' || body.isStatic) continue;
    drawLabel(canvas, body.label, Offset(body.position.x, body.bounds.min.y - 10), fontSize: 10);
  }
}
