import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';

/// Collision categories. Pickups meet nothing but the rover, so crates and planks never set them off, and the
/// boards of a broken crate meet everything but the rover.
abstract final class RoverLayer {
  static const int world = 0x0001;
  static const int rover = 0x0002;
  static const int pickup = 0x0004;
}

/// The rover: a chassis that hangs between two wheels on springs.
///
/// Nothing pushes the chassis. [drive] spins the wheels with `Body.setAngularVelocity` and the friction of the
/// tyres on the ground does the rest, so the rover climbs, slips and lifts its nose as the terrain dictates.
///
/// Each wheel is held by two soft constraints in a V, from the hub up to the corners of the chassis: a steep one
/// that carries the weight and a long, flatter one that keeps the wheel from swaying back and forth.
///
/// ```dart
/// final rover = RoverVehicle(Vector(0, groundY), accent: Colors.blue);
/// engine.world.add(rover.parts);
/// // every step:
/// rover.drive(1); // full throttle
/// ```
class RoverVehicle {
  /// Builds a rover standing on the ground at [foot] (the point on the ground below the middle of the chassis).
  RoverVehicle(Vector foot, {required Color accent}) {
    // The outline of the chassis around the middle of its deck, clockwise from the tail. Tail and nose are long,
    // low points that reach out past the wheels. They stop a wheelie (or a nose-dive) at less than sixty degrees,
    // from where the rover falls back onto its wheels: with blunt ends it could stand on end for good.
    final List<Vector> hull = <Vector>[
      Vector(-66, 4),
      Vector(-40, -19),
      Vector(36, -19),
      Vector(66, 4),
      Vector(56, 7),
      Vector(-56, 7),
    ];
    // fromVertices places the centre of mass, not the origin of the outline, so everything attached to the
    // chassis is measured from that centre.
    final Vector centre = hullCentre = Vertices.centre(hull);
    final Vector deck = Vector(foot.x, foot.y - wheelRadius - _hubDrop);

    // The parts of the rover pass through each other: a wheel overlaps the chassis it carries.
    final int group = Body.nextGroup(true);
    CollisionFilter filter() => CollisionFilter(group: group, category: RoverLayer.rover);

    chassis = Bodies.fromVertices(
      deck.x + centre.x,
      deck.y + centre.y,
      hull,
      BodyOptions(
        density: 0.001,
        // Next to none: the solver holds a resting polygon still until it slides faster than its friction allows,
        // however hard it is pushed, so a tail that touched the ground with any grip would anchor the rover.
        friction: 0.02,
        frictionAir: _drag,
        maxSpeed: speedLimit,
        label: 'chassis',
        collisionFilter: filter(),
        render: solid(accent),
      ),
    );

    Body wheel(double x) => Bodies.circle(
      deck.x + x,
      deck.y + _hubDrop,
      wheelRadius,
      BodyOptions(
        // Heavy wheels put the centre of mass low, which is what keeps the rover on its feet.
        density: 0.0011,
        // Full grip: the ground is static (friction 1) and a contact uses the smaller of the two values.
        friction: 1,
        frictionAir: _drag,
        maxSpeed: speedLimit,
        label: 'wheel',
        collisionFilter: filter(),
        render: BodyRenderOptions(fillStyle: const Color(0xFF1F2330), strokeStyle: shade(accent, 0.55), lineWidth: 2.5),
      ),
    );
    rearWheel = wheel(-_hubReach);
    frontWheel = wheel(_hubReach);

    // Both mounts of a wheel sit higher above the belly of the chassis than the radius of the wheel. A distance
    // constraint is just as content with the wheel mirrored to the other side of its mounts, and a hard landing
    // overpowers any soft spring; this way the belly hits the ground before a hub can get that far.
    Constraint spring(Body body, Vector mount, double stiffness, ConstraintRenderOptions render) => Constraint(
      bodyA: chassis,
      pointA: mount - centre,
      bodyB: body,
      stiffness: stiffness,
      damping: _damping,
      // Longer than the distance it is built at: the weight of the chassis squeezes it back to about that.
      length: (Vector(body.position.x - deck.x, _hubDrop) - mount).magnitude() + _preload,
      render: render,
    );
    suspension = <Constraint>[
      for (final (Body body, double side) in <(Body, double)>[(rearWheel, -1), (frontWheel, 1)]) ...[
        // The shock: drawn as the coil spring it is (the painter's choice for any soft constraint).
        spring(
          body,
          Vector(side * 47, -11),
          _shockStiffness,
          ConstraintRenderOptions(strokeStyle: const Color(0xFFE2E8F0), lineWidth: 1.5, anchors: false),
        ),
        // The arm: just as much a spring, but drawn as a plain strut.
        spring(
          body,
          Vector(0, -16),
          _armStiffness,
          ConstraintRenderOptions(
            strokeStyle: shade(accent, -0.32),
            lineWidth: 4,
            anchors: false,
            type: ConstraintRenderType.line,
          ),
        ),
      ],
    ];
  }

