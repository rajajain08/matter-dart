import 'package:flutter/material.dart';

import '../demos/demo_registry.dart';
import '../games/core/game_card.dart';
import '../games/games_registry.dart';
import 'demo_preview.dart';
import 'home_physics_background.dart';
import 'home_sections.dart';
import 'project_about.dart';

/// The gallery home page for phones: what the package is, how to install
/// it, and every scene as a live preview card, grouped by category.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final HomePhysicsController _physics = HomePhysicsController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: HomePhysicsBackground(controller: _physics, maxBodies: 14)),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x590B0C14), Color(0xB30B0C14)],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: LivePreviewArea(
              // Two scenes simulating at once is plenty on a phone.
              maxActive: 2,
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _Header(onAddShapes: () => _physics.spawnBurst(count: 5))),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    sliver: SliverToBoxAdapter(child: GamesSection(games: gamesRegistry)),
                  ),
                  ...demoSectionSlivers(
                    demos: demoRegistry,
                    sidePadding: 20,
                    spacing: 12,
                    columnsFor: (width) => width >= 520 ? 3 : 2,
                  ),
                  const SliverPadding(
                    padding: EdgeInsets.fromLTRB(20, 32, 20, 40),
                    sliver: SliverToBoxAdapter(child: HomeFooter()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onAddShapes});

  final VoidCallback onAddShapes;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ProjectLogo(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text(
                            ProjectAbout.packageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              height: 1.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const VersionPill(),
                      ],
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      ProjectAbout.tagline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Drop shapes into the background',
                child: Material(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onAddShapes,
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.add_rounded, color: kHomeBlueSoft, size: 22),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            '${ProjectAbout.pitch} ${ProjectAbout.summary}',
            style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 14),
          const InstallLine(),
          const SizedBox(height: 12),
          const ProjectLinks(),
        ],
      ),
    );
  }
}
