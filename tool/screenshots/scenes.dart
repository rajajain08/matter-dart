// Scenes rendered by render_test.dart into the screenshots and GIFs used in
// the README and on pub.dev.
import 'dart:math' as math;
import 'dart:ui';

import 'package:matter_dart/matter_dart.dart';

const double sceneWidth = 800;
const double sceneHeight = 500;

const Color background = Color(0xFF0B0C14);
const Color wallColor = Color(0xFF1F2333);
const List<Color> palette = [
  Color(0xFF60A5FA),
  Color(0xFF8B5CF6),
  Color(0xFFF59E0B),
  Color(0xFF10B981),
  Color(0xFFEF4444),
  Color(0xFF06B6D4),
  Color(0xFFF472B6),
];

BodyRenderOptions fill(Color color) => BodyRenderOptions(fillStyle: color, lineWidth: 0);
BodyRenderOptions colour(int i) => fill(palette[i % palette.length]);
ConstraintRenderOptions rope([Color color = const Color(0xFF9CA3AF)]) =>
    ConstraintRenderOptions(strokeStyle: color, lineWidth: 2, anchors: false, type: ConstraintRenderType.line);

/// A simulation plus how long to run it before and while recording.
class Scene {
  Scene(this.name, this.engine, {this.warmup = 0, this.frames = 180, this.onStep});

  final String name;
  final Engine engine;

  /// Steps to simulate before the first recorded frame.
  final int warmup;

  /// Number of frames to record (one engine step each).
  final int frames;

  /// Called before every engine step with the step index (warm-up included).
  final void Function(int step)? onStep;
}

/// Floor, ceiling and side walls around the scene.
List<Body> walls({bool ceiling = false}) {
  const double t = 60;
  final options = BodyOptions(isStatic: true, render: fill(wallColor));
  return [
    Bodies.rectangle(sceneWidth / 2, sceneHeight + t / 2 - 20, sceneWidth + 2 * t, t, options),
    Bodies.rectangle(-t / 2 + 12, sceneHeight / 2, t, sceneHeight * 2, options),
    Bodies.rectangle(sceneWidth + t / 2 - 12, sceneHeight / 2, t, sceneHeight * 2, options),
    if (ceiling) Bodies.rectangle(sceneWidth / 2, -t / 2 + 12, sceneWidth + 2 * t, t, options),
  ];
}

/// A wrecking ball swings into a wall of boxes while shapes rain down.
Scene wreckingBall() {
  final engine = Engine.create(EngineOptions(positionIterations: 10, constraintIterations: 4));
  final world = engine.world..add(walls());
  const double floor = sceneHeight - 20;

  const int rows = 8, cols = 5;
  const double w = 38, h = 30;
  for (int row = 0; row < rows; row++) {
    for (int col = 0; col < cols; col++) {
      world.add(
        Bodies.rectangle(
          470 + col * w + (row.isOdd ? w / 2 : 0),
          floor - h / 2 - row * h,
          w - 1,
          h - 1,
          BodyOptions(friction: 0.6, density: 0.0015, render: colour(row + col)),
        ),
      );
    }
  }

  final ball = Bodies.circle(
    90,
    150,
    34,
    BodyOptions(density: 0.05, restitution: 0.1, frictionAir: 0.001, render: fill(const Color(0xFFE5E7EB))),
  );
  world.add([ball, Constraint(pointA: Vector(380, 40), bodyB: ball, stiffness: 0.9, render: rope())]);

  return Scene('wrecking_ball', engine, warmup: 0, frames: 210);
}

/// Mixed shapes tumbling into a pile, with a chain hanging across.
Scene mixedShapes() {
  final engine = Engine.create(EngineOptions(positionIterations: 8, constraintIterations: 4));
  final world = engine.world..add(walls());
  final rng = math.Random(7);

  // Static pegs to scatter the shapes.
  for (int i = 0; i < 5; i++) {
    world.add(
      Bodies.polygon(
        130 + i * 135,
        300 + (i.isOdd ? 40 : 0),
        6,
        18,
        BodyOptions(isStatic: true, render: fill(wallColor)),
      ),
    );
  }

  for (int i = 0; i < 70; i++) {
    final double x = 60 + rng.nextDouble() * (sceneWidth - 120);
    final double y = -700 + rng.nextDouble() * 720;
    final double size = 14 + rng.nextDouble() * 18;
    final options = BodyOptions(restitution: 0.3, friction: 0.2, angle: rng.nextDouble() * math.pi, render: colour(i));
    switch (i % 4) {
      case 0:
        world.add(Bodies.circle(x, y, size * 0.7, options));
      case 1:
        world.add(Bodies.rectangle(x, y, size * 1.6, size, options));
      case 2:
        world.add(Bodies.polygon(x, y, 3 + rng.nextInt(4), size * 0.8, options));
      default:
        world.add(Bodies.trapezoid(x, y, size * 1.6, size, 0.5, options));
    }
  }

  return Scene('mixed_shapes', engine, warmup: 40, frames: 200);
}

