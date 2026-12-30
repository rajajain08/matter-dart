import 'package:matter_dart/src/body/composite.dart';
import 'package:matter_dart/src/body/support/models.dart';

/// The top-level [Composite] holding everything in a simulation.
///
/// As in Matter.js, a world is just a composite: use `add`, `remove` and
/// `clear` like on any other. An `Engine` creates its own world, so you only
/// need this class to build a world up front and hand it to the engine.
class World extends Composite {
  /// Creates an empty world.
  World() : super(label: 'World');

  /// Creates a world from [options].
  factory World.create([CompositeOptions? options]) {
    options ??= CompositeOptions();
    final world = World();
    return world
      ..id = options.id ?? world.id
      ..label = options.label ?? world.label
      ..parent = options.parent
      ..isModified = options.isModified ?? false
      ..adopt(options);
  }
}
