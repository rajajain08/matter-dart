// A minimal app-side test of matter_dart, compiled against whatever Flutter runs it. CI copies it into a freshly
// created app that depends on the package by path and runs it on the oldest Flutter the package claims to support
// (see .github/workflows/dart.yml), which proves that everything the package exports compiles and runs there.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  test('the engine simulates', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true, subSteps: 2));
    final ball = Bodies.circle(200, 40, 24, BodyOptions(restitution: 0.5));
    final star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(100, 40, 60, 60));
    final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true));
    engine.world.add([
      ball,
      star,
      platform,
      Bodies.fromSvgPath(300, 100, 'M0 0 H40 V40 H0 Z'),
      Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true)),
      Constraint(pointA: Vector(100, 0), bodyB: star, stiffness: 0.05),
    ]);
    int contacts = 0;
    engine.onCollisionStart((pairs) => contacts += pairs.length);
    for (int i = 0; i < 240; i++) {
      Forces.accelerate(ball, Vector(0.0002, 0));
      engine.update();
    }
    expect(contacts, greaterThan(0));
    expect(ball.position.y.isFinite, isTrue);
    expect(Query.raycast(engine.world.allBodies(), Vector(200, 0), Vector(200, 500)), isNotNull);
  });

  testWidgets('PhysicsView runs, draws and carries a widget', (tester) async {
    final engine = Engine.create();
    final card = Bodies.rectangle(200, 100, 120, 40);
    engine.world.add([card, Bodies.rectangle(200, 590, 400, 20, BodyOptions(isStatic: true))]);

    await tester.pumpWidget(
      MaterialApp(
        home: PhysicsView(
          engine: engine,
          worldWidth: 400,
          worldHeight: 600,
          children: [BodyWidget(body: card, child: const SizedBox(width: 120, height: 40, child: Text('hello')))],
        ),
      ),
    );
    final double before = card.position.y;
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(card.position.y, greaterThan(before));
    expect(find.text('hello'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
