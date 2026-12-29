import '../core/demo.dart';
import 'ball_pit_demo.dart';
import 'bullets_demo.dart';
import 'collision_events_demo.dart';
import 'collision_filters_demo.dart';
import 'one_way_demo.dart';
import 'plinko_demo.dart';
import 'queries_demo.dart';
import 'raycast_demo.dart';
import 'sensors_demo.dart';

/// Scenes listed under "Collision" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.collision`, and add it to this list.
final List<Demo> collisionDemos = <Demo>[
  plinkoDemo,
  ballPitDemo,
  sensorsDemo,
  collisionFiltersDemo,
  oneWayDemo,
  bulletsDemo,
  collisionEventsDemo,
  raycastDemo,
  queriesDemo,
];