  /// Radius of the wheels.
  static const double wheelRadius = 18;

  /// Wheel spin at full throttle, in radians per step. Times [wheelRadius] it is the top speed on the flat.
  static const double topSpin = 0.37;

  /// Top speed on the flat, in world units per step.
  static const double topSpeed = topSpin * wheelRadius;

  /// The fastest any part may move, in units per step (`BodyOptions.maxSpeed`). The engine has no continuous
  /// collision detection: this keeps a falling rover from passing through the ground.
  static const double speedLimit = 12;

  // Where the hubs sit, relative to the middle of the deck.
  static const double _hubReach = 32, _hubDrop = 17;

  // Soft enough to see the wheels work, damped enough to stop bouncing after one swing.
  static const double _shockStiffness = 0.007;
  static const double _armStiffness = 0.02;
  static const double _damping = 0.09;
  static const double _preload = 4;

  // Spin gained per step at a standstill; it fades to nothing at top speed, like an electric motor.
  static const double _motorKick = 0.033;
  static const double _brakeKick = 0.045;
  static const double _reverseSpin = 0.16;
  static const double _holdSpin = 0.01;

  static const double _leanKick = 0.0035;
  static const double _maxLean = 0.1;
  static const double _drag = 0.002;

  late final Body chassis;

  /// Where the centre of mass of the chassis lies, measured from the middle of its deck (the origin its outline
  /// is drawn around). The stage needs it to paint the rover's trim in the right place.
  late final Vector hullCentre;

  late final Body rearWheel;
  late final Body frontWheel;

  /// The two springs of the rear wheel, then the two of the front wheel.
  late final List<Constraint> suspension;

  /// Whether each wheel touched something solid during the last step. Set by the game from collision events.
  bool rearGrounded = false, frontGrounded = false;

  /// Everything to add to the world.
  List<Object> get parts => <Object>[...bodies, ...suspension];

  /// The chassis and the two wheels.
  List<Body> get bodies => <Body>[chassis, rearWheel, frontWheel];

  /// The two wheels, rear first.
  List<Body> get wheels => <Body>[rearWheel, frontWheel];

  Vector get position => chassis.position;

  /// Whether neither wheel is on the ground.
  bool get isAirborne => !rearGrounded && !frontGrounded;

  /// Forward speed in units per step; negative when rolling backwards.
  double get speed => chassis.velocity.x;

  /// How far the chassis is tilted, between -π and π: negative with the nose up.
  double get tilt => math.atan2(math.sin(chassis.angle), math.cos(chassis.angle));

  /// Whether the rover is lying on its roof (tilted more than 110°).
  bool get isOnItsBack => tilt.abs() > 1.9;

  /// Whether [body] is a part of the rover.
  bool owns(Body body) => identical(body, chassis) || identical(body, rearWheel) || identical(body, frontWheel);

