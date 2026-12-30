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
