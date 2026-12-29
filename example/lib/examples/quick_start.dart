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
