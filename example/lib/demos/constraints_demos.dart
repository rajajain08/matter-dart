import '../core/demo.dart';
import 'chain_demo.dart';
import 'double_pendulum_demo.dart';
import 'motors_demo.dart';
import 'newtons_cradle_demo.dart';
import 'ragdoll_demo.dart';
import 'rope_demo.dart';
import 'seesaw_demo.dart';
import 'slingshot_demo.dart';
import 'springs_demo.dart';
import 'wrecking_ball_demo.dart';

/// Scenes listed under "Constraints" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.constraints`, and add it to this list.
final List<Demo> constraintsDemos = <Demo>[
  chainDemo,
  newtonsCradleDemo,
  wreckingBallDemo,
  ropeDemo,
  doublePendulumDemo,
  springsDemo,
  seesawDemo,
  motorsDemo,
  ragdollDemo,
  slingshotDemo,
];
