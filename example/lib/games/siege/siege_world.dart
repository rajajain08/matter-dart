import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';

/// Sizes and places of the Siege world, in world units (y grows downwards).
abstract final class SiegeWorld {
  /// The playfield runs from x = 0 to [width]. A stone that flies out of it is gone.
  static const double width = 700;

  /// Height of the ground's surface. Everything is built upwards from here.
  static const double groundY = 600;

  /// The highest line the camera always shows. A stone that climbs above it pushes it up, and the view zooms out.
  static const double skyY = 180;

  /// Gravity in world units per step squared: the engine's default (0.001 per ms²) times a 1/60 s step, squared.
  static const double gravityPerStep = 0.001 * (1000 / 60) * (1000 / 60);

  /// Colour of the stones the player slings (the game's accent).
  static const Color stoneColor = Color(0xFFF87171);

  /// Colour of the crystals.
  static const Color crystalColor = Color(0xFF67E8F9);

  /// Colour of the fixed ledges of bedrock in some strongholds.
  static const Color bedrockColor = Color(0xFF2D3044);

  /// The ground: one thick static slab, much wider than the playfield so that rubble can roll off screen. The
  /// painter draws it, as far down as the view goes.
  ///
  /// It is 200 thick because the engine has no continuous collision detection: a thin floor could be crossed in one
  /// step by a piece falling at full speed. (A static body always has friction 1, so what slides on the ground
  /// slides with its own friction: a contact uses the smaller of the two.)
  static Body ground() {
    return Bodies.rectangle(
      width / 2,
      groundY + 100,
      width + 1200,
      200,
      BodyOptions(isStatic: true, label: 'ground', render: BodyRenderOptions(visible: false)),
    );
  }

  /// A fixed ledge of bedrock: [w] wide and [h] tall, its lower left corner at x = [left], [up] above the ground.
  static Body ledge(double left, double up, double w, double h) {
    return Bodies.rectangle(
      left + w / 2,
      groundY - up - h / 2,
      w,
      h,
      BodyOptions(isStatic: true, label: 'ledge', render: solid(bedrockColor)),
    );
  }

  /// A crystal standing with its base centred on x = [x], [up] above the ground.
  ///
  /// The outline is a quartz point: a flat base to stand on and a tip. `Bodies.fromVertices` puts the centre of
  /// mass, not the middle of the outline, on the given point, so the body is created first and then moved until
  /// its bounds sit on the base line.
  static Body crystal(double x, double up) {
    final Body body = Bodies.fromVertices(
      x,
      0,
      [Vector(-10, 15), Vector(10, 15), Vector(10, -5), Vector(0, -17), Vector(-10, -5)],
      // Light and grippy: it rides along when its perch moves, and anything heavy that lands on it wins.
      BodyOptions(
        label: 'crystal',
        density: 0.0008,
        friction: 0.7,
        render: BodyRenderOptions(
          fillStyle: crystalColor.withValues(alpha: 0.42),
          strokeStyle: crystalColor,
          lineWidth: 1.5,
        ),
      ),
    );
    body.translate(Vector(0, groundY - up - body.bounds.max.y));
    return body;
  }
}

/// What a piece of a stronghold is made of. The materials differ only in the numbers the engine cares about:
/// weight, grip and bounce.
enum BlockMaterial {
  /// Light, a little springy: one good hit sends it flying.
  wood(density: 0.0006, friction: 0.5, restitution: 0.1, color: Color(0xFFD6A46C)),

  /// More than four times the weight of wood, and grippy: a wall of it shrugs off a glancing stone.
  granite(density: 0.0026, friction: 0.8, restitution: 0, color: Color(0xFF7C89A3));

  const BlockMaterial({required this.density, required this.friction, required this.restitution, required this.color});

  /// Mass per unit area. The engine's default is 0.001.
  final double density;

  /// Kinetic friction. A contact uses the smaller value of its two bodies.
  final double friction;

  /// Bounciness. A contact uses the larger value of its two bodies.
  final double restitution;

  /// Fill colour of the pieces.
  final Color color;

  /// A block of this material, [w] wide and [h] tall, centred on ([x], [y]).
  Body block(double x, double y, double w, double h) {
    return Bodies.rectangle(
      x,
      y,
      w,
      h,
      BodyOptions(
        label: name,
        density: density,
        friction: friction,
        // Static friction is what keeps a leaning tower leaning instead of sliding apart.
        frictionStatic: 0.9,
        restitution: restitution,
        render: solid(color),
      ),
    );
  }
}

/// The sling: a fixed anchor, a stone, and the elastic between them.
///
/// The elastic is a real [Constraint] of zero rest length and very low stiffness. Pulled back and let go, it
/// accelerates the stone towards the anchor for a few steps, and the game cuts it when the stone gets there. Nothing
/// sets the stone's velocity by hand, so the launch is whatever the engine makes of the pull.
///
/// To show the player where a pull will send the stone, the sling replays the launch in a private engine holding
/// nothing but a stone and an elastic ([flight]). The engine is deterministic, so the real stone follows the same
/// path exactly until it hits something.
class Sling {
  /// Measures the sling once, with a level pull of full length.
  Sling() {
    final List<Vector> path = flight(Vector(-maxPull, 0), steps: 2);
    // Verlet: the velocity is the distance covered in the last step.
    speedPerPull = (path[1].x - path[0].x) / maxPull;
    sag = path[1].y - path[0].y;
    muzzleDrop = path[0].y - anchorY;
  }

