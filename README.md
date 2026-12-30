<div align="center">

# matter_dart

**A 2D rigid-body physics engine for Flutter — a Dart port of [Matter.js](https://brm.io/matter-js/).**

[![pub package](https://img.shields.io/pub/v/matter_dart.svg)](https://pub.dev/packages/matter_dart)
[![pub points](https://img.shields.io/pub/points/matter_dart)](https://pub.dev/packages/matter_dart/score)
[![CI](https://github.com/rajajain08/matter-dart/actions/workflows/dart.yml/badge.svg)](https://github.com/rajajain08/matter-dart/actions/workflows/dart.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Live Demo](https://img.shields.io/badge/demo-matter--dart.vercel.app-0B0C14?logo=vercel&logoColor=white)](https://matter-dart.vercel.app)

[**Live demo**](https://matter-dart.vercel.app) · [API reference](https://pub.dev/documentation/matter_dart/latest/) · [Examples](example/example.md) · [Cookbook](doc/cookbook.md) · [Changelog](CHANGELOG.md)

<img src="screenshots/wrecking_ball.gif" alt="A wrecking ball knocking down a wall of boxes, simulated by matter_dart" width="640">

<table>
  <tr>
    <td><img src="screenshots/bridge.gif" alt="A plank bridge built from constraints, with soft bodies beside it" width="260"></td>
    <td><img src="screenshots/cloth.gif" alt="Balls thrown into a cloth made from a mesh of constraints" width="260"></td>
    <td><img src="screenshots/plinko.gif" alt="Balls bouncing through a field of pegs" width="260"></td>
  </tr>
  <tr>
    <td align="center">Constraints, chains, soft bodies</td>
    <td align="center">Cloth from a constraint mesh</td>
    <td align="center">True circles, hundreds of bodies</td>
  </tr>
</table>

</div>

---

`matter_dart` adds real physics to Flutter apps and games: rigid bodies, gravity, collision detection, friction and
bounce, joints (rods, springs, ropes, hinges with stops and motors), kinematic and one-way platforms, compound and
concave shapes, bodies from any Flutter `Path` or SVG path, sensors, collision filtering, sleeping, ray casts and
collision events — plus a drop-in `PhysicsView` widget that runs and draws the simulation, follows the action with
a camera and lets users drag bodies around.

- **All Dart.** No native code, no FFI, no game-engine dependency. It runs wherever Flutter runs: Android, iOS, web
  (JavaScript and WASM), macOS, Windows and Linux.
- **The Matter.js API you may already know.** `Engine`, `Bodies`, `Body`, `Composite`, `Composites`, `Constraint`,
  `Query`, `Sleeping` and `Events` keep their names and behaviour, so Matter.js tutorials and examples carry over
  ([mapping table](#coming-from-matterjs)).
- **Verified against Matter.js.** The test suite replays scenes recorded from real Matter.js 0.17.1 and checks that
  every body is in the same place (to a millionth of a unit after 30 steps), natively and compiled to JavaScript.
- **True circles.** Circles collide with exact circle maths instead of a polygon approximation: faster and smoother.
- **Flutter-native extras.** `PhysicsView`, widgets that are bodies (`BodyWidget`), a follow camera with zoom and
  shake (`PhysicsCamera`), pointer dragging, bodies from a `Path`, a `ShapeBorder` or SVG path data, a fixed-timestep
  `Runner` and a ready-made debug painter.
- **Batteries for games.** Kinematic bodies, one-way platforms, bullets that do not tunnel, ropes, hinges with stops
  and motors, impulses, impact speed and contact direction in collision callbacks, ready-made forces (explosions,
  magnets, buoyancy, wind), and [seven complete games](#games) to learn from.
- **Measured.** A benchmark suite runs the same scenes in matter_dart, Matter.js and forge2d, natively and in the
  browser; the [numbers](#performance) are in this README, including the ones that do not flatter.

**Good fit:** physics-driven UI and animations, casual 2D games, puzzle and toy mechanics, simulations for teaching,
prototypes, anything that should also run on the web without native binaries.
**Not the right tool:** 3D; fast bodies that must not pass through each other (fast bodies are swept against the
scenery with `isBullet`, not against other moving bodies); thousands of bodies all moving at once; sliding
(prismatic), gear or weld joints (the joints here are rods, ropes, springs and hinges with stops and motors).

## How it compares

[forge2d](https://pub.dev/packages/forge2d) and [just_physics_engine](https://pub.dev/packages/just_physics_engine)
both wrap the native Box2D library. matter_dart is written in Dart from top to bottom and comes with the widgets.
Which one fits depends on what you are building:

| | matter_dart | forge2d 0.15 | just_physics_engine 2.2 |
| --- | --- | --- | --- |
| Engine | Dart, a port of Matter.js | Native Box2D v3 in C, called through `dart:ffi`; a WebAssembly build on the web | Native Box2D v3.2 through FFI; a Dart fallback on the web |
| Build needs | Flutter 3.29, nothing else | Flutter 3.38, and a C toolchain on native platforms | Flutter 3.47 |
| Units | Any world size, scaled to the widget: pixels work | Metres, kilograms, seconds | |
| Drawing and input | `PhysicsView` runs, draws and lets users drag; or paint it yourself | Bring your own: an abstract `DebugDraw`, or the Flame game engine through `flame_forge2d` | Bring your own: a debug render call for your `CustomPainter` |
| Flutter widgets as bodies | Yes (`BodyWidget`) | | |
| Joints | Rods, ropes that go slack, springs, hinges with angle limits and motors | Distance, revolute, prismatic, weld, wheel, motor, mouse, filter | Distance, revolute, prismatic, weld, wheel, mouse |
| Fast bodies and thin walls | Opt-in sweep against static and kinematic bodies (`isBullet`); a speed limit and sub-steps | Speculative contacts | Continuous collision on native platforms |
| For AI coding agents | An agent skill in the package, `llms.txt`, and the Matter.js API that assistants already know | | |

Facts about the other packages are from their pub.dev pages in December 2026; an empty cell means the page does not
say. Choose a Box2D package when you need prismatic or weld joints, continuous collision between moving bodies, or
the largest body counts native code can give. Choose matter_dart when physics is part of a Flutter interface or a
casual game: no native build step, one code path on every platform (the test suite runs natively and compiled to
JavaScript), a widget that works out of the box, and source you can read and step through in Dart.

## Contents

- [How it compares](#how-it-compares)
- [Install](#install)
- [Quick start](#quick-start)
- [Guide](#guide): [bodies](#bodies) · [the world](#the-world) · [running the simulation](#running-the-simulation) ·
  [collision events](#collision-events) · [constraints](#constraints-joints-ropes-springs) ·
  [composites](#composites-stacks-chains-cars-soft-bodies) · [concave and compound bodies](#concave-and-compound-bodies) ·
  [sensors and collision filters](#sensors-and-collision-filters) · [queries](#queries-hit-tests-and-ray-casts) ·
  [moving bodies yourself](#moving-bodies-yourself) · [widgets as bodies](#widgets-as-bodies) · [camera](#camera) ·
  [custom rendering](#custom-rendering)
- [Units, time and tuning](#units-time-and-tuning)
- [Performance](#performance)
- [Coming from Matter.js](#coming-from-matterjs)
- [Using matter_dart with AI coding agents](#using-matter_dart-with-ai-coding-agents)
- [Demos](#demos)
- [Contributing](#contributing)

## Install

```sh
flutter pub add matter_dart
```

```dart
import 'package:matter_dart/matter_dart.dart';
```

Requires Flutter 3.29 / Dart 3.7 or newer.

## Quick start

A complete app: a walled world with a few shapes in it. Drag bodies to throw them; tap to drop a ball.

<!-- quick-start:begin (generated by tool/sync_docs.dart from example/lib/examples/quick_start.dart) -->
```dart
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
<!-- quick-start:end -->

No widget needed? The engine also runs headless, for tests, for fast-forwarding a simulation or for your own
renderer (it still needs the Flutter SDK: bodies carry `dart:ui` colours, so it is not for a plain Dart server):

```dart
final engine = Engine.create();
final ball = Bodies.circle(200, 40, 24);
engine.world.add([ball, Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true))]);

for (var i = 0; i < 120; i++) {
  engine.update(); // one step of 1/60 s
}
print(ball.position); // resting on the floor
```

## Guide

### Bodies

`Bodies` creates the common shapes. The first two arguments are always the position of the body's **centre**;
`y` points down, as on Flutter's canvas.

```dart
Bodies.rectangle(x, y, width, height);
Bodies.circle(x, y, radius);
Bodies.polygon(x, y, sides, radius); // regular polygon: 3 = triangle, 6 = hexagon
Bodies.trapezoid(x, y, width, height, slope); // slope 0 = rectangle, 1 = triangle
Bodies.fromVertices(x, y, points); // any outline, convex or concave
```

Every factory takes an optional `BodyOptions` as its last argument:

```dart
final crate = Bodies.rectangle(
  100, 100, 60, 60,
  BodyOptions(
    label: 'crate', // identify it in collision callbacks
    restitution: 0.3, // bounciness, 0..1
    friction: 0.5, // surface friction, 0..1
    frictionAir: 0.02, // air drag per step
    density: 0.002, // mass per unit of area (default 0.001)
    angle: 0.4, // initial rotation in radians
    velocity: Vector(2, -5), // initial velocity, units per step
    chamfer: ChamferOptions(radius: [8]), // rounded corners
    render: BodyRenderOptions(fillStyle: const Color(0xFFF59E0B)),
  ),
);
```

| Option | Meaning | Default |
| --- | --- | --- |
| `isStatic` | Never moves: floors, walls, pegs | `false` |
| `isKinematic` | A static body the engine moves at its velocity: platforms, lifts, spinners | `false` |
| `isOneWay` | Solid only from above: a ledge to jump up through and land on | `false` |
| `isBullet` | Its path is swept each step, so it cannot fly through a thin wall | `false` |
| `isSensor` | Detects collisions but nothing bounces off it | `false` |
| `restitution` | Bounciness from 0 (none) to 1 (perfectly elastic) | `0` |
| `friction` / `frictionStatic` | Sliding and resting friction | `0.1` / `0.5` |
| `frictionAir` | Fraction of velocity lost each step | `0.01` |
| `density` or `mass` | How heavy the body is | `0.001` per unit² |
| `inertia` | `double.infinity` stops the body rotating | computed |
| `gravityScale` | Multiplies gravity for this body: `0` floats, negative rises | `1` |
| `maxSpeed` | A speed limit for this body, in units per step | none |
| `collisionFilter` | Which bodies it may collide with | everything |
| `label`, `userData` | Your own tag and data, readable in callbacks | `'… Body'`, `null` |

A static body keeps the `restitution` and `friction` you give it, so `BodyOptions(isStatic: true, restitution: 0.9)`
is a bouncy wall and `friction: 0` an icy floor.

Change a body after creating it with its methods — never by assigning to `position` or `velocity` directly:

```dart
body.setPosition(Vector(200, 100));
body.setVelocity(Vector(5, -8)); // units per 1/60 s step
body.setAngle(1.57);
body.setAngularVelocity(0.1);
body.applyForce(body.position, Vector(0, -0.05)); // acts on the next update, then is cleared
body.applyImpulse(Vector(0, -8) * body.mass); // a kick: 8 units per step faster, at once
body.setStatic(true);
body.scale(1.5, 1.5);
```

and read the simulated state back from `body.position`, `body.angle`, `body.velocity`, `body.speed`,
`body.vertices` and `body.bounds`.

### The world

`engine.world` is a `Composite`: a container of bodies, constraints and other composites.

```dart
engine.world.add(ball); // one object
engine.world.add([floor, rope, car]); // or several, of any kind
engine.world.remove(ball);
engine.world.remove(coin, true); // true: wherever it is, also inside a child composite
engine.world.clear(true); // remove everything except static bodies

for (final body in engine.world.allBodies()) { /* ... */ }
```

Most worlds start with a box to keep things in. `Composites.walls` makes one in a call, and
`Composites.resizeWalls` moves it when the widget changes size:

```dart
final walls = Composites.walls(400, 600); // static walls just outside (0, 0)-(400, 600), 50 thick
engine.world.add(walls);

Composites.resizeWalls(walls, 800, 600); // the same bodies, moved; what was inside stays inside
```

Gravity is a direction and a scale on the engine:

```dart
engine.gravity.y = 0; // top-down game: no gravity
engine.gravity.x = 0.3; // wind
engine.gravity.scale = 0.002; // twice as heavy
```

### Running the simulation

Pick one of three ways to advance the engine.

**1. `PhysicsView`** — steps the engine every frame, draws it, and handles dragging. See [Quick start](#quick-start).
Useful parameters: `running` (pause), `enableDrag`, `fit`, `onBeforeUpdate` (game logic and forces, once per physics
step), `onTick` (once per frame), `onTapWorld`, `onTapBody`, `background`, debug switches such as `wireframes`,
`showVelocity` and `showCollisions`, and `children` ([widgets as bodies](#widgets-as-bodies)).

**2. `Runner`** — a frame-synchronised game loop for when you paint the world yourself:

```dart
final runner = Runner();
runner.run(engine, onTick: () => setState(() {})); // or notify a painter
// in dispose():
runner.stop();
```

The runner advances the engine in fixed 1/60 s steps whatever the display's refresh rate, which keeps the simulation
stable and repeatable.

**3. `engine.update()`** — call it yourself, once per step, from a test, an isolate or your own loop.

### Collision events

```dart
engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    if (pair.involves(player) && pair.other(player)?.label == 'coin') {
      engine.world.remove(pair.other(player)!);
      score++;
    }
  }
});
```

`onCollisionStart` fires once when two bodies begin to touch, `onCollisionActive` on every following step while they
keep touching, and `onCollisionEnd` once when they separate. Each returns a function that cancels the subscription.
A `Pair` tells you what a game needs to know about the contact:

```dart
engine.onCollisionStart((pairs) {
  for (final pair in pairs.where((pair) => pair.involves(player))) {
    if (pair.impactSpeed > 8) print('ouch'); // how fast the two were closing, in units per step
    if (pair.normalFor(player).y < -0.7) onGround = true; // pushed upwards: standing on something
    print(pair.contactPoint); // where to put the sparks
  }
});
```

Between events, ask the engine: `engine.areTouching(player, lift)`, `engine.bodiesTouching(player)`, and
`engine.isAtRest` once everything has settled. `onBeforeUpdate` and `onAfterUpdate` run around every engine update,
`onSleepStart` / `onSleepEnd` when a body dozes off or wakes. The Matter.js string form works too:
`engine.on('collisionStart', (event) { ... })`.

### Constraints: joints, ropes, springs

A `Constraint` keeps two bodies — or a body and a fixed point in the world — a set distance apart.

```dart
// Pendulum on a rod: the bob stays at its current distance from a fixed world point.
final bob = Bodies.circle(300, 250, 20);
final rod = Constraint(pointA: Vector(300, 100), bodyB: bob);

// Soft spring between two bodies, attached off-centre on the first.
final spring = Constraint(
  bodyA: boxA,
  pointA: Vector(20, 0), // offset from boxA's centre
  bodyB: boxB,
  stiffness: 0.02, // 1 = rigid rod, 0.01 = very soft
  damping: 0.05,
);

engine.world.add([bob, rod, spring]);
```

A rope only pulls: it stops its ends getting further apart than its length and goes slack when they come together.
A hinge pins a body to a point, and can have stops and a motor:

```dart
// A rope 200 long between two crates: they can bump into each other, but not drift further apart.
final tether = Constraint.rope(bodyA: boxA, bodyB: boxB, maxLength: 200);
if (!tether.isSlack) print('taut');

// A door hinged to the world at (200, 300). It opens a quarter turn (angles are in radians) and no further.
final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: 1.57);

// A driven wheel: the motor turns it at 0.3 radians per step relative to the car, with a limited torque.
final axle = Constraint.hinge(bodyA: car, bodyB: ball, anchor: ball.position, motorSpeed: 0.3);
axle.maxMotorTorque = ball.inertia * 0.3 / 30 / 278; // up to speed in about half a second
axle.motorSpeed = 0; // brake

engine.world.add([tether, hinge, axle]);
```

| To make | Use |
| --- | --- |
| A rod | `Constraint(bodyA: a, bodyB: b)` |
| A spring | a `stiffness` below 1, with `damping` |
| A rope, tether or leash | `Constraint.rope(...)`, or `maxLength` on any constraint |
| Two things kept apart; a telescopic strut | `minLength`; `minLength` and `maxLength` together |
| A hinge, axle or pin | `Constraint.hinge(bodyA: a, bodyB: b, anchor: point)` |
| A door, an elbow or a flipper with stops | `minAngle` and `maxAngle` on the hinge; `jointAngle` reads how far it has turned |
| A motor, a driven wheel, a brake | `motorSpeed` and `maxMotorTorque` on the hinge |

For long chains or stiff ropes raise `Engine.constraintIterations` (default 2) to 4–6.

### Composites: stacks, chains, cars, soft bodies

`Composites` builds common arrangements in one call:

```dart
// A 6 x 4 wall of boxes with its top-left corner at (100, 200).
final wall = Composites.stack(100, 200, 6, 4, 0, 0, (x, y, column, row, lastBody, i) {
  return Bodies.rectangle(x, y, 40, 30);
});

// A rope bridge: a row of planks, chained end to end.
final bridge = Composites.stack(160, 290, 12, 1, 0, 0, (x, y, column, row, lastBody, i) {
  return Bodies.rectangle(x, y, 50, 20, BodyOptions(collisionFilter: CollisionFilter(group: -1)));
});
Composites.chain(bridge, 0.3, 0, -0.3, 0, stiffness: 0.9);

final car = Composites.car(150, 100, 150, 30, 30);
final jelly = Composites.softBody(250, 100, 5, 5, 0, 0, true, 18);
final cradle = Composites.newtonsCradle(280, 100, 5, 30, 200);

engine.world.add([wall, bridge, car, jelly, cradle]);
```

Also available: `Composites.pyramid` and `Composites.mesh` (cloth and nets).

### Concave and compound bodies

`Bodies.fromVertices` accepts any simple outline. Concave outlines are split into convex pieces automatically and
behave as one rigid body (an outline that crosses itself throws). It puts the centre of mass at the position you
give; `Bodies.fromWorldVertices(points)` instead leaves the outline where its points are, which is what terrain and
level outlines want. `Bodies.fromPath`, `fromSvgPath` and `fromShapeBorder` make bodies from anything Flutter can
draw: see the [cookbook](doc/cookbook.md#from-a-flutter-path-a-shapeborder-or-svg).

```dart
final arrow = Bodies.fromVertices(200, 100, [
  Vector(40, 0), Vector(40, 20), Vector(100, 20), Vector(100, 80),
  Vector(40, 80), Vector(40, 100), Vector(0, 50),
]);
```

Or weld existing bodies together into one compound body:

```dart
final cross = Body.create(BodyOptions(parts: [
  Bodies.rectangle(200, 200, 120, 20),
  Bodies.rectangle(200, 200, 20, 120),
]));
```

### Sensors and collision filters

A **sensor** reports collisions without physically reacting — ideal for goals, triggers and pick-ups:

```dart
final goal = Bodies.rectangle(200, 500, 120, 10, BodyOptions(isStatic: true, isSensor: true, label: 'goal'));
```

A **collision filter** decides what a body may hit. Bodies sharing a negative `group` never collide with each other;
`category` and `mask` give finer control:

```dart
// The links of a chain should not collide with each other.
final group = Body.nextGroup(true);
final link = Bodies.rectangle(0, 0, 20, 40, BodyOptions(collisionFilter: CollisionFilter(group: group)));

// Players hit walls but pass through each other.
const wall = 0x0001, player = 0x0002;
final hero = Bodies.circle(0, 0, 10, BodyOptions(collisionFilter: CollisionFilter(category: player, mask: wall)));
```

A **one-way platform** is solid only from above: bodies pass up through it and land on it.

```dart
final ledge = Bodies.rectangle(200, 300, 160, 12, BodyOptions(isStatic: true, isOneWay: true));
```

For any other rule, decide per contact: `engine.onBeforeSolve` is called with the pairs that are touching before
they are solved, and a pair can be switched off for the step (`pair.isEnabled = false`) or until the two bodies have
parted (`pair.disableUntilSeparated()`). It is still reported in the collision events.

```dart
// Drop through thin floors while "down" is held.
engine.onBeforeSolve((pairs) {
  for (final pair in pairs) {
    if (jumpPressed && pair.involves(player) && pair.other(player)!.label == 'thin floor') {
      pair.disableUntilSeparated();
    }
  }
});
```

### Queries: hit tests and ray casts

```dart
final bodies = engine.world.allBodies();

final under = Query.point(bodies, Vector(120, 80)); // bodies containing a point
final inArea = Query.region(bodies, Bounds.fromLTRB(0, 0, 200, 100)); // bodies in a rectangle
final hit = Query.raycast(bodies, from, to, where: (body) => body != player); // nearest body along a ray
if (hit != null) print('${hit.body.label} at ${hit.point}, normal ${hit.normal}');
final crossed = Query.raycastAll(bodies, from, to); // every body on the ray, nearest first
final inRange = Query.circle(bodies, Vector(200, 300), 120); // bodies overlapping a disc
final touch = Query.circleCast(bodies, from, to, 12); // where a ball of radius 12 would first touch
final wouldOverlap = Query.collides(ghost, bodies).isNotEmpty; // test a body that is not in the world
```

### Moving bodies yourself

Apply forces before each step for thrust, wind or attraction:

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  onBeforeUpdate: (delta) {
    if (thrusting) rocket.applyForce(rocket.position, Vector(0, -0.004 * rocket.mass));
  },
)
```

Set velocities for direct control (a character, a launched projectile): `player.setVelocity(Vector(4, player.velocity.y))`.
For a single kick use an impulse: `ball.applyImpulse(Vector(3, -6) * ball.mass)`. Explosions, magnets, wind and
water are one call each: see `Forces` in the [cookbook](doc/cookbook.md#explosion).

A moving platform, lift or spinner is a **kinematic** body: it cannot be pushed, the engine moves it at the velocity
you set, and it carries and strikes what it touches.

```dart
final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true, friction: 1));
platform.setVelocity(Vector(1.5, 0)); // keeps going until you set another velocity
final spinner = Bodies.rectangle(200, 150, 140, 16, BodyOptions(isKinematic: true))..setAngularVelocity(0.05);
```

A body that must follow the pointer exactly (a paddle) is a static body you move yourself, **every update**, passing
`true` so that the move counts as its velocity for that update:

```dart
paddle.setPosition(Vector(pointer.x, paddle.position.y), true);
```

Users can already drag bodies in a `PhysicsView`; `canDrag: (body) => ...` limits which ones, and a dragged body
stops at static walls. For your own input, `onPointerEvent: (event, position) { ... }` delivers every pointer event
with its position in world units. To wire dragging to gestures outside a `PhysicsView`, use `MouseConstraint`
(`startDrag`, `updateDrag`, `endDrag` with world coordinates).

### Widgets as bodies

Real Flutter widgets can be bodies: they fall, collide, rotate and are dragged, and stay fully interactive. This is
how to build falling tags, draggable cards and other physics-driven UI. `BodyWidget.auto` makes the body for you, as
large as the widget turns out to be:

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  renderBodies: false, // show only the widgets
  children: [
    BodyWidget.auto(
      key: const ValueKey('flutter'),
      position: Vector(200, 60), // where its centre starts
      shape: BodyWidgetShape.stadium, // rectangle (the default), circle or stadium
      options: BodyOptions(restitution: 0.4),
      child: FilledButton(onPressed: () => print('tapped'), child: const Text('Flutter')),
    ),
  ],
)
```

The body follows the widget's size if that changes and leaves the world when the widget leaves the tree. To put a
widget on a body you made yourself, use `BodyWidget(body: chipBody, child: ...)` and give the child the size of the
body.

### Camera

A `PhysicsCamera` shows part of a larger world and moves without rebuilding anything: the view updates it after every
engine step. Taps, drags and widgets on bodies follow it.

```dart
final camera = PhysicsCamera(); // a ChangeNotifier: keep it in your State and dispose it

camera.follow(car, lookAhead: 12, smoothing: 0.9, bounds: Bounds.fromLTRB(0, 0, 3200, 600));
camera.zoom = 1.5;
camera.shake(6); // on a hard landing

PhysicsView(engine: engine, worldWidth: 400, worldHeight: 600, camera: camera);
```

`lookAt` cuts to a point, `deadZone` lets the body move a little before the camera does, and `visibleWorld`,
`worldToScreen` and `screenToWorld` say what is on show and where.

### Custom rendering

`PhysicsView` and `WorldPaint` draw bodies with their `render` colours, which is enough for prototypes and many
games. For sprites, gradients or shadows, paint the world yourself: every body exposes `position`, `angle`,
`vertices` (already in world space) and `circleRadius`.

```dart
class MyPainter extends CustomPainter {
  MyPainter(this.engine, Listenable repaint) : super(repaint: repaint);
  final Engine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final t = WorldTransform.fit(size: size, worldWidth: 400, worldHeight: 600, fit: BoxFit.contain);
    canvas.translate(t.offsetX, t.offsetY);
    canvas.scale(t.scaleX, t.scaleY);
    for (final body in engine.world.allBodies()) {
      if (body.isCircle) {
        canvas.drawCircle(Offset(body.position.x, body.position.y), body.circleRadius!, Paint());
      } else {
        canvas.drawPath(Path()..addPolygon([for (final v in body.vertices) Offset(v.x, v.y)], true), Paint());
      }
    }
  }

  @override
  bool shouldRepaint(MyPainter oldDelegate) => true;
}
```

Plug it into `PhysicsView(painterBuilder: (engine, repaint) => MyPainter(engine, repaint))`, or drive it with a
`Runner`. `WorldTransform` also converts pointer positions to world coordinates (`toWorld`).

To add to the built-in drawing instead of replacing it, `paintBackground` and `paintForeground` draw under and over
the bodies on a canvas that is already in world units, camera included:

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  paintBackground: (canvas, visibleWorld) => canvas.drawRect(visibleWorld, Paint()..color = const Color(0xFF0B1020)),
  paintForeground: (canvas, visibleWorld) {
    canvas.drawCircle(Offset(player.position.x, player.position.y), 30, Paint()..style = PaintingStyle.stroke);
  },
)
```

## Units, time and tuning

| Quantity | Unit and typical values |
| --- | --- |
| Position, size | World units. `PhysicsView` maps `worldWidth × worldHeight` units onto the widget, so use whatever is convenient (pixels work well). Bodies between 10 and 200 units across behave best. |
| Axes | `x` right, `y` **down**. Angles in radians, clockwise positive. |
| Time | One `engine.update()` is 1/60 s. `Runner` and `PhysicsView` call it at that rate. |
| Velocity | Units per step: `setVelocity(Vector(5, 0))` moves 5 units per update, 300 per second. |
| Force | Small numbers. A 40×40 box has mass 1.6; a force of `0.05` is a strong kick. Scale forces by `body.mass` to get the same acceleration for any body. |
| Gravity | `engine.gravity`: direction `(0, 1)` × `scale` `0.001` by default. |

Making a simulation behave:

- **Piles look squashy, or stacks sink into each other:** raise `subSteps` to 2–4 (most effective), or
  `positionIterations` to 10–20. `Engine.create(EngineOptions(subSteps: 2))`.
- **Fast bodies pass through walls (tunnelling):** collisions are checked once per step, so a body gets through a
  wall if it clears the whole of it between two checks, that is when it travels further than the wall's thickness
  plus its own size. For a shot, a pinball or a fast puck, set `isBullet: true`: its path is then swept in every
  step and it is stopped at the first static or kinematic body in its way, however thin. For everything else,
  speeds are capped at `Body.maxVelocity` (25 units per 1/60 s; `maxSpeed` sets a limit per body), so a wall 25
  units thick stops any body flying by itself, and `subSteps` shortens the distance between checks. Two fast dynamic
  bodies can still pass through each other, and a body being pushed by something that cannot be stopped (a
  hand-moved paddle, a wildly dragged neighbour) can still be forced through.
- **A slow ball does not bounce:** two bodies that meet slower than 2 units per step are treated as resting on each
  other, which is what lets piles settle. A top-down or zero-gravity game that needs slow bounces lowers the limit
  for its engine: `EngineOptions(restingThreshold: 0.01)`.
- **Chains and ropes stretch:** raise `constraintIterations`, shorten the chain, or make the links heavier relative to
  what hangs from them.
- **A box creeps down a slope although its friction is high:** an artefact shared with Matter.js (about 6 units per
  second on a 20° slope). Enable sleeping: the body dozes off after a second and then stays exactly where it is.
  For polygons `friction` is not a true coefficient either: on a slope every value above about 0.005 gives the same
  slow slide, and only 0 slides freely. (Circles use real Coulomb friction.)
- **Hundreds of resting bodies:** enable sleeping so settled bodies cost nothing:
  `Engine.create(EngineOptions(enableSleeping: true))`. A sleeping body wakes when something hits it or pushes on
  it, when its support moves away, when gravity changes, and whenever you set its position or velocity or apply a
  force. A body held by a constraint under tension stays awake.
- **Slow motion or pause:** `engine.timing.timeScale = 0.5` (or `0`), or `PhysicsView(running: false)`.

## Performance

<!-- benchmarks:begin (generated by tool/sync_docs.dart from benchmark/RESULTS.md) -->
Milliseconds per simulation step of 1/60 s; lower is better, and a 60 fps frame is 16.7 ms long. Release
builds on one machine (Apple M4 Pro, 2026-12-30), every engine with its default settings, the same scenes in each.

| Scene | matter_dart 2.0 | matter_dart 1.0 | Matter.js 0.20 (Node) | forge2d 0.14 (Dart) | forge2d 0.15 (native C) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 800 circles in a pile | **1.20** | 3.16 | 3.26 | 3.53 | 0.244 |
| 2000 circles in a pile | **5.52** | 10.2 | 11.4 | 15.6 | 0.575 |
| 1000 polygons in a pile | **2.10** | 3.53 | 2.60 | 7.50 | 0.372 |
| 2000 circles and polygons, sleeping on | **3.13** | 7.49 | 5.31 | 18.7 | 0.670 |
| A pyramid of 120 boxes | **0.132** | 0.313 | 0.184 | 0.441 | 0.054 |
| 300 concave bodies | **0.607** | 1.25 | 0.790 | 2.58 | 0.161 |
| A cloth of 1000 particles | **0.372** | 0.689 | 0.530 | 1.03 | 0.179 |
| 25 chains of 20 links | **0.197** | 0.406 | 0.245 | 2.33 | 0.145 |

The largest pile that fits a whole 16.7 ms frame, physics alone: about
3900 circles or 2900 polygons in a native release build,
3500 circles or 2850 polygons compiled to WebAssembly and
2900 circles or 2500 polygons compiled to JavaScript.

What the numbers say, over all 16 scenes of the report:

- **Native code is in another league.** forge2d 0.15 wraps Box2D v3, which is written in C for SIMD: it
  is 1.3 to 19 times faster than matter_dart, depending on the scene. Where the number
  of bodies decides, use it.
- **Next to the other engines written in Dart or JavaScript, a release build of matter_dart 2.0 is ahead in
  every scene**: 1.5 to 3.0 times faster than matter_dart 1.0, 2.3 to 13 times faster
  than forge2d 0.14 (its last release written in Dart), and 1.2 to 3.2 times faster than
  Matter.js 0.20 under Node. The larger margins over Matter.js are on circles, which it collides as
  polygons of 10 to 14 sides and matter_dart as true circles; where both do the same work (polygons,
  compound bodies, cloth, chains) the margin is 1.2 to 1.4 times.
- **In the browser it depends on the build.** Compiled to WebAssembly, matter_dart is
  1.1 to 2.5 times as fast as Matter.js in the same Chrome on circles and
  0.8 to 1.5 times as fast on the other scenes; compiled to JavaScript it is
  0.5 to 1.5 times as fast. The WebAssembly build is up to
  2.0 times faster than the JavaScript one.
<!-- benchmarks:end -->

The method, the machine, the web builds, a phase-by-phase profile and how to run it yourself are in
[benchmark/RESULTS.md](https://github.com/rajajain08/matter-dart/blob/main/benchmark/RESULTS.md)
(`benchmark/run_all.sh` regenerates it).

## Coming from Matter.js

Module functions that took the object as their first argument are methods in Dart; option objects are typed classes.
Everything else keeps its name.

| Matter.js | matter_dart |
| --- | --- |
| `Engine.create({ enableSleeping: true })` | `Engine.create(EngineOptions(enableSleeping: true))` |
| `Engine.update(engine, delta)` | `engine.update(delta)` |
| `Composite.add(engine.world, [a, b])` | `engine.world.add([a, b])` |
| `Bodies.rectangle(x, y, w, h, { isStatic: true })` | `Bodies.rectangle(x, y, w, h, BodyOptions(isStatic: true))` |
| `Body.setVelocity(body, { x: 5, y: 0 })` | `body.setVelocity(Vector(5, 0))` |
| `Body.applyForce(body, position, force)` | `body.applyForce(position, force)` |
| `Constraint.create({ bodyA, bodyB, stiffness: 0.5 })` | `Constraint(bodyA: a, bodyB: b, stiffness: 0.5)` |
| `Composites.stack(x, y, cols, rows, gapX, gapY, fn)` | `Composites.stack(x, y, cols, rows, gapX, gapY, fn)` |
| `Events.on(engine, 'collisionStart', fn)` | `engine.on('collisionStart', fn)` or `engine.onCollisionStart(fn)` |
| `Query.point(bodies, point)` | `Query.point(bodies, point)` |
| `Runner.run(runner, engine)` | `Runner().run(engine)` |
| `Render.create(...)` + `Render.run` | `PhysicsView(engine: engine, ...)` |
| `MouseConstraint.create(engine)` | `PhysicsView(enableDrag: true)` (default) or `MouseConstraint(engine.world)` |
| `body.plugin` | `body.userData` |

Polygons follow Matter.js 0.17 exactly (same solver, same defaults; the test suite replays Matter.js scenes). The
deliberate differences: circles are true circles with real Coulomb friction, so balls roll instead of skidding;
speed is capped by `Body.maxVelocity`; `Engine.subSteps` splits each update into smaller steps; velocities are
always per 1/60 s, whatever step size the engine runs at, also inside collision callbacks; a contact does not "end"
because its bodies fell asleep; setting a sleeping body's position or velocity wakes it; and static bodies keep the
`restitution` and `friction` you give them. The full list is in the
[migration guide](doc/matterjs-migration.md#behaviour-differences).

## Using matter_dart with AI coding agents

The package ships an [agent skill](https://dart.dev/tools/pub/package-skills) that teaches coding agents (Claude
Code, Cursor, Copilot, Gemini CLI, …) the API, the units and the common pitfalls. After adding the dependency, run:

```sh
dart run skills@ get
```

Agents that read plain text can use [`llms.txt`](https://matter-dart.vercel.app/llms.txt) (an index) and
[`llms-full.txt`](https://matter-dart.vercel.app/llms-full.txt) (the whole guide in one file).

## Demos

The [live demo](https://matter-dart.vercel.app) is the app in [`example/`](example/), built for the web. Each scene is
a small, self-contained file under [`example/lib/demos/`](example/lib/demos/) that you can copy as a starting point.

<!-- demos:begin (generated by tool/sync_docs.dart from example/lib/demos) -->
50 scenes in 9 categories. A name opens the scene in the browser; its source is
`example/lib/demos/<name>_demo.dart`.

| Category | Scenes |
| --- | --- |
| Basics | [Pyramid](https://matter-dart.vercel.app/#/demo/pyramid) · [Restitution](https://matter-dart.vercel.app/#/demo/restitution) · [Friction](https://matter-dart.vercel.app/#/demo/friction) · [Air Friction](https://matter-dart.vercel.app/#/demo/air-friction) · [Density](https://matter-dart.vercel.app/#/demo/density) |
| Constraints | [Chain](https://matter-dart.vercel.app/#/demo/chain) · [Newton's Cradle](https://matter-dart.vercel.app/#/demo/newtons-cradle) · [Wrecking Ball](https://matter-dart.vercel.app/#/demo/wrecking-ball) · [Slack Rope](https://matter-dart.vercel.app/#/demo/rope) · [Double Pendulum](https://matter-dart.vercel.app/#/demo/double-pendulum) · [Springs](https://matter-dart.vercel.app/#/demo/springs) · [Seesaw](https://matter-dart.vercel.app/#/demo/seesaw) · [Motors & Limits](https://matter-dart.vercel.app/#/demo/motors) · [Rag Doll](https://matter-dart.vercel.app/#/demo/ragdoll) · [Slingshot](https://matter-dart.vercel.app/#/demo/slingshot) |
| Composites | [Rope Bridge](https://matter-dart.vercel.app/#/demo/bridge) · [Cloth](https://matter-dart.vercel.app/#/demo/cloth) · [Soft Bodies](https://matter-dart.vercel.app/#/demo/soft-body) · [Car](https://matter-dart.vercel.app/#/demo/car) · [Brick Wall](https://matter-dart.vercel.app/#/demo/wall) |
| Shapes | [Mixed Shapes](https://matter-dart.vercel.app/#/demo/mixed-shapes) · [Mixed Soup](https://matter-dart.vercel.app/#/demo/mixed-soup) · [Concave Shapes](https://matter-dart.vercel.app/#/demo/concave) · [Paths & SVG](https://matter-dart.vercel.app/#/demo/paths) · [Compound Bodies](https://matter-dart.vercel.app/#/demo/compound) · [Chamfer](https://matter-dart.vercel.app/#/demo/chamfer) · [Polygon Catalogue](https://matter-dart.vercel.app/#/demo/polygons) |
| Collision | [Plinko](https://matter-dart.vercel.app/#/demo/plinko) · [Ball Pit](https://matter-dart.vercel.app/#/demo/ball-pit) · [Sensors](https://matter-dart.vercel.app/#/demo/sensors) · [Collision Filters](https://matter-dart.vercel.app/#/demo/collision-filters) · [One-Way Platforms](https://matter-dart.vercel.app/#/demo/one-way) · [Bullets](https://matter-dart.vercel.app/#/demo/bullets) · [Collision Events](https://matter-dart.vercel.app/#/demo/collision-events) · [Raycast](https://matter-dart.vercel.app/#/demo/raycast) · [Region & Point Queries](https://matter-dart.vercel.app/#/demo/queries) |
| Forces & Motion | [Gravity](https://matter-dart.vercel.app/#/demo/gravity) · [Attractors](https://matter-dart.vercel.app/#/demo/attractors) · [Explosions](https://matter-dart.vercel.app/#/demo/explosions) · [Buoyancy](https://matter-dart.vercel.app/#/demo/buoyancy) · [Kinematic Bodies](https://matter-dart.vercel.app/#/demo/kinematic) · [Moving Platforms](https://matter-dart.vercel.app/#/demo/moving-platforms) · [Time Scale](https://matter-dart.vercel.app/#/demo/time-scale) |
| Rendering & Widgets | [Physics Widgets](https://matter-dart.vercel.app/#/demo/physics-widgets) · [Custom Painter](https://matter-dart.vercel.app/#/demo/custom-painter) · [Follow Camera](https://matter-dart.vercel.app/#/demo/camera) |
| Performance | [Stress Test](https://matter-dart.vercel.app/#/demo/stress) · [Sleeping](https://matter-dart.vercel.app/#/demo/sleeping) · [Avalanche](https://matter-dart.vercel.app/#/demo/avalanche) |
| Games | [Flippers](https://matter-dart.vercel.app/#/demo/flippers) |
<!-- demos:end -->

### Games

<table>
  <tr>
    <td><a href="https://matter-dart.vercel.app/#/game/tower"><img src="screenshots/game_tower.gif" alt="Tower: a crane swings blocks on a rope and stacks them into a leaning tower" width="260"></a></td>
    <td><a href="https://matter-dart.vercel.app/#/game/siege"><img src="screenshots/game_siege.gif" alt="Siege: a sling throws stones at a structure guarding a crystal" width="260"></a></td>
    <td><a href="https://matter-dart.vercel.app/#/game/puck"><img src="screenshots/game_puck.gif" alt="Puck Duel: two mallets and a puck on a frictionless table" width="260"></a></td>
  </tr>
  <tr>
    <td><a href="https://matter-dart.vercel.app/#/game/rover"><img src="screenshots/game_rover.gif" alt="Rover: a sprung rover drives over hills collecting coins" width="260"></a></td>
    <td><a href="https://matter-dart.vercel.app/#/game/putt"><img src="screenshots/game_putt.gif" alt="Putt: mini golf seen from above, with bumpers and a scorecard" width="260"></a></td>
    <td><a href="https://matter-dart.vercel.app/#/game/bricks"><img src="screenshots/game_bricks.gif" alt="Bricks: a brick breaker in which bricks come loose and tumble down" width="260"></a></td>
  </tr>
</table>

<!-- games:begin (generated by tool/sync_docs.dart from example/lib/games) -->
7 games, each built on the engine alone: no game framework, no assets. A name opens the game in
the browser; its source is `example/lib/games/<name>/`.

| Game | What you do | Built with |
| --- | --- | --- |
| [Tower](https://matter-dart.vercel.app/#/game/tower) | Stack swinging blocks as high as you dare. | `Constraint`, `Composite.remove`, `Engine.onCollisionStart`, `Body.setStatic` |
| [Siege](https://matter-dart.vercel.app/#/game/siege) | Sling stones at towers to topple the crystals. | `Constraint`, `Engine.onCollisionStart`, `Composites.stack`, `Composites.pyramid` |
| [Puck Duel](https://matter-dart.vercel.app/#/game/puck) | Out-shoot the machine on a frictionless table. | `Body.setPosition(position, true)`, `Engine.onCollisionStart`, `Pair.impactSpeed`, `BodyOptions.isSensor` |
| [Rover](https://matter-dart.vercel.app/#/game/rover) | Drive over endless hills before the battery dies. | `Constraint`, `Body.setAngularVelocity`, `Bodies.fromVertices`, `PhysicsView.worldLeft` |
| [Putt](https://matter-dart.vercel.app/#/game/putt) | Nine holes of mini golf with moving trouble. | `BodyOptions.isSensor`, `Engine.onCollisionStart`, `Engine.onCollisionEnd`, `Body.frictionAir` |
| [Bricks](https://matter-dart.vercel.app/#/game/bricks) | Break the wall, dodge the rubble. | `Body.setStatic`, `CollisionFilter`, `Engine.onCollisionStart`, `Body.setPosition` |
| [Suika](https://matter-dart.vercel.app/#/suika) | Drop fruits, merge matching ones, chase the melon. | `Bodies.circle`, `Engine.onCollisionStart` |
<!-- games:end -->

Each game is a `PhysicsGame` (rules and world) shown by a shared page; start from
[`example/lib/games/core/game.dart`](example/lib/games/core/game.dart) to write your own.

### Single-file examples

[`example/lib/examples/`](example/lib/examples/) holds minimal apps:

| Example | Shows |
| --- | --- |
| [`quick_start.dart`](example/lib/examples/quick_start.dart) | `PhysicsView`, shapes, tap to spawn, drag to throw |
| [`collision_events.dart`](example/lib/examples/collision_events.dart) | Sensors, labels, `onCollisionStart`, spawning and removing bodies |
| [`custom_painter.dart`](example/lib/examples/custom_painter.dart) | `Runner` with your own `CustomPainter` |
| [`physics_widgets.dart`](example/lib/examples/physics_widgets.dart) | Flutter widgets that fall and collide (`BodyWidget`) |
| [`mini_game.dart`](example/lib/examples/mini_game.dart) | A whole game in one file: a paddle that follows the pointer, sensors, collision events, score, lives and restart |

```sh
cd example
flutter run                                   # the demo gallery
flutter run -t lib/examples/quick_start.dart  # a single example
```

## Contributing

Bug reports, ideas, demos, docs and pull requests are all welcome.

- **Found a bug?** [Open an issue](https://github.com/rajajain08/matter-dart/issues/new) with what you expected, what
  happened, and a minimal snippet.
- **Sending code?** Branch off `main`, add tests, and run `dart format .`, `flutter analyze` and `flutter test`
  before opening a pull request. See [CONTRIBUTING.md](CONTRIBUTING.md).
- **Adding a demo?** Drop a file in `example/lib/demos/` and add it to the list of its category (for example
  `constraints_demos.dart`).

## Support

If `matter_dart` is useful to you, star the repository or
[buy the author a coffee](https://buymeacoffee.com/rajajain08).

<a href="https://github.com/rajajain08/matter-dart/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=rajajain08/matter-dart" alt="Contributors" />
</a>

## License

MIT. See [LICENSE](LICENSE). Matter.js is © Liam Brummitt and contributors, also MIT.
