import '../core/demo.dart';
import 'chamfer_demo.dart';
import 'compound_demo.dart';
import 'concave_demo.dart';
import 'mixed_shapes_demo.dart';
import 'mixed_soup_demo.dart';
import 'paths_demo.dart';
import 'polygons_demo.dart';

/// Scenes listed under "Shapes" on the home page, in display order.
///
/// To add a scene: create `<name>_demo.dart` in this folder, give its `Demo`
/// `category: DemoCategory.shapes`, and add it to this list.
final List<Demo> shapesDemos = <Demo>[
  mixedShapesDemo,
  mixedSoupDemo,
  concaveDemo,
  pathsDemo,
  compoundDemo,
  chamferDemo,
  polygonsDemo,
];
