import '../core/demo.dart';
import 'basics_demos.dart';
import 'collision_demos.dart';
import 'composites_demos.dart';
import 'constraints_demos.dart';
import 'forces_demos.dart';
import 'games_demos.dart';
import 'performance_demos.dart';
import 'rendering_demos.dart';
import 'shapes_demos.dart';

/// Every scene in the gallery: the single source of truth for the home page,
/// the `/demo/<slug>` routes and the tests.
///
/// Scenes are grouped in one list file per category (`basics_demos.dart`,
/// `constraints_demos.dart`, ...). To add a scene, write its file and add it
/// to the list of its category; nothing here needs to change. A brand new
/// list file needs its import and one more spread below.
final List<Demo> demoRegistry = _checked(<Demo>[
  ...basicsDemos,
  ...constraintsDemos,
  ...compositesDemos,
  ...shapesDemos,
  ...collisionDemos,
  ...forcesDemos,
  ...renderingDemos,
  ...performanceDemos,
  ...gamesDemos,
]);

/// The scene with the given [slug], or null if there is none.
Demo? demoBySlug(String slug) => _bySlug[slug];

/// The scenes of [category], in display order.
List<Demo> demosIn(DemoCategory category) => <Demo>[
  for (final demo in demoRegistry)
    if (demo.category == category) demo,
];

/// The categories that have at least one scene, in display order.
List<DemoCategory> get demoCategories => <DemoCategory>[
  for (final category in DemoCategory.values)
    if (demoRegistry.any((demo) => demo.category == category)) category,
];

final Map<String, Demo> _bySlug = <String, Demo>{for (final demo in demoRegistry) demo.slug: demo};

final RegExp _slugPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

/// Fails fast (in debug builds and tests) on a duplicate or malformed slug.
List<Demo> _checked(List<Demo> demos) {
  assert(() {
    final seen = <String>{};
    for (final demo in demos) {
      if (!_slugPattern.hasMatch(demo.slug)) {
        throw StateError('Demo slug "${demo.slug}" must be lower-case letters, digits and single dashes.');
      }
      if (!seen.add(demo.slug)) {
        throw StateError('Duplicate demo slug "${demo.slug}": every Demo needs a unique slug.');
      }
    }
    return true;
  }());
  return List<Demo>.unmodifiable(demos);
}
