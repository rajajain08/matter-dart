import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFFACC15);
const Color _bumperColor = Color(0xFFF472B6);
const Color _kickerColor = Color(0xFF38BDF8);
const Color _guideColor = Color(0xFF475569);

/// A flipper table. The flippers are static bodies swung about their pivots
/// by hand; because each swing is passed on as velocity, they bat the ball
/// away instead of just pushing through it. Bumpers and slingshots kick the
/// ball from a collision callback, and sensors count it through the lanes at
/// the top. A wide screen gets three pairs of flippers under one playfield.
/// The table plays itself until you tap.
final Demo flippersDemo = Demo(
  slug: 'flippers',
  name: 'Flippers',
  description: 'Hand-driven flippers keep balls in play between kicking bumpers, slingshots and scoring lanes',
  category: DemoCategory.games,
  icon: Icons.sports_esports_rounded,
  accent: _accent,
  sourceFile: 'flippers_demo.dart',
  hint: 'Tap to flip. The table plays by itself again when you stop',
  uses: [
    'Body.rotate',
    'isStatic',
    'isSensor',
    'Engine.onCollisionStart',
    'Collision.normal',
    'Body.setVelocity',
    'Bodies.fromVertices',
  ],
  // The table is tilted rather than upright: gravity is weaker than free fall.
  gravity: EngineGravityOptions(y: 0.7),
  subSteps: 2,
  enableDrag: false,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _onTap,
  overlayPainter: _paintOverlay,
);

const String _ballLabel = 'ball';
const String _flipperLabel = 'flipper';
const String _bumperLabel = 'bumper';
const String _slingshotLabel = 'slingshot';
const String _laneLabel = 'lane';

/// What touching each kind of target is worth.
const Map<String, int> _points = {_bumperLabel: 10, _slingshotLabel: 5, _laneLabel: 25};

const double _ballRadius = 10;
const double _bumperRadius = 22;
const double _flipperLength = 62;
const double _laneWidth = 46;

/// Angle of a left flipper at rest and raised; a right one is its mirror image.
const double _restAngle = 0.5;
const double _raisedAngle = -0.5;

/// How fast a flipper swings, in radians per step at normal speed.
const double _swing = 0.17;

/// The speed a bumper or a slingshot sends the ball away with.
const double _kick = 9;

/// How many pairs of flippers there are, side by side.
int get _tables => WorldDimensions.isWide ? 3 : 1;

/// The width of the playfield above one pair of flippers, and its centre line.
double get _tableWidth => WorldDimensions.innerWidth / _tables;
double _centre(int table) => WorldDimensions.innerLeft + (table + 0.5) * _tableWidth;

/// The table that [x] is over.
int _tableAt(double x) => ((x - WorldDimensions.innerLeft) / _tableWidth).floor().clamp(0, _tables - 1);

/// The pivots sit this far either side of the centre line and this far above the floor.
const double _pivotOffset = 70;
double get _pivotY => WorldDimensions.innerBottom - 96;

Vector _pivot(int table, int side) => Vector(_centre(table) + side * _pivotOffset, _pivotY);

/// The angle of the flipper on [side] (-1 left, 1 right) for the left flipper's [angle].
double _mirrored(int side, double angle) => side < 0 ? angle : math.pi - angle;

