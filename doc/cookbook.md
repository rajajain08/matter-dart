# matter_dart cookbook

Short, copy-ready recipes. Every snippet assumes `import 'package:matter_dart/matter_dart.dart';` and an
`engine` created with `Engine.create()`. See the [README](../README.md) for the basics.

- [World setup](#world-setup): [walls](#an-enclosure-of-walls) · [resizing](#a-world-the-size-of-the-widget) ·
  [no gravity](#top-down-world-without-gravity) ·
  [pause and slow motion](#pause-slow-motion-reset) · [off-screen clean-up](#remove-bodies-that-leave-the-screen) ·
  [wrap-around](#wrap-around-edges)
- [Moving things](#moving-things): [player](#a-player-that-runs-and-jumps) ·
  [one-way platforms](#one-way-platforms-and-dropping-through) · [top-down steering](#top-down-steering) ·
  [launching and bullets](#launch-a-projectile) · [explosion](#explosion) · [attraction](#attract-bodies-to-a-point) ·
  [wind](#wind-and-other-steady-pushes) · [water](#float-in-water) ·
  [moving platforms](#moving-platforms-lifts-and-paddles) · [conveyor belt](#conveyor-belt)
- [Joints](#joints): [pendulum, rod and rope](#pendulum-rod-and-rope) · [hinge with stops](#hinge) ·
  [motor](#motor) · [spring](#spring) ·
  [chain and bridge](#chain-and-bridge) · [slingshot](#slingshot) · [car](#car) · [soft body and cloth](#soft-body-and-cloth)
- [Collisions](#collisions): [who hit whom](#who-hit-whom) · [pick-ups](#pick-ups-and-trigger-zones) ·
  [is it on the ground?](#is-the-body-on-the-ground) · [impact strength](#how-hard-was-the-impact) ·
  [has it settled?](#wait-until-everything-has-settled) · [filtering](#choose-what-collides) ·
  [one-shot contact](#break-or-remove-on-impact)
- [Queries](#queries): [tap a body](#find-the-body-under-a-tap) · [line of sight](#line-of-sight-and-lasers) ·
  [free space](#is-this-spot-free)
- [Input](#input): [drag and throw](#drag-and-throw) · [custom gestures](#drag-with-your-own-gestures)
- [Rendering](#rendering): [colours](#colours-and-visibility) · [sprites](#draw-sprites) ·
  [camera](#camera-that-follows-a-body) · [world-space layers](#backgrounds-and-effects-in-world-units) ·
  [widgets on bodies](#flutter-widgets-on-bodies) · [debug view](#debug-view)
- [Shapes](#shapes): [rounded corners](#rounded-corners) · [concave outlines](#concave-outlines) ·
  [paths, borders and SVG](#from-a-flutter-path-a-shapeborder-or-svg) · [compound bodies](#compound-bodies)
- [Performance and stability](#performance-and-stability)
- [Games](#games): [a whole game](#a-whole-game)
- [Testing](#testing)

## World setup

### An enclosure of walls

`Composites.walls` makes static walls just outside the rectangle from (0, 0) to the size you give, 50 units thick so
that fast bodies cannot tunnel through, and overlapping at the corners.

```dart
final walls = Composites.walls(400, 600);
engine.world.add(walls);

// A bucket: open at the top, with bouncy sides.
final bucket = Composites.walls(400, 600, top: false, options: BodyOptions(restitution: 0.8));
```

The bodies are labelled `'Wall Top'`, `'Wall Bottom'`, `'Wall Left'` and `'Wall Right'`, for telling them apart in a
collision callback.

### A world the size of the widget

When the view can change size (a window that is resized, a phone that is turned), keep the world as large as the
widget and move the walls with it. `Composites.resizeWalls` moves the same four bodies, wakes whatever was resting on
them and, when the box has become smaller, brings the bodies in it along.

```dart
final walls = Composites.walls(400, 600);
engine.world.add(walls);

Widget build(BuildContext context) {
  return LayoutBuilder(
    builder: (context, constraints) {
      Composites.resizeWalls(walls, constraints.maxWidth, constraints.maxHeight);
      return PhysicsView(engine: engine, worldWidth: constraints.maxWidth, worldHeight: constraints.maxHeight);
    },
  );
}
```

### Top-down world without gravity

```dart
final engine = Engine(gravity: EngineGravityOptions(x: 0, y: 0));
// Air friction now acts as ground friction: higher values slow bodies sooner.
final puck = Bodies.circle(200, 300, 20, BodyOptions(frictionAir: 0.05, restitution: 0.9));
engine.world.add(puck);

// frictionAir takes a share of the speed each step, so a body gets ever slower but never quite stops.
// For a ball that rolls to a halt, also take a fixed amount off each step:
engine.onBeforeUpdate(() => Forces.brake(puck, 0.02));
```

### Pause, slow motion, reset

```dart
engine.timing.timeScale = 0; // freeze (momentum is kept)
engine.timing.timeScale = 0.25; // slow motion
engine.timing.timeScale = 1; // normal

engine.world.clear(true); // remove everything except static bodies
engine.world.clear(); // remove everything
```

With `PhysicsView`, `running: false` pauses stepping entirely.

### Remove bodies that leave the screen

```dart
engine.onAfterUpdate(() {
  for (final body in engine.world.allBodies()) {
    if (body.position.y > 2000) engine.world.remove(body);
  }
});
```

### Wrap-around edges

```dart
final screen = Bounds.fromLTRB(0, 0, 400, 600);
engine.onAfterUpdate(() {
  for (final body in engine.world.allBodies()) {
    Forces.wrap(body, screen); // gone off one side: comes back in on the other
  }
});
```

The body is moved with `setPosition`, which teleports without changing velocity, so it keeps flying.

## Moving things

### A player that runs and jumps

Lock rotation with `inertia: double.infinity`, steer by setting the horizontal velocity, and allow a jump only while
something is underneath.

```dart
final player = Bodies.rectangle(
  100, 300, 30, 50,
  BodyOptions(inertia: double.infinity, friction: 0.05, frictionAir: 0.02, label: 'player'),
);
engine.world.add(player);

bool onGround = false;
engine.onBeforeUpdate(() => onGround = false);
engine.onCollisionActive((pairs) {
  for (final pair in pairs) {
    if (!pair.involves(player) || pair.isSensor) continue;
    // normalFor gives the direction the other body pushes the player in. Upwards: standing on something.
    if (pair.normalFor(player).y < -0.5) onGround = true;
  }
});

// Call once per physics step, e.g. from PhysicsView.onBeforeUpdate.
void control({required bool left, required bool right, required bool jump}) {
  final double vx = right ? 4 : (left ? -4 : player.velocity.x * 0.8);
  player.setVelocity(Vector(vx, player.velocity.y));
  // An impulse is a mass times a change of speed: this adds 9 units per step upwards, whatever the player weighs.
  if (jump && onGround) player.applyImpulse(Vector(0, -9) * player.mass);
}
```

`onGround` describes the previous step, which is what you want when reading input before the next one.
(`collisionActive` reports a contact from its second step on; the first is reported by `collisionStart` alone, so a
player who has only just landed can jump one step later.)

### One-way platforms and dropping through

A platform made with `isOneWay: true` is solid only from above: the player jumps up through it and lands on it. It
may be static, kinematic (a moving ledge) or moved by hand. "Above" is the platform's own up, which turns with it,
and the decision is made when a contact starts: a body whose lowest point is then at the top of the platform (or no
more than two units below it) is held, anything else passes until the two have parted.

```dart
final ledge = Bodies.rectangle(
  200, 300, 160, 12,
  BodyOptions(isStatic: true, isOneWay: true, label: 'ledge'),
);
engine.world.add(ledge);
```

To let the player drop down through the ledge it is standing on, switch that contact off before the solver sees
it. `disableUntilSeparated` keeps it off until the two have parted, so the player falls right through and lands on
the next ledge as usual:

```dart
bool dropping = false; // true while "down" is held

engine.onBeforeSolve((pairs) {
  if (!dropping) return;
  for (final pair in pairs) {
    if (pair.involves(player) && pair.other(player)!.label == 'ledge') pair.disableUntilSeparated();
  }
});
```

`pair.isEnabled = false` switches a contact off for one step only, for rules that are decided anew in every step
(a ghost that walks through walls while a power-up lasts). A contact that is switched off is still reported in the
collision events, as a sensor's is.

### Top-down steering

```dart
// Accelerate towards a target point; frictionAir limits the top speed.
void steer(Body body, Vector target, {double strength = 0.0006}) {
  final direction = (target - body.position).normalise();
  body.applyForce(body.position, direction * (strength * body.mass));
}
```

Call it every step from `onBeforeUpdate`.

### Launch a projectile

```dart
final shot = Bodies.circle(from.x, from.y, 8, BodyOptions(frictionAir: 0, restitution: 0.4));
final aim = (to - from).normalise();
shot.setVelocity(aim * 18); // 18 units per step
engine.world.add(shot);
```

A small fast shot can cross a thin wall between two collision checks. Make it a bullet and its path is swept in
every step: it is stopped at the first static or kinematic body in its way, however thin, and bounces from there.

```dart
final bullet = Bodies.circle(from.x, from.y, 4, BodyOptions(isBullet: true, frictionAir: 0, restitution: 0.4));
bullet.setVelocity((to - from).normalise() * 24);
engine.world.add(bullet);
```

Speeds above `Body.maxVelocity` (25 per step) are clamped; raise it for faster shots (`Body.maxVelocity = 60`).
A bullet is swept against the scenery, not against other moving bodies: a target that must not be missed should
be larger than the distance the shot covers in a step, or the engine should run with `subSteps`.

### Explosion

Throw every nearby body away from a point, hardest at the centre:

```dart
final thrown = Forces.explosion(engine.world.allBodies(), bomb.position, radius: 200, speed: 14);
engine.world.remove(bomb);
```

`speed` is what a body at the centre gains, in units per step; it falls to nothing at `radius`. Sleeping bodies are
woken, static ones ignored, and the bodies that were reached come back as a list (for sparks or damage).

### Attract bodies to a point

```dart
engine.gravity.scale = 0; // turn normal gravity off
engine.onBeforeUpdate(() {
  for (final body in engine.world.allBodies()) {
    Forces.attract(body, Vector(200, 300), strength: 0.0005); // 0.001 is as strong as default gravity
  }
});
```

Give it a `radius` for a magnet that only reaches so far and pulls harder up close, a negative `strength` to repel.
For planets and moons use `Forces.gravitate(sun, planet)`, which is Newton's inverse-square law between two bodies.

### Wind and other steady pushes

```dart
engine.onBeforeUpdate(() {
  for (final body in engine.world.allBodies()) {
    if (body.position.y < 200) Forces.accelerate(body, Vector(0.0006, 0)); // a breeze in the upper part
  }
});
```

`Forces.accelerate` is in the units of `engine.gravity` and ignores mass: every body speeds up alike.

### Float in water

```dart
const double waterline = 420;
engine.onBeforeUpdate(() {
  for (final body in engine.world.allBodies()) {
    Forces.buoyancy(body, surfaceY: waterline);
  }
});

final cork = Bodies.circle(120, 300, 18, BodyOptions(density: 0.0005)); // rides high
final crate = Bodies.rectangle(200, 300, 50, 50); // default density 0.001: half under water
final anvil = Bodies.rectangle(280, 300, 40, 30, BodyOptions(density: 0.004)); // sinks
```

The water has density 0.002 unless you pass `fluidDensity`; anything lighter floats, with that share of it under
water. The push acts at the centre of the submerged part, so hulls right themselves and planks lie flat.

### Moving platforms, lifts and paddles

Make the body **kinematic**: a static body that the engine moves at the velocity you give it. It cannot be pushed,
and it carries what stands on it and knocks away what it hits.

```dart
final platform = Bodies.rectangle(200, 300, 160, 20, BodyOptions(isKinematic: true, friction: 1));
platform.setVelocity(Vector(1.5, 0)); // 1.5 units per step, until told otherwise
engine.world.add(platform);

// Turn round at the ends of its track.
engine.onBeforeUpdate(() {
  if (platform.position.x > 320) platform.setVelocity(Vector(-1.5, 0));
  if (platform.position.x < 80) platform.setVelocity(Vector(1.5, 0));
});

// A spinner needs no code at all once it is turning.
final spinner = Bodies.rectangle(200, 150, 140, 16, BodyOptions(isKinematic: true));
spinner.setAngularVelocity(0.05);
```

Boxes ride a platform but are not glued to it: on one that keeps going the same way a box falls behind by about one
part in a hundred of the distance (16 units in 15 seconds at this speed), and an instant change of direction rocks it
for a moment. Give the platform `friction: 1`, ease its speed at the ends if the cargo is tall, and for a character
that must stay put, add the platform's velocity to the one you set on the character each step.

For a body that must be at an exact place each step (a paddle under the pointer), move a plain static body by hand
instead, passing `true` so that the move counts as its velocity:

```dart
engine.onBeforeUpdate(() {
  paddle.setPosition(Vector(pointer.x, paddle.position.y), true);
});
```

Three things to know about moving by hand:

- **Move it every update.** The velocity a hand move gives lasts for that one update and is then cleared, so a
  paddle that has stopped no longer strikes what touches it. (Without `true`, `setPosition` is a teleport that
  imparts no motion at all.) `setAngle(angle, true)` does the same for rotation: a flipper.
- **Limit how far it moves per update** to less than the thickness of what it might hit. A paddle that jumps across
  the screen in one step lands on the far side of the ball without ever touching it.
- **Nothing stops it.** A dynamic body caught between it and a wall has nowhere to go. Stop the paddle where it
  would pin a body against something solid.

Hit by something that cannot be pushed back, a perfectly bouncy ball leaves with its own speed plus twice the
paddle's, as a ball does off a moving bat.

### Conveyor belt

Give a static body a velocity without moving it: anything touching it is dragged along. The velocity is in units
per 1/60 s like every other, and stays the same belt speed at any `timeScale` or number of sub-steps.

```dart
final belt = Bodies.rectangle(200, 400, 300, 20, BodyOptions(isStatic: true, friction: 1));
belt.setVelocity(Vector(2, 0));
engine.world.add(belt);
```

## Joints

### Pendulum, rod and rope

```dart
final bob = Bodies.circle(300, 300, 20, BodyOptions(frictionAir: 0.001));
// With no bodyA, pointA is a fixed position in the world.
final rod = Constraint(pointA: Vector(200, 100), bodyB: bob);
engine.world.add([bob, rod]);
```

The length is the distance between the two anchors when the constraint is created, so placing the bob off to one
side starts it swinging. A plain constraint is a rod: it pushes as well as pulls. A rope only pulls, and goes slack
when its ends come together:

```dart
final ball = Bodies.circle(300, 250, 20);
final rope = Constraint.rope(pointA: Vector(300, 100), bodyB: ball); // as long as the gap is now
final tether = Constraint.rope(bodyA: boxA, bodyB: boxB, maxLength: 200); // or a length of your own
engine.world.add([ball, rope, tether]);

rope.maxLength = 90; // reel it in
if (!rope.isSlack) {
  // it is holding its load
}
```

A taut rope is rigid: it does not stretch like a spring (for an elastic cord that pulls only when stretched, give it
a `stiffness` below 1). `minLength` is the opposite bound: alone it keeps two things apart without tying them
together, and with `maxLength` it makes a telescopic strut. The built-in painter draws a slack rope as a hanging
curve. `isSlack` says whether the rope had any work to do in the last `engine.update()`, so read it after a step, not
straight after moving a body by hand. A rope holding a load whose other end rests on something can sit a fraction of
a unit short of its full length and still be taut.

### Hinge

`Constraint.hinge` pins a body to a point in the world, or two bodies to each other, at an `anchor` given in world
coordinates. `minAngle` and `maxAngle` are stops:

```dart
// A door hinged to the world at its left edge. It opens a quarter turn clockwise and no further.
final door = Bodies.rectangle(250, 300, 100, 12);
final hinge = Constraint.hinge(bodyB: door, anchor: Vector(200, 300), minAngle: 0, maxAngle: math.pi / 2);

// A seesaw that tips 0.3 radians each way, with nothing in the world for it to rest on.
final plank = Bodies.rectangle(200, 400, 240, 12);
final pivot = Constraint.hinge(bodyB: plank, anchor: plank.position, minAngle: -0.3, maxAngle: 0.3);

// Two bodies hinged to each other: a forearm on an upper arm, which bends one way only.
final elbow = Constraint.hinge(bodyA: boxA, bodyB: boxB, anchor: Vector(300, 200), minAngle: 0, maxAngle: 2.6);

engine.world.add([door, hinge, plank, pivot, elbow]);
```

The angles are measured from the pose the bodies are created in, clockwise positive; `hinge.jointAngle` reads how far
the joint has turned. A body that reaches a stop comes to rest against it and does not bounce (a hinge between two
free bodies may overshoot its stop by a few hundredths of a radian for a moment). Two bodies joined by a
hinge still collide with each other: where they overlap at the joint, give them the same non-colliding group
(`CollisionFilter(group: Body.nextGroup(true))`).

### Motor

A hinge with a `motorSpeed` turns by itself: a windmill, a crank, a conveyor roller, a driven wheel.

```dart
// The rotor turns at 0.05 radians per step: about one turn in two seconds.
final rotor = Bodies.rectangle(300, 200, 200, 14);
final motor = Constraint.hinge(bodyB: rotor, anchor: rotor.position, motorSpeed: 0.05);
engine.world.add([rotor, motor]);

// Limit its strength: from rest to speed in about half a second, and it slows or stalls under a heavy load.
motor.maxMotorTorque = rotor.inertia * 0.05 / 30 / 278;

motor.motorSpeed = 0; // hold still: a brake, as strong as maxMotorTorque
motor.motorSpeed = null; // switched off: the rotor turns freely
```

Without a `maxMotorTorque` the motor is as strong as it needs to be and reaches its speed in one step. A torque `T`
changes the spin of a body by `T / body.inertia * 278` radians per step in every step (278 is the square of the
16.67 ms step), which is why the limit is easiest to give as a multiple of `inertia`. Air friction works against a
weak motor: a rotor that never quite reaches its speed wants a lower `frictionAir`. A motor does not drive a joint
through its stops. A weak motor stalls against something that cannot move; a heavy body that can move creeps away
under it instead.

### Spring

```dart
final spring = Constraint(
  bodyA: boxA,
  bodyB: boxB,
  stiffness: 0.02, // softer = lower
  damping: 0.05, // how quickly the bounce dies away
  length: 80, // rest length
);
engine.world.add(spring);
```

### Chain and bridge

```dart
final group = Body.nextGroup(true); // links ignore each other
final links = Composites.stack(100, 100, 10, 1, 4, 0, (x, y, column, row, lastBody, i) {
  return Bodies.rectangle(x, y, 40, 14, BodyOptions(collisionFilter: CollisionFilter(group: group)));
});
// Join each link's right end to the next one's left end.
Composites.chain(links, 0.5, 0, -0.5, 0, stiffness: 0.9, length: 2);

// Hang the first link from a fixed point: this is a chain.
final first = links.bodies.first;
links.addConstraint(
  Constraint(pointA: Vector(first.position.x - 25, first.position.y), bodyB: first, pointB: Vector(-20, 0), stiffness: 0.9),
);

// Fix the last link too and it becomes a bridge.
final last = links.bodies.last;
links.addConstraint(
  Constraint(pointA: Vector(last.position.x + 25, last.position.y), bodyB: last, pointB: Vector(20, 0), stiffness: 0.9),
);

engine.world.add(links);
```

Long chains need `Engine.create(EngineOptions(constraintIterations: 4))` or more to stay taut.

### Slingshot

Hold a projectile on an elastic constraint, let the user drag it back (dragging is built into `PhysicsView`), cut
the elastic as the projectile flies back past the anchor, and load the next one when the first is out of its way
(a rock created on top of the one leaving would shove it).

```dart
final anchor = Vector(150, 400);
Body rock = Bodies.circle(anchor.x, anchor.y, 14, BodyOptions(density: 0.004));
final elastic = Constraint(pointA: anchor, bodyB: rock, stiffness: 0.05, length: 0);
engine.world.add([rock, elastic]);

Body? inFlight; // the rock just fired, until the next one is loaded

engine.onAfterUpdate(() {
  final Body? fired = inFlight;
  if (fired == null) {
    // Let go as the rock flies back past the anchor.
    if (rock.speed > 6 && rock.position.x > anchor.x) {
      engine.world.remove(elastic);
      inFlight = rock;
    }
  } else if (Vector.distance(fired.position, anchor) > 40) {
    // It is clear of the sling: load the next rock.
    rock = Bodies.circle(anchor.x, anchor.y, 14, BodyOptions(density: 0.004));
    elastic.bodyB = rock;
    engine.world.add([rock, elastic]);
    inFlight = null;
  }
});
```

### Car

```dart
final car = Composites.car(150, 300, 120, 24, 22); // x, y, body width, body height, wheel radius
engine.world.add(car);

// Drive with a motor in each axle. An axle runs from the wheel to the body, so the body turns against the wheel:
// a negative speed turns the wheels clockwise, which drives to the right.
for (final axle in car.constraints) {
  axle.motorSpeed = -0.3;
  // The wheels spin up over a third of a second, and spin on the spot against something too heavy to push.
  axle.maxMotorTorque = car.bodies[1].inertia * 0.3 / 20 / 278;
}
```

Set `motorSpeed` to 0 to brake and to null to coast. Setting the spin of the wheels in every step does the same job
without a torque limit: `wheel.setAngularVelocity(0.3)` from `engine.onBeforeUpdate`.

### Soft body and cloth

```dart
// A jelly block: 5 x 5 particles joined by springs.
final jelly = Composites.softBody(120, 100, 5, 5, 0, 0, true, 14, stiffness: 0.4);

// Cloth: a grid of small circles joined into a mesh, with the top row pinned.
final group = Body.nextGroup(true);
final cloth = Composites.stack(100, 80, 12, 8, 6, 6, (x, y, column, row, lastBody, i) {
  return Bodies.circle(
    x, y, 5,
    BodyOptions(isStatic: row == 0, frictionAir: 0.02, collisionFilter: CollisionFilter(group: group)),
  );
});
Composites.mesh(cloth, 12, 8, false, stiffness: 0.3);

engine.world.add([jelly, cloth]);
```

## Collisions

### Who hit whom

```dart
engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    final a = pair.parentA, b = pair.parentB; // the bodies (parents, for compound bodies)
    print('${a.label} touched ${b.label}');
  }
});
```

Give bodies a `label` or `userData` when you create them so you can recognise them here. `pair.involves(body)` and
`pair.other(body)` save you from checking both orders, and `pair.normalFor(body)` is the direction in which the
other body pushes `body`.

### Pick-ups and trigger zones

A sensor fires collision events but does not block anything.

```dart
final coin = Bodies.circle(240, 300, 10, BodyOptions(isStatic: true, isSensor: true, label: 'coin'));
engine.world.add(coin);

engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    if (!pair.involves(player)) continue;
    final other = pair.other(player)!;
    if (other.label == 'coin') {
      engine.world.remove(other, true); // true: also when the coin lives in a child composite
      score++;
    }
  }
});
```

For a zone, listen to `onCollisionStart` (entered) and `onCollisionEnd` (left) of a large sensor rectangle. A body
that falls asleep inside the zone stays in it: sleeping does not end a contact.

### Is the body on the ground?

Ask the engine what a body is touching right now:

```dart
final bool standing = engine.bodiesTouching(player).any((other) => !other.isSensor);
final bool onLift = engine.areTouching(player, lift);
```

To tell the ground from a wall, look at the direction of each contact, as in
[A player that runs and jumps](#a-player-that-runs-and-jumps).

### How hard was the impact?

```dart
engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    // The speed at which the two were closing when they met, in units per step.
    if (pair.impactSpeed > 8) {
      print('crash between ${pair.parentA.label} and ${pair.parentB.label} at ${pair.contactPoint}');
    }
  }
});
```

`impactSpeed` is the same whatever the engine's sub-step count, and so are `body.velocity` and `body.speed` read
inside a collision callback.

### Wait until everything has settled

For turn-based games: the next shot when the last one has come to rest.

```dart
engine.onAfterUpdate(() {
  if (engine.isAtRest) print('ready for the next turn');
});
```

`engine.onSleepStart((body) { ... })` and `onSleepEnd` report single bodies dozing off and waking, when sleeping is
enabled.

### Choose what collides

```dart
// Categories are bit flags; mask lists the categories a body collides with.
const int wallBit = 0x0001, playerBit = 0x0002, enemyBit = 0x0004, bulletBit = 0x0008;

final hero = Bodies.circle(
  100, 100, 12,
  BodyOptions(collisionFilter: CollisionFilter(category: playerBit, mask: wallBit | enemyBit)),
);
final bullet = Bodies.circle(
  120, 100, 3,
  BodyOptions(collisionFilter: CollisionFilter(category: bulletBit, mask: wallBit | enemyBit)), // never hits the player
);

// Groups override categories: the same negative group never collides, the same positive group always does.
final ragdollGroup = Body.nextGroup(true);
```

Both bodies must allow the collision: A's mask must include B's category **and** B's mask must include A's.

### Break or remove on impact

```dart
engine.onCollisionStart((pairs) {
  for (final pair in pairs) {
    for (final body in [pair.parentA, pair.parentB]) {
      if (body.label == 'glass' && pair.other(body)!.speed > 6) engine.world.remove(body);
    }
  }
});
```

Removing bodies inside a collision callback is safe.

## Queries

### Find the body under a tap

`PhysicsView(onTapBody: (body, position) { ... })` does this for you. By hand:

```dart
final hits = Query.point(engine.world.allBodies(), worldPoint);
final Body? top = hits.isEmpty ? null : hits.last; // later bodies are drawn on top
```

Convert a widget position to world coordinates with the same transform the painter uses:

```dart
final transform = WorldTransform.fit(size: size, worldWidth: 400, worldHeight: 600, fit: BoxFit.contain);
final worldPoint = transform.toWorld(localPosition);
```

### Line of sight and lasers

```dart
final hit = Query.raycast(engine.world.allBodies(), from, to);
if (hit == null) {
  // nothing between `from` and `to`
} else {
  print('blocked by ${hit.body.label} at ${hit.point}');
  // Mirror reflection: d - 2 (d·n) n
  final d = (to - from).normalise();
  final double dot = d.x * hit.normal.x + d.y * hit.normal.y;
  final reflected = Vector(d.x - 2 * dot * hit.normal.x, d.y - 2 * dot * hit.normal.y);
}
```

Leave bodies out with `where`, for example the shooter and anything that is only a sensor:

```dart
final hit = Query.raycast(
  engine.world.allBodies(),
  from,
  to,
  where: (body) => !identical(body, player) && !body.isSensor,
);
```

`Query.raycastAll` returns every body the ray crosses, nearest first (a laser that goes through glass, a shot that
pierces). `Query.circleCast` sweeps a circle instead of a point: `fraction` then tells where the circle's centre is
when it first touches, which is what an aim line for a ball needs:

```dart
final touch = Query.circleCast(engine.world.allBodies(), ball.position, target, ball.circleRadius!);
if (touch != null) {
  final centreAtImpact = ball.position + (target - ball.position) * touch.fraction;
}
```

### Is this spot free?

```dart
bool isFree(Engine engine, Vector position, double radius) {
  return Query.circle(engine.world.allBodies(), position, radius).isEmpty;
}
```

`Query.circle` lists the bodies overlapping a disc, with the same optional `where` filter: also the way to find who
is in range of a blast or a pick-up. For any other shape, test a body that is not in the world:
`Query.collides(Bodies.rectangle(x, y, 40, 40), engine.world.allBodies()).isEmpty`.

## Input

### Drag and throw

`PhysicsView` lets users grab any non-static body and throw it; nothing to write. Tune or disable it with
`enableDrag` and `dragStiffness`, and listen with `onDragStart` / `onDragEnd`.

### Drag with your own gestures

```dart
final mouseConstraint = MouseConstraint(engine.world, stiffness: 0.2);

Widget build(BuildContext context) {
  return GestureDetector(
    onPanDown: (d) => mouseConstraint.startDrag(transform.toWorld(d.localPosition)),
    onPanUpdate: (d) => mouseConstraint.updateDrag(transform.toWorld(d.localPosition)),
    onPanEnd: (_) => mouseConstraint.endDrag(),
    onPanCancel: mouseConstraint.endDrag,
    child: WorldPaint(
      bodies: engine.world.allBodies(),
      constraints: engine.world.allConstraints(),
      worldWidth: 400,
      worldHeight: 600,
    ),
  );
}
```

Restrict what can be grabbed with `MouseConstraint(world, collisionFilter: CollisionFilter(mask: playerBit))`.
If the body being dragged is removed with `world.remove(body)`, the drag ends by itself. A dragged body stops at
static bodies: holding the pointer behind a wall does not pull the body through it.

With a `PhysicsView` there is less to write. `canDrag` chooses which bodies the built-in drag may pick up, and
`onPointerEvent` hands you every pointer event with its position already in world units, without getting in the way
of dragging, taps or scrolling:

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  canDrag: (body) => body.label == 'card',
  onPointerEvent: (event, position) {
    if (event is PointerDownEvent || event is PointerMoveEvent) pointer = position;
  },
)
```

A mouse that moves without a button pressed sends `PointerHoverEvent`, which needs
`import 'package:flutter/gestures.dart';`.

## Rendering

### Colours and visibility

```dart
final box = Bodies.rectangle(
  100, 100, 60, 60,
  BodyOptions(
    render: BodyRenderOptions(
      fillStyle: const Color(0xFF60A5FA),
      strokeStyle: const Color(0xFF1E3A8A),
      lineWidth: 2,
      opacity: 0.9,
    ),
  ),
);

box.render.fillStyle = const Color(0xFFEF4444); // change it later
box.render.visible = false; // hide it (it still collides)
```

Constraints have `render` too: `Constraint(..., render: ConstraintRenderOptions(visible: false))`.

### Draw sprites

Draw each body yourself, using its position and angle:

```dart
class SpritePainter extends CustomPainter {
  SpritePainter(this.engine, Listenable repaint) : super(repaint: repaint);
  final Engine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final t = WorldTransform.fit(size: size, worldWidth: 400, worldHeight: 600, fit: BoxFit.contain);
    canvas.translate(t.offsetX, t.offsetY);
    canvas.scale(t.scaleX, t.scaleY);

    for (final body in engine.world.allBodies()) {
      canvas.save();
      canvas.translate(body.position.x, body.position.y);
      canvas.rotate(body.angle);
      // Draw anything centred on the origin: an image, a rounded rect, text...
      final half = Offset(body.bounds.width / 2, body.bounds.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromPoints(-half, half), const Radius.circular(6)),
        Paint()..color = body.render.fillStyle ?? const Color(0xFFFFFFFF),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(SpritePainter oldDelegate) => true;
}

// Use it in place of the built-in painter:
Widget build(BuildContext context) {
  return PhysicsView(
    engine: engine,
    worldWidth: 400,
    worldHeight: 600,
    painterBuilder: (engine, repaint) => SpritePainter(engine, repaint),
  );
}
```

`body.bounds` grows as a body rotates; for exact sizes keep your own width and height in `body.userData`.

### Camera that follows a body

A `PhysicsCamera` chooses which part of a larger world the view shows. The view moves it after every engine step, so
nothing has to be rebuilt; taps, drags and widgets on bodies follow it.

```dart
final camera = PhysicsCamera(); // keep it in your State, and dispose() it there

// Aim 12 steps ahead of the car, ease after it, and never show beyond the level.
camera.follow(car, lookAhead: 12, smoothing: 0.9, bounds: Bounds.fromLTRB(0, 0, 3200, 600));

PhysicsView(
  engine: engine,
  worldWidth: 400, // what is on show at a zoom of 1, in world units
  worldHeight: 600,
  camera: camera,
);
```

| To | Use |
| --- | --- |
| Cut to a place | `camera.lookAt(Vector(1200, 300))` |
| Zoom in or out | `camera.zoom = 2` (half as much of the world, twice the size), `0.5` for twice as much |
| Let the body move a little before the camera does | `follow(body, deadZone: const Size(80, 120))` |
| Shake the picture on a hard knock | `camera.shake(6)`, for example where `pair.impactSpeed > 8` |
| Know what is on show (to spawn just off screen, to cull) | `camera.visibleWorld` |
| Put a Flutter widget over a world point, or the reverse | `camera.worldToScreen(body.position)`, `camera.screenToWorld(offset)` |

`smoothing` is the share of the remaining distance the camera puts off at each step: 0 is there at once, 0.9 is a soft
follow. The shake moves the picture, not `camera.position`.

### Backgrounds and effects in world units

`paintBackground` and `paintForeground` draw under and over the bodies on a canvas that is already moved and scaled
like the bodies are, whatever the size of the widget and wherever the camera is. `visibleWorld` is the rectangle on
show, for a backdrop that fills the view or for drawing only what can be seen.

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  camera: camera,
  paintBackground: (canvas, visibleWorld) {
    // A grid that scrolls with the world.
    final line = Paint()..color = const Color(0x22FFFFFF);
    for (double x = (visibleWorld.left / 50).floor() * 50; x < visibleWorld.right; x += 50) {
      canvas.drawLine(Offset(x, visibleWorld.top), Offset(x, visibleWorld.bottom), line);
    }
  },
  paintForeground: (canvas, visibleWorld) {
    // An aim line from the player to the pointer, drawn over the bodies.
    canvas.drawLine(
      Offset(player.position.x, player.position.y),
      Offset(pointer.x, pointer.y),
      Paint()..color = const Color(0xFFFFD166),
    );
  },
);
```

For scenery that scrolls more slowly than the world (parallax), draw it at `visibleWorld.left * (1 - pace)` further
on, with a `pace` between 0 (fixed to the screen) and 1 (part of the world). The order of the layers is: the
`background` colour, `paintBackground`, the bodies, `paintForeground`, the `children`, the `foregroundPainter`.

### Flutter widgets on bodies

`BodyWidget.auto` gives a widget a body of its own, as large as the widget turns out to be: no sizes to keep in step.

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  renderBodies: false,
  children: [
    BodyWidget.auto(
      key: const ValueKey('card'),
      position: Vector(200, 80), // where its centre starts
      options: BodyOptions(restitution: 0.3),
      onBodyCreated: (body) => cardBody = body, // keep it, to push it or to recognise it in collisions
      child: const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Drag me'))),
    ),
    BodyWidget.auto(
      key: const ValueKey('chip'),
      position: Vector(120, 20),
      shape: BodyWidgetShape.stadium, // or BodyWidgetShape.circle for avatars and badges
      child: const Chip(label: Text('physics')),
    ),
  ],
);
```

The body is made when the widget has been laid out (one frame after it is first built), is resized if the widget
changes size, and leaves the world when the widget leaves the tree. Give each such widget a key if the list of
children can change.

To put a widget on a body you made yourself, use `BodyWidget(body: ..., child: ...)` and give the child the size of
the body:

```dart
BodyWidget(
  body: cardBody, // Bodies.rectangle(x, y, 160, 90)
  child: const SizedBox(width: 160, height: 90, child: Card(child: Center(child: Text('Drag me')))),
);
```

Either way the widget is centred on its body, rotates with it, scales with the world and keeps receiving taps.

### Debug view

```dart
PhysicsView(
  engine: engine,
  worldWidth: 400,
  worldHeight: 600,
  wireframes: true,
  showBounds: true,
  showVelocity: true,
  showAngleIndicator: true,
  showCollisions: true,
  showSleeping: true,
);
```

## Shapes

### Rounded corners

```dart
final pill = Bodies.rectangle(100, 100, 120, 40, BodyOptions(chamfer: ChamferOptions(radius: [20])));
final softBox = Bodies.rectangle(100, 200, 60, 60, BodyOptions(chamfer: ChamferOptions(radius: [10, 10, 0, 0])));
```

### Concave outlines

```dart
// A "U" shaped cup. Points are relative to each other; the body's centre of mass ends up at (200, 300).
final cup = Bodies.fromVertices(200, 300, [
  Vector(0, 0), Vector(20, 0), Vector(20, 80), Vector(100, 80),
  Vector(100, 0), Vector(120, 0), Vector(120, 100), Vector(0, 100),
], BodyOptions(isStatic: true));
```

Concave outlines are split into convex parts automatically. The outline must not cross itself: an outline that
cannot be cut into pieces covering its area throws an `ArgumentError` instead of giving you part of the shape.

When the points are already where the body should be (terrain, a level drawn in world coordinates), use
`Bodies.fromWorldVertices`, which does not move the outline: the body's corners are your points. (As in
`fromVertices`, a point that is almost in line with its neighbours is dropped; the edge still runs through it.)

```dart
// Ground that follows a height function, from x = 0 to 800, closed along the bottom.
final outline = <Vector>[
  for (double x = 0; x <= 800; x += 40) Vector(x, 400 - 30 * math.sin(x / 90)),
  Vector(800, 520),
  Vector(0, 520),
];
final ground = Bodies.fromWorldVertices(outline, BodyOptions(isStatic: true));
```

### From a Flutter Path, a ShapeBorder or SVG

Anything you can draw can be a body. Curves are followed with short straight edges (within `tolerance` world units)
and concave shapes are split into convex parts for you.

```dart
// A Path, exactly where it is drawn: paint the same path and it lines up with the body.
final track = Path()
  ..moveTo(0, 300)
  ..quadraticBezierTo(200, 420, 400, 300)
  ..lineTo(400, 460)
  ..lineTo(0, 460)
  ..close();
final bowl = Bodies.fromPath(track, options: BodyOptions(isStatic: true));

// Any ShapeBorder, filling a rectangle: the shape of a widget decorated with it.
final star = Bodies.fromShapeBorder(const StarBorder(points: 5), const Rect.fromLTWH(100, 40, 80, 80));
final pill = Bodies.fromShapeBorder(const StadiumBorder(), const Rect.fromLTWH(40, 200, 120, 40));

// SVG path data (the `d` attribute), with its centre of mass at (200, 120). Icons are small: scale them up.
final heart = Bodies.fromSvgPath(
  200,
  120,
  'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z',
  scale: 0.6,
);

engine.world.add([bowl, star, pill, heart]);
```

Holes are filled in, and each separate outline of the path becomes part of the same rigid body. For a plain circle
use `Bodies.circle`, which collides as a true circle. `Svg.parsePath` gives the `Path` on its own, and
`Vertices.outlines(path)` the points.

### Compound bodies

```dart
final hammer = Body.create(BodyOptions(parts: [
  Bodies.rectangle(200, 200, 20, 120), // handle
  Bodies.rectangle(200, 140, 80, 40), // head
]));
engine.world.add(hammer);
```

The parts move as one rigid body; mass and centre of mass are combined.

## Performance and stability

| Goal | Setting |
| --- | --- |
| Firmer stacks and piles | `EngineOptions(subSteps: 2)` to `4` (best), or `positionIterations: 10` to `20` |
| No tunnelling | `isBullet: true` on the fast body; or walls at least as thick as the fastest body moves per step (`Body.maxVelocity`, 25 by default); or `subSteps: 2`–`4` |
| Stiffer chains and ropes | `constraintIterations: 4` to `8` |
| Many resting bodies | `enableSleeping: true` |
| A box that must not creep down a slope | `enableSleeping: true` (resting polygons otherwise slide a few units per second on slopes, as in Matter.js) |
| Balls that grip (wheels, rolling) | `friction` of 0.3 or more on the ball; the default 0.1 lets a ball slip on slopes steeper than about 17° |
| Many small bodies | Fewer vertices (prefer circles and rectangles); `Grid(bucketWidth: ..., bucketHeight: ...)` near the typical body size |
| Smooth 120 Hz displays | The default fixed 60 Hz step is stable; for one step per frame use `Runner(isFixed: false)` |
| Identical results on every run | Keep the default fixed step, create bodies in the same order, seed your `Random` |

What a step costs for piles of 300 to 5000 bodies, cloth and chains, in release builds, in the browser and next to
other engines, is measured in [benchmark/RESULTS.md](../benchmark/RESULTS.md) and summarised in the
[README](../README.md#performance). Measure your own scene with `flutter test benchmark/engine_benchmark.dart`
(the JIT test runner; release builds are faster), or read `engine.timing.lastElapsed`: the milliseconds the last
update took, as measured by the `Runner` (and so by `PhysicsView`).

## Games

### A whole game

[`example/lib/examples/mini_game.dart`](../example/lib/examples/mini_game.dart) is a complete game in one file to
start from: a paddle that follows the pointer, falling bodies, sensors for what is caught, collision events with
labels for what hurts, a spawner in the per-step callback, score, lives, game over and restart.

The gallery's [seven games](../README.md#games) are built the same way, a little larger. What they have in common is
worth copying:

- **Keep the rules out of the widget.** Each game is a plain object that owns its `Engine`, builds its bodies, and
  has one method that runs before every physics step. The widget only shows it. The game can then be played by a test
  with no widget at all: `game.start(); game.advance(steps: 600); expect(game.score, ...)`.
- **Input is method calls.** Gesture and key handlers call `dropBlock()`, `aimAt(point)`, `setThrottle(1)`; so do
  the tests, and so does the autoplay that drives the home page previews.
- **Decide in the step callback, react in collision events.** Timers, spawning, input and win or lose checks belong
  in the per-step callback; damage, pick-ups and sound belong in `onCollisionStart`, using `pair.impactSpeed` and
  labels.
- **Machines are kinematic, paddles are moved by hand, everything else is left to the solver.** Do not animate the
  position of a dynamic body.
- **One source of randomness**, seeded: the same seed replays the same game, which makes failures reproducible.
- **Bound everything.** A speed limit on fast bodies (`maxSpeed`), thick walls or sub-steps, a cap on spawned bodies,
  and removal of whatever leaves the world.

The base class the gallery uses is [`example/lib/games/core/game.dart`](../example/lib/games/core/game.dart).

## Testing

The engine has no dependency on a running app, so physics logic can be unit tested:

```dart
test('a dropped ball comes to rest on the floor', () {
  final engine = Engine.create();
  final ball = Bodies.circle(100, 0, 10);
  final floor = Bodies.rectangle(100, 210, 400, 20, BodyOptions(isStatic: true));
  engine.world.add([ball, floor]);

  for (var i = 0; i < 300; i++) {
    engine.update(); // 1/60 s per call
  }

  expect(ball.position.y, closeTo(190, 1)); // floor top (200) minus radius (10)
  expect(ball.speed, lessThan(0.1));
});
```

Simulations are deterministic: the same bodies created in the same order and stepped the same number of times end
up in exactly the same place.
