import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFF54C5F8);

/// Flutter widgets as physical objects: every chip, card, avatar, button and
/// switch here is a real widget riding on a body through a `BodyWidget`. The
/// bodies themselves are not painted. The widgets stay live: the buttons
/// count their taps and the switches flip while they tumble.
///
/// The scene starts as a tidy wrap of widgets, lets it collapse, and every
/// few seconds flies each widget back to where it started.
final Demo physicsWidgetsDemo = Demo(
  slug: 'physics-widgets',
  name: 'Physics Widgets',
  description: 'Real Flutter widgets (chips, cards, working buttons) collapse into a pile and fly back together',
  category: DemoCategory.rendering,
  icon: Icons.widgets_rounded,
  accent: _accent,
  sourceFile: 'physics_widgets_demo.dart',
  hint: 'Drag the widgets, press a button, flip a switch. Tap empty space for another chip',
  uses: ['BodyWidget', 'PhysicsView.children', 'Body.userData', 'BodyRenderOptions.visible', 'Body.isSensor'],
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _update,
  onTap: _addChip,
  children: _children,
);

const List<(IconData, String, String)> _cards = [
  (Icons.bolt_rounded, 'matter_dart', '2D physics for Flutter'),
  (Icons.widgets_rounded, 'BodyWidget', 'Any widget on a body'),
  (Icons.touch_app_rounded, 'Still interactive', 'Taps reach the widgets'),
  (Icons.layers_rounded, 'PhysicsView', 'Bodies below, widgets above'),
  (Icons.sync_rounded, 'Every frame', 'Position and angle follow'),
  (Icons.back_hand_rounded, 'Drag anything', 'Then throw it'),
];

const List<(IconData, Color)> _avatars = [
  (Icons.person_rounded, Color(0xFF8B5CF6)),
  (Icons.rocket_launch_rounded, Color(0xFFF97316)),
  (Icons.pets_rounded, Color(0xFF10B981)),
  (Icons.star_rounded, Color(0xFFEAB308)),
  (Icons.favorite_rounded, Color(0xFFEC4899)),
  (Icons.music_note_rounded, Color(0xFF3B82F6)),
];

const List<String> _chipLabels = [
  'Engine', 'Bodies', 'Constraint', 'Composite', 'Query', 'Runner', 'Sleeping', 'Vector', 'Bounds', //
  'Collision', 'Events', 'Gravity', 'Friction', 'Bounce', 'Sensors', 'Raycast', 'Hinges', 'Springs',
];

const int _maxAddedChips = 12;

/// Every [_cycle] seconds the widgets spend [_tidyTime] seconds flying home.
const double _cycle = 11;
const double _tidyTime = 2;

/// The widgets of the scene: one `BodyWidget` for every body that carries a
/// widget in its `userData`. The key keeps each widget's state (a button's
/// count) with its body when the list changes.
List<BodyWidget> _children(DemoContext ctx) => [
  for (final body in ctx.world.bodies)
    if (body.userData case final Widget child) BodyWidget(key: ValueKey(body.id), body: body, child: child),
];

/// A body for [child]: exactly the widget's size, with the same rounded
/// corners, and invisible, so that only the widget is seen.
Body _carrier(double width, double height, double corner, Widget child) {
  return Bodies.rectangle(
    0,
    0,
    width,
    height,
    BodyOptions(
      chamfer: ChamferOptions(radius: [corner]),
      restitution: 0.25,
      friction: 0.4,
      render: BodyRenderOptions(visible: false),
      userData: SizedBox(width: width, height: height, child: child),
    ),
  );
}

Body _chip(String label) => _carrier(30 + label.length * 7.5, 32, 16, _Chip(label));

Body _card((IconData, String, String) card) => _carrier(200, 64, 12, _InfoCard(card.$1, card.$2, card.$3));

Body _button() => _carrier(132, 40, 20, const _CounterButton());

Body _switchTile() => _carrier(120, 48, 12, const _SwitchTile());

Body _logo() => _carrier(64, 64, 12, const _Tile(child: FlutterLogo(size: 40)));

Body _avatar((IconData, Color) avatar) {
  const double radius = 24;
  return Bodies.circle(
    0,
    0,
    radius,
    BodyOptions(
      restitution: 0.4,
      friction: 0.4,
      render: BodyRenderOptions(visible: false),
      userData: SizedBox.square(dimension: radius * 2, child: _Avatar(avatar.$1, avatar.$2)),
    ),
  );
}