void _build(Composite world, math.Random rng) {
  final WorldLayout layout = WorldDimensions.layout;
  final double top = layout.innerTop;
  final double half = _tableWidth / 2;
  final guide = solid(_guideColor, rim: 0);

  for (int table = 0; table < _tables; table++) {
    final double centre = _centre(table);

    for (final side in const [-1, 1]) {
      final Vector pivot = _pivot(table, side);
      final double angle = _mirrored(side, _restAngle);
      final double edge = centre + side * half;

      // A flipper: a static bar whose pivot is near one end.
      final double reach = _flipperLength / 2 - 8;
      world.add(
        Bodies.rectangle(
          pivot.x + math.cos(angle) * reach,
          pivot.y + math.sin(angle) * reach,
          _flipperLength,
          16,
          BodyOptions(
            isStatic: true,
            label: _flipperLabel,
            angle: angle,
            restitution: 0.4,
            chamfer: ChamferOptions(radius: [8]),
            render: solid(_accent),
          ),
        ),
      );

      // A slanted guide from the edge of the table down to the pivot, at the angle of the resting flipper.
      final double run = half - _pivotOffset - 4;
      world.add(
        Bodies.rectangle(
          (edge + pivot.x) / 2,
          pivot.y - run * math.tan(_restAngle) / 2 - 4,
          run / math.cos(_restAngle) + 8,
          10,
          BodyOptions(isStatic: true, angle: angle, render: guide),
        ),
      );
    }

    // Three lanes between four posts, each with a sensor that counts the ball through.
    for (int i = -3; i <= 3; i += 2) {
      world.add(
        Bodies.rectangle(
          centre + i * _laneWidth / 2,
          top + 78,
          8,
          44,
          BodyOptions(isStatic: true, chamfer: ChamferOptions(radius: [4]), render: guide),
        ),
      );
    }
    for (int i = -1; i <= 1; i++) {
      world.add(
        Bodies.rectangle(
          centre + i * _laneWidth,
          top + 78,
          _laneWidth - 16,
          30,
          BodyOptions(isStatic: true, isSensor: true, label: _laneLabel, render: glass(_kickerColor, lineWidth: 1)),
        ),
      );
    }

    // Three bumpers.
    for (int i = -1; i <= 1; i++) {
      world.add(
        Bodies.circle(
          centre + i * half / 2,
          top + (i == 0 ? 170 : 250),
          _bumperRadius,
          BodyOptions(isStatic: true, label: _bumperLabel, render: solid(_bumperColor)),
        ),
      );
    }
  }

  // A slingshot sits just above every ridge between two tables, too low for
  // a ball to come to rest on the ridge under it, and half of one against
  // each side wall.
  for (int edge = 0; edge <= _tables; edge++) {
    final double x = layout.innerLeft + edge * _tableWidth;
    final List<Vector> corners = [
      Vector(x, _pivotY - 140),
      Vector(edge == _tables ? x : x + 46, _pivotY - 62),
      Vector(edge == 0 ? x : x - 46, _pivotY - 62),
    ];
    // fromVertices puts the centre of mass at the given point: for a triangle, the mean of its corners.
    final Vector middle = (corners[0] + corners[1] + corners[2]) / 3;
    world.add(
      Bodies.fromVertices(
        middle.x,
        middle.y,
        corners,
        BodyOptions(isStatic: true, label: _slingshotLabel, render: solid(_kickerColor, rim: 0)),
      ),
    );
  }

  // A deflector across each top corner, so the ball cannot settle there.
  for (final x in [layout.innerLeft, layout.innerRight]) {
    world.add(Bodies.rectangle(x, top, 150, 150, Walls.scenery(angle: math.pi / 4, restitution: 0.5)));
  }

  // One ball more than there are pairs of flippers, each above a lane.
  for (int i = 0; i <= _tables; i++) {
    world.add(
      Bodies.circle(
        _centre(i % _tables) + (i < _tables ? -_laneWidth : _laneWidth),
        top + 24,
        _ballRadius,
        BodyOptions(
          label: _ballLabel,
          restitution: 0.45,
          friction: 0.02,
          frictionAir: 0.002,
          render: solid(const Color(0xFFF8FAFC)),
        ),
      ),
    );
  }
}

