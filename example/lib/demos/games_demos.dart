import '../core/demo.dart';
import 'flippers_demo.dart';

/// Scenes listed under "Games" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.games`, and add it to this list.
final List<Demo> gamesDemos = <Demo>[flippersDemo];
