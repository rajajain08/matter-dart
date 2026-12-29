import '../core/demo.dart';
import 'air_friction_demo.dart';
import 'density_demo.dart';
import 'friction_demo.dart';
import 'pyramid_demo.dart';
import 'restitution_demo.dart';

/// Scenes listed under "Basics" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.basics`, and add it to this list.
final List<Demo> basicsDemos = <Demo>[pyramidDemo, restitutionDemo, frictionDemo, airFrictionDemo, densityDemo];