void _build(Composite world, math.Random rng) {
  // The same handful of widgets over and over: twice on a phone, six times on a wide screen, and only twice in
  // the small card on the home page, where every one of them is a live widget.
  final int fitting = math.min(_cards.length, (WorldDimensions.innerWidth / 150).round());
  final int groups = WorldDimensions.isPreview ? math.min(2, fitting) : fitting;
  final items = <Body>[
    for (int g = 0; g < groups; g++) ...[
      _card(_cards[g]),
      _chip(_chipLabels[3 * g]),
      _chip(_chipLabels[3 * g + 1]),
      _avatar(_avatars[g]),
      g.isEven ? _button() : _switchTile(),
      _chip(_chipLabels[3 * g + 2]),
      if (g % 3 == 0) _logo(),
    ],
  ];

  // Lay the widgets out in rows, like a `Wrap`, and let gravity take it from there.
  const double gap = 10;
  double x = WorldDimensions.innerLeft + gap;
  double y = WorldDimensions.innerTop + 42;
  for (final item in items) {
    final double width = item.bounds.width;
    if (x + width > WorldDimensions.innerRight - gap) {
      x = WorldDimensions.innerLeft + gap;
      y += 70;
    }
    item
      ..setPosition(Vector(x + width / 2, y))
      ..setAngularVelocity((rng.nextDouble() - 0.5) * 0.06);
    world.add(item);
    x += width + gap;
  }
}

void _setup(DemoContext ctx) {
  // Where each widget started: its place in the layout.
  ctx.data['homes'] = {for (final body in ctx.world.bodies.where(_hasWidget)) body: body.position.clone()};

  // Toss one of the widgets (not the one in the user's hand) into the air every few seconds.
  ctx.every(2.4, delay: 3.2, () {
    final List<Body> carriers = [
      for (final body in ctx.world.bodies)
        if (_hasWidget(body) && !identical(body, ctx.draggedBody)) body,
    ];
    carriers[ctx.rng.nextInt(carriers.length)]
      ..setVelocity(Vector((ctx.rng.nextDouble() - 0.5) * 8, -13))
      ..setAngularVelocity((ctx.rng.nextDouble() - 0.5) * 0.3);
  });
}

bool _hasWidget(Body body) => body.userData is Widget;

void _update(DemoContext ctx, double delta) {
  final homes = ctx.data['homes']! as Map<Body, Vector>;
  final bool tidying = ctx.elapsed % _cycle > _cycle - _tidyTime;

  for (final MapEntry(key: body, value: home) in homes.entries) {
    // On its way home a widget is a sensor: it still reports collisions but
    // passes through everything, so the pile cannot hold it back.
    body.isSensor = tidying && !identical(body, ctx.draggedBody);
    if (!body.isSensor) continue;

    // Steer by velocity: a fraction of the remaining way, and of the
    // remaining turn back to upright, each step.
    final double turn = math.atan2(math.sin(-body.angle), math.cos(-body.angle));
    body
      ..setVelocity((home - body.position) * 0.07)
      ..setAngularVelocity(turn * 0.07);
  }
}

void _addChip(DemoContext ctx, Vector position) {
  final added = (ctx.data['added'] ??= <Body>[]) as List<Body>;
  final Body chip = _chip(_chipLabels[ctx.rng.nextInt(_chipLabels.length)])..setPosition(position);
  added.add(chip);
  ctx.world.add(chip);
  if (added.length > _maxAddedChips) ctx.world.remove(added.removeAt(0));

  // The set of widgets has changed: have Demo.children called again.
  ctx.markNeedsBuild();
}

class _Chip extends StatelessWidget {
  const _Chip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: shade(_accent, -0.7),
        shape: StadiumBorder(side: BorderSide(color: _accent.withValues(alpha: 0.8))),
      ),
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(color: Color(0xFFE0F2FE), fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// The dark rounded panel behind cards, switches and the logo.
class _Tile extends StatelessWidget {
  const _Tile({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF232739),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Center(child: child),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard(this.icon, this.title, this.subtitle);

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(icon, color: _accent, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.icon, this.color);

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: shade(color, 0.5), width: 2),
      ),
      child: Icon(icon, color: Colors.white, size: 26),
    );
  }
}

/// An ordinary stateful button. Its state lives in the widget tree as usual
/// and survives being thrown around.
class _CounterButton extends StatefulWidget {
  const _CounterButton();

  @override
  State<_CounterButton> createState() => _CounterButtonState();
}

class _CounterButtonState extends State<_CounterButton> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: () => setState(() => _taps++),
      style: FilledButton.styleFrom(
        backgroundColor: _accent,
        foregroundColor: const Color(0xFF0B2533),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        _taps == 0 ? 'Tap me' : 'Tapped $_taps×',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// A labelled `Switch` that works wherever it lands.
class _SwitchTile extends StatefulWidget {
  const _SwitchTile();

  @override
  State<_SwitchTile> createState() => _SwitchTileState();
}

class _SwitchTileState extends State<_SwitchTile> {
  bool _on = true;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _on ? 'On' : 'Off',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            Switch(
              value: _on,
              onChanged: (value) => setState(() => _on = value),
              activeTrackColor: _accent,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}
