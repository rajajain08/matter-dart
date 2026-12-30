import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/demo.dart';
import '../demos/demo_registry.dart';
import '../games/core/game.dart';
import '../games/core/game_page.dart';
import '../games/games_registry.dart';
import '../games/suika/suika_page.dart';
import 'demo_page.dart';
import 'home_page.dart';
import 'web_home_page.dart';

/// The app's URLs. On the web they are hash URLs: `/#/demo/chain`.
///
/// | Route | Page |
/// | --- | --- |
/// | `/` | the gallery home page |
/// | `/demo/<slug>` | one scene (see `demoRegistry`) |
/// | `/game/<slug>` | one game (see `gamesRegistry`) |
/// | `/suika` | the merge game |
///
/// Anything else, including an unknown slug, shows the home page.
abstract final class AppRoutes {
  static const String home = '/';
  static const String suika = '/suika';

  /// The route of [demo]: `/demo/<slug>`.
  static String demo(Demo demo) => demo.route;

  /// The route of [game]: `/game/<slug>`.
  static String game(GameInfo game) => game.route;

  /// The same title as the static HTML shell in `web/index.html`, so the tab
  /// title does not change when Flutter takes over.
  static const String homeTitle = 'matter_dart — 2D physics engine for Flutter (Dart port of Matter.js)';
  static const String suikaTitle = 'Suika merge game — matter_dart demo';

  /// Browser tab title of a scene page.
  static String demoTitle(Demo demo) => '${demo.name} — matter_dart demo';

  /// Browser tab title of the page at [routeName].
  static String titleFor(String? routeName) {
    final _Target target = _resolve(routeName);
    final Demo? demo = target.demo;
    if (demo != null) return demoTitle(demo);
    final GameInfo? game = target.game;
    if (game != null) return game.pageTitle;
    return target.isSuika ? suikaTitle : homeTitle;
  }

  /// Builds the page for [settings]. Never returns null: unknown names fall
  /// back to the home page (and to its URL).
  static Route<dynamic> onGenerateRoute(RouteSettings settings) => _routeFor(_resolve(settings.name));

  /// The stack to start with when the app is opened on [initialRoute], e.g.
  /// from a shared link: the home page, with the linked page on top of it so
  /// that Back leads somewhere.
  static List<Route<dynamic>> onGenerateInitialRoutes(String initialRoute) {
    final _Target target = _resolve(initialRoute);
    return <Route<dynamic>>[_routeFor(const _Target.home()), if (!target.isHome) _routeFor(target)];
  }

  static Route<dynamic> _routeFor(_Target target) {
    final Demo? demo = target.demo;
    if (demo != null) {
      return MaterialPageRoute<void>(settings: RouteSettings(name: demo.route), builder: (_) => DemoPage(demo: demo));
    }
    final GameInfo? game = target.game;
    if (game != null) {
      return MaterialPageRoute<void>(settings: RouteSettings(name: game.route), builder: (_) => GamePage(info: game));
    }
    if (target.isSuika) {
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: suika),
        builder: (_) => Title(title: suikaTitle, color: const Color(0xFF0B0C14), child: const SuikaPage()),
      );
    }
    return MaterialPageRoute<void>(settings: const RouteSettings(name: home), builder: (_) => const HomeShell());
  }

  static _Target _resolve(String? routeName) {
    final Uri? uri = routeName == null ? null : Uri.tryParse(routeName);
    final List<String> segments = [
      for (final segment in uri?.pathSegments ?? const <String>[])
        if (segment.isNotEmpty) segment,
    ];
    if (segments.length == 2 && segments[0] == 'demo') {
      final Demo? demo = demoBySlug(segments[1].toLowerCase());
      if (demo != null) return _Target.demo(demo);
    }
    if (segments.length == 2 && segments[0] == 'game') {
      final GameInfo? game = gameBySlug(segments[1].toLowerCase());
      if (game != null && game.create != null) return _Target.game(game);
    }
    if (segments.length == 1 && segments[0] == 'suika') return const _Target.suika();
    return const _Target.home();
  }
}

class _Target {
  const _Target.home() : demo = null, game = null, isSuika = false;
  const _Target.suika() : demo = null, game = null, isSuika = true;
  const _Target.demo(Demo this.demo) : game = null, isSuika = false;
  const _Target.game(GameInfo this.game) : demo = null, isSuika = false;

  final Demo? demo;
  final GameInfo? game;
  final bool isSuika;

  bool get isHome => demo == null && game == null && !isSuika;
}

/// The home page in the layout that suits the screen: the wide landing page
/// on the web and on large screens, the compact one on phones.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context) {
    final bool wide = kIsWeb || MediaQuery.sizeOf(context).width >= 700;
    return Title(
      title: AppRoutes.homeTitle,
      color: const Color(0xFF0B0C14),
      child: wide ? const WebDemoHomePage() : const HomePage(),
    );
  }
}

/// Keeps the browser tab title in step with the page on top of the stack.
///
/// Each page sets its title when it is built (a `Title` widget); this
/// observer restores the title of the page underneath when one is popped.
class TitleObserver extends NavigatorObserver {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _apply(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _apply(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _apply(newRoute);

  void _apply(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    SystemChrome.setApplicationSwitcherDescription(
      ApplicationSwitcherDescription(label: AppRoutes.titleFor(route.settings.name), primaryColor: 0xFF0B0C14),
    );
  }
}
