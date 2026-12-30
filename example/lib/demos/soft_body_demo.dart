import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF472B6);

/// Composites.softBody: blocks of jelly, each a grid of particles joined by
/// springs, fall through a field of pegs. The softer the springs, the more a
/// block wobbles and the more easily it squeezes through a gap.
final Demo softBodyDemo = Demo(
  slug: 'soft-body',
  name: 'Soft Bodies',
  description: 'Jelly blocks of particles and springs wobble and squeeze their way down through pegs',
  category: DemoCategory.composites,
  icon: Icons.bubble_chart_rounded,
  accent: _accent,
  sourceFile: 'soft_body_demo.dart',
  hint: 'Grab a block by a particle and stretch it: the pale ones are the softest',
  uses: ['Composites.softBody', 'Constraint.stiffness', 'Composite.remove', 'Composite.bodies'],
  build: _build,
  onSetup: _setup,
);

/// A kind of jelly: grid size, particle radius, spring stiffness and colour.
typedef _Jelly = ({int columns, int rows, double radius, double stiffness, Color color});

final List<_Jelly> _kinds = [
  // Wider than the gap between two pegs, but soft enough to be squeezed through by its own weight.
  (columns: 5, rows: 5, radius: 9, stiffness: 0.08, color: shade(_accent, 0.4)),
  // Five times as stiff: it bounces off the pegs like a rigid box, so it is small enough to fit between them.
  (columns: 3, rows: 3, radius: 10, stiffness: 0.4, color: shade(_accent, -0.3)),
  // A slab that drapes itself over a peg and slides off.
  (columns: 7, rows: 3, radius: 7, stiffness: 0.2, color: _accent),
];

const double _pegRadius = 20;
const double _pegSpacing = 120;

void _build(Composite world, math.Random rng) {
  final peg = BodyOptions(isStatic: true, render: solid(const Color(0xFF64748B), rim: 0));

  // Three rows of pegs, the middle one shifted by half a space. The gaps of
  // the outer rows, also those next to the side walls, are 80 wide. The pegs
  // are much bigger than a particle: a thin one would part the springs of
  // the softest block and pass right through it.
  final int perRow = (WorldDimensions.innerWidth / _pegSpacing).floor();
  for (int row = 0; row < 3; row++) {
    final int count = row.isOdd ? perRow - 1 : perRow;
    final double left = WorldDimensions.centerX - (count - 1) * _pegSpacing / 2;
    for (int i = 0; i < count; i++) {
      world.add(Bodies.circle(left + i * _pegSpacing, WorldDimensions.innerTop + 190 + row * 115, _pegRadius, peg));
    }
  }
}

void _setup(DemoContext ctx) {
  final blocks = <Composite>[];
  final restedFor = <Composite, int>{};
  final int limit = ctx.isPreview ? 2 : (ctx.layout.isWide ? 5 : 3);
  int dropped = 0;

  void drop() {
    final _Jelly kind = _kinds[dropped++ % _kinds.length];
    final double width = kind.columns * kind.radius * 2;
    final block = Composites.softBody(
      ctx.layout.innerLeft + 12 + ctx.rng.nextDouble() * (ctx.layout.innerWidth - width - 24),
      ctx.layout.innerTop + 8,
      kind.columns,
      kind.rows,
      0,
      0,
      true, // cross braces: without them the grid would shear flat, like cloth
      kind.radius,
      particleOptions: BodyOptions(friction: 0.02, render: solid(kind.color, rim: 0)),
      stiffness: kind.stiffness,
      render: rope(shade(kind.color, 0.35), lineWidth: 1.5),
    );
    blocks.add(block);
    restedFor[block] = 0;
    ctx.world.add(block);
  }

  drop();
  ctx.every(1.6, () {
    if (blocks.length < limit) drop();
  });

  // Twice a second, take away every block that has lain still for a while
  // (and is not in the user's hand), to make room for the next drop.
  ctx.every(0.5, () {
    for (final block in List<Composite>.of(blocks)) {
      final List<Body> particles = block.bodies;
      final double speed = particles.fold(0.0, (sum, particle) => sum + particle.speed) / particles.length;
      final bool atRest = speed < 0.15 && !particles.contains(ctx.draggedBody);
      restedFor[block] = atRest ? restedFor[block]! + 1 : 0;

      if (restedFor[block]! >= 3) {
        ctx.world.remove(block);
        blocks.remove(block);
        restedFor.remove(block);
      }
    }
  });
}
