# Coming from Matter.js

`matter_dart` is a Dart port of [Matter.js](https://brm.io/matter-js/). The modules, their names and the physics are
the same, so a Matter.js example translates almost line by line. This page lists the differences.

## The two rules

1. **Module functions become methods.** `Module.fn(object, ...args)` in Matter.js is `object.fn(...args)` in Dart.
   Factories (`Bodies.rectangle`, `Composites.stack`, `Engine.create`) and pure helpers (`Query.point`,
   `Vector.add`, `Sleeping.set`) stay as they are.
2. **Option objects become typed classes.** `{ isStatic: true }` is `BodyOptions(isStatic: true)`,
   `{ x: 1, y: 2 }` is `Vector(1, 2)`.

## Side by side

```js
// Matter.js
const engine = Engine.create();
const box = Bodies.rectangle(400, 200, 80, 80, { restitution: 0.5 });
const ground = Bodies.rectangle(400, 610, 810, 60, { isStatic: true });
Composite.add(engine.world, [box, ground]);

Events.on(engine, 'collisionStart', (event) => {
  for (const pair of event.pairs) console.log(pair.bodyA.label, pair.bodyB.label);
});

Body.setVelocity(box, { x: 2, y: -5 });
Engine.update(engine, 1000 / 60);
```

```dart
// matter_dart
final engine = Engine.create();
final box = Bodies.rectangle(400, 200, 80, 80, BodyOptions(restitution: 0.5));
final ground = Bodies.rectangle(400, 610, 810, 60, BodyOptions(isStatic: true));
engine.world.add([box, ground]);

engine.onCollisionStart((pairs) {
  for (final pair in pairs) print('${pair.bodyA.label} ${pair.bodyB.label}');
});

box.setVelocity(Vector(2, -5));
engine.update(1000 / 60);
```

## API mapping

### Engine and world

| Matter.js | matter_dart |
| --- | --- |
| `Engine.create()` | `Engine.create()` or `Engine()` |
| `Engine.create({ enableSleeping: true, positionIterations: 10 })` | `Engine.create(EngineOptions(enableSleeping: true, positionIterations: 10))` |
| `Engine.update(engine, delta)` | `engine.update(delta)` |
| `Engine.clear(engine)` | `engine.clear()` |
| `engine.gravity.y = 0` | `engine.gravity.y = 0` |
| `engine.timing.timeScale = 0.5` | `engine.timing.timeScale = 0.5` |
| `Composite.add(engine.world, x)` / `World.add(...)` | `engine.world.add(x)` |
| `Composite.remove(engine.world, x)` | `engine.world.remove(x)` |
| `Composite.clear(engine.world, keepStatic)` | `engine.world.clear(keepStatic)` |
| `Composite.allBodies(composite)` | `composite.allBodies()` |
| `Composite.translate(composite, { x, y })` | `composite.translate(Vector(x, y))` |

### Bodies

| Matter.js | matter_dart |
| --- | --- |
| `Bodies.rectangle(x, y, w, h, options)` | `Bodies.rectangle(x, y, w, h, BodyOptions(...))` |
| `Bodies.circle(x, y, r, options)` | `Bodies.circle(x, y, r, BodyOptions(...))` |
| `Bodies.polygon(x, y, sides, r, options)` | `Bodies.polygon(x, y, sides, r, BodyOptions(...))` |
| `Bodies.trapezoid(x, y, w, h, slope, options)` | `Bodies.trapezoid(x, y, w, h, slope, BodyOptions(...))` |
| `Bodies.fromVertices(x, y, points, options)` | `Bodies.fromVertices(x, y, points, BodyOptions(...))` |
| `Body.create({ parts: [a, b] })` | `Body.create(BodyOptions(parts: [a, b]))` |
| `Body.setPosition(body, { x, y })` | `body.setPosition(Vector(x, y))` |
| `Body.setVelocity(body, { x, y })` | `body.setVelocity(Vector(x, y))` |
| `Body.setAngle(body, a)` / `Body.setAngularVelocity(body, w)` | `body.setAngle(a)` / `body.setAngularVelocity(w)` |
| `Body.applyForce(body, position, force)` | `body.applyForce(position, force)` |
| `Body.setStatic(body, true)` | `body.setStatic(true)` |
| `Body.setMass` / `setDensity` / `setInertia` | `body.setMass(m)` / `setDensity(d)` / `setInertia(i)` |
| `Body.scale(body, sx, sy)` / `Body.rotate` / `Body.translate` | `body.scale(sx, sy)` / `body.rotate(a)` / `body.translate(Vector(x, y))` |
| `Body.nextGroup(true)` / `Body.nextCategory()` | `Body.nextGroup(true)` / `Body.nextCategory()` |
| `body.collisionFilter = { group, category, mask }` | `BodyOptions(collisionFilter: CollisionFilter(group: g, category: c, mask: m))` |
| `body.render.fillStyle = '#f00'` | `BodyOptions(render: BodyRenderOptions(fillStyle: const Color(0xFFFF0000)))` |
| `body.plugin.myData` | `body.userData` |

### Constraints and composites

| Matter.js | matter_dart |
| --- | --- |
| `Constraint.create({ bodyA, pointA, bodyB, pointB, stiffness, damping, length })` | `Constraint(bodyA: a, pointA: Vector(..), bodyB: b, pointB: Vector(..), stiffness: s, damping: d, length: l)` |
| `Composites.stack(x, y, columns, rows, colGap, rowGap, fn)` | `Composites.stack(x, y, columns, rows, colGap, rowGap, fn)` |
| `Composites.pyramid(...)` | `Composites.pyramid(...)` |
| `Composites.chain(composite, xA, yA, xB, yB, { stiffness })` | `Composites.chain(composite, xA, yA, xB, yB, stiffness: s)` |
| `Composites.mesh(composite, columns, rows, crossBrace, { stiffness })` | `Composites.mesh(composite, columns, rows, crossBrace, stiffness: s)` |
| `Composites.car(x, y, w, h, wheelSize)` | `Composites.car(x, y, w, h, wheelSize)` |
| `Composites.softBody(x, y, cols, rows, colGap, rowGap, crossBrace, radius, particleOptions, constraintOptions)` | `Composites.softBody(x, y, cols, rows, colGap, rowGap, crossBrace, radius, particleOptions: BodyOptions(...), stiffness: s)` |
| `Composites.newtonsCradle(x, y, number, size, length)` | `Composites.newtonsCradle(x, y, number, size, length)` |

The stack callback has the same arguments, typed: `(double x, double y, int column, int row, Body? lastBody, int i)`.

Additions that Matter.js does not have: `Constraint.rope` and `maxLength` / `minLength` (a constraint that only
pulls, or only pushes; `isSlack`), `Constraint.hinge` with `minAngle` / `maxAngle` stops and `jointAngle`, motors
(`motorSpeed`, `maxMotorTorque`), and `Composites.walls` / `resizeWalls`. A constraint that uses none of them is
solved exactly as in Matter.js.

### Events

| Matter.js | matter_dart |
| --- | --- |
| `Events.on(engine, 'collisionStart', fn)` | `engine.on('collisionStart', fn)` — `fn` receives a `Map` with `pairs`, `name`, `source` |
| | or typed: `engine.onCollisionStart((List<Pair> pairs) { ... })`, which returns a cancel function |
| `Events.off(engine, 'collisionStart', fn)` | `engine.off('collisionStart', fn)` |
| `Events.on(engine, 'beforeUpdate', fn)` | `engine.on('beforeUpdate', fn)` or `engine.onBeforeUpdate(() { ... })` |
| `Events.on(composite, 'afterAdd', fn)` | `composite.on('afterAdd', fn)` |

Event names are unchanged: `beforeUpdate`, `afterUpdate`, `collisionStart`, `collisionActive`, `collisionEnd`,
`beforeAdd`, `afterAdd`, `beforeRemove`, `afterRemove`.

### Queries, geometry, sleeping

`Query.point`, `Query.region`, `Query.ray`, `Query.collides`, `Vector.*`, `Vertices.*`, `Bounds`, `Axes` and
`Sleeping.set` keep their names. Where Matter.js passes the object as the first argument, Dart uses a method:

| Matter.js | matter_dart |
| --- | --- |
| `Vector.magnitude(v)`, `Vector.normalise(v)` | `v.magnitude()`, `v.normalise()` |
| `Vector.rotate(v, angle)`, `Vector.rotateAbout(v, angle, point)` | `v.rotate(angle)`, `v.rotateAbout(angle, point)` |
| `Vector.add(a, b)`, `sub`, `mult`, `div`, `dot`, `cross`, `perp`, `neg`, `angle` | the same static calls, or the operators `a + b`, `a - b`, `a * 2`, `a / 2` |
| `Bounds.overlaps(a, b)`, `Bounds.contains(bounds, point)` | `a.overlaps(b)`, `bounds.contains(point)` |
| `Bounds.update(bounds, vertices, velocity)` | `bounds.update(vertices, velocity)` |
| `Vertices.chamfer(vertices, radius, quality, qualityMin, qualityMax)` | `Vertices.chamfer(vertices, radius: [8], quality: -1, ...)` (named) |

Additions: `Query.raycast` returns the nearest hit with its point and normal, and `Vector.distance(a, b)`.

### Rendering, running and input

Matter.js's browser-specific modules are replaced by Flutter ones.

| Matter.js | matter_dart |
| --- | --- |
| `Render.create({ element, engine })` + `Render.run(render)` | `PhysicsView(engine: engine, worldWidth: w, worldHeight: h)` |
| `render.options.wireframes`, `showVelocity`, `showCollisions`, ... | `PhysicsView(wireframes: true, showVelocity: true, showCollisions: true, ...)` |
| `Runner.run(Runner.create(), engine)` | `Runner().run(engine, onTick: ...)` (not needed with `PhysicsView`) |
| `Mouse.create` + `MouseConstraint.create(engine, { mouse })` | built into `PhysicsView` (`enableDrag`), or `MouseConstraint(engine.world)` with `startDrag` / `updateDrag` / `endDrag` |
| `Render.lookAt(render, bounds)` | `PhysicsView(camera: camera)` with a `PhysicsCamera` (`lookAt`, `follow`, `zoom`, `bounds`), or a fixed window with `worldLeft` / `worldTop` |
| custom canvas drawing in `beforeRender` / `afterRender` | `PhysicsView(paintBackground: ..., paintForeground: ...)` (already in world units), `painterBuilder`, or your own `CustomPainter` |
| four `Bodies.rectangle` walls | `Composites.walls(width, height)`, and `Composites.resizeWalls` when the view changes size |
| sprites via `render.sprite.texture` | draw them in your own painter; `body.render.sprite` carries the values |

## Behaviour differences

The solver, the integrator, the defaults and the units are those of Matter.js 0.17, and the test suite checks
trajectories against it. The deliberate differences:

- **Circles are true circles.** Matter.js approximates circles with polygons. Here circle–circle and circle–polygon
  contacts are exact, a circle's area and inertia are analytic, and rolling is smooth. Scenes with circles therefore
  do not match Matter.js digit for digit.
- **Circle contacts use Coulomb friction.** The friction impulse at a circle's contact point cancels the sliding
  velocity there, limited to `friction ×` the normal impulse, so `friction` on a ball means what it does in a textbook:
  on a slope of angle θ a ball rolls without slipping when `friction ≥ tan θ / 3`, and slips below that. (Matter.js's
  friction formula is tuned for polygon contacts and makes an exact point contact skid.) Polygon contacts use
  Matter.js's formula unchanged; `frictionStatic` only applies to them.
- **Fast bodies leave a wall the way they came in.** When a fast body ends a step past the middle of a thin wall,
  Matter.js pushes it out through the nearest side, which is the far one, and it drops through. matter_dart pushes
  it back through the side it entered by. This only applies to a new contact in which the body came from the
  opposite side; every other contact is resolved exactly as in Matter.js.
- **Speed cap.** A body's speed is limited to `Body.maxVelocity` (25 units per 1/60 s, whatever the step length or
  sub-step count) and its rotation to `Body.maxAngularVelocity` (0.4 rad per 1/60 s) to reduce tunnelling. Set them
  to `double.infinity` for stock Matter.js behaviour. `BodyOptions.maxSpeed` limits one body.
