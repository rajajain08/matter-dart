import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/app_routes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light),
    );
  }
  runApp(const MatterDartDemoApp());
}

/// The matter_dart demo gallery.
///
/// Every page has its own URL (see [AppRoutes]): `/` is the gallery,
/// `/demo/<slug>` a scene and `/suika` the game. On the web these are hash
/// URLs such as `https://matter-dart.vercel.app/#/demo/chain`, so a scene can
/// be linked to directly and the browser's Back button works.
class MatterDartDemoApp extends StatefulWidget {
  const MatterDartDemoApp({super.key, this.initialRoute});

  /// The route to open first. Null means the one in the browser's address
  /// bar (on the web) or the home page.
  final String? initialRoute;

  @override
  State<MatterDartDemoApp> createState() => _MatterDartDemoAppState();
}

class _MatterDartDemoAppState extends State<MatterDartDemoApp> {
  final TitleObserver _titleObserver = TitleObserver();

  @override
  Widget build(BuildContext context) {
    const scaffoldBg = Color(0xFF0B0C14);
    final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);

    return MaterialApp(
      title: AppRoutes.homeTitle,
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        scaffoldBackgroundColor: scaffoldBg,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF60A5FA),
          secondary: Color(0xFFF59E0B),
          surface: Color(0xFF14151F),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0.2),
        ),
        textTheme: base.textTheme.apply(
          bodyColor: const Color(0xFFE5E7EB),
          displayColor: Colors.white,
          fontFamily: kIsWeb ? 'DM Sans' : null,
        ),
      ),
      initialRoute: widget.initialRoute,
      onGenerateRoute: AppRoutes.onGenerateRoute,
      onGenerateInitialRoutes: AppRoutes.onGenerateInitialRoutes,
      navigatorObservers: <NavigatorObserver>[_titleObserver],
    );
  }
}
