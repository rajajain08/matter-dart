import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/demo.dart';
import '../core/scene_kit.dart';
import '../demos/demo_registry.dart';
import '../games/core/game_card.dart';
import '../games/games_registry.dart';
import 'demo_preview.dart';
import 'home_physics_background.dart';
import 'home_sections.dart';
import 'project_about.dart';

/// The landing page for the web and for large screens: pitch, install line
/// and links, a featured live scene, then the searchable gallery grouped by
/// category. Adapts from one phone-width column up to a 1280-wide layout.
class WebDemoHomePage extends StatefulWidget {
  const WebDemoHomePage({super.key});

  static const Key searchKey = Key('demo-search');

  @override
  State<WebDemoHomePage> createState() => _WebDemoHomePageState();
}

class _WebDemoHomePageState extends State<WebDemoHomePage> {
  static const double _maxContentWidth = 1280;

  final ScrollController _scroll = ScrollController();
  final GlobalKey _demosKey = GlobalKey();
  final HomePhysicsController _physics = HomePhysicsController();
  final TextEditingController _search = TextEditingController();
  String _query = '';
  DemoCategory? _category;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _scrollToDemos() {
    final BuildContext? target = _demosKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  static int _columnsForWidth(double width) {
    if (width >= 1100) return 4;
    if (width >= 800) return 3;
    return 2;
  }

  static double _gutter(double width) {
    if (width >= 1100) return 40;
    if (width >= 600) return 28;
    return 20;
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final double width = media.size.width;
    // Content sits in a centred column of at most 1280 px.
    final double side = math.max(_gutter(width), (width - _maxContentWidth) / 2 + _gutter(width));
    final List<Demo> demos = filterDemos(query: _query, category: _category);

    Widget boxed(Widget child, {double top = 0, double bottom = 0, Key? key}) {
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(side, top, side, bottom),
        sliver: SliverToBoxAdapter(child: KeyedSubtree(key: key, child: child)),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0F1020), Color(0xFF0B0C14), Color(0xFF12182A)],
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.85, -0.35),
                  radius: 1.15,
                  colors: [Color(0x1F60A5FA), Color(0x0060A5FA)],
                ),
              ),
            ),
          ),
          Positioned.fill(child: HomePhysicsBackground(controller: _physics, maxBodies: width < 600 ? 10 : 20)),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  scrollbars: width >= 700,
                  dragDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: LivePreviewArea(
                  // How many card previews may simulate at once (the featured one counts).
                  maxActive: width >= 900 ? 5 : 2,
                  child: CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      boxed(_TopBar(onDemos: _scrollToDemos), top: media.padding.top + 16, bottom: 8),
                      boxed(
                        _Hero(onBrowse: _scrollToDemos, onDropShapes: () => _physics.spawnBurst(count: 6)),
                        top: 16,
                        bottom: 20,
                      ),
                      boxed(GamesSection(games: gamesRegistry), bottom: 12),
                      boxed(
                        key: _demosKey,
                        top: 16,
                        _GalleryToolbar(
                          controller: _search,
                          shown: demos.length,
                          category: _category,
                          onQuery: (value) => setState(() => _query = value),
                          onCategory: (value) => setState(() => _category = value),
                        ),
                      ),
                      if (demos.isEmpty)
                        SliverToBoxAdapter(child: NoDemosFound(query: _query))
                      else
                        ...demoSectionSlivers(
                          demos: demos,
                          sidePadding: side,
                          spacing: width >= 600 ? 16 : 12,
                          columnsFor: _columnsForWidth,
                        ),
                      boxed(const HomeFooter(), top: 40, bottom: 48),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onDemos});

  final VoidCallback onDemos;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool roomy = constraints.maxWidth >= 760;
        return Row(
          children: [
            const ProjectLogo(size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Scales down rather than overflowing on the narrowest phones.
                  const FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ProjectAbout.packageName,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        SizedBox(width: 8),
                        VersionPill(),
                      ],
                    ),
                  ),
                  const Text(
                    ProjectAbout.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0x80FFFFFF), fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (roomy) ...[
              _NavLink(label: 'Demos', onPressed: onDemos),
              _NavLink(label: 'pub.dev', onPressed: () => openUrl(context, ProjectAbout.pubUrl)),
              _NavLink(label: 'API docs', onPressed: () => openUrl(context, ProjectAbout.docsUrl)),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                backgroundColor: const Color(0xFF1F2937),
                foregroundColor: Colors.white,
              ),
              onPressed: () => openUrl(context, ProjectAbout.repoUrl),
              icon: const Icon(Icons.star_rounded, size: 18, color: Color(0xFFFBBF24)),
              label: const Text('GitHub'),
            ),
          ],
        );
      },
    );
  }
}

