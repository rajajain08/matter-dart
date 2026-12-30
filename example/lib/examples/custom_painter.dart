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