  /// Runs the motors for one step: [throttle] 1 is flat out, -1 brakes and then reverses, 0 coasts.
  ///
  /// Returns how hard the motors pushed, from 0 to 1 (for the dust).
  double drive(double throttle) {
    double effort = 0, total = 0;
    for (final Body wheel in wheels) {
      final double spin = wheel.angularVelocity;
      double kick = 0;
      if (throttle > 0) {
        // Full pull up to half speed, then fading to nothing at top speed.
        kick = throttle * _motorKick * (2 * (1 - spin / topSpin)).clamp(0.0, 1.0);
      } else if (throttle < 0) {
        // Forward spin is braked hard; from a standstill the same pedal backs the rover up, slowly.
        kick = throttle * (spin > 0.01 ? _brakeKick : _motorKick * (1 + spin / _reverseSpin).clamp(0.0, 1.0));
      } else if (spin.abs() < _holdSpin) {
        // With no pedal down the motors hold a rover that has all but stopped, so that it stays parked on a
        // slope. (A rover without power gets no such help: see [drag].)
        wheel.setAngularVelocity(0);
      }
      if (kick == 0) continue;
      wheel.setAngularVelocity(spin + kick);
      total += kick;
      effort = math.max(effort, kick.abs() / _motorKick);
    }
    // A motor that turns a wheel one way turns its mounting the other way. This is what lifts the nose under
    // power, and what makes flooring it on a steep climb a bad idea.
    if (total != 0) {
      chassis.setAngularVelocity(chassis.angularVelocity - total * rearWheel.inertia / chassis.inertia);
    }
    return math.min(effort, 1);
  }

  /// What the motors do without power: they resist being turned, so a dead rover rolls to a halt within a few
  /// seconds unless a slope keeps it going.
  void drag() {
    for (final Body wheel in wheels) {
      wheel.setAngularVelocity(wheel.angularVelocity * 0.98);
    }
  }

  /// Tilts the rover in the air: [direction] 1 lifts the nose, -1 drops it.
  void lean(double direction) {
    final double spin = chassis.angularVelocity - direction * _leanKick;
    // Never spin a tumble up further, but always allow slowing one down.
    if (spin.abs() <= _maxLean || spin.abs() < chassis.angularVelocity.abs()) chassis.setAngularVelocity(spin);
  }
}

/// What the rover can collect.
enum RoverPickupKind { coin, cell }

/// A coin or a battery cell: a static sensor, so the rover drives straight through it and the engine still
/// reports the touch.
class RoverPickup {
  RoverPickup(this.kind, double x, double y)
    : body = Bodies.circle(
        x,
        y,
        kind == RoverPickupKind.coin ? 11 : 15,
        BodyOptions(
          isStatic: true,
          isSensor: true,
          label: kind.name,
          collisionFilter: CollisionFilter(category: RoverLayer.pickup, mask: RoverLayer.rover),
          // Drawn by the stage (a spinning coin, a glowing cell), not by the world painter.
          render: BodyRenderOptions(visible: false),
        ),
      ) {
    body.userData = this;
  }

  final RoverPickupKind kind;
  final Body body;
}

/// Something that stands on the course: its bodies and the constraints that hold them together.
class RoverProp {
  final List<Body> bodies = <Body>[];
  final List<Constraint> constraints = <Constraint>[];

  static const double _crateSize = 26;
  static const Color _wood = Color(0xFFD4A373);
  static const Color _steel = Color(0xFF94A3B8);

  /// A pile of light crates on the ground at ([x], [ground]): [rows] crates in the bottom row, one fewer in each
  /// row above it.
  static RoverProp crates(double x, double ground, {required int rows}) {
    final RoverProp prop = RoverProp();
    for (int row = 0; row < rows; row++) {
      final int count = rows - row;
      for (int i = 0; i < count; i++) {
        prop.bodies.add(
          Bodies.rectangle(
            x + (i - (count - 1) / 2) * (_crateSize + 1),
            ground - _crateSize / 2 - row * _crateSize,
            _crateSize,
            _crateSize,
            // Light, so the pile costs speed without stopping the rover dead.
            BodyOptions(
              density: 0.0004,
              friction: 0.3,
              label: 'crate',
              render: solid(shade(_wood, -0.1 * row)),
              chamfer: ChamferOptions(radius: <double>[3]),
            ),
          ),
        );
      }
    }
    return prop;
  }