void _setup(DemoContext ctx) {
  ctx.data['score'] = 0;
  ctx.data['tappedAt'] = double.negativeInfinity;
  ctx.data['flipUntil'] = List<double>.filled(_tables, 0);
  final lit = ctx.data['lit'] = <Body, double>{};

  ctx.engine.onCollisionStart((pairs) {
    for (final pair in pairs) {
      final Body ball = pair.bodyA.label == _ballLabel ? pair.bodyA : pair.bodyB;
      final Body target = pair.other(ball)!;
      final int? points = _points[target.label];
      if (ball.label != _ballLabel || points == null) continue;

      // Score, and remember when the target was hit, to flash it.
      ctx.data['score'] = (ctx.data['score']! as int) + points;
      lit[target] = ctx.elapsed;

      // Bumpers and slingshots kick: the ball leaves straight off their
      // surface at a set speed, however slowly it arrived. The collision
      // normal points from bodyB towards bodyA.
      if (target.isSensor) continue;
      final Vector normal = pair.collision.normal!;
      ball.setVelocity((identical(ball, pair.bodyA) ? normal : -normal) * _kick);
    }
  });
}

void _onTap(DemoContext ctx, Vector position) {
  ctx.data['tappedAt'] = ctx.elapsed;
  (ctx.data['flipUntil']! as List<double>).fillRange(0, _tables, ctx.elapsed + 0.2);
}

void _update(DemoContext ctx, double delta) {
  final flipUntil = ctx.data['flipUntil']! as List<double>;

  // The table plays itself, unless the user has tapped in the last few seconds.
  final bool autoplay = ctx.elapsed - (ctx.data['tappedAt']! as double) > 4;

  for (final body in ctx.world.bodies) {
    final int table = _tableAt(body.position.x);

    if (body.label == _ballLabel) {
      final double dx = (body.position.x - _centre(table)).abs();
      final double dy = body.position.y - _pivotY;

      if (dy > 60) {
        // Drained between the flippers: serve the ball again through one of the lanes.
        final double lane = _centre(ctx.rng.nextInt(_tables)) + (ctx.rng.nextInt(3) - 1) * _laneWidth;
        body
          ..setPosition(Vector(lane, ctx.layout.innerTop + 24))
          ..setVelocity(Vector(ctx.rng.nextDouble() - 0.5, 0));
      } else if (autoplay && body.velocity.y > 0 && dx < _pivotOffset - 18 && dy > -26 && dy < 30) {
        // Coming down onto the outer part of a flipper, where it swings fast
        // enough to throw the ball: raise the pair for a moment. A ball next
        // to a pivot is left to roll down the flipper first.
        flipUntil[table] = ctx.elapsed + 0.2;
      }
    } else if (body.label == _flipperLabel) {
      // Swing towards the target angle at a limited speed (slower in slow
      // motion), about the pivot. The final `true` makes the swing the
      // flipper's velocity for this step, so it strikes the ball; a swing of
      // 0 brings it to rest again.
      final int side = body.position.x < _centre(table) ? -1 : 1;
      final double target = _mirrored(side, ctx.elapsed < flipUntil[table] ? _raisedAngle : _restAngle);
      final double reach = _swing * ctx.engine.timing.timeScale;
      body.rotate((target - body.angle).clamp(-reach, reach), _pivot(table, side), true);
    }
  }
}

void _paintOverlay(DemoContext ctx, Canvas canvas) {
  // Every target glows for a moment after it has been hit.
  final lit = ctx.data['lit']! as Map<Body, double>;
  for (final MapEntry(key: target, value: at) in lit.entries) {
    final double t = (ctx.elapsed - at) / 0.3;
    if (t >= 1) continue;
    final glow = Paint()..color = Colors.white.withValues(alpha: 0.7 * (1 - t));
    if (target.circleRadius case final double radius) {
      glow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      canvas.drawCircle(Offset(target.position.x, target.position.y), radius + 3 + 10 * t, glow);
    } else {
      canvas.drawPath(Path()..addPolygon([for (final v in target.vertices) Offset(v.x, v.y)], true), glow);
    }
  }

  drawLabel(
    canvas,
    'score ${ctx.data['score']}',
    Offset(ctx.layout.centerX, ctx.layout.innerBottom + 15),
    color: shade(_accent, 0.3),
    fontSize: 13,
  );
}
