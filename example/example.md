# matter_dart examples

Live gallery of every demo: **https://matter-dart.vercel.app**

Each example below is a complete, runnable single-file app from
[`example/lib/examples/`](https://github.com/rajajain08/matter-dart/tree/main/example/lib/examples). Run one with:

```sh
cd example
flutter run -t lib/examples/quick_start.dart
```

| Example | Shows |
| --- | --- |
| [Quick start](#quick-start) | `PhysicsView`, shapes, tap to spawn, drag to throw |
| [Collision events](#collision-events) | Sensors, labels, `onCollisionStart`, spawning and removing bodies |
| [Custom painter](#custom-painter) | A `Runner` driving your own `CustomPainter` |
| [Physics-driven widgets](#physics-driven-widgets) | Flutter widgets that fall, collide and stay tappable |
| [A small game](#a-small-game) | A whole game in one file: pointer-driven paddle, sensors, collision events, score, lives, restart |

## Quick start

```dart
// The smallest complete matter_dart app: a walled world with a few shapes in
// it, shown with PhysicsView. Drag bodies to throw them; tap empty space
// to drop a new ball.
//
// Run it with:  flutter run -t lib/examples/quick_start.dart
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

void main() => runApp(const MaterialApp(home: QuickStart()));

class QuickStart extends StatefulWidget {
  const QuickStart({super.key});

  @override
  State<QuickStart> createState() => _QuickStartState();
}

class _QuickStartState extends State<QuickStart> {
  // The world is 400 x 600 units; PhysicsView scales it to fit the screen.
  static const double width = 400, height = 600;

  final Engine engine = Engine.create();

  @override
  void initState() {
    super.initState();
    engine.world.add([
      // Static walls just outside the world, so nothing leaves it.
      Composites.walls(width, height),
      // Positions are the CENTRE of each body.
      Bodies.circle(200, 80, 30, BodyOptions(restitution: 0.8)), // bouncy ball
      Bodies.rectangle(180, 200, 80, 50),
      Bodies.polygon(240, 300, 6, 35),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C14),
      body: Center(
        child: AspectRatio(
          aspectRatio: width / height,
          child: PhysicsView(
            engine: engine,
            worldWidth: width,
            worldHeight: height,
            background: const Color(0xFF14151F),
            onTapWorld: (position) {
              engine.world.add(Bodies.circle(position.x, position.y, 16, BodyOptions(restitution: 0.6)));
            },
          ),
        ),
      ),
    );
  }
}
```

## Collision events

```dart
// Collision events, sensors and labels: balls rain into a funnel, and a sensor
// strip near the bottom counts each ball that passes through it.
//
// Run it with:  flutter run -t lib/examples/collision_events.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

void main() => runApp(const MaterialApp(home: CollisionEvents()));

class CollisionEvents extends StatefulWidget {
  const CollisionEvents({super.key});

  @override
  State<CollisionEvents> createState() => _CollisionEventsState();
}

class _CollisionEventsState extends State<CollisionEvents> {
  static const double width = 400, height = 600;

  final Engine engine = Engine.create();
  final math.Random random = math.Random();
  late final Body goal;
  int score = 0;
  double sinceLastBall = 0;

  @override
  void initState() {
    super.initState();
    const slate = Color(0xFF374151);
    final wall = BodyOptions(isStatic: true);

    // A sensor detects overlaps but nothing bounces off it.
    goal = Bodies.rectangle(
      width / 2,
      height - 80,
      120,
      12,
      BodyOptions(
        isStatic: true,
        isSensor: true,
        label: 'goal',
        render: BodyRenderOptions(fillStyle: const Color(0x5510B981)),
      ),
    );

    engine.world.add([
      // Two slopes forming a funnel. The gap between them (about 50 units)
      // lets one ball (24 across) through at a time.
      Bodies.rectangle(
        80,
        360,
        200,
        16,
        BodyOptions(isStatic: true, angle: 0.5, render: BodyRenderOptions(fillStyle: slate)),
      ),
      Bodies.rectangle(
        320,
        360,
        200,
        16,
        BodyOptions(isStatic: true, angle: -0.5, render: BodyRenderOptions(fillStyle: slate)),
      ),
      Bodies.rectangle(-25, height / 2, 50, height * 2, wall),
      Bodies.rectangle(width + 25, height / 2, 50, height * 2, wall),
      goal,
    ]);

    // Fires once for each pair of bodies that starts touching.
    engine.onCollisionStart((pairs) {
      for (final pair in pairs) {
        if (pair.involves(goal) && pair.other(goal)?.label == 'ball') {
          setState(() => score++);
        }
      }
    });
  }

  /// Called before every physics step with the step length in milliseconds.
  void beforeUpdate(double delta) {
    sinceLastBall += delta;
    if (sinceLastBall > 400) {
      sinceLastBall = 0;
      engine.world.add(
        Bodies.circle(60 + random.nextDouble() * (width - 120), -20, 12, BodyOptions(label: 'ball', restitution: 0.5)),
      );
    }

    // Remove balls that have fallen out of view.
    for (final body in engine.world.allBodies()) {
      if (body.position.y > height + 100) engine.world.remove(body);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C14),
      body: Center(
        child: AspectRatio(
          aspectRatio: width / height,
          child: PhysicsView(
            engine: engine,
            worldWidth: width,
            worldHeight: height,
            background: const Color(0xFF14151F),
            onBeforeUpdate: beforeUpdate,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Score: $score', style: const TextStyle(color: Colors.white, fontSize: 24)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
```

## Custom painter

```dart
// Drawing the world yourself: a Runner steps the engine every frame and a
// CustomPainter reads each body's position, angle and vertices.
//
// Use this approach when you want sprites, gradients, shadows or anything
// else the built-in WorldPainter does not draw.
//
// Run it with:  flutter run -t lib/examples/custom_painter.dart
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

void main() => runApp(const MaterialApp(home: CustomPainterExample()));

class CustomPainterExample extends StatefulWidget {
  const CustomPainterExample({super.key});

  @override
  State<CustomPainterExample> createState() => _CustomPainterExampleState();
}

class _CustomPainterExampleState extends State<CustomPainterExample> {
  static const double width = 400, height = 600;

  final Engine engine = Engine.create();
  final Runner runner = Runner();

  // Notifies the painter after every frame, so only the canvas repaints.
  final ValueNotifier<int> frame = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    engine.world.add([
      Bodies.rectangle(width / 2, height - 10, width, 20, BodyOptions(isStatic: true)),
      for (int i = 0; i < 6; i++) Bodies.rectangle(120 + i * 30, 60.0 + i * 70, 60, 40),
      for (int i = 0; i < 6; i++) Bodies.circle(280 - i * 25, 40.0 + i * 70, 22, BodyOptions(restitution: 0.7)),
    ]);
    runner.run(engine, onTick: () => frame.value++);
  }

  @override
  void dispose() {
    runner.stop();
    frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C14),
      body: Center(
        child: AspectRatio(aspectRatio: width / height, child: CustomPaint(painter: _GlowPainter(engine, frame))),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.engine, Listenable repaint) : super(repaint: repaint);

  final Engine engine;

  @override
  void paint(Canvas canvas, Size size) {
    // Map world units to this canvas.
    final transform = WorldTransform.fit(size: size, worldWidth: 400, worldHeight: 600);
    canvas.translate(transform.offsetX, transform.offsetY);
    canvas.scale(transform.scaleX, transform.scaleY);

    final glow =
        Paint()
          ..color = const Color(0x8060A5FA)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final fill = Paint()..color = const Color(0xFF60A5FA);
    final ground = Paint()..color = const Color(0xFF374151);

    for (final body in engine.world.allBodies()) {
      final paint = body.isStatic ? ground : fill;

      if (body.isCircle) {
        final centre = Offset(body.position.x, body.position.y);
        canvas.drawCircle(centre, body.circleRadius!, glow);
        canvas.drawCircle(centre, body.circleRadius!, paint);
        continue;
      }

      // body.vertices are already in world space and follow the body's rotation.
      final path = Path()..addPolygon([for (final v in body.vertices) Offset(v.x, v.y)], true);
      if (!body.isStatic) canvas.drawPath(path, glow);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlowPainter oldDelegate) => true;
}
```

## Physics-driven widgets

```dart
// Physics-driven UI: real Flutter widgets that fall, collide and can be
// dragged. BodyWidget.auto gives each widget a body of its own, as large as
// the widget turns out to be.
//
// Run it with:  flutter run -t lib/examples/physics_widgets.dart
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

void main() => runApp(const MaterialApp(home: PhysicsWidgets()));

class PhysicsWidgets extends StatefulWidget {
  const PhysicsWidgets({super.key});

  @override
  State<PhysicsWidgets> createState() => _PhysicsWidgetsState();
}

class _PhysicsWidgetsState extends State<PhysicsWidgets> {
  static const double width = 400, height = 600;
  static const List<String> labels = ['Flutter', 'Dart', 'Physics', 'Widgets', 'Gravity', 'Bounce', 'Drag me'];

  final Engine engine = Engine.create();
  String tapped = 'Tap a tag';

  @override
  void initState() {
    super.initState();
    // A floor and two sides; the tags fall in through the open top.
    engine.world.add(Composites.walls(width, height, top: false));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C14),
      appBar: AppBar(title: Text(tapped)),
      body: Center(
        child: AspectRatio(
          aspectRatio: width / height,
          child: PhysicsView(
            engine: engine,
            worldWidth: width,
            worldHeight: height,
            renderBodies: false, // draw only the widgets below
            children: [
              for (final (int i, String label) in labels.indexed)
                // No sizes anywhere: the body is made to fit the button, whatever its text and font.
                BodyWidget.auto(
                  key: ValueKey(label),
                  position: Vector(90.0 + (i % 3) * 110, -40.0 - i * 70), // where its centre starts
                  shape: BodyWidgetShape.stadium, // a rectangle with round ends, like the button
                  options: BodyOptions(restitution: 0.4, angle: 0.3 * i),
                  child: FilledButton(onPressed: () => setState(() => tapped = 'Tapped $label'), child: Text(label)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
```

## A small game

```dart
// A complete small game in one file: catch the stars, dodge the rocks.
//
// Everything a game needs is here: a paddle that follows the pointer (a static
// body moved by hand every update), things that fall (dynamic bodies), stars
// that are caught without being bumped (sensors), rocks that hurt (collision
// events with labels), a spawner that speeds up (the per-step callback), a
// score, lives, game over and restart. Use it as a starting point.
//
// Run it with:  flutter run -t lib/examples/mini_game.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

void main() => runApp(const MaterialApp(home: MiniGame()));

class MiniGame extends StatefulWidget {
  const MiniGame({super.key});

  @override
  State<MiniGame> createState() => _MiniGameState();
}

class _MiniGameState extends State<MiniGame> {
  // The world is 400 x 600 units; PhysicsView scales it to fit the screen.
  static const double width = 400, height = 600;

  late Engine engine;
  late Body paddle;
  math.Random random = math.Random(1);
  double pointerX = width / 2;
  int score = 0;
  int lives = 3;
  int stepsToNextDrop = 0;

  bool get isOver => lives == 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Builds a fresh world. Called once at the start and again for every new game.
  void _start() {
    engine = Engine.create();
    random = math.Random(1);
    score = 0;
    lives = 3;
    stepsToNextDrop = 30;
    pointerX = width / 2;

    // Static, so nothing that lands on it can push it down. It is moved by hand in _beforeStep.
    paddle = Bodies.rectangle(
      width / 2,
      height - 40,
      90,
      16,
      BodyOptions(
        isStatic: true,
        label: 'paddle',
        chamfer: ChamferOptions(radius: [8]),
        render: BodyRenderOptions(fillStyle: const Color(0xFF60A5FA)),
      ),
    );
    engine.world.add(paddle);

    // Collision events tell what touched the paddle. Bodies are recognised by their label.
    engine.onCollisionStart((pairs) {
      for (final pair in pairs.where((pair) => pair.involves(paddle))) {
        final Body other = pair.other(paddle)!;
        if (other.label == 'star') {
          engine.world.remove(other);
          setState(() => score++);
        } else if (other.label == 'rock') {
          // A rock counts once: after the hit it is only debris, kicked up and away from the paddle.
          other.label = 'debris';
          final double side = other.position.x < paddle.position.x ? -1 : 1;
          other.applyImpulse(Vector(side * 4, -7) * other.mass);
          setState(() => lives = math.max(0, lives - 1));
        }
      }
    });
  }

  /// Runs before every physics step (60 times a second, whatever the display's refresh rate).
  void _beforeStep(double delta) {
    // The paddle follows the pointer, at most 14 units a step so that it cannot jump past a falling body. Passing
    // `true` makes the move count as its velocity: a rock it strikes sideways is knocked away.
    final double target = pointerX.clamp(45.0, width - 45.0);
    final double x = paddle.position.x + (target - paddle.position.x).clamp(-14.0, 14.0);
    paddle.setPosition(Vector(x, paddle.position.y), true);

    // Drop something new every so often, sooner as the score grows.
    if (--stepsToNextDrop <= 0) {
      stepsToNextDrop = math.max(18, 50 - score);
      _drop();
    }

    // What has fallen past the bottom is gone.
    for (final Body body in engine.world.allBodies()) {
      if (body.position.y > height + 60) engine.world.remove(body);
    }
  }

  void _drop() {
    final double x = 30 + random.nextDouble() * (width - 60);
    if (random.nextInt(3) == 0) {
      engine.world.add(
        Bodies.rectangle(
          x,
          -20,
          30,
          30,
          BodyOptions(
            label: 'rock',
            angle: random.nextDouble() * math.pi,
            restitution: 0.3,
            render: BodyRenderOptions(fillStyle: const Color(0xFF94A3B8)),
          ),
        ),
      );
    } else {
      // A sensor reports its contacts but passes through everything: the star is caught, not bounced.
      engine.world.add(
        Bodies.circle(
          x,
          -20,
          12,
          BodyOptions(
            label: 'star',
            isSensor: true,
            frictionAir: 0.03,
            render: BodyRenderOptions(fillStyle: const Color(0xFFFBBF24)),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C14),
      body: Center(
        child: AspectRatio(
          aspectRatio: width / height,
          child: Stack(
            children: [
              PhysicsView(
                engine: engine,
                worldWidth: width,
                worldHeight: height,
                background: const Color(0xFF14151F),
                // The world stops when the game is over; the last frame stays on screen.
                running: !isOver,
                // Nothing is dragged here: the pointer steers the paddle.
                enableDrag: false,
                onBeforeUpdate: _beforeStep,
                // Every pointer event, with its position already in world units.
                onPointerEvent: (event, position) => pointerX = position.x,
                onTapWorld: (position) {
                  if (isOver) setState(_start);
                },
              ),
              // The read-outs lie over the playfield and must not swallow its taps.
              IgnorePointer(
                child: Stack(
                  children: [
                    Positioned(
                      left: 16,
                      top: 12,
                      child: Text(
                        'Score $score   Lives $lives',
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isOver)
                      const Center(
                        child: Text(
                          'Game over\nTap to play again',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

## More

- The demo gallery's scenes live in [`example/lib/demos/`](https://github.com/rajajain08/matter-dart/tree/main/example/lib/demos),
  one small file each. Copy one as a starting point.
- The [README](https://pub.dev/packages/matter_dart) has a guide to every feature, and the
  [cookbook](https://github.com/rajajain08/matter-dart/blob/main/doc/cookbook.md) has short recipes.
