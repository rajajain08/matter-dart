import '../core/demo.dart';
import 'bridge_demo.dart';
import 'car_demo.dart';
import 'cloth_demo.dart';
import 'soft_body_demo.dart';
import 'wall_demo.dart';

/// Scenes listed under "Composites" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.composites`, and add it to this list.
final List<Demo> compositesDemos = <Demo>[bridgeDemo, clothDemo, softBodyDemo, carDemo, wallDemo];
