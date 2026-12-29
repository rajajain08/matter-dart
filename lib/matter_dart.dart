/// A 2D rigid-body physics engine for Flutter, inspired by Matter.js.
///
/// Create an [Engine], add [Bodies] and [Constraint]s to its world, then
/// either show it with a [PhysicsView] or step it yourself with
/// [Engine.update]:
///
/// ```dart
/// import 'package:matter_dart/matter_dart.dart';
///
/// final engine = Engine.create();
/// engine.world.add([
///   Bodies.circle(200, 40, 24, BodyOptions(restitution: 0.8)),
///   Bodies.rectangle(200, 400, 400, 40, BodyOptions(isStatic: true)),
/// ]);
///
/// // In a widget tree:
/// PhysicsView(engine: engine, worldWidth: 400, worldHeight: 420);
/// ```
///
/// The main entry points:
///
/// - [Engine]: the simulation and its world, gravity and collision events.
/// - [Bodies]: rectangles, circles, polygons, trapezoids and arbitrary outlines.
/// - [Composites]: stacks, pyramids, chains, cloth, cars and soft bodies.
/// - [Body] and [BodyOptions]: a rigid body and its material properties.
/// - [Constraint]: rods, ropes, springs and pin joints.
/// - [Composite]: groups of bodies and constraints; the world is one.
/// - [PhysicsView]: a widget that runs, draws and lets you drag a world.
/// - [Runner]: a frame-synchronised game loop for custom rendering.
/// - [Query]: hit tests, ray casts and region queries.
library;

export 'src/body/body.dart';
export 'src/body/composite.dart';
export 'src/body/support/models.dart';
export 'src/body/world.dart';

export 'src/collision/broadphase/grid.dart';
export 'src/collision/detection/sat.dart';
export 'src/collision/detection/circle.dart';
export 'src/collision/models/collision.dart';
export 'src/collision/models/contact.dart';
export 'src/collision/models/pair.dart';
export 'src/collision/models/pairs.dart';
export 'src/collision/response/resolver.dart';
export 'src/collision/detector.dart';
export 'src/collision/query.dart';

export 'src/constraint/constraint.dart';
export 'src/constraint/mouse_constraint.dart';

export 'src/core/engine.dart';
export 'src/core/events.dart';
export 'src/core/forces.dart';
export 'src/core/runner.dart';
export 'src/core/sleeping.dart';

export 'src/factory/bodies.dart';
export 'src/factory/composites.dart';

export 'src/geometry/axes.dart';
export 'src/geometry/bounds.dart';
export 'src/geometry/decomp.dart';
export 'src/geometry/svg.dart';
export 'src/geometry/vector.dart';
export 'src/geometry/vertices.dart';

export 'src/render/physics_view.dart';
export 'src/render/world_painter.dart';

export 'src/utils/common.dart';
export 'src/utils/enums.dart';
