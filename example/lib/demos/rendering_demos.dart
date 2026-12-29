import '../core/demo.dart';
import 'camera_demo.dart';
import 'custom_painter_demo.dart';
import 'physics_widgets_demo.dart';

/// Scenes listed under "Rendering & Widgets" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.rendering`, and add it to this list.
final List<Demo> renderingDemos = <Demo>[physicsWidgetsDemo, customPainterDemo, cameraDemo];
