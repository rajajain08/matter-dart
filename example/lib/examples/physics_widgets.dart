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
