import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF43F5E);
const Color _obstacleColor = Color(0xFF64748B);
const Color _normalColor = Color(0xFF7DD3FC);

/// Ray casting: `Query.raycast` returns the first body a line segment runs
/// into, the exact point where it enters and the surface normal there. A
/// laser sweeps round from the middle of the stage; the beam stops at its
/// hit point and outlines what it hit, a short blue line shows the normal,
/// and the beam is mirrored about that normal and cast once more.
final Demo raycastDemo = Demo(
  slug: 'raycast',
  name: 'Raycast',
  description: 'A sweeping laser stops at the first body it meets and reflects off it',
  category: DemoCategory.collision,
  icon: Icons.highlight_rounded,
  accent: _accent,
  sourceFile: 'raycast_demo.dart',
  hint: 'Move the pointer (or drag a finger) over the stage to aim the laser, tap to add an obstacle',
  uses: ['Query.raycast', 'RaycastHit.point', 'RaycastHit.normal', 'RaycastHit.part', 'Vector.dot'],
  // Weightless, so the obstacles keep drifting through the beam.
  gravity: EngineGravityOptions(x: 0, y: 0),
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _addObstacle,
  overlayPainter: _paintLaser,
);

const String _emitterLabel = 'emitter';

/// Speed of the obstacles, in world units per step.
const double _drift = 1.2;

const int _maxObstacles = 20;

/// How far the laser turns each step when it sweeps by itself, in radians.
const double _sweep = 0.0075;

/// How long the laser stays on a pointer that has stopped moving, in seconds.
const double _pointerHold = 3;

/// What the scene remembers between steps.
class _State {
  _State(this.emitter, this.obstacles);

  final Body emitter;
  final List<Body> obstacles;

  /// Direction of the laser, in radians.
  double angle = 0;

  Vector? lastPointer;
  double pointerMovedAt = 0;
}

_State _stateOf(DemoContext ctx) => ctx.data['state']! as _State;

/// A drifting, slowly turning obstacle. The [kind]s are: box, ball, compound
/// cross, concave "L", triangle.
Body _obstacle(math.Random rng, int kind, double x, double y) {
  final BodyRenderOptions look = solid(shade(_obstacleColor, rng.nextDouble() * 0.4 - 0.1));
  // Fully elastic and frictionless: they bounce around for ever.
  BodyOptions material({List<Body>? parts}) {
    return BodyOptions(parts: parts, restitution: 1, friction: 0, frictionAir: 0, render: look);
  }

  final part = BodyOptions(render: look);
  final Body body = switch (kind % 5) {
    0 => Bodies.rectangle(x, y, 66, 44, material()),
    1 => Bodies.circle(x, y, 27, material()),
    2 => Body.create(material(parts: [Bodies.rectangle(x, y, 78, 20, part), Bodies.rectangle(x, y, 20, 78, part)])),
    3 => Bodies.fromVertices(x, y, Vertices.fromPath('0 0 24 0 24 46 66 46 66 70 0 70'), material(), true),
    _ => Bodies.polygon(x, y, 3, 34, material()),
  };
  return body
    ..setAngle(rng.nextDouble() * 2 * math.pi)
    ..setVelocity(Vector(0, _drift).rotate(rng.nextDouble() * 2 * math.pi))
    ..setAngularVelocity((rng.nextBool() ? 1 : -1) * (0.008 + rng.nextDouble() * 0.012));
}

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;

  // The laser sits in a small static hub, so nothing can drift over its origin.
  world.add(
    Bodies.circle(
      layout.centerX,
      layout.centerY,
      11,
      BodyOptions(isStatic: true, label: _emitterLabel, render: solid(shade(_obstacleColor, -0.4))),
    ),
  );

  // Obstacles start in randomly chosen cells of a grid, which keeps them apart.
  final int columns = layout.isWide ? 6 : 3;
  final int rows = layout.isWide ? 3 : 4;
  final int count = layout.isWide ? 12 : 8;
  final List<int> cells = List<int>.generate(columns * rows, (i) => i)..shuffle(rng);

  for (int i = 0; i < count; i++) {
    final double x = layout.innerLeft + (cells[i] % columns + 0.5) * layout.innerWidth / columns;
    final double y = layout.innerTop + (cells[i] ~/ columns + 0.5) * layout.innerHeight / rows;
    world.add(_obstacle(rng, i, x, y));
  }
}