- **Step-size independence.** Springs, bounces and friction are scaled by the step length, so they behave the same
  at any `delta`, `subSteps` or `timeScale` (as Matter.js 0.19+ does). At the default 1/60 s step the result is
  unchanged.
- **Sleeping.** Matter.js leaves sleepers hanging in mid-air, ends their contacts and ignores what you do to them.
  Here:
  - static bodies are never marked asleep, and `body.speed` is the solved speed, so bodies fall asleep a step or two
    earlier than in Matter.js 0.17;
  - a sleeper wakes when its support is removed or moves out of reach, when a moving static or kinematic body
    touches it, and when a driven body keeps pressing on it;
  - `setPosition`, `setVelocity`, `setAngle`, `setAngularVelocity`, `translate`, `rotate`, `applyForce`,
    `applyImpulse` and a change of the engine's gravity wake a sleeping body (in Matter.js they are silently lost);
  - a body that is still gaining speed (toppling, starting to slide) does not fall asleep;
  - the contacts of sleeping bodies are suspended, not ended: no `collisionEnd` when a body dozes off and no second
    `collisionStart` when it wakes, so a sensor zone keeps its sleeping occupants;
  - `Sleeping.motionSleepThreshold` and `motionWakeThreshold` are settable; `engine.onSleepStart` / `onSleepEnd`
    report the changes.
