import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFA3E635);
const Color _pointColor = Color(0xFFF472B6);
const Color _bodyColor = Color(0xFF64748B);

/// Spatial queries: `Query.region` returns the bodies whose bounding box
/// overlaps a rectangle, and `Query.point` the bodies that contain a point.
/// A probe rectangle sweeps over a field of drifting bodies and a probe point
/// hops from body to body; every step the bodies each query returned are
/// tinted, and get their own colour back when they drop out of the result.
///
/// Watch the corners of the rectangle: `Query.region` compares bounding
/// boxes (drawn as thin frames), so it can report a body whose shape is still
/// just outside. `Query.point` tests the exact shape.
final Demo queriesDemo = Demo(
  slug: 'queries',
  name: 'Region & Point Queries',
  description: 'A probe rectangle and a probe point pick out the bodies they touch',
  category: DemoCategory.collision,
  icon: Icons.select_all_rounded,
  accent: _accent,
  sourceFile: 'queries_demo.dart',
  hint: 'Move the pointer (or drag a finger) over the stage to carry both probes, tap to add a body',
  uses: ['Query.region', 'Query.point', 'Bounds', 'Body.bounds', 'BodyRenderOptions.fillStyle'],
  // Weightless, so the field stays spread out.
  gravity: EngineGravityOptions(x: 0, y: 0),
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _addBody,
  overlayPainter: _paintOverlay,
);

/// Speed of the bodies, in world units per step.
const double _drift = 0.6;

const int _maxBodies = 80;

/// How long the probes stay on a pointer that has stopped moving, in seconds.
const double _pointerHold = 4;

/// What the scene remembers between steps.
class _State {
  /// The bodies the queries look at, with the colour each one owns.
  final Map<Body, Color> colors = <Body, Color>{};

  /// Centre of the probe rectangle, and the rectangle itself.
  Vector centre = Vector(0, 0);
  Bounds region = Bounds.fromLTRB(0, 0, 0, 0);

  /// The probe point, and the body it is heading for.
  Vector point = Vector(0, 0);
  late Body target;

  Vector? lastPointer;
  double pointerMovedAt = 0;
  List<Body> inRegion = const <Body>[];
  List<Body> underPoint = const <Body>[];
}

_State _stateOf(DemoContext ctx) => ctx.data['state']! as _State;

Body _body(math.Random rng, double x, double y) {
  final double size = 16 + rng.nextDouble() * 11;
  final options = BodyOptions(
    restitution: 1,
    friction: 0,
    frictionAir: 0,
    angle: rng.nextDouble() * math.pi,
    velocity: Vector(0, _drift).rotate(rng.nextDouble() * 2 * math.pi),
    angularVelocity: (rng.nextDouble() - 0.5) * 0.02,
    render: solid(shade(_bodyColor, rng.nextDouble() * 0.35 - 0.2)),
  );
  return switch (rng.nextInt(3)) {
    0 => Bodies.circle(x, y, size, options),
    1 => Bodies.rectangle(x, y, size * 2.2, size * 1.3, options),
    _ => Bodies.polygon(x, y, 3 + rng.nextInt(4), size * 1.2, options),
  };
}

