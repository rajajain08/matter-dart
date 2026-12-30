import '../core/demo.dart';
import 'avalanche_demo.dart';
import 'sleeping_demo.dart';
import 'stress_demo.dart';

/// Scenes listed under "Performance" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.performance`, and add it to this list.
final List<Demo> performanceDemos = <Demo>[stressDemo, sleepingDemo, avalancheDemo];