- **Collision listeners.** `body.velocity`, `body.speed` and `pair.impactSpeed` read inside a listener are per
  1/60 s whatever the sub-step count. A force applied inside a collision listener acts in the next update (Matter.js
  discards it). `collisionActive` reports a contact from the step after it started, as in Matter.js.
- **Static bodies keep their material.** `restitution`, `friction` and `frictionStatic` given to a static body are
  honoured (Matter.js overwrites them with 0 and 1), so a wall can be bouncy and a floor icy. Left out, they are 0 and
  1 as before. A `mass` set while a body is static is kept for when it is made dynamic.
- **Moving static bodies.** The velocity that `setPosition(p, true)`, `setAngle(a, true)`, `translate` or `rotate`
  give a static body lasts for one update and is then cleared (in Matter.js it stays until the next move, so a paddle
  that has stopped keeps hitting). A velocity given with `setVelocity` stays: a conveyor belt. Kinematic bodies
  (`isKinematic`) are an addition: static bodies the engine moves at their velocity.
- **Slow contacts and bounce.** Contacts closing slower than 2 units per step are resting contacts, as in Matter.js.
  For circles they are now fully inelastic (they used to keep a little bounce by accident). The limits are settings
  of each engine: `EngineOptions(restingThreshold: ..., restingThresholdTangent: ...)`, with `Resolver.restingThresh`
  (4) and `restingThreshTangent` (6) as defaults; a body's own `timeScale` scales them.
