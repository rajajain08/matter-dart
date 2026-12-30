import 'package:flutter/material.dart';

import '../core/demo.dart';
import '../core/scene_kit.dart';
import 'demo_preview.dart';

/// A home page tile: a live preview of the scene above its name and
/// description. Tapping it opens the scene at its own URL.
class DemoPreviewCard extends StatefulWidget {
  const DemoPreviewCard({super.key, required this.demo});

  final Demo demo;

  /// Height of the text block under the preview.
  static const double textHeight = 86;

  /// The height of a card that is [width] wide.
  static double heightFor(double width) => width / DemoPreview.layout.aspectRatio + textHeight;

  @override
  State<DemoPreviewCard> createState() => _DemoPreviewCardState();
}

class _DemoPreviewCardState extends State<DemoPreviewCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final Demo demo = widget.demo;
    final Color accent = demo.accent;
    final BorderRadius radius = BorderRadius.circular(16);

    return Semantics(
      button: true,
      label: '${demo.name} demo. ${demo.description}',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pushNamed(demo.route),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF12131C),
                borderRadius: radius,
                border: Border.all(color: accent.withValues(alpha: _hover ? 0.6 : 0.22)),
                boxShadow:
                    _hover
                        ? [BoxShadow(color: accent.withValues(alpha: 0.28), blurRadius: 24, spreadRadius: -4)]
                        : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: DemoPreview.layout.aspectRatio,
                    child: ColoredBox(color: kStageColor, child: DemoPreview(demo: demo, priority: _hover)),
                  ),
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [accent.withValues(alpha: _hover ? 0.20 : 0.13), accent.withValues(alpha: 0.03)],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(demo.icon, color: accent, size: 16),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    demo.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Flexible(
                              child: Text(
                                demo.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12, height: 1.3),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
