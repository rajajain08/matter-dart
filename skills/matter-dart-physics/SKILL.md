---
name: matter-dart-physics
description: Use when adding 2D physics to a Flutter app or game with the matter_dart package (a Dart port of Matter.js) - rigid bodies, gravity, collisions, bouncing, constraints, springs, ropes, drag and throw, physics-driven widgets - or when code imports package:matter_dart and bodies fall through floors, do not move, tunnel, jitter, or the simulation will not start. Covers the Engine, Bodies, BodyOptions, Constraint, Composites, PhysicsView, Runner, collision events, units and tuning.
license: MIT
metadata:
  package: matter_dart
---

# matter_dart physics

`matter_dart` is a 2D rigid-body physics engine for Flutter with the Matter.js API. It is all Dart (no FFI) and works
on every Flutter platform. One import gives you everything:

```dart
import 'package:matter_dart/matter_dart.dart';
```

## Mental model

1. An `Engine` owns a `world` (a `Composite`) and advances it with `update()`; one update is 1/60 s.
2. You create bodies with the `Bodies` factories and add them (and `Constraint`s) to `engine.world`.
3. Something calls `engine.update()` every frame: a `PhysicsView` widget (which also draws and handles dragging), a
   `Runner`, or your own loop. Use exactly one of them.
4. You read results from `body.position`, `body.angle`, `body.velocity`, and react to `engine.onCollisionStart`.

## Minimal complete widget

```dart
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

class PhysicsDemo extends StatefulWidget {
  const PhysicsDemo({super.key});

  @override
  State<PhysicsDemo> createState() => _PhysicsDemoState();
}

class _PhysicsDemoState extends State<PhysicsDemo> {
  static const double width = 400, height = 600; // world size in units

  final Engine engine = Engine.create(); // create ONCE, never in build()

  @override
  void initState() {
    super.initState();
    engine.world.add([
      Composites.walls(width, height), // four static walls just outside the view, 50 thick
      Bodies.circle(200, 80, 30, BodyOptions(restitution: 0.8)),
      Bodies.rectangle(180, 200, 80, 50),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: width / height,
      child: PhysicsView(
        engine: engine,
        worldWidth: width,
        worldHeight: height,
        onTapWorld: (p) => engine.world.add(Bodies.circle(p.x, p.y, 16)),
      ),
    );
  }
}
```

`PhysicsView` fills the space its parent gives it and scales the world into it (`fit`, default `BoxFit.contain`);
where the parent sets no limit it takes the world's own size. It manages its own ticker; there is nothing to dispose.

## Rules

Follow these; most bugs come from breaking one of them.

- **Positions are centres.** `Bodies.rectangle(x, y, w, h)` and `Bodies.circle(x, y, r)` take the centre of the
  body. `y` points down. Angles are radians.
- **Never assign to `body.position`, `body.velocity` or `body.angle`.** Use `setPosition(Vector)`,
  `setVelocity(Vector)`, `setAngle(double)`, `setAngularVelocity(double)`. Assignments are silently ignored by the
  integrator or corrupt the body.
- **Velocity is per step, not per second.** `setVelocity(Vector(5, 0))` moves 5 units every 1/60 s (300 units/s).
- **Forces are tiny and last one step.** `body.applyForce(body.position, Vector(0, -0.05))` is a strong kick for a
  40x40 box. For continuous thrust call it every step from `onBeforeUpdate`, and multiply by `body.mass` to get the
  same acceleration for any size.
- **For a single kick use an impulse.** `body.applyImpulse(Vector(0, -9) * body.mass)` adds 9 units per step of
  upward speed at once, whatever the body weighs: a jump, a hit, a recoil.
- **Things that move on their own are kinematic.** A platform, lift, door or spinner is
  `BodyOptions(isKinematic: true)` plus `setVelocity` / `setAngularVelocity`: the engine moves it, nothing pushes it,
  and it carries and strikes what it touches. Do not animate a dynamic body's position.
- **Static bodies make the scenery.** Floors, walls and pegs use `BodyOptions(isStatic: true)`; the box around the
  world is `Composites.walls(width, height)`. Hand-made walls should be 30-50 units thick and just outside the
  visible world, so nothing tunnels through. Speed is capped at 25 units per step (`Body.maxVelocity`; `maxSpeed`
  per body).