/// Newton's cradle: momentum passing through a row of hanging balls.
Scene newtonsCradle() {
  final engine = Engine.create(EngineOptions(positionIterations: 20, velocityIterations: 8, constraintIterations: 6));
  final world = engine.world;
  const int count = 6;
  const double radius = 28, length = 250, anchorY = 90;
  const double startX = sceneWidth / 2 - (count - 1) * radius;

  world.add(
    Bodies.rectangle(
      sceneWidth / 2,
      anchorY - 12,
      count * radius * 2 + 80,
      16,
      BodyOptions(isStatic: true, render: fill(wallColor)),
    ),
  );

  for (int i = 0; i < count; i++) {
    final double x = startX + i * radius * 2;
    final bool lifted = i == 0;
    final ball = Bodies.circle(
      lifted ? x - length * math.sin(1.0) : x,
      lifted ? anchorY + length * math.cos(1.0) : anchorY + length,
      radius,
      BodyOptions(restitution: 1, friction: 0, frictionAir: 0, slop: 0.01, density: 0.02, render: colour(i)),
    );
    world.add([ball, Constraint(pointA: Vector(x, anchorY), bodyB: ball, stiffness: 1, render: rope())]);
  }

  return Scene('newtons_cradle', engine, warmup: 0, frames: 200);
}

/// Balls bouncing down a field of pegs into bins.
Scene plinko() {
  final engine = Engine.create(EngineOptions(positionIterations: 8, subSteps: 2));
  final world = engine.world..add(walls());
  final rng = math.Random(3);
  const double floor = sceneHeight - 20;

  for (int row = 0; row < 6; row++) {
    final int n = row.isEven ? 11 : 10;
    for (int i = 0; i < n; i++) {
      world.add(
        Bodies.circle(
          70 + (row.isEven ? 0 : 33) + i * 66,
          120 + row * 44,
          6,
          BodyOptions(isStatic: true, restitution: 0.6, render: fill(const Color(0xFF6B7280))),
        ),
      );
    }
  }
  for (int i = 0; i <= 10; i++) {
    world.add(Bodies.rectangle(70 + i * 66, floor - 35, 6, 70, BodyOptions(isStatic: true, render: fill(wallColor))));
  }

  final balls = <Body>[];
  for (int i = 0; i < 130; i++) {
    balls.add(
      Bodies.circle(
        330 + rng.nextDouble() * 140,
        -40.0 - i * 16,
        7,
        BodyOptions(restitution: 0.55, friction: 0.01, frictionAir: 0.004, render: colour(i)),
      ),
    );
  }
  world.add(balls);

  return Scene('plinko', engine, warmup: 100, frames: 220);
}

/// A plank bridge sagging under falling shapes, with jelly blocks alongside.
Scene bridgeAndJelly() {
  final engine = Engine.create(EngineOptions(positionIterations: 8, constraintIterations: 6));
  final world = engine.world..add(walls());
  final rng = math.Random(11);

  // Bridge: a row of planks chained end to end between two pillars.
  final group = Body.nextGroup(true);
  int plank = 0;
  final bridge = Composites.stack(118, 250, 11, 1, 4, 0, (x, y, column, row, lastBody, i) {
    return Bodies.rectangle(
      x,
      y,
      38,
      12,
      BodyOptions(
        collisionFilter: CollisionFilter(group: group),
        density: 0.004,
        frictionAir: 0.03,
        render: colour(plank++),
      ),
    );
  });
  Composites.chain(bridge, 0.5, 0, -0.5, 0, stiffness: 0.9, length: 3, render: rope());
  final first = bridge.bodies.first, last = bridge.bodies.last;
  bridge.addConstraint(
    Constraint(
      pointA: Vector(100, 250),
      bodyB: first,
      pointB: Vector(-19, 0),
      stiffness: 0.9,
      length: 4,
      render: rope(),
    ),
  );
  bridge.addConstraint(
    Constraint(pointA: Vector(582, 250), bodyB: last, pointB: Vector(19, 0), stiffness: 0.9, length: 4, render: rope()),
  );
  final pillar = BodyOptions(isStatic: true, render: fill(wallColor));
  world.add([Bodies.rectangle(70, 370, 60, 240, pillar), Bodies.rectangle(612, 370, 60, 240, pillar), bridge]);

  // Things to land on the bridge.
  for (int i = 0; i < 9; i++) {
    final double x = 190 + rng.nextDouble() * 300;
    final double y = -60.0 - i * 70;
    final options = BodyOptions(restitution: 0.2, friction: 0.4, render: colour(i + 3));
    world.add(
      i.isEven ? Bodies.circle(x, y, 16 + rng.nextDouble() * 8, options) : Bodies.polygon(x, y, 5, 20, options),
    );
  }

  // Jelly blocks on the right.
  for (int i = 0; i < 2; i++) {
    final jelly = Composites.softBody(
      672,
      40.0 - i * 190,
      4,
      4,
      0,
      0,
      true,
      11,
      particleOptions: BodyOptions(friction: 0.3, render: colour(i == 0 ? 3 : 6)),
      stiffness: 0.5,
      render: ConstraintRenderOptions(strokeStyle: const Color(0x66FFFFFF), lineWidth: 1, anchors: false),
    );
    world.add(jelly);
  }

  return Scene('bridge', engine, warmup: 30, frames: 260);
}

