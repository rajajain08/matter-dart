import '../core/demo.dart';
import 'attractors_demo.dart';
import 'buoyancy_demo.dart';
import 'explosions_demo.dart';
import 'gravity_demo.dart';
import 'kinematic_demo.dart';
import 'moving_platforms_demo.dart';
import 'time_scale_demo.dart';

/// Scenes listed under "Forces & Motion" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.forces`, and add it to this list.
final List<Demo> forcesDemos = <Demo>[
  gravityDemo,
  attractorsDemo,
  explosionsDemo,
  buoyancyDemo,
  kinematicDemo,
  movingPlatformsDemo,
  timeScaleDemo,
];