- **Fast small bodies are bullets.** A shot, a pinball or a fast puck gets `BodyOptions(isBullet: true)`: its path
  is swept every step and it stops at the first static or kinematic body in its way, however thin. Other moving
  bodies are not swept for.
- **Platforms to jump up through are one-way.** `BodyOptions(isStatic: true, isOneWay: true)` is solid only from
  above. To drop down through one, call `pair.disableUntilSeparated()` for that pair in `engine.onBeforeSolve`.
- **Slow contacts do not bounce.** Bodies meeting slower than 2 units per step rest on each other whatever their
  `restitution` (that is what lets piles settle). A top-down or zero-gravity game that needs slow bounces creates its
  engine with `EngineOptions(restingThreshold: 0.01)`.
- **One driver only.** With `PhysicsView` or `Runner.run(engine)` do not also call `engine.update()` yourself.
- **Create the engine once** (a `State` field or `initState`), never inside `build`.
- **A `Runner` must be stopped**: call `runner.stop()` in `dispose()`.
- **Options objects are not shared state.** A `BodyOptions` can be reused for many bodies; the engine copies it.
- **Add and remove through the composite**: `engine.world.add(x)`, `engine.world.remove(x)`. Do not mutate
  `world.bodies` directly. Adding and removing inside collision callbacks is allowed. A body that lives in a child
  composite (a link of a `Composites.chain`, a coin in a `coins` composite) needs `engine.world.remove(x, true)`.

## Bodies and options

```dart
Bodies.rectangle(x, y, width, height, [options]);
Bodies.circle(x, y, radius, [options]);
Bodies.polygon(x, y, sides, radius, [options]);
Bodies.trapezoid(x, y, width, height, slope, [options]);
Bodies.fromVertices(x, y, <Vector>[...], [options]); // any outline, concave allowed

final options = BodyOptions(
  isStatic: false,        // immovable scenery (keeps the restitution and friction given with it)
  isKinematic: false,     // static, but moved by the engine at its velocity: platforms, lifts, spinners
  isSensor: false,        // reports collisions, blocks nothing
  restitution: 0,         // bounce 0..1
  friction: 0.1,          // 0 = ice, 1 = rubber
  frictionAir: 0.01,      // air drag per step
  density: 0.001,         // mass = density * area   (or give mass: directly)
  inertia: double.infinity, // use this to stop a body rotating (e.g. a player)
  gravityScale: 1,        // 0 = weightless, negative = rises
  maxSpeed: 20,           // optional speed limit for this body, units per step
  angle: 0, velocity: Vector(0, 0), angularVelocity: 0,
  label: 'player', userData: {'lives': 3},
  collisionFilter: CollisionFilter(group: 0, category: 0x0001, mask: 0xFFFFFFFF),
  chamfer: ChamferOptions(radius: [8]),
  render: BodyRenderOptions(fillStyle: const Color(0xFF60A5FA)),
);
```

Compound body: `Body.create(BodyOptions(parts: [bodyA, bodyB]))`.

Other ways to make a body: `Bodies.fromWorldVertices(points)` (terrain and level outlines: stays where the points
are), `Bodies.fromPath(path)` (any Flutter `Path`), `Bodies.fromShapeBorder(const StarBorder(), rect)`,
`Bodies.fromSvgPath(x, y, 'M0 0 L...', scale: 2)`.

## Engine

```dart
final engine = Engine.create(EngineOptions(
  enableSleeping: true,     // resting bodies stop costing CPU
  subSteps: 2,              // firmer piles, less tunnelling (cost x2)
  positionIterations: 10,   // firmer stacks
  constraintIterations: 4,  // stiffer chains and ropes
));
engine.gravity.y = 0;            // no gravity (top-down game); default is (0, 1) * 0.001
engine.timing.timeScale = 0.5;   // slow motion; 0 freezes
```