  /// Where the elastic is fixed.
  static const double anchorX = 125, anchorY = 452;

  /// The longest pull, in world units.
  static const double maxPull = 96;

  /// A pull shorter than this is not a shot: letting go just drops the stone back into the sling.
  static const double minPull = 14;

  /// The launch direction may point from this far below the horizon...
  static const double minAngle = -15;

  /// ...to this far above it, in degrees.
  static const double maxAngle = 85;

  /// Radius of a stone.
  static const double stoneRadius = 13;

  /// Stiffness of the elastic. At 0.005 the stone needs nine steps to reach the anchor: long enough to see the
  /// elastic work, and a full pull launches at about 16 units per step, well under `Body.maxVelocity` (25).
  static const double stiffness = 0.005;

  /// The elastic lets go after this many steps at the latest. An elastic this soft cannot lift a stone that was
  /// pulled only a little, straight down, back up to the anchor: without the limit it would hang there for ever.
  static const int maxLaunchSteps = 30;

  /// Launch speed gained per unit of pull. The elastic is a linear spring, so speed is proportional to pull.
  late final double speedPerPull;

  /// Downward speed that gravity adds while the elastic is still accelerating the stone.
  late final double sag;

  /// How far below the anchor a stone is when the elastic lets go of it.
  late final double muzzleDrop;

  /// The anchor as a vector.
  static Vector get anchor => Vector(anchorX, anchorY);

  /// A stone centred on [at].
  static Body createStone(Vector at) {
    return Bodies.circle(
      at.x,
      at.y,
      stoneRadius,
      BodyOptions(
        label: 'stone',
        // Four times the default density: a stone weighs about as much as two wooden blocks.
        density: 0.004,
        friction: 0.5,
        restitution: 0.25,
        // No air drag in flight, so the path is a clean parabola. The game adds drag once the stone has landed.
        frictionAir: 0,
        render: solid(SiegeWorld.stoneColor),
      ),
    );
  }

  /// The elastic between the anchor and [stone]. It is drawn by the game's painter, as two bands.
  static Constraint createElastic(Body stone) {
    return Constraint(
      pointA: anchor,
      bodyB: stone,
      length: 0,
      stiffness: stiffness,
      render: ConstraintRenderOptions(visible: false),
    );
  }

  /// Limits [pull] (the stone's offset from the anchor) to [maxPull] and to the directions the sling can shoot in.
  static Vector clampPull(Vector pull) {
    final double length = math.min(pull.magnitude(), maxPull);
    if (length == 0) return Vector(0, 0);
    return pullFor(angleOf(pull).clamp(minAngle, maxAngle), length / maxPull);
  }

  /// The pull that aims [angle] degrees above the horizon with [power] from 0 to 1.
  static Vector pullFor(double angle, double power) {
    final double radians = angle * math.pi / 180;
    return Vector(-math.cos(radians) * power * maxPull, math.sin(radians) * power * maxPull);
  }

  /// The angle above the horizon, in degrees, that [pull] aims at: the stone flies opposite to the pull.
  static double angleOf(Vector pull) => math.atan2(pull.y, -pull.x) * 180 / math.pi;

  /// Whether the elastic lets go of a stone that was released from [pull] [steps] steps ago and is now at
  /// [position]: when the stone is back at the anchor, or after [maxLaunchSteps].
  static bool letsGo(Vector position, Vector pull, int steps) {
    final bool atAnchor = (position.x - anchorX) * pull.x + (position.y - anchorY) * pull.y <= 0;
    return atAnchor || steps >= maxLaunchSteps;
  }

  /// The pull that launches a stone with [velocity] (world units per step).
  Vector pullForVelocity(Vector velocity) {
    return Vector(-velocity.x / speedPerPull, -(velocity.y - sag) / speedPerPull);
  }

  /// Where a stone released from [pull] will be in each of the first [steps] steps after the elastic lets go,
  /// if it meets nothing on the way.
  List<Vector> flight(Vector pull, {int steps = 14}) {
    final Engine probe = Engine.create();
    final Body stone = createStone(Vector(anchorX + pull.x, anchorY + pull.y));
    final Constraint elastic = createElastic(stone);
    probe.world.add([stone, elastic]);

    final List<Vector> path = <Vector>[];
    bool attached = true;
    for (int step = 0; path.length < steps; step++) {
      if (attached && letsGo(stone.position, pull, step)) {
        probe.world.remove(elastic);
        attached = false;
      }
      if (!attached) path.add(stone.position.clone());
      probe.update();
    }
    return path;
  }
}
