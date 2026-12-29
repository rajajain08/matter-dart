import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFF472B6);

/// Rag dolls: eleven bodies each, held together by ten hinges (neck,
/// shoulders, elbows, hips and knees).
///
/// A hinge pins a point on one body to a point on another. Elbows, knees,
/// hips and the neck have stops (minAngle and maxAngle), so a knee bends
/// backwards only and a head cannot loll right round. The parts of one doll share a negative collision
/// group, so they pass through each other but hit everything else. Three
/// weak springs keep the head up and the legs from folding into the body.
/// The dolls tumble through a field of pegs and are dropped again once they
/// lie still.
final Demo ragdollDemo = Demo(
  slug: 'ragdoll',
  name: 'Rag Doll',
  description: 'Limbs pinned together at the joints tumble through pegs',
  category: DemoCategory.constraints,
  icon: Icons.accessibility_new_rounded,
  accent: _accent,
  sourceFile: 'ragdoll_demo.dart',
  hint: 'Drag a doll by any limb, or tap to drop one there',
  uses: [
    'Constraint.hinge',
    'Constraint.minAngle',
    'Constraint.maxAngle',
    'Body.nextGroup',
    'CollisionFilter.group',
    'Composite.rotate',
  ],
  // Ten joints in a tree: a few more passes keep hands and feet attached
  // when a doll is whipped around.
  constraintIterations: 6,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _respawnResting,
  onTap: _dropAtTap,
);

/// How long a doll may lie still before it is dropped again, in steps.
const int _restSteps = 90;

/// How long a doll may lie still before it goes limp, in steps.
const int _limpSteps = 12;

/// Label of the weak springs that hold a doll's pose.
const String _toneLabel = 'tone';

int get _dollCount => WorldDimensions.isWide ? 3 : 2;

void _build(Composite world, math.Random rng) {
  // Three staggered rows of pegs, spaced so that a doll fits between them.
  final peg = BodyOptions(isStatic: true, render: solid(const Color(0xFF64748B), rim: 0));
  final int columns = (WorldDimensions.innerWidth / 160).floor();
  final double top = WorldDimensions.innerTop + 230;
  for (int row = 0; row < 3; row++) {
    final int count = row.isOdd ? columns - 1 : columns;
    final double rowLeft = WorldDimensions.centerX - (count - 1) * 80;
    for (int i = 0; i < count; i++) {
      world.add(Bodies.circle(rowLeft + i * 160, top + row * 125, row.isOdd ? 24 : 18, peg));
    }
  }
}

void _setup(DemoContext ctx) {
  ctx.data['dolls'] = List<_Doll?>.filled(_dollCount, null);

  // The dolls enter one after another.
  final int count = ctx.isPreview ? 1 : _dollCount;
  for (int i = 0; i < count; i++) {
    ctx.after(i * 1.3, () => _drop(ctx, i));
  }
}

/// Replaces doll number [index] with a fresh one at [at], or above the pegs
/// in its own lane.
void _drop(DemoContext ctx, int index, [Vector? at]) {
  final dolls = ctx.data['dolls']! as List<_Doll?>;
  final _Doll? old = dolls[index];
  if (old != null) ctx.world.remove(old.parts);

  final double lane = ctx.layout.innerLeft + ctx.layout.innerWidth * (index + 0.5) / _dollCount;
  final Vector position = at ?? Vector(lane + (ctx.rng.nextDouble() - 0.5) * 60, ctx.layout.innerTop + 75);
  final List<Color> colors = [_accent, shade(_accent, 0.4), shade(_accent, -0.3)];
  final Composite parts = _buildDoll(position.x, position.y, colors[index % colors.length]);

  // Tip it over a little, so that no two falls are the same.
  parts.rotate((ctx.rng.nextDouble() - 0.5) * 1.6, position);

  ctx.world.add(parts);
  dolls[index] = _Doll(parts);
}

/// Drops a doll again once its torso has stayed in one place for a while.
///
/// Rest is judged by distance moved, not by `Body.speed`: in a doll lying in
/// a strained pose the joints push its parts into the floor on every step
/// and the floor pushes them back out, which reads as speed although nothing
/// moves.
void _respawnResting(DemoContext ctx, double delta) {
  final dolls = ctx.data['dolls']! as List<_Doll?>;

  for (int i = 0; i < dolls.length; i++) {
    final _Doll? doll = dolls[i];
    if (doll == null) continue;
    final bool moved = Vector.distance(doll.torso.position, doll.restedAt) > 3;
    if (moved || doll.parts.bodies.contains(ctx.draggedBody)) {
      doll.restedAt = doll.torso.position.clone();
      doll.stillFor = 0;
    } else {
      doll.stillFor++;
    }

    // A doll that has stopped goes limp: its pose springs are taken out.
    // They are rarely relaxed in a doll lying on the floor, and a spring that
    // stays strained keeps pushing the parts into the floor, so that the doll
    // creeps along and never settles.
    if (doll.stillFor == _limpSteps) {
      final springs = doll.parts.constraints.where((constraint) => constraint.label == _toneLabel).toList();
      springs.forEach(doll.parts.remove);
    }

    if (doll.stillFor > _restSteps) _drop(ctx, i);
  }
}