void _build(Composite world, math.Random rng) {
  // One body per cell of a loose grid.
  final int columns = WorldDimensions.isWide ? 11 : 4;
  final int rows = 5;
  final double cellWidth = WorldDimensions.innerWidth / columns;
  final double cellHeight = WorldDimensions.innerHeight / rows;

  for (int i = 0; i < columns * rows; i++) {
    world.add(
      _body(
        rng,
        WorldDimensions.innerLeft + (i % columns + 0.5) * cellWidth + (rng.nextDouble() - 0.5) * 24,
        WorldDimensions.innerTop + (i ~/ columns + 0.5) * cellHeight + (rng.nextDouble() - 0.5) * 24,
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  final state = _State();
  ctx.data['state'] = state;
  for (final body in ctx.world.bodies) {
    if (!body.isStatic) state.colors[body] = body.render.fillStyle!;
  }

  // Both probes start in the middle. The point picks a new body to visit every now and then.
  Body anyBody() => state.colors.keys.elementAt(ctx.rng.nextInt(state.colors.length));
  state.centre = Vector(ctx.layout.centerX, ctx.layout.centerY);
  state.point = Vector(ctx.layout.centerX, ctx.layout.centerY);
  state.target = anyBody();
  ctx.every(1.7, () => state.target = anyBody());
}

/// Adds a body where the stage was tapped; beyond [_maxBodies] the oldest one goes.
void _addBody(DemoContext ctx, Vector position) {
  final _State state = _stateOf(ctx);
  final Body body = _body(ctx.rng, position.x, position.y);
  state.colors[body] = body.render.fillStyle!;
  ctx.world.add(body);

  if (state.colors.length > _maxBodies) {
    final Body oldest = state.colors.keys.first;
    state.colors.remove(oldest);
    ctx.world.remove(oldest);
    if (identical(state.target, oldest)) state.target = body;
  }
}

void _update(DemoContext ctx, double delta) {
  final _State state = _stateOf(ctx);
  final WorldLayout layout = ctx.layout;
  final double halfWidth = layout.isWide ? 110 : 75;
  const double halfHeight = 60;

  // Both probes go to the pointer while it is in use. Otherwise the
  // rectangle wanders along a smooth loop and the point glides to the body
  // it is visiting.
  final Vector? pointer = _movingPointer(ctx, state);
  final double t = ctx.elapsed;
  final Vector loop = Vector(
    layout.centerX + (layout.innerWidth / 2 - halfWidth - 8) * math.sin(t * 0.43),
    layout.centerY + (layout.innerHeight / 2 - halfHeight - 8) * math.sin(t * 0.31 + 1),
  );
  final double pace = pointer == null ? 0.05 : 0.3;
  state.centre += ((pointer ?? loop) - state.centre) * pace;
  state.point += ((pointer ?? state.target.position) - state.point) * pace;

  final Vector centre = state.centre;
  state.region = Bounds.fromLTRB(
    centre.x - halfWidth,
    centre.y - halfHeight,
    centre.x + halfWidth,
    centre.y + halfHeight,
  );

  // The queries run on the list they are given: here the drifting bodies,
  // without the walls.
  final List<Body> bodies = state.colors.keys.toList();
  state.inRegion = Query.region(bodies, state.region);
  state.underPoint = Query.point(bodies, state.point);

  for (final body in bodies) {
    body.render.fillStyle =
        state.underPoint.contains(body)
            ? _pointColor
            : state.inRegion.contains(body)
            ? _accent
            : state.colors[body];

    // Slow contacts are resolved without bounce: keep the field drifting.
    if (body.speed < _drift && !identical(body, ctx.draggedBody)) body.setSpeed(body.speed + 0.01);
  }
}

/// The pointer, as long as it keeps moving. `ctx.pointer` is the last known
/// position: after a tap on a touch screen it stays where the finger was, so
/// a pointer that has rested for a few seconds no longer counts.
Vector? _movingPointer(DemoContext ctx, _State state) {
  final Vector? pointer = ctx.pointer;
  if (pointer == null) return null;
  final Vector? last = state.lastPointer;
  if (last == null || last.x != pointer.x || last.y != pointer.y) {
    state.lastPointer = pointer.clone();
    state.pointerMovedAt = ctx.elapsed;
  }
  return ctx.elapsed - state.pointerMovedAt < _pointerHold ? pointer : null;
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  final _State state = _stateOf(ctx);
  final Rect region = state.region.toRect();
  final Offset point = state.point.toOffset();
  final stroke =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;

  // The bounding boxes that made Query.region report each body.
  for (final body in state.inRegion) {
    canvas.drawRect(body.bounds.toRect(), stroke..color = _accent.withValues(alpha: 0.45));
  }

  canvas.drawRect(region, Paint()..color = _accent.withValues(alpha: 0.1));
  canvas.drawRect(region, stroke..color = _accent);
  drawLabel(
    canvas,
    'Query.region: ${state.inRegion.length}',
    region.topLeft - const Offset(0, 10),
    color: _accent,
    anchor: Alignment.centerLeft,
  );

  // A cross-hair for the probe point.
  stroke
    ..color = Colors.white
    ..strokeWidth = 2;
  canvas.drawCircle(point, 7, stroke);
  canvas.drawLine(point - const Offset(17, 0), point + const Offset(17, 0), stroke);
  canvas.drawLine(point - const Offset(0, 17), point + const Offset(0, 17), stroke);
  // The read-out sits beside the cross-hair, on the side that has room for it.
  final bool onLeft = point.dx > ctx.width - 160;
  drawLabel(
    canvas,
    'Query.point: ${state.underPoint.length}',
    point + Offset(onLeft ? -20 : 20, 18),
    color: _pointColor,
    anchor: onLeft ? Alignment.centerRight : Alignment.centerLeft,
  );
}
