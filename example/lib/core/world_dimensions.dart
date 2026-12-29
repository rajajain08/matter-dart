import 'dart:ui' show Size;

/// The logical playfield a scene is built in: its size, and how much of each
/// edge the default enclosure walls cover.
///
/// Scenes are authored for two layouts with the same height: [mobile]
/// (400 x 700, portrait) and [web] (1000 x 700, landscape). The stage scales
/// whichever one is active to fit the screen, so a scene never deals in
/// pixels. Use [forScreenWidth] to pick one.
class WorldLayout {
  const WorldLayout({
    required this.width,
    required this.height,
    required this.wallThickness,
    required this.groundThickness,
  });

  /// Phone-style portrait field.
  static const WorldLayout mobile = WorldLayout(width: 400, height: 700, wallThickness: 40, groundThickness: 80);

  /// Wider field with the same height, so gravity scenes feel the same.
  static const WorldLayout web = WorldLayout(width: 1000, height: 700, wallThickness: 40, groundThickness: 80);

  /// Both layouts every scene must work in.
  static const List<WorldLayout> values = <WorldLayout>[mobile, web];

  /// Picks [web] on wide screens (at least 700 logical pixels) and [mobile]
  /// otherwise, so that phone browsers get the portrait field too.
  static WorldLayout forScreenWidth(double screenWidth) => screenWidth >= 700 ? web : mobile;

  final double width;
  final double height;

  /// Visible thickness of the left, right and top walls.
  final double wallThickness;

  /// Visible thickness of the floor.
  final double groundThickness;

  /// Whether this is the landscape layout.
  bool get isWide => width > height;

  Size get size => Size(width, height);
  double get aspectRatio => width / height;

  /// The free space inside the enclosure walls.
  double get innerLeft => wallThickness;
  double get innerRight => width - wallThickness;
  double get innerTop => wallThickness;
  double get innerBottom => height - groundThickness;
  double get innerWidth => innerRight - innerLeft;
  double get innerHeight => innerBottom - innerTop;
  double get innerArea => innerWidth * innerHeight;
  double get centerX => width / 2;
  double get centerY => (innerTop + innerBottom) / 2;

  /// Reference inner area of [mobile], for scaling crowd sizes on wide layouts.
  static const double _mobileInnerArea = 320.0 * 580.0;

  /// Scales a body count tuned for [mobile] to this layout's area, capped at [max].
  int scaledBodyCount(int nominal, {int max = 240}) {
    if (nominal <= 0) return 0;
    final scaled = (nominal * innerArea / _mobileInnerArea).round();
    return scaled < nominal ? nominal : (scaled > max ? max : scaled);
  }

  @override
  String toString() => 'WorldLayout(${width.toStringAsFixed(0)} x ${height.toStringAsFixed(0)})';
}

/// The layout of the scene that is currently being built or stepped.
///
/// Scene code reads the static getters (`WorldDimensions.width`,
/// `WorldDimensions.innerLeft`, ...) instead of hard-coding sizes. They are
/// valid inside every `Demo` callback (build, setup, per-step hooks, tap
/// handlers, overlay painters): a `DemoSession` binds its own layout around
/// each call with [runWith], so several scenes with different layouts can be
/// alive at once.
class WorldDimensions {
  WorldDimensions._();

  static WorldLayout _active = WorldLayout.mobile;
  static bool _preview = false;

  /// The layout in effect.
  static WorldLayout get layout => _active;

  /// True while a scene is being built for a small home page card rather than for its own page. A scene's
  /// `build` has no context to ask, so it reads this to add fewer bodies (afterwards use `DemoContext.isPreview`).
  static bool get isPreview => _preview;

  /// Makes [layout] the active one until [resetBinding] or the next [bind].
  static void bind(WorldLayout layout) => _active = layout;

  /// Restores the default ([WorldLayout.mobile]).
  static void resetBinding() => _active = WorldLayout.mobile;

  /// Runs [body] with [layout] (and [isPreview]) active, then restores whatever was active before.
  static T runWith<T>(WorldLayout layout, T Function() body, {bool isPreview = false}) {
    final WorldLayout previous = _active;
    final bool previousPreview = _preview;
    _active = layout;
    _preview = isPreview;
    try {
      return body();
    } finally {
      _active = previous;
      _preview = previousPreview;
    }
  }

  static double get width => _active.width;
  static double get height => _active.height;
  static bool get isWide => _active.isWide;
  static double get wallThickness => _active.wallThickness;
  static double get groundThickness => _active.groundThickness;
  static double get innerLeft => _active.innerLeft;
  static double get innerRight => _active.innerRight;
  static double get innerTop => _active.innerTop;
  static double get innerBottom => _active.innerBottom;
  static double get innerWidth => _active.innerWidth;
  static double get innerHeight => _active.innerHeight;
  static double get centerX => _active.centerX;
  static double get centerY => _active.centerY;

  static int scaledBodyCount(int nominal, {int max = 240}) => _active.scaledBodyCount(nominal, max: max);
}