With `enableSleeping`, a body wakes when it is hit or pushed, when its support moves away, when gravity changes, and
when you call a setter or apply a force or impulse; `body.isSleeping` tells you. `engine.isAtRest` is true once
every body has settled (use it to wait for the next turn).

## Collision events

```dart
final cancel = engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    if (pair.involves(player)) {
      final other = pair.other(player)!;
      if (other.label == 'coin') engine.world.remove(other);
    }
  }
});
// engine.onCollisionActive / onCollisionEnd / onBeforeUpdate / onAfterUpdate work the same way.
// Call cancel() to unsubscribe.
```

In a callback: `pair.normalFor(player)` is the direction the other body pushes `player` in (`.y < -0.7` means it
is standing on something), `pair.impactSpeed` how fast the two were closing when they met (units per step: compare
it with a threshold for damage or sound), `pair.contactPoint` where. Use `label` or `userData` on bodies to tell
them apart. Outside callbacks: `engine.areTouching(a, b)` and `engine.bodiesTouching(body)`.
`onCollisionActive` starts one step after `onCollisionStart`. A sensor zone keeps a body that falls asleep in it.

To decide whether two bodies collide at all, per contact: `engine.onBeforeSolve((pairs) { ... })` runs before the
solver; there `pair.isEnabled = false` lets the two pass through each other for this step and
`pair.disableUntilSeparated()` until they have parted. The pair is still reported in the events above.

## Constraints

```dart
// A body anchored to a fixed world point (pendulum on a rod): pointA is a WORLD position.
Constraint(pointA: Vector(300, 100), bodyB: bob);

// Two bodies: each point is an OFFSET from that body's centre.
Constraint(bodyA: a, pointA: Vector(20, 0), bodyB: b, pointB: Vector(-20, 0), stiffness: 0.9, length: 0);

// Spring: low stiffness, some damping.
Constraint(bodyA: a, bodyB: b, stiffness: 0.02, damping: 0.05);

// Rope: only pulls, goes slack when the ends come together. maxLength defaults to the current distance.
final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball); // rope.isSlack, rope.maxLength = 90

// Hinge at a WORLD anchor, with optional stops (radians from the starting pose, clockwise positive)...
Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: 1.57);

// ...and an optional motor (radians per step; null = off, 0 = brake). Limit its strength with maxMotorTorque.
final axle = Constraint.hinge(bodyA: a, bodyB: b, anchor: b.position, motorSpeed: 0.3);
axle.maxMotorTorque = b.inertia * 0.3 / 30 / 278; // reaches speed in about 30 steps
```

`length` defaults to the current distance between the anchors; a plain constraint is a rod (it pushes and pulls).
`length: 0` or `Constraint.hinge` makes a pin. `minLength` keeps two things apart. Add constraints to the world like
bodies. Give linked bodies a shared negative collision group (`Body.nextGroup(true)`) so they do not collide with
each other. To drive a `Composites.car`, set `axle.motorSpeed = -0.3` on `car.constraints` (negative drives right).

## Composites

```dart
Composites.stack(x, y, columns, rows, columnGap, rowGap, (x, y, column, row, lastBody, i) => Bodies.rectangle(x, y, 40, 40));
Composites.pyramid(x, y, columns, rows, columnGap, rowGap, callback);
Composites.chain(composite, xOffsetA, yOffsetA, xOffsetB, yOffsetB, stiffness: 0.9); // link a stack end to end
Composites.mesh(composite, columns, rows, crossBrace, stiffness: 0.2);               // cloth / net
Composites.car(x, y, width, height, wheelSize);
Composites.softBody(x, y, columns, rows, columnGap, rowGap, crossBrace, particleRadius);
Composites.newtonsCradle(x, y, number, ballSize, length);
```

Each returns a `Composite`; add it with `engine.world.add(composite)`.

## Input and queries

- Dragging is built into `PhysicsView` (`enableDrag: true` by default).
- `PhysicsView(onTapWorld: (Vector p) {...}, onTapBody: (Body b, Vector p) {...})` gives world coordinates.
- Custom gestures: `MouseConstraint(engine.world)` with `startDrag(worldPoint)`, `updateDrag(worldPoint)`,
  `endDrag()`; convert pointer positions with `WorldTransform.fit(size: ..., worldWidth: ..., worldHeight: ..., fit: ...).toWorld(localPosition)`.
