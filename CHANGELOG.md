## 2.0.0 - 2026-12-30

A large release: a drop-in widget with a camera, widgets that are bodies, joints (ropes, hinges with stops, motors),
kinematic and one-way platforms, bullets, bodies from any Flutter path, ready-made forces, a faster engine, and a
simulation that is now checked against real Matter.js, natively and compiled to JavaScript. It contains breaking
changes; see [Migrating from 1.x](#migrating-from-1x).

### Added

- **`PhysicsView`**: a widget that runs an engine, draws it and lets users drag and throw bodies. Supports pausing,
  `BoxFit` scaling, a scrolling camera (`worldLeft` / `worldTop`), tap callbacks in world coordinates
  (`onTapWorld`, `onTapBody`), per-step and per-frame callbacks, a custom painter, and debug views (wireframes,
  bounds, velocity, collisions, angle, sleeping).
- **`BodyWidget`**: Flutter widgets that follow bodies (position and rotation) inside a `PhysicsView` and stay
  interactive, for physics-driven UI. `BodyWidget.auto` makes the body itself, as large as the widget turns out to be
  (a rectangle, a circle or a stadium), resizes it with the widget and removes it with the widget.
- **`PhysicsCamera`** (`PhysicsView(camera: ...)`): follows a body with look-ahead, easing and a dead zone, zooms,
  shakes and stays inside the bounds of a level, without rebuilding the view. Taps, drags and widgets on bodies follow
  it; `visibleWorld`, `worldToScreen` and `screenToWorld` say what is on show.
- **`PhysicsView.paintBackground` / `paintForeground`**: draw under and over the bodies on a canvas that is already
  in world units, with the rectangle of the world on show.
- **`Composites.walls` / `Composites.resizeWalls`**: an enclosure in one call, and one that follows the size of the
  widget, bringing the bodies inside along when it shrinks.
- **`Composites`**: `stack`, `pyramid`, `chain`, `mesh`, `newtonsCradle`, `car` and `softBody`, ported from Matter.js.
- **`Bodies.fromVertices` / `Bodies.fromVertexSets`**: bodies from any outline. Concave outlines are decomposed into
  convex parts automatically (`Decomp`, a port of poly-decomp.js).
- **`MouseConstraint`**: grab, drag and throw bodies from your own gesture handlers. A drag ends by itself when the
  dragged body is removed from the world.
- **Typed events**: `engine.onCollisionStart`, `onCollisionActive`, `onCollisionEnd`, `onBeforeUpdate` and
  `onAfterUpdate`, each returning a cancel function. `Pair.involves(body)` and `Pair.other(body)`.
- **`Query.raycast`**: the nearest hit along a ray, with hit point, surface normal and distance fraction.
  `Query.point` and `Query.collides` now treat circles exactly.
- **`Runner`** now steps the engine itself (`runner.run(engine, onTick: ...)`) with a fixed 60 Hz timestep that stays
  steady on 60, 120 and 240 Hz displays and keeps real time on every other refresh rate, catch-up after slow frames
  and frame-time clamping; `isFixed: false` gives one variable step per frame. It can be driven manually with
  `attach` and `tick`.
- **Ropes**: `Constraint.rope` and `maxLength` make a constraint that only pulls: it stops its ends getting further
  apart than its length, goes slack when they come together (`isSlack`) and is drawn hanging while it is. `minLength`
  keeps two things apart; both together make a telescopic strut.
- **Hinges with stops and motors**: `Constraint.hinge(bodyA:, bodyB:, anchor:)` pins a body at a world point;
  `minAngle` / `maxAngle` limit how far it turns (doors, elbows, seesaws; `jointAngle` reads the angle), and
  `motorSpeed` with `maxMotorTorque` drives it (wheels, windmills, cranks, brakes).
- **One-way platforms**: `BodyOptions(isOneWay: true)` makes a body solid only from above, so a character jumps up
  through a ledge and lands on it. Static, kinematic, hand-moved and dynamic bodies can all be one-way.
- **Contacts you can switch off**: `engine.onBeforeSolve` is called with the touching pairs before they are solved;
  `Pair.isEnabled = false` lets two bodies pass through each other for a step and `Pair.disableUntilSeparated()`
  until they have parted (dropping through a platform, a ghost power-up). The pair is still reported in the events.
- **Bullets**: `BodyOptions(isBullet: true)` sweeps the path of a fast body in every step and stops it at the first
  static or kinematic body in its way, however thin (continuous collision detection against the scenery). Exact for
  circles; other dynamic bodies are not swept for.
- **Kinematic bodies**: `BodyOptions(isKinematic: true)` makes a static body that the engine moves at the velocity
  and angular velocity you set: platforms, lifts, doors and spinners that carry and strike what they touch and
  cannot be pushed.
- **Moving static bodies by hand**: `setPosition`, `setAngle`, `translate` and `rotate` take an optional
  `updateVelocity` argument that turns the move into the body's velocity for that update, so a paddle or flipper
  strikes what it touches.
- **Impulses and per-body limits**: `Body.applyImpulse` (an instant change of velocity, with spin when applied off
  centre), `BodyOptions.gravityScale` (0 for weightless), `BodyOptions.maxSpeed`, `Body.isFrozen`, `Body.isMoving`.
- **What a game needs to know about a contact**: `Pair.impactSpeed` (how fast the bodies were closing),
  `Pair.normalFor(body)` (the direction the other body pushes it in) and `Pair.contactPoint`; `Engine.areTouching`,
  `Engine.bodiesTouching` and `Engine.isAtRest`; `Engine.onSleepStart` / `onSleepEnd`.
- **`Forces`**: `explosion`, `attract`, `gravitate` (Newton's law between two bodies), `accelerate` (wind and other
  steady pushes), `buoyancy` (floating and sinking by density, with hulls that right themselves), `brake` (rolling
  to a stop) and `wrap` (wrap-around edges).
- **Bodies from anything Flutter can draw**: `Bodies.fromPath` (a `Path`, placed where it is drawn),
  `Bodies.fromShapeBorder` and `Bodies.fromSvgPath`; `Svg.parsePath`, `pathToVertices` and `pathToVertexSets` (every
  SVG path command); `Vertices.outlines` and `Vertices.simplify`. `Bodies.fromWorldVertices` /
  `fromWorldVertexSets` leave an outline where its points are, for terrain and levels.
- **More queries**: `Query.raycastAll` (every hit, nearest first), `Query.circle` (bodies overlapping a disc),
  `Query.circleCast` (where a moving ball first touches), and a `where` filter on ray casts.
- **More of `PhysicsView`**: `canDrag` (which bodies may be dragged), `onPointerEvent` (every pointer event with its
  position in world units), `onDoubleTapBody`; several views may show one engine.
- **Solver settings per engine**: `EngineOptions.restingThreshold` and `restingThresholdTangent` (how slow a contact
  must be to count as resting; lower it for slow bounces in zero gravity), `Sleeping.motionSleepThreshold` and
  `motionWakeThreshold`.
- `Composite.remove(object, true)` also searches child composites.
- **`WorldTransform`**: converts between widget and world coordinates for any `BoxFit`.
- **`WorldPainter` / `WorldPaint`**: `fit`, `background`, camera offset (`worldLeft` / `worldTop`), wireframes and
  debug overlays; draws compound
  bodies part by part without their internal edges or seams between the parts; honours `render.visible`,
  `render.opacity` and constraint render options (line, spring, pin).
- `Events.on / off / trigger` for code ported from Matter.js.
- `Body.label` and `Body.userData`; `BodyOptions.velocity` and `angularVelocity` now take effect; `Body.setSpeed`,
  `Body.isCircle`, `Body.updateBounds`, `Body.updateVelocities`; `Constraint.worldPointA` / `worldPointB` /
  `currentLength`; `Vector` operators (`+ - * /`), `Vector.distance`, `clone`; `Bounds.fromLTRB`, `width`, `height`,
  `centre`; `Vertices.fromPath`; `Engine.clear`; composite events (`beforeAdd`, `afterAdd`, `beforeRemove`,
  `afterRemove`); `CollisionFilter.canCollideWith`.
- An [agent skill](https://dart.dev/tools/pub/package-skills) for AI coding agents (`dart run skills@ get`), a
  cookbook, a Matter.js migration guide and five single-file example apps, one of them a whole small game.
- The demo gallery grew from 10 scenes to 50, and has seven complete games built on the engine (Tower, Siege, Puck
  Duel, Rover, Putt, Bricks and the merge game), each a few files to learn from.
- The test suite (about 1,900 tests, up from 29) also runs compiled to JavaScript in a browser, Matter.js parity
  included.

### Changed

- **Faster.** In release builds a step takes 1.5 to 3 times less time than in 1.0.0 in each of the 16 benchmark
  scenes (800 circles: 3.16 ms to 1.20 ms; 1000 polygons: 3.53 ms to 2.10 ms; a cloth of 1000 particles: 0.69 ms to
  0.37 ms). The broadphase, narrow phase and solver no longer allocate in their hot loops and use integer keys
  instead of strings; rectangles no longer carry a redundant collision axis; pairs that collision filters rule out
  (the particles of a cloth, the links of a chain) are no longer tracked by the broadphase. All numbers, the method
  and the comparisons with Matter.js and forge2d are in
  [benchmark/RESULTS.md](https://github.com/rajajain08/matter-dart/blob/main/benchmark/RESULTS.md).
- **Faithful to Matter.js.** Constraints are now solved in two passes per step as in Matter.js, and the default
  constraint stiffness is 0.7 for zero-length constraints. A new parity test replays scenes in Matter.js 0.17.1 and
  requires identical trajectories.
- **Fast bodies no longer fall through thin floors.** A body that ends a step past the middle of a wall is pushed
  back out through the side it came in by, instead of through the nearest side (which sent it on through). In tests,
  small balls and boxes at the speed cap went through a 20-unit floor about 45% of the time before, and never do
  now; a body only tunnels if it clears the whole wall within a single step. Ordinary contacts are unaffected.
- **Circles roll.** Circle contacts use Coulomb friction (limited to `friction ×` the normal impulse) with the exact
  effective mass, so balls and wheels grip and roll at the physically correct rate instead of skidding, and light
  balls no longer drift or spin while resting.
- **Behaviour no longer depends on the step size.** `body.velocity`, `speed` and `setVelocity` are always per 1/60 s
  step, whatever delta or `subSteps` the engine runs at, and reflect the solved state after each update. Springs,
  bounces, friction and air drag behave the same with any `delta`, `subSteps` or `timeScale` (soft constraints used
  to get stiffer, and bounces used to die, as sub-steps were added). The velocity of a static body (a conveyor belt,
  a platform moved by hand) follows the same rule: a belt used to carry its load four times as far per second at a
  quarter of the time scale.
- The speed cap `Body.maxVelocity` now limits the speed and keeps the direction of travel; it used to clamp each
  axis separately, bending the path of fast diagonal bodies. It is per 1/60 s whatever the sub-step count, so
  raising `subSteps` really does protect thinner walls.
- **Sleeping:** static bodies are never marked asleep. A sleeping body wakes when what it rests on is removed or
  moves out of reach (also further down a stack), when a moving static or kinematic body touches it, when something
  driven keeps pressing on it, when gravity changes, and when you set its position or velocity or apply a force
  (these used to be silently ignored). A body that is still gaining speed does not fall asleep, so toppling things
  no longer freeze at an angle. The contacts of sleeping bodies are suspended, not ended: there is no
  `collisionEnd` when a body dozes off and no second `collisionStart` when it wakes, so sensor zones keep their
  sleeping occupants. Because `speed` is now the solved speed, bodies fall asleep a step or two earlier than before.
- **Static bodies keep their material:** `restitution`, `friction` and `frictionStatic` given to a static body are
  honoured (they used to be overwritten), so a wall can be bouncy and a floor icy.
- **A hand move lasts one update:** the velocity that `setPosition(p, true)` gives a static body is cleared after the
  update, so a paddle that has stopped no longer hits what touches it. Move it every update, or use a kinematic body.
- **Collision listeners** receive their own copy of the pair list, which stays valid after the step. `velocity` and
  `speed` read inside them are per 1/60 s whatever the sub-step count, and a force applied inside one now acts in
  the next update instead of being discarded.
- **Slow contacts:** circles that meet slower than the resting threshold (2 units per step) no longer keep a little
  bounce; lower `restingThreshold` where slow bounces matter. A body's own `timeScale` now scales the threshold, so
  a slowed body bounces as it should, and `timeScale` 0 freezes a body completely, keeping its momentum.
- **Dragging:** a body dragged with `PhysicsView` or `MouseConstraint` stops at static bodies instead of being pulled
  through walls.
- **Concave outlines:** `Bodies.fromVertices` throws an `ArgumentError` when an outline cannot be cut into convex
  pieces that cover it, instead of silently returning part of the shape. The pieces of a concave body share the
  body's `render`, so changing its look after creation works.
- `PhysicsView.defaultFillStyle`, `defaultStrokeStyle` and `strokeWidth` now apply to bodies that were given no look
  of their own (and are nullable).
- `Composite.clear(true)` also keeps static bodies inside child composites.
- `Engine.world`, `Engine.grid`, `Engine.pairs`, `Body.bounds`, `Body.positionPrev` and `Body.parent` are no longer
  nullable.
- Options are now optional: `Engine.create()`, `Bodies.circle(x, y, r)`, `Body.create()`, `Composite.create()`.
- `Composite.add` and `remove` accept a single object or a list and return the composite; adding an object that is
  already present is ignored.
- Default body colours are picked deterministically from the body id instead of at random.
- The package no longer imports Flutter's Material library, only `widgets`: it has no opinion about the design
  system of the app around it, and stays clear of the deprecation of `package:flutter/material.dart` in Flutter 3.47.
- Minimum SDK is Dart 3.7 / Flutter 3.29.

### Fixed

- `collisionEnd` fired on every step for a second after two bodies separated; it now fires once.
- A body resting on a ball lost that contact every fourth step: `collisionStart` and `collisionEnd` fired over and
  over for a stack that was standing still, and "is it on the ground" checks flickered.
- With sleeping on, large piles of circles (about a thousand and up) could press circles out through thick walls.
  The solver no longer moves a circle further than its own radius in a step, and a circle lying against a static
  face ends every step in front of it.
- With `subSteps > 1`, gravity was multiplied by the number of sub-steps and forces applied by the application were
  weakened.
- Circle contacts kept the contact point of the first touch, giving rolling and resting circles wrong torques.
- A circle pushed deep into an asymmetric polygon could be pushed out through the wrong side.
- `Body.label` could not be set (it was a static constant) and the label passed in `BodyOptions` was ignored.
- Reusing one `BodyOptions` for several bodies leaked state between them: a rectangle created after a circle with the
  same options became a circle, and bodies shared their position, velocity, axes and render objects.
- `Engine()` (the plain constructor) ignored its `gravity` and `timing` arguments and created no world.
- `Vertices.chamfer` produced broken outlines (an edge normal was not normalised), so `BodyOptions.chamfer` did not
  work; `ChamferOptions` also had no constructor.
- `WorldPainter` rotated constraint anchors twice, drawing off-centre anchors in the wrong place on rotated bodies,
  and ignored constraint render options.
- Compound bodies: the `angle` option rotated only the hull, the hull was misplaced when the body was not at the
  origin, parts did not track their own angle, circle parts made the bounds too small, and static parts were summed
  with the wrong mass.
- `Body.setCentre(…, relative: true)`, `Body.scale` (circles, scaling about a point, and the velocity it left
  behind), `Body.setStatic(true)` leaving a stale `velocity`, `Body.setVertices` on a circle and on a moving body.
- `Composite.scale`, `Composite.removeComposite(…, deep: true)`, `Composite.move` when given the composite's own
  list, `Composite.clear` leaving children attached, and composites created from one `CompositeOptions` sharing lists.
- A body switched between static and dynamic could miss collisions with bodies it already overlapped.
- A sleeping circle kept slightly too small bounds and could miss gentle contacts.
- `Query.ray` used an infinitely wide ray by default and ignored the ray's direction. It now tests circles by their
  distance to the ray, and `Query.collides` tests a compound probe part by part instead of by its hull.
- Collision pairs of bodies that were removed from the world while asleep were kept for ever: a slow leak in games
  that despawn resting debris. A body removed while asleep is awake when it is added again.
- `WorldPaint` without a `size` collapsed to nothing under loose constraints (in a `Center`, a `Stack` or the body of
  a `Scaffold`); it now fills the space it is offered.
- A long frame (for example after the app was in the background) produced one huge, unstable step.
- Bodies fell through the floor after touching bodies were welded into a compound, or a compound was broken up.
- `NaN` positions after `setStatic` was called inside a collision listener, and for bodies with a degenerate mass.
- A resting contact fired `collisionEnd` and `collisionStart` again and again after `Composite.rebase`.
- A second `Engine` created on a world that had already been simulated detected no collisions.
- A circle turned into a polygon (`scale`, `setVertices`) while touching something kept circle friction.
- A body held by a constraint, then made static or cut loose, got a stale kick later and took seconds to fall asleep.
- A body hanging still on a damped spring reported a small velocity.
- Balls hopped and lost speed on floors tiled from several static bodies.
- A body squeezed between two immovable bodies could be shot away at great speed.
- Concave outlines with a notch on a straight edge lost most of their area; a closed concave outline that started
  at its inner corner was taken for convex.
- `PhysicsView`: a second finger pulled a dragged body away; a trackpad scroll grabbed bodies; bodies could not be
  dragged inside a scroll view; toggling `enableDrag` rebuilt child widgets; it needed a `Directionality` and threw
  under intrinsic sizing (`IntrinsicHeight`, dialog content); two views of one engine ran it at double speed.
- `Composites.softBody` with render options showed anchor dots.
- `Eventful.off(name, callback)` removed only the first of several registrations; `Vertices.hull([])` threw.
- `WorldPainter.shouldRepaint` ignored most of its settings when `shouldAlwaysRepaint` was off.
- Long sessions could exhaust the range of body ids that collision pairs can tell apart: `Query.ray` no longer uses
  up an id per call, the range is far larger on native platforms, and the broadphase grid sheds emptied cells.

### Migrating from 1.x

Most code only needs the first three edits.

| 1.x | 2.0 |
| --- | --- |
| `engine.world!.add([...])` | `engine.world.add([...])` (the `!` is now a warning) |
| `Engine.create(null)`, `Bodies.circle(x, y, r, null)` | `Engine.create()`, `Bodies.circle(x, y, r)` (passing `null` still works) |
| `Bodies.circle(x, y, r, options, maxSides: 24)` | `Bodies.circle(x, y, r, options, 24)`, or drop it: circles are exact now |
| `runner.run((dt, correction) { engine.update(dt * 1000, correction); }, engineTiming: ...)` | `runner.run(engine, onTick: ...)`. The old form remains as `runWithCallback`, deprecated |
| `EngineOptions(positionIterations: 10.0)` | Iteration counts are `int`s: `positionIterations: 10` |
| `body.bounds!.min.dx` | `body.bounds.min.x` (`Bounds.min` / `max` are `Vector`s; `.dx` / `.dy` still work, deprecated) |
| `Bounds(min: Offset(...), max: Offset(...))` | `Bounds.fromLTRB(left, top, right, bottom)` |
| `vector.rotateVactor(angle)` | `vector.rotate(angle)` (old name deprecated) |
| `constraint.pointAWorld(constraint)` | `constraint.worldPointA` (old method deprecated) |
| `engine.pairs!.table` keyed by `String` | Keyed by `int` (`Pair.key`); `Pair.id` still returns the string form |
| `BodyRenderOptions()..fillStyle = c` | Still works; `BodyRenderOptions(fillStyle: c)` is now available |
| `Body.label` (static) | `body.label` (per body) |
| `Engine.events`, `Body.original` | Removed (they were unused) |
| `body.timescale`, `BodyOptions(timescale: ...)` | `timeScale`, as in Matter.js (old spelling deprecated) |
| `Bodies()`, `Vertices()`, `Query()` and other helper classes | They are `abstract final` now: call their static methods |

Behaviour to re-check after upgrading:

- Chains, ropes and springs are stiffer and more stable because constraints are solved twice per step.
- Zero-length constraints created without an explicit `stiffness` now use 0.7 instead of 1.
- Balls roll and grip instead of sliding. If a scene relied on slippery circles, lower their `friction`.
- `WorldPaint` / `WorldPainter` still stretch to fill by default; pass `fit: BoxFit.contain` to keep the aspect ratio.
- If you used `subSteps`, gravity is no longer exaggerated: remove any compensation you added.

## 1.0.0 - 2026-05-14

Initial stable release.

- Added a Flutter-friendly 2D rigid-body physics API inspired by Matter.js.
- Added engines, bodies, composites, worlds, constraints, collision handling, sleeping, geometry helpers, and event support.
- Added `WorldPainter` for lightweight Flutter rendering and `WorldPaint` as a `CustomPaint` wrapper.
- Added an interactive Flutter example app with multiple physics demos.