- **Circles on tiled ground.** A circle rolling across the seam between two static bodies whose faces line up ignores
  the buried corner instead of hopping on it.
- **Squeezed bodies.** A body pressed between two bodies that cannot move (static, kinematic, sleeping) is held, not
  bounced back and forth with growing speed.
- **Constraints.** `setStatic(true)` and removing a constraint clear the body's stored constraint impulse (no stale
  kick later). An anchor on a static body turns with the body. A constraint whose dynamic body has left the world is
  skipped until the body is back. A body hanging still on a damped spring reports no velocity.
- **`timeScale` 0** freezes a body or the whole engine completely and keeps its momentum for later.
- **Composites.** `clear(true)` also keeps static bodies inside child composites. `remove(object, true)` searches
  child composites, as in Matter.js.
- **Concave outlines.** `Bodies.fromVertices` throws an `ArgumentError` when an outline cannot be cut into convex
  pieces that cover it (poly-decomp silently returns part of the shape for some outlines); a second decomposition is
  tried first. `Decomp.makeCCW` decides by signed area. The pieces of a concave body share the body's `render`.
- **Dragging.** A body dragged with `MouseConstraint` or `PhysicsView` stops at static bodies instead of being pulled
  through them.
- **`mass` option.** Giving a body a `mass` also scales its inertia (Matter.js leaves the inertia of the default
  density, so heavier bodies there spin too easily).