/// A tap drops the doll that has been lying still the longest at the tap.
void _dropAtTap(DemoContext ctx, Vector position) {
  final dolls = ctx.data['dolls']! as List<_Doll?>;
  int pick = dolls.indexOf(null);
  if (pick < 0) {
    pick = 0;
    for (int i = 1; i < dolls.length; i++) {
      if (dolls[i]!.stillFor > dolls[pick]!.stillFor) pick = i;
    }
    if (dolls[pick]!.parts.bodies.contains(ctx.draggedBody)) return;
  }
  _drop(ctx, pick, position);
}

/// A doll in play, and how long it has been lying where it is.
class _Doll {
  _Doll(this.parts) : restedAt = parts.bodies.first.position.clone();

  final Composite parts;

  /// Where the torso was when it last moved noticeably.
  Vector restedAt;

  /// Steps since then.
  int stillFor = 0;

  /// [_buildDoll] adds the torso first.
  Body get torso => parts.bodies.first;
}

/// Builds a doll whose torso is centred on ([x], [y]).
Composite _buildDoll(double x, double y, Color color) {
  // Bodies sharing a negative group never collide with each other: without
  // it the overlapping limbs would push each other apart at the joints.
  final filter = CollisionFilter(group: Body.nextGroup(true));

  Body limb(double dx, double dy, double width, double height, Color fill) {
    return Bodies.rectangle(
      x + dx,
      y + dy,
      width,
      height,
      BodyOptions(
        collisionFilter: filter,
        friction: 0.05,
        frictionAir: 0.02,
        chamfer: ChamferOptions(radius: [width * 0.4]),
        render: solid(fill),
      ),
    );
  }

  final Color skin = shade(color, 0.35);
  final Color sleeve = shade(color, -0.2);

  final torso = limb(0, 0, 32, 50, color);
  final head = Bodies.circle(
    x,
    y - 40,
    14,
    BodyOptions(collisionFilter: filter, friction: 0.05, frictionAir: 0.02, render: solid(skin)),
  );
  final doll = Composite(label: 'Rag Doll')..add([torso, head]);

  /// Hinges [b] to [a] at a point given relative to the torso centre. [b] may turn from [min] to [max] radians
  /// away from the pose the doll is built in (clockwise is positive): joints that bend one way only.
  void pin(Body a, Body b, double dx, double dy, {double? min, double? max}) {
    doll.add(
      Constraint.hinge(
        bodyA: a,
        bodyB: b,
        anchor: Vector(x + dx, y + dy),
        minAngle: min,
        maxAngle: max,
        stiffness: 0.9,
        render: rope(shade(color, 0.7), lineWidth: 2),
      ),
    );
  }

  /// A weak, invisible spring from the torso to [part], relaxed in the pose
  /// the doll is built in. Like muscle tone, it lets the doll fold under load
  /// and straightens it out again afterwards. It starts [dx] to the side of
  /// the torso centre, in line with the limb it holds straight.
  void tone(Body part, double dx) {
    doll.add(
      Constraint(
        bodyA: torso,
        pointA: Vector(dx, 0),
        bodyB: part,
        label: _toneLabel,
        stiffness: 0.04,
        damping: 0.1,
        render: ConstraintRenderOptions(visible: false),
      ),
    );
  }

  pin(torso, head, 0, -26, min: -0.7, max: 0.7); // the neck nods to either side, and no further
  tone(head, 0);

  // An arm and a leg on each side: side is -1 for the left, 1 for the right.
  for (final double side in const [-1.0, 1.0]) {
    final upperArm = limb(side * 11, -8, 10, 30, sleeve);
    final lowerArm = limb(side * 11, 16, 9, 28, skin);
    final upperLeg = limb(side * 8, 37, 12, 34, sleeve);
    final lowerLeg = limb(side * 8, 65, 11, 32, skin);
    doll.add([upperArm, lowerArm, upperLeg, lowerLeg]);

    pin(torso, upperArm, side * 11, -19); // shoulder: turns all the way round
    // An elbow folds the forearm up in front of the doll and a knee folds the shin up behind it, never the other
    // way. The doll faces to its right, so "in front" is anticlockwise for the hanging forearm.
    pin(upperArm, lowerArm, side * 11, 4, min: -2.5, max: 0); // elbow
    pin(torso, upperLeg, side * 8, 23, min: -1.9, max: 0.7); // hip
    pin(upperLeg, lowerLeg, side * 8, 51, min: 0, max: 2.4); // knee
    tone(lowerLeg, side * 8);
  }

  return doll;
}
