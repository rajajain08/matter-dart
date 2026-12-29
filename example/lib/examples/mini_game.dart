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