- **Sub-stepping.** `Engine.subSteps` divides each update into smaller steps. Matter.js has no equivalent option; the
  default of 1 behaves like Matter.js.
- **Velocity units are fixed.** `body.velocity` and `setVelocity` are always per 1/60 s step, whatever delta or
  sub-step count the engine runs at (this is the convention Matter.js adopted in 0.19).
- **`correction` is gone.** `engine.update(delta, correction)` still accepts the second argument but ignores it;
  bodies correct for a changing delta themselves.
- **`Runner` is fixed-timestep by default.** It steps the engine at 60 Hz regardless of display refresh rate. Pass
  `Runner(isFixed: false)` for one variable-length step per frame.
- **Shared with Matter.js, not fixed:** a polygon resting on a slope creeps downhill by `gravity × sin(angle)` per
  step however high its friction, because bodies are moved before contacts are solved. With `enableSleeping` it falls
  asleep after a second and stops.
- **Shared with Matter.js, not fixed:** velocities are solved with the contacts found before the second constraint
  pass, so a constraint that moves a body right after it hits something can leave part of the impact unresolved.
- **No `Render`, `Mouse`, `Plugin` or `Common.extend`.** Flutter widgets, typed options and plain Dart replace them.
  `Svg` is here in Flutter form: `Svg.parsePath(d)` gives a `Path`, `Svg.pathToVertices(d)` the points, and
  `Bodies.fromSvgPath` / `Bodies.fromPath` a body (`Vertices.fromPath` still parses simple point lists). The
  popular plugins have equivalents in `Forces`: matter-attractors is `Forces.attract` and `Forces.gravitate`,
  matter-wrap is `Forces.wrap`.
- **Not ported from later Matter.js versions:** the 0.18+ sweep-and-prune `Detector` (a spatial grid is used), and the
  0.20 `Runner` options. `Body.setSpeed` and delta-independent velocities from 0.19 are included.

## Porting checklist

1. Replace `{ x, y }` literals with `Vector(x, y)` and option literals with `BodyOptions(...)` / `EngineOptions(...)`.
2. Turn `Module.fn(obj, ...)` calls into `obj.fn(...)`.
3. Replace colour strings with `Color` values in `BodyRenderOptions`.
4. Delete `Render`, `Runner`, `Mouse` and `MouseConstraint` setup; show the engine with one `PhysicsView`.
5. Move code from `Events.on(engine, 'beforeUpdate', ...)` into `engine.onBeforeUpdate` or
   `PhysicsView(onBeforeUpdate: ...)`.
6. If the original relied on very fast bodies, raise `Body.maxVelocity` and consider `subSteps: 2`–`4`.