  /// The boards a broken [crate] turns into, flying on with its speed. They are too slight to matter to the
  /// rover: their filter leaves its category out, so a broken pile can never jam under the bumper.
  static List<Body> splinters(Body crate, {required int count}) => <Body>[
    for (int i = 0; i < count; i++)
      Bodies.rectangle(
        crate.position.x + (i - 1) * 4,
        crate.position.y + (i - 1) * 8,
        _crateSize,
        _crateSize / 4,
        BodyOptions(
          angle: crate.angle + (i - 1) * 0.5,
          velocity: Vector(crate.velocity.x * 0.8 + (i - 1) * 1.2, crate.velocity.y - 2.2 + (i - 1).abs()),
          angularVelocity: crate.angularVelocity + (i - 1) * 0.12,
          density: 0.0004,
          label: 'splinter',
          collisionFilter: CollisionFilter(mask: ~RoverLayer.rover),
          render: solid(crate.render.fillStyle ?? _wood),
        ),
      ),
  ];

  /// A plank on a pivot above ([x], [ground]). The pivot sits a little ahead of the middle of the plank, so the
  /// near end rests on the ground until the rover has driven past it.
  static RoverProp seesaw(double x, double ground) {
    const double length = 236, thickness = 7, height = 26, offset = 14;
    final Vector pivot = Vector(x, ground - height);
    final double tilt = -math.asin((height - thickness / 2) / (length / 2 + offset));
    final Vector arm = Vector(offset * math.cos(tilt), offset * math.sin(tilt));
    final Body plank = Bodies.rectangle(
      pivot.x - arm.x,
      pivot.y - arm.y,
      length,
      thickness,
      BodyOptions(angle: tilt, density: 0.0012, friction: 0.9, label: 'seesaw', render: solid(_steel)),
    );
    // The stand is only there to be looked at: with an empty mask nothing collides with it.
    final Body stand = Bodies.polygon(
      pivot.x,
      ground - height * 0.45,
      3,
      height * 0.66,
      BodyOptions(
        isStatic: true,
        angle: math.pi / 2,
        collisionFilter: CollisionFilter(mask: 0),
        render: solid(shade(_steel, -0.45)),
      ),
    );
    return RoverProp()
      ..bodies.addAll(<Body>[stand, plank])
      // A constraint of length zero from a point of the world to a point of the plank: a hinge.
      ..constraints.add(
        Constraint(
          pointA: pivot,
          bodyB: plank,
          pointB: arm,
          length: 0,
          stiffness: 1,
          render: rope(shade(_steel, 0.5), lineWidth: 3),
        ),
      );
  }

  /// Planks pinned end to end across a hole from [from] to [to], and to the rim at both ends.
  static RoverProp bridge(double from, double to, double rim) {
    const double thickness = 7;
    final RoverProp prop = RoverProp();
    final int count = ((to - from) / 36).round();
    final double plank = (to - from) / count;
    // Planks of one bridge pass through each other, so they can hinge without jamming.
    final int group = Body.nextGroup(true);
    final double y = rim + thickness / 2;

    // Each pin joins the left end of a plank to whatever is to its left: the rim, or the plank before it.
    Constraint pin(Body? left, Body? right) => Constraint(
      bodyA: left,
      pointA: left == null ? Vector(from, y) : Vector(plank / 2, 0),
      bodyB: right,
      pointB: right == null ? Vector(to, y) : Vector(-plank / 2, 0),
      length: 0,
      stiffness: 0.9,
      render: rope(shade(_wood, 0.35), lineWidth: 2),
    );

    Body? previous;
    for (int i = 0; i < count; i++) {
      final Body body = Bodies.rectangle(
        from + (i + 0.5) * plank,
        y,
        plank,
        thickness,
        BodyOptions(
          density: 0.0025,
          friction: 0.9,
          label: 'plank',
          collisionFilter: CollisionFilter(group: group),
          render: solid(shade(_wood, i.isEven ? -0.05 : -0.2)),
        ),
      );
      prop.bodies.add(body);
      prop.constraints.add(pin(previous, body));
      previous = body;
    }
    prop.constraints.add(pin(previous, null));
    return prop;
  }
}