void _setup(DemoContext ctx) {
  ctx.data['state'] = _State(ctx.body(_emitterLabel)!, [
    for (final body in ctx.world.bodies)
      if (!body.isStatic) body,
  ]);
}

/// Adds an obstacle where the stage was tapped; beyond [_maxObstacles] the oldest one goes.
void _addObstacle(DemoContext ctx, Vector position) {
  final List<Body> obstacles = _stateOf(ctx).obstacles;
  final Body body = _obstacle(ctx.rng, obstacles.length, position.x, position.y);
  obstacles.add(body);
  ctx.world.add(body);
  if (obstacles.length > _maxObstacles) ctx.world.remove(obstacles.removeAt(0));
}

void _update(DemoContext ctx, double delta) {
  final _State state = _stateOf(ctx);

  // Slow contacts are resolved without bounce, so the obstacles would
  // gradually come to rest: nudge them back up to drifting speed.
  for (final body in state.obstacles) {
    if (body.speed < _drift && !identical(body, ctx.draggedBody)) body.setSpeed(body.speed + 0.02);
  }

  // Aim at the pointer while it is in use, otherwise sweep on from wherever
  // the laser points.
  final Vector? pointer = _movingPointer(ctx, state);
  if (pointer == null) {
    state.angle += _sweep;
  } else {
    state.angle = Vector.angle(state.emitter.position, pointer);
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

void _paintLaser(DemoContext ctx, Canvas canvas) {
  final Body emitter = _stateOf(ctx).emitter;
  // The ray sees everything except the hub it starts in, walls included.
  final List<Body> targets = [
    for (final body in ctx.world.allBodies())
      if (!identical(body, emitter)) body,
  ];
  final double reach = ctx.width + ctx.height;

  final glow =
      Paint()
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round;
  final beam =
      Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
  final normalPaint =
      Paint()
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = _normalColor;
  final outline =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = shade(_accent, 0.35);

  Vector from = emitter.position;
  Vector direction = Vector(1, 0).rotate(_stateOf(ctx).angle);

  // The beam itself, then its first reflection.
  for (int bounce = 0; bounce < 2; bounce++) {
    final Vector to = from + direction * reach;
    final RaycastHit? hit = Query.raycast(targets, from, to);
    final Vector end = hit?.point ?? to;

    final double strength = bounce == 0 ? 1 : 0.6;
    canvas.drawLine(from.toOffset(), end.toOffset(), glow..color = _accent.withValues(alpha: 0.25 * strength));
    canvas.drawLine(from.toOffset(), end.toOffset(), beam..color = shade(_accent, 0.25).withValues(alpha: strength));
    if (hit == null) break;

    // hit.body is the body that was struck and hit.part the convex piece of
    // it: one bar of the cross, one half of the "L".
    if (bounce == 0 && !hit.body.isStatic) {
      final Body part = hit.part;
      if (part.isCircle) {
        canvas.drawCircle(part.position.toOffset(), part.circleRadius!, outline);
      } else {
        canvas.drawPath(Path()..addPolygon([for (final vertex in part.vertices) vertex.toOffset()], true), outline);
      }
    }
    canvas.drawLine(hit.point.toOffset(), (hit.point + hit.normal * 30).toOffset(), normalPaint);
    canvas.drawCircle(hit.point.toOffset(), 4.5, Paint()..color = Colors.white);

    // Mirror the direction about the normal: r = d - 2 (d . n) n. The next
    // ray starts a hair off the surface so that it does not hit it again.
    direction = direction - hit.normal * (2 * Vector.dot(direction, hit.normal));
    from = hit.point + hit.normal * 0.01;
  }

  canvas.drawCircle(emitter.position.toOffset(), 5, Paint()..color = shade(_accent, 0.25));
}
