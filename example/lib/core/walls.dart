import 'package:flutter/painting.dart' show Color;
import 'package:matter_dart/matter_dart.dart';

import 'world_dimensions.dart';

/// The static enclosure most scenes sit in: a floor, a ceiling and two side
/// walls, drawn as a quiet frame around the stage.
class Walls {
  Walls._();

  /// Label of every enclosure body.
  static const String label = 'wall';

  /// Fill of the enclosure and of other scenery ("this never moves").
  static const Color fill = Color(0xFF1C1E2D);

  /// Hairline edge that separates the enclosure from the stage background.
  static const Color edge = Color(0xFF2A2D40);

  /// How far each wall extends beyond the visible world, so that fast bodies
  /// cannot tunnel out however hard they are thrown.
  static const double overhang = 200;

  /// The look shared by the enclosure and by static scenery in scenes.
  static BodyRenderOptions get render => BodyRenderOptions(fillStyle: fill, strokeStyle: edge, lineWidth: 1);

  /// Body options for a static piece of scenery in the enclosure style.
  static BodyOptions scenery({String? label, double? friction, double? restitution, double? angle}) {
    return BodyOptions(
      isStatic: true,
      label: label,
      friction: friction,
      restitution: restitution,
      angle: angle,
      render: render,
    );
  }

  /// Adds the enclosure for [layout] (default: the active [WorldDimensions]
  /// layout) to [world]. Only the inner [WorldLayout.wallThickness] /
  /// [WorldLayout.groundThickness] of each wall is inside the visible world.
  static void addTo(Composite world, [WorldLayout? layout]) {
    final WorldLayout l = layout ?? WorldDimensions.layout;
    final double w = l.width;
    final double h = l.height;
    final double side = l.wallThickness + overhang;
    final double ground = l.groundThickness + overhang;

    world.add(<Body>[
      _wall(w / 2, l.innerBottom + ground / 2, w + 2 * overhang, ground), // floor
      _wall(w / 2, l.innerTop - side / 2, w + 2 * overhang, side), // ceiling
      _wall(l.innerLeft - side / 2, h / 2, side, h + 2 * overhang), // left
      _wall(l.innerRight + side / 2, h / 2, side, h + 2 * overhang), // right
    ]);
  }

  static Body _wall(double x, double y, double w, double h) {
    return Bodies.rectangle(x, y, w, h, BodyOptions(isStatic: true, label: label, render: render));
  }
}
