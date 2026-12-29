import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFFB923C);
const Color _light = Color(0xFF94A3B8);
const Color _marker = Color(0xFFFFFFFF);

/// Compound bodies: several simple bodies welded into one with
/// `Body.create(BodyOptions(parts: [...]))`. The parts keep their own shape,
/// density and colour but move as a single rigid body, whose position is the
/// combined centre of mass. Each one is tossed up with some spin: the marked
/// centre of mass flies a smooth arc while the rest of the body whirls
/// around it.
final Demo compoundDemo = Demo(
  slug: 'compound',
  name: 'Compound Bodies',
  description: 'Hammers and dumbbells welded from parts tumble about their centre of mass',
  category: DemoCategory.shapes,
  icon: Icons.hardware_rounded,
  accent: _accent,
  sourceFile: 'compound_demo.dart',
  hint: 'Throw one: it spins about the marked centre of mass, not about its middle',
  uses: ['Body.create', 'BodyOptions.parts', 'BodyOptions.density', 'Body.setVelocity', 'Body.setAngularVelocity'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _recordTrails,
  overlayPainter: _paintOverlay,
);

const String _label = 'compound';

/// How many steps of its path each centre of mass leaves behind.
const int _trailLength = 36;

/// Welds [parts] into one body. Material properties set here apply to the
/// whole body; each part contributes its own shape, mass and look.
Body _weld(List<Body> parts) {
  return Body.create(BodyOptions(label: _label, parts: parts, restitution: 0.35, friction: 0.3, frictionAir: 0.004));
}

/// A light handle with a head four times as dense: the centre of mass sits
/// just below the head.
Body _hammer(double x, double y) {
  return _weld([
    Bodies.rectangle(x, y + 15, 12, 90, BodyOptions(render: solid(_light))),
    Bodies.rectangle(x, y - 45, 58, 30, BodyOptions(density: 0.004, render: solid(_accent))),
  ]);
}

/// Two circles of different size joined by a thin bar.
Body _dumbbell(double x, double y) {
  return _weld([
    Bodies.rectangle(x, y, 80, 8, BodyOptions(render: solid(_light))),
    Bodies.circle(x - 40, y, 22, BodyOptions(render: solid(shade(_accent, -0.12)))),
    Bodies.circle(x + 40, y, 12, BodyOptions(render: solid(shade(_accent, 0.3)))),
  ]);
}

/// A long bar crossed by a short one near its top.
Body _cross(double x, double y) {
  final part = BodyOptions(render: solid(shade(_accent, 0.25)));
  return _weld([Bodies.rectangle(x, y, 18, 104, part), Bodies.rectangle(x, y - 22, 66, 18, part)]);
}

/// An "L": two boxes meeting at a corner.
Body _lShape(double x, double y) {
  final part = BodyOptions(render: solid(shade(_accent, -0.2)));
  return _weld([Bodies.rectangle(x, y, 20, 84, part), Bodies.rectangle(x + 36, y + 32, 52, 20, part)]);
}

void _build(Composite world, math.Random rng) {
  const factories = [_hammer, _dumbbell, _cross, _lShape];
  final int count = WorldDimensions.isWide ? 8 : 4;

  // Spread across the stage at two heights, already flying and spinning.
  for (int i = 0; i < count; i++) {
    final double x = WorldDimensions.innerLeft + WorldDimensions.innerWidth * (i + 0.5) / count;
    final double y = WorldDimensions.innerBottom - (i.isEven ? 130 : 330);
    final Body body = factories[i % factories.length](x, y);
    body.setVelocity(Vector((rng.nextDouble() - 0.5) * 3, i.isEven ? -11 : -5));
    body.setAngularVelocity((i.isEven ? 1 : -1) * (0.12 + rng.nextDouble() * 0.08));
    world.add(body);
  }
}

void _setup(DemoContext ctx) {
  final List<Body> bodies = [
    for (final body in ctx.world.bodies)
      if (body.label == _label) body,
  ];
  ctx.data['trails'] = <Body, List<Offset>>{for (final body in bodies) body: <Offset>[]};

  // Toss the bodies up one after another, each towards a random landing spot
  // (a toss this high stays in the air for about 100 steps).
  int next = 0;
  ctx.every(3.6 / bodies.length, delay: 1.2, () {
    final Body body = bodies[next++ % bodies.length];
    if (identical(body, ctx.draggedBody)) return;
    final math.Random rng = ctx.rng;
    final double target = ctx.layout.innerLeft + 60 + rng.nextDouble() * (ctx.layout.innerWidth - 120);
    body.setVelocity(Vector(((target - body.position.x) / 100).clamp(-5, 5), -13 - rng.nextDouble() * 3));
    body.setAngularVelocity((rng.nextBool() ? 1 : -1) * (0.13 + rng.nextDouble() * 0.1));
  });
}

void _recordTrails(DemoContext ctx, double delta) {
  final trails = ctx.data['trails']! as Map<Body, List<Offset>>;
  trails.forEach((body, trail) {
    // body.position of a compound body is its centre of mass.
    trail.add(Offset(body.position.x, body.position.y));
    if (trail.length > _trailLength) trail.removeAt(0);
  });
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final trails = ctx.data['trails']! as Map<Body, List<Offset>>;
  final trailPaint =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = _marker.withValues(alpha: 0.4);

  trails.forEach((body, trail) {
    if (trail.length > 1) canvas.drawPath(Path()..addPolygon(trail, false), trailPaint);
    _paintMarker(canvas, Offset(body.position.x, body.position.y));
  });

  // Legend.
  final Offset legend = Offset(ctx.layout.innerLeft + 18, ctx.layout.innerTop + 18);
  _paintMarker(canvas, legend);
  drawLabel(canvas, 'centre of mass', legend + const Offset(12, 0), anchor: Alignment.centerLeft);
}

/// A small target symbol.
void _paintMarker(Canvas canvas, Offset centre) {
  canvas.drawCircle(centre, 6, Paint()..color = kStageColor);
  canvas.drawCircle(
    centre,
    6,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = _marker,
  );
  canvas.drawCircle(centre, 2.5, Paint()..color = _marker);
}