class _NavLink extends StatelessWidget {
  const _NavLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        foregroundColor: kHomeBlueSoft,
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onBrowse, required this.onDropShapes});

  final VoidCallback onBrowse;
  final VoidCallback onDropShapes;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool wide = constraints.maxWidth >= 900;
        final CrossAxisAlignment cross = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
        final TextAlign align = wide ? TextAlign.left : TextAlign.center;
        final WrapAlignment wrap = wide ? WrapAlignment.start : WrapAlignment.center;

        final Widget pitch = Column(
          crossAxisAlignment: cross,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '2D rigid-body physics for Flutter',
              textAlign: align,
              style: TextStyle(
                color: Colors.white,
                fontSize: wide ? 38 : 27,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Text(
                'A Dart port of Matter.js. ${ProjectAbout.summary}',
                textAlign: align,
                style: TextStyle(color: const Color(0xB3FFFFFF), fontSize: wide ? 15 : 13.5, height: 1.5),
              ),
            ),
            const SizedBox(height: 18),
            const InstallLine(),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: wrap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: onBrowse,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    backgroundColor: kHomeBlue,
                    foregroundColor: const Color(0xFF0B0C14),
                  ),
                  child: Text(
                    'Browse ${demoRegistry.length} demos',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const ProjectLinks(),
                TextButton.icon(
                  onPressed: onDropShapes,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Drop shapes'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: kHomeBlueSoft),
                ),
              ],
            ),
            // On narrow screens the live scene comes next instead: it says more than a list of features.
            if (wide) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: wrap,
                children: [for (final text in ProjectAbout.highlights) _Highlight(text)],
              ),
            ],
          ],
        );

        final Demo featured = demoBySlug('wrecking-ball') ?? demoRegistry.first;
        final Widget showcase = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 560 : 460),
          child: _FeaturedDemo(demo: featured),
        );

        if (!wide) {
          return Column(mainAxisSize: MainAxisSize.min, children: [pitch, const SizedBox(height: 24), showcase]);
        }
        return Row(
          children: [Expanded(flex: 11, child: pitch), const SizedBox(width: 32), Expanded(flex: 9, child: showcase)],
        );
      },
    );
  }
}

class _Highlight extends StatelessWidget {
  const _Highlight(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x0FFFFFFF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Text(text, style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 11.5)),
    );
  }
}

/// A large live scene in the hero: the first thing a visitor sees moving.
class _FeaturedDemo extends StatelessWidget {
  const _FeaturedDemo({required this.demo});

  final Demo demo;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      label: 'Featured demo: ${demo.name}. ${demo.description}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pushNamed(demo.route),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(color: demo.accent.withValues(alpha: 0.22), blurRadius: 40, spreadRadius: -8),
                const BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 12)),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Container(
                color: kStageColor,
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: demo.accent.withValues(alpha: 0.35)),
                ),
                child: AspectRatio(
                  aspectRatio: DemoPreview.layout.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DemoPreview(demo: demo, priority: true),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 10,
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(color: Color(0xFF34D399), shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'Live: ${demo.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const Text(
                              'Open',
                              style: TextStyle(color: kHomeBlueSoft, fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 18, color: kHomeBlueSoft),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Heading of the gallery with the search field and the category filter.
class _GalleryToolbar extends StatelessWidget {
  const _GalleryToolbar({
    required this.controller,
    required this.shown,
    required this.category,
    required this.onQuery,
    required this.onCategory,
  });

  final TextEditingController controller;
  final int shown;
  final DemoCategory? category;
  final ValueChanged<String> onQuery;
  final ValueChanged<DemoCategory?> onCategory;

  @override
  Widget build(BuildContext context) {
    final int total = demoRegistry.length;
    final Widget heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Interactive demos',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4),
        ),
        const SizedBox(height: 3),
        Text(
          shown == total
              ? '$total scenes, each one a small file. Open one to drag things around.'
              : 'Showing $shown of $total scenes',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0x80FFFFFF), fontSize: 13),
        ),
      ],
    );

    final Widget search = SizedBox(
      height: 42,
      child: TextField(
        key: WebDemoHomePage.searchKey,
        controller: controller,
        onChanged: onQuery,
        style: const TextStyle(color: Colors.white, fontSize: 13.5),
        cursorColor: kHomeBlue,
        decoration: InputDecoration(
          hintText: 'Search: chain, bounce, Constraint…',
          hintStyle: const TextStyle(color: Color(0x66FFFFFF), fontSize: 13.5),
          prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0x80FFFFFF)),
          suffixIcon:
              controller.text.isEmpty
                  ? null
                  : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded, size: 16, color: Color(0x99FFFFFF)),
                    onPressed: () {
                      controller.clear();
                      onQuery('');
                    },
                  ),
          filled: true,
          fillColor: const Color(0xB30B0C14),
          contentPadding: EdgeInsets.zero,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0x24FFFFFF)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kHomeBlue),
          ),
        ),
      ),
    );

    final Widget filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterChip(label: 'All', selected: category == null, onTap: () => onCategory(null)),
          for (final item in demoCategories)
            _FilterChip(label: item.label, selected: category == item, onTap: () => onCategory(item)),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool wide = constraints.maxWidth >= 720;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [Expanded(child: heading), const SizedBox(width: 16), SizedBox(width: 300, child: search)],
              )
            else ...[
              heading,
              const SizedBox(height: 12),
              search,
            ],
            const SizedBox(height: 12),
            filters,
          ],
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? kHomeBlue.withValues(alpha: 0.22) : const Color(0x0FFFFFFF),
        shape: StadiumBorder(
          side: BorderSide(color: selected ? kHomeBlue.withValues(alpha: 0.7) : const Color(0x1FFFFFFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : const Color(0xB3FFFFFF),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
