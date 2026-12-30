/// How a `Constraint` is drawn by `WorldPainter`.
enum ConstraintRenderType {
  /// A straight line between the two anchors.
  line,

  /// A dot: used for zero-length (pin joint) constraints.
  pin,

  /// A zig-zag: used for soft constraints.
  spring,

  /// Not drawn.
  none,
}