- Any pointer input in world units: `PhysicsView(onPointerEvent: (event, position) {...})`. Limit the built-in
  drag with `canDrag: (body) => ...`. A dragged body stops at static bodies.
- `Query.point(bodies, point)`, `Query.region(bodies, Bounds.fromLTRB(l, t, r, b))`,
  `Query.circle(bodies, centre, radius)`, `Query.raycast(bodies, from, to, where: (b) => b != shooter)` (nearest
  hit: `body`, `point`, `normal`, `fraction`), `Query.raycastAll(...)`, `Query.circleCast(bodies, from, to, radius)`.

## Game logic per step

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  onBeforeUpdate: (delta) {            // once per physics step, delta in ms
    if (leftPressed) player.setVelocity(Vector(-4, player.velocity.y));
    if (thrust) rocket.applyForce(rocket.position, Vector(0, -0.002 * rocket.mass));
  },
  onTick: () => setState(() {}),       // once per frame, e.g. to refresh a HUD
)
```

Moving platform, lift or spinner: a kinematic body with a velocity (see Rules). A body that must sit exactly under
the pointer (a paddle) is a static body you move by hand **every update** with the second argument `true`, so the
move counts as its velocity for that update and touching bodies are struck:
`paddle.setPosition(Vector(pointer.x, paddle.position.y), true);` (`setAngle(a, true)` for flippers). The velocity
is cleared after the update, so a paddle that stops no longer hits. Plain `setPosition(p)` is a teleport.

Ready-made forces, called once per step unless noted: `Forces.accelerate(body, Vector(0.0006, 0))` (wind),
`Forces.attract(body, point, strength: 0.0005)`, `Forces.gravitate(sun, planet)`, `Forces.buoyancy(body, surfaceY: 420)`,
`Forces.brake(body, 0.02)` (rolls to a stop), `Forces.wrap(body, bounds)`, and once: `Forces.explosion(bodies, at, radius: 200, speed: 14)`.

## Widgets as bodies

`BodyWidget.auto` makes a body as large as the widget (rectangle by default, `BodyWidgetShape.circle` or `.stadium`),
keeps it that size, and removes it with the widget. Give each a `key`.

```dart
PhysicsView(
  engine: engine, worldWidth: 400, worldHeight: 600,
  renderBodies: false,
  children: [
    BodyWidget.auto(
      key: const ValueKey('hi'),
      position: Vector(200, 60), // centre, in world units
      options: BodyOptions(restitution: 0.3),
      onBodyCreated: (body) => cardBody = body, // optional: keep it for forces or collision checks
      child: const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Hi'))),
    ),
  ],
)
```

For a body you made yourself use `BodyWidget(body: cardBody, child: ...)` and make the child the size of the body.

## Camera and drawing in world units

A world larger than the view: give the view a `PhysicsCamera`. Do not rebuild the view to scroll it.

```dart
final camera = PhysicsCamera(); // State field; camera.dispose() in dispose()
camera.follow(player, lookAhead: 12, smoothing: 0.9, bounds: Bounds.fromLTRB(0, 0, 3200, 600));
// camera.zoom = 2; camera.lookAt(Vector(1200, 300)); camera.shake(6); camera.visibleWorld

