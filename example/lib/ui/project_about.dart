/// Names, copy and links shared by the gallery pages.
abstract final class ProjectAbout {
  static const String packageName = 'matter_dart';
  static const String version = '2.0.0';

  static const String tagline = '2D rigid-body physics engine for Flutter';
  static const String pitch = 'A 2D rigid-body physics engine for Flutter — a Dart port of Matter.js.';
  static const String summary =
      'Rigid bodies, collisions, constraints, composites, sensors, sleeping and ray casts, plus a drop-in '
      'PhysicsView widget. All Dart, no native code: Android, iOS, web, macOS, Windows and Linux.';

  static const String installCommand = 'flutter pub add matter_dart';

  static const String siteUrl = 'https://matter-dart.vercel.app';
  static const String pubUrl = 'https://pub.dev/packages/matter_dart';
  static const String docsUrl = 'https://pub.dev/documentation/matter_dart/latest/';
  static const String repoUrl = 'https://github.com/rajajain08/matter-dart';

  static const String authorName = 'Raja Jain';
  static const String authorHandle = 'rajajain08';

  /// What the engine offers, in a few words each.
  static const List<String> highlights = <String>[
    'All Dart, no FFI',
    'Matter.js API',
    'True circles',
    'PhysicsView widget',
    'Constraints & composites',
    'Concave bodies',
    'Sensors & filters',
    'Sleeping',
    'Ray casts',
  ];
}
