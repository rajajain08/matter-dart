import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/demo.dart';
import '../demos/demo_registry.dart';
import 'demo_preview_card.dart';
import 'project_about.dart';

/// Pieces shared by the phone home page and the wide web home page.

const Color kHomeBlue = Color(0xFF60A5FA);
const Color kHomeBlueSoft = Color(0xFF93C5FD);

/// Opens [url] outside the app, with a snack bar if that fails.
Future<void> openUrl(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  bool opened = false;
  try {
    opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } on Exception {
    opened = false;
  }
  if (!opened) messenger?.showSnackBar(SnackBar(content: Text('Could not open $url')));
}

/// The scenes matching a search [query] (name, description, category and
/// API names) and an optional [category], in registry order.
List<Demo> filterDemos({String query = '', DemoCategory? category}) {
  final List<String> words = query.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
  return <Demo>[
    for (final demo in demoRegistry)
      if (category == null || demo.category == category)
        if (words.every(_haystack(demo).contains)) demo,
  ];
}

String _haystack(Demo demo) {
  return '${demo.name} ${demo.slug} ${demo.description} ${demo.category.label} ${demo.uses.join(' ')}'.toLowerCase();
}

/// The gallery as slivers: for every category that has a scene in [demos], a
/// heading followed by a grid of preview cards.
///
/// [sidePadding] is the empty space left and right of the content;
/// [columnsFor] maps the content width to a column count.
List<Widget> demoSectionSlivers({
  required List<Demo> demos,
  required double sidePadding,
  required int Function(double width) columnsFor,
  double spacing = 14,
}) {
  return <Widget>[
    for (final category in DemoCategory.values)
      if (demos.any((demo) => demo.category == category)) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(sidePadding, 22, sidePadding, 12),
          sliver: SliverToBoxAdapter(
            child: CategoryHeader(category: category, count: demos.where((demo) => demo.category == category).length),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: sidePadding),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final List<Demo> section = [
                for (final demo in demos)
                  if (demo.category == category) demo,
              ];
              final int columns = columnsFor(constraints.crossAxisExtent);
              final double cardWidth = (constraints.crossAxisExtent - spacing * (columns - 1)) / columns;
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: spacing,
                  crossAxisSpacing: spacing,
                  mainAxisExtent: DemoPreviewCard.heightFor(cardWidth),
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => DemoPreviewCard(key: ValueKey<String>(section[index].slug), demo: section[index]),
                  childCount: section.length,
                ),
              );
            },
          ),
        ),
      ],
  ];
}

/// Heading of one gallery section: name, scene count and what it covers.
class CategoryHeader extends StatelessWidget {
  const CategoryHeader({super.key, required this.category, required this.count});

  final DemoCategory category;
  final int count;

  @override
  Widget build(BuildContext context) {
    final Widget title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(color: kHomeBlue, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            category.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(8)),
          child: Text(
            '$count',
            style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
    final Widget blurb = Text(
      category.blurb,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Color(0x73FFFFFF), fontSize: 12.5),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // On a phone the description goes under the title instead of beside it.
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, Padding(padding: const EdgeInsets.only(left: 14, top: 3), child: blurb)],
          );
        }
        return Row(
          children: [Flexible(flex: 3, child: title), const SizedBox(width: 12), Expanded(flex: 2, child: blurb)],
        );
      },
    );
  }
}

/// The `flutter pub add matter_dart` line with a copy button.
class InstallLine extends StatefulWidget {
  const InstallLine({super.key});

  static const Key copyKey = Key('install-copy');

  @override
  State<InstallLine> createState() => _InstallLineState();
}

class _InstallLineState extends State<InstallLine> {
  bool _copied = false;
  Timer? _revert;

  @override
  void dispose() {
    _revert?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(const ClipboardData(text: ProjectAbout.installCommand));
    if (!mounted) return;
    setState(() => _copied = true);
    _revert?.cancel();
    _revert = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: const Color(0xCC0B0C14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(r'$', style: TextStyle(color: Color(0x73FFFFFF), fontSize: 13.5, fontFamily: 'monospace')),
          const SizedBox(width: 8),
          const Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                ProjectAbout.installCommand,
                maxLines: 1,
                style: TextStyle(color: Colors.white, fontSize: 13.5, fontFamily: 'monospace'),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            key: InstallLine.copyKey,
            onPressed: _copy,
            tooltip: _copied ? 'Copied' : 'Copy install command',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              _copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 17,
              color: _copied ? const Color(0xFF34D399) : kHomeBlueSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small outlined link: pub.dev, API docs, GitHub.
class LinkChip extends StatelessWidget {
  const LinkChip({super.key, required this.icon, required this.label, required this.url, this.iconColor});

  final IconData icon;
  final String label;
  final String url;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x14FFFFFF),
      shape: const StadiumBorder(side: BorderSide(color: Color(0x24FFFFFF))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openUrl(context, url),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: iconColor ?? kHomeBlueSoft),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(width: 4),
              const Icon(Icons.open_in_new_rounded, size: 11, color: Color(0x80FFFFFF)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The three places to go next: the package page, the API reference and the
/// source repository.
class ProjectLinks extends StatelessWidget {
  const ProjectLinks({super.key, this.alignment = WrapAlignment.start});

  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: alignment,
      children: const [
        LinkChip(icon: Icons.inventory_2_rounded, label: 'pub.dev', url: ProjectAbout.pubUrl),
        LinkChip(icon: Icons.menu_book_rounded, label: 'API docs', url: ProjectAbout.docsUrl),
        LinkChip(icon: Icons.star_rounded, label: 'GitHub', url: ProjectAbout.repoUrl, iconColor: Color(0xFFFBBF24)),
      ],
    );
  }
}

/// The version badge next to the package name.
class VersionPill extends StatelessWidget {
  const VersionPill({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: kHomeBlue.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: kHomeBlue.withValues(alpha: 0.4)),
      ),
      child: const Text(
        'v${ProjectAbout.version}',
        style: TextStyle(
          color: kHomeBlueSoft,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// The gradient logo tile.
class ProjectLogo extends StatelessWidget {
  const ProjectLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [kHomeBlue, Color(0xFF8B5CF6)]),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: [BoxShadow(color: kHomeBlue.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Icon(Icons.science_rounded, color: Colors.white, size: size * 0.55),
    );
  }
}

/// Shown when a search matches nothing.
class NoDemosFound extends StatelessWidget {
  const NoDemosFound({super.key, required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        children: [
          const Icon(Icons.search_off_rounded, color: Color(0x73FFFFFF), size: 32),
          const SizedBox(height: 10),
          Text(
            'No demo matches "$query"',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// Closing line of the home pages: licence, credits and links.
class HomeFooter extends StatelessWidget {
  const HomeFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Divider(color: Color(0x14FFFFFF)),
        const SizedBox(height: 16),
        const Text(
          '${ProjectAbout.packageName} ${ProjectAbout.version} · MIT licence · a Dart port of Matter.js\n'
          'Every scene on this page is a small file you can copy.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0x73FFFFFF), fontSize: 12.5, height: 1.5),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: const [
            LinkChip(icon: Icons.inventory_2_rounded, label: 'pub.dev', url: ProjectAbout.pubUrl),
            LinkChip(icon: Icons.menu_book_rounded, label: 'API docs', url: ProjectAbout.docsUrl),
            LinkChip(icon: Icons.code_rounded, label: 'GitHub', url: ProjectAbout.repoUrl),
            LinkChip(icon: Icons.smart_toy_rounded, label: 'llms.txt', url: '${ProjectAbout.siteUrl}/llms.txt'),
          ],
        ),
      ],
    );
  }
}