PhysicsView(
  engine: engine, worldWidth: 400, worldHeight: 600, // what is on show at zoom 1
  camera: camera,
  paintBackground: (canvas, visibleWorld) => canvas.drawRect(visibleWorld, Paint()..color = const Color(0xFF0B1020)),
  paintForeground: (canvas, visibleWorld) {
    // Canvas is already in world units: draw at body positions directly.
    canvas.drawCircle(Offset(player.position.x, player.position.y), 30, Paint()..style = PaintingStyle.stroke);
  },
);
```

Taps (`onTapWorld`), drags and `onPointerEvent` already report world positions, camera included.

## Custom rendering

Either `PhysicsView(painterBuilder: (engine, repaint) => MyPainter(engine, repaint))`, or a `Runner` plus your own
`CustomPaint`. In the painter read `body.position`, `body.angle`, `body.circleRadius` and `body.vertices` (world
space, already rotated). Pass the `repaint` listenable to `super(repaint: repaint)`.

```dart
final runner = Runner();
runner.run(engine, onTick: () => frame.value++); // frame: a ValueNotifier the painter listens to
// dispose(): runner.stop();
```

## Headless use and tests

```dart
test('ball lands on the floor', () {
  final engine = Engine.create();
  final ball = Bodies.circle(100, 0, 10);
  engine.world.add([ball, Bodies.rectangle(100, 210, 400, 20, BodyOptions(isStatic: true))]);
  for (var i = 0; i < 300; i++) {
    engine.update();
  }
  expect(ball.position.y, closeTo(190, 1));
});
```

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| Nothing moves | Nothing is calling `engine.update()`: use `PhysicsView`, `Runner.run(engine)`, or your own loop. Or `running: false` / `timeScale` is 0. |
| Body ignores the position or velocity I set | You assigned the field. Call `setPosition` / `setVelocity`. |
| Body falls through the floor | Floor not static, floor too thin for the speed, or the body was spawned overlapping it. Thicken walls, raise `subSteps`. |
| Fast body passes through walls | Set `isBullet: true` on it (swept against static and kinematic bodies). Otherwise it only tunnels if it clears the whole wall in one step (speed per step > wall thickness + body size): use walls 25+ units thick (speed is capped at `Body.maxVelocity` = 25/step) or `subSteps: 2`-`4`. |
| Piles are squashy or jitter | `subSteps: 2`-`4`, `positionIterations: 10`+, and `enableSleeping: true`. |
| Chain or rope stretches | `constraintIterations: 4`-`6`; heavier links; fewer links. |
| Box slowly slides down a slope despite high friction | Known solver artefact (same in Matter.js). Use `enableSleeping: true`; the box falls asleep after about a second and stays put. |
| Wheels or balls slip | Raise their `friction` (0.8 for wheels). A ball needs `friction >= tan(slope) / 3` to roll without slipping. |
| Forces seem to do nothing | Too small or applied once. Scale by `body.mass` and apply every step in `onBeforeUpdate`. |
| Linked bodies fight each other | They collide. Give them the same negative `collisionFilter.group`. |
| Player spins or tips over | Create it with `inertia: double.infinity`. |
| World looks stretched | `WorldPaint`/`WorldPainter` default to `BoxFit.fill`; give the widget the world's aspect ratio or pass `fit: BoxFit.contain`. `PhysicsView` defaults to `contain`. |
| `PhysicsView` is the wrong size | It fills its parent; wrap it in `AspectRatio`, `SizedBox` or `Expanded` to size it. Unbounded (in a `Column` or scroll view) it takes the world's size. |
| Old code uses `engine.world!`, `Engine.create(null)`, `Bodies.circle(x, y, r, null)` | That is the 1.x API. In 2.x the world is non-null and options are optional: `Engine.create()`, `Bodies.circle(x, y, r)`. |

## Matter.js to matter_dart

`Module.fn(object, args)` becomes `object.fn(args)`; option objects become typed classes.

| Matter.js | matter_dart |
| --- | --- |
| `Engine.update(engine, delta)` | `engine.update(delta)` |
| `Composite.add(engine.world, body)` | `engine.world.add(body)` |
| `Bodies.rectangle(x, y, w, h, { isStatic: true })` | `Bodies.rectangle(x, y, w, h, BodyOptions(isStatic: true))` |
| `Body.setVelocity(body, { x: 1, y: 0 })` | `body.setVelocity(Vector(1, 0))` |
| `Body.applyForce(body, pos, force)` | `body.applyForce(pos, force)` |
| `Constraint.create({ bodyA, bodyB })` | `Constraint(bodyA: a, bodyB: b)` |
| `Events.on(engine, 'collisionStart', fn)` | `engine.onCollisionStart(fn)` or `engine.on('collisionStart', fn)` |
| `Runner.run(runner, engine)` | `Runner().run(engine)` |
| `Render` + `MouseConstraint` | `PhysicsView(engine: engine, ...)` |