/// A car driving over ramps and through a pile of crates.
Scene car() {
  final engine = Engine.create(EngineOptions(positionIterations: 8, constraintIterations: 4));
  final world = engine.world..add(walls());
  const double floor = sceneHeight - 20;
  final ground = BodyOptions(isStatic: true, friction: 1, render: fill(wallColor));

  // Two ramps (trapezoids sit with their base on the floor) and a bump.
  world.add([
    Bodies.trapezoid(300, floor - 22, 220, 44, 0.75, ground),
    Bodies.trapezoid(590, floor - 14, 160, 28, 0.6, ground),
    Bodies.circle(455, floor + 14, 30, ground),
  ]);

  final vehicle = Composites.car(80, floor - 40, 110, 24, 22);
  vehicle.bodies[0].render.fillStyle = palette[0];
  for (final wheel in vehicle.bodies.where((b) => b.isCircle)) {
    wheel.render
      ..fillStyle = const Color(0xFFE5E7EB)
      ..strokeStyle = const Color(0xFF111827)
      ..lineWidth = 2;
  }
  for (final axle in vehicle.constraints) {
    axle.render.visible = false;
  }
  world.add(vehicle);

  // A stack of crates to drive into.
  for (int row = 0; row < 4; row++) {
    for (int col = 0; col < 2; col++) {
      world.add(
        Bodies.rectangle(
          705.0 + col * 27,
          floor - 13 - row * 26,
          26,
          26,
          BodyOptions(friction: 0.5, density: 0.0006, render: colour(row * 2 + col + 1)),
        ),
      );
    }
  }

  return Scene(
    'car',
    engine,
    warmup: 10,
    frames: 300,
    onStep: (step) {
      for (final wheel in vehicle.bodies.where((b) => b.isCircle)) {
        wheel.setAngularVelocity(0.13);
      }
    },
  );
}

/// A cloth pinned along its top edge, with balls thrown into it.
Scene cloth() {
  final engine = Engine.create(EngineOptions(constraintIterations: 6, positionIterations: 8));
  final world = engine.world..add(walls());
  final group = Body.nextGroup(true);
  const int columns = 22, rows = 12;

  final net = Composites.stack(140, 70, columns, rows, 8, 8, (x, y, column, row, lastBody, i) {
    return Bodies.circle(
      x,
      y,
      8,
      BodyOptions(
        isStatic: row == 0 && column % 3 == 0,
        frictionAir: 0.03,
        collisionFilter: CollisionFilter(group: group),
        render: BodyRenderOptions(visible: false),
      ),
    );
  });
  Composites.mesh(
    net,
    columns,
    rows,
    false,
    stiffness: 0.35,
    render: ConstraintRenderOptions(
      strokeStyle: palette[5],
      lineWidth: 1.5,
      anchors: false,
      type: ConstraintRenderType.line,
    ),
  );
  world.add(net);

  // Balls lobbed into the cloth one after another.
  final balls = <Body>[
    for (int i = 0; i < 5; i++)
      Bodies.circle(60, 300, 20, BodyOptions(density: 0.004, restitution: 0.3, render: colour(i + 2))),
  ];

  return Scene(
    'cloth',
    engine,
    warmup: 20,
    frames: 260,
    onStep: (step) {
      if (step >= 20 && (step - 20) % 40 == 0 && (step - 20) ~/ 40 < balls.length) {
        final ball = balls[(step - 20) ~/ 40];
        ball.setVelocity(Vector(11, -9));
        world.add(ball);
      }
    },
  );
}
