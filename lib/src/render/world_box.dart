import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Gives its child the size a view of a world takes: all the space its parent offers, and in a direction the parent
/// leaves unbounded (a `Column`, a scroll view, a dialog that asks how large the child would like to be) the size
/// of the world in that direction.
///
/// `PhysicsView` and `WorldPaint` size themselves with it. Unlike a `LayoutBuilder` it can be measured, so it
/// works inside `IntrinsicHeight`, as the content of an `AlertDialog` and in a `Table`.
class WorldBox extends SingleChildRenderObjectWidget {
  /// Creates a box that is [worldWidth] by [worldHeight] wherever its parent sets no limit.
  const WorldBox({super.key, required this.worldWidth, required this.worldHeight, super.child});

  /// The width used when the parent leaves the width unbounded.
  final double worldWidth;

  /// The height used when the parent leaves the height unbounded.
  final double worldHeight;

  @override
  RenderWorldBox createRenderObject(BuildContext context) => RenderWorldBox(worldWidth, worldHeight);

  @override
  void updateRenderObject(BuildContext context, RenderWorldBox renderObject) {
    renderObject
      ..worldWidth = worldWidth
      ..worldHeight = worldHeight;
  }
}

/// The render object of a [WorldBox].
class RenderWorldBox extends RenderProxyBox {
  /// Creates the render object of a [WorldBox].
  RenderWorldBox(this._worldWidth, this._worldHeight);

  double _worldWidth;
  double _worldHeight;

  /// The width used when the parent leaves the width unbounded.
  double get worldWidth => _worldWidth;
  set worldWidth(double value) {
    if (value == _worldWidth) return;
    _worldWidth = value;
    markNeedsLayout();
  }

  /// The height used when the parent leaves the height unbounded.
  double get worldHeight => _worldHeight;
  set worldHeight(double value) {
    if (value == _worldHeight) return;
    _worldHeight = value;
    markNeedsLayout();
  }

  static double _usable(double value) => value.isFinite && value > 0 ? value : 0;

  Size _sizeFor(BoxConstraints constraints) {
    return constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : _usable(_worldWidth),
        constraints.hasBoundedHeight ? constraints.maxHeight : _usable(_worldHeight),
      ),
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => _usable(_worldWidth);

  @override
  double computeMaxIntrinsicWidth(double height) => _usable(_worldWidth);

  @override
  double computeMinIntrinsicHeight(double width) => _usable(_worldHeight);

  @override
  double computeMaxIntrinsicHeight(double width) => _usable(_worldHeight);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    child?.layout(BoxConstraints.tight(size));
  }
}
