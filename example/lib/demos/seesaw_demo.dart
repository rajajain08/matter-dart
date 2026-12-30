import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/scene.dart';

const Color _accent = Color(0xFFFB923C);
const Color _weightColor = Color(0xFF64748B);

/// A hinge: a zero-length [Constraint] pins a plank to a fixed point, so the
/// plank can only turn about it.
///
/// Each seesaw has its hinge in a different place. The same heavy weight
/// hangs from a rope (a second kind of constraint) at the same height above
/// the short arm of each. The ropes are cut in turn: the longer the other
/// arm, the faster its end comes up and the higher the ball is thrown. A tick
/// marks how high each ball got.
final Demo seesawDemo = Demo(
  slug: 'seesaw',
  name: 'Seesaw',
  description: 'Hinged planks as levers: the longer the ball\'s arm, the higher the same weight throws it',
  category: DemoCategory.constraints,
  icon: Icons.balance_rounded,
  accent: _accent,
  sourceFile: 'seesaw_demo.dart',
  hint: 'Tap to drop a weight there. Drag a plank to feel its hinge, or swing a hanging weight',
  uses: ['Constraint', 'Constraint.length', 'Composite.remove', 'Body.create', 'BodyOptions.parts', 'subSteps'],
  // The hinge has to hold against a weight forty times as heavy as the plank
  // landing on it: more passes keep the pin from being knocked off its point.
  constraintIterations: 6,
  // The weight hands its speed to the ball through the plank and the hinge in
  // the few steps before the plank is level. Sub-steps give the solver time
  // to pass it on; without them the longer arms lose most of their advantage.
  subSteps: 4,
  build: _build,
  onSetup: _setup,
  onBeforeUpdate: _trackPeaks,
  overlayPainter: _paintPeaks,
  onTap: (ctx, position) => _dropWeight(ctx, position.x, position.y),
);

const String _plankLabel = 'plank';
const String _ballLabel = 'ball';
const String _weightLabel = 'weight';

/// How many times longer the ball's arm is than the weight's arm, per seesaw.
List<double> get _armRatios => WorldDimensions.isWide ? const [1, 1.5, 2] : const [1, 2];

/// Two seesaws share the width of a phone, so everything is smaller there.
double get _unit => WorldDimensions.isWide ? 1 : 0.62;

double get _thickness => 12 * _unit;
double get _stopWidth => 8 * _unit;
double get _ballRadius => 13 * _unit;
double get _weightRadius => 19 * _unit;

/// Distance along the plank between the ball's seat and the weight's seat.
double get _span => 190 * _unit;

/// How far the hinge is above the floor.
double get _hingeHeight => 46 * _unit;

/// How far above its seat a weight hangs.
const double _dropHeight = 150;

/// Seconds between two cuts of the rope over the same seesaw, and how long
/// the fallen weight stays on the plank.
const double _period = 4.5;
const double _stay = 3;

/// Distance from the hinge of seesaw [i] to the weight's seat, and to the ball's.
double _weightArm(int i) => _span / (1 + _armRatios[i]);
double _ballArm(int i) => _span - _weightArm(i);

/// The fixed point seesaw [i] turns about. Each plank is centred in its own
/// column of the stage, with the ball on the left.
Vector _hinge(int i) {
  final double column = WorldDimensions.innerWidth / _armRatios.length;
  final double seatsCentre = WorldDimensions.innerLeft + column * (i + 0.5) + (_ballRadius - _weightRadius) / 2;
  return Vector(seatsCentre - _span / 2 + _ballArm(i), WorldDimensions.innerBottom - _hingeHeight);
}

/// How far the plank of seesaw [i] reaches from its hinge on the ball's side.
double _reach(int i) => _ballArm(i) + _ballRadius + 2 * _unit + _stopWidth;

/// The angle of the plank of seesaw [i] when the ball's end rests on the floor.
double _restAngle(int i) => -math.asin((_hingeHeight - _thickness) / _reach(i));

/// The point [along] the plank of seesaw [i] from its hinge (negative is the
/// ball's side) and [above] its top face, when the plank is at [angle].
Vector _onPlank(int i, double angle, double along, double above) {
  return _hinge(i) + Vector(along, -_thickness / 2 - above).rotate(angle);
}

void _build(Composite world, math.Random rng) {
  final Color wood = shade(_accent, -0.35);

  for (int i = 0; i < _armRatios.length; i++) {
    final Vector hinge = _hinge(i);

    // A light plank: nearly all of the weight's push goes into the ball.
    Body piece(double centre, double width, double height) {
      return Bodies.rectangle(
        hinge.x + centre,
        hinge.y - (height - _thickness) / 2,
        width,
        height,
        BodyOptions(density: 0.0004, render: solid(wood)),
      );
    }

    // One rigid body made of five parts: the plank and, at each end, a pair
    // of stops that seat the ball (left) and the weight (right).
    final double ballStop = _ballRadius + 2 * _unit + _stopWidth / 2;
    final double weightStop = _weightRadius + 2 * _unit + _stopWidth / 2;
    final double left = -_reach(i);
    final double right = _weightArm(i) + weightStop + _stopWidth / 2;
    final plank = Body.create(
      BodyOptions(
        label: _plankLabel,
        friction: 0.6,
        parts: [
          piece((left + right) / 2, right - left, _thickness),
          for (final stop in [-ballStop, ballStop]) piece(-_ballArm(i) + stop, _stopWidth, _thickness + 14 * _unit),
          for (final stop in [-weightStop, weightStop])
            piece(_weightArm(i) + stop, _stopWidth, _thickness + 14 * _unit),
        ],
      ),
    );

    plank.rotate(_restAngle(i), hinge);

    // Scenery: a fulcrum whose tip stays just clear of the turning plank, and
    // a block that stops the weight's end when the plank is level. The ball
    // leaves its seat at that moment, straight up.
    final double restHeight = _hingeHeight - _thickness / 2;
    final fulcrum = Bodies.trapezoid(
      hinge.x,
      WorldDimensions.innerBottom - (restHeight - 3) / 3,
      restHeight * 1.2,
      restHeight - 3,
      1,
      Walls.scenery(),
    );
    final rest = Bodies.rectangle(
      hinge.x + _weightArm(i),
      WorldDimensions.innerBottom - restHeight / 2,
      2 * _weightRadius,
      restHeight,
      Walls.scenery(),
    );

    final Vector seat = _onPlank(i, _restAngle(i), -_ballArm(i), _ballRadius);
    final ball = Bodies.circle(
      seat.x,
      seat.y,
      _ballRadius,
      // No bounce, so the ball stays in touch with the plank until it is thrown.
      BodyOptions(
        label: _ballLabel,
        density: 0.0006,
        restitution: 0,
        friction: 0.3,
        frictionAir: 0.001,
        render: solid(shade(_accent, 0.25)),
      ),
    );

    world.add([fulcrum, rest, plank, ball]);
    world.add(
      // Length 0 leaves no slack: the two anchors must coincide, which is a pin
      // joint. pointA is a world position; pointB is where that position is on
      // the plank, measured from the plank's centre of mass.
      Constraint(
        pointA: hinge,
        bodyB: plank,
        pointB: hinge - plank.position,
        length: 0,
        stiffness: 1,
        render: rope(Colors.white, lineWidth: 5 * _unit),
      ),
    );
  }
}

List<Body> _labelled(DemoContext ctx, String label) => [
  for (final body in ctx.world.bodies)
    if (body.label == label) body,
];

void _setup(DemoContext ctx) {
  final List<Body> planks = _labelled(ctx, _plankLabel);
  final List<Body> balls = ctx.data['balls'] = _labelled(ctx, _ballLabel);
  final List<double> peaks = ctx.data['peaks'] = [for (final ball in balls) ball.position.y];
  final List<Constraint?> ropes = ctx.data['ropes'] = List<Constraint?>.filled(balls.length, null);

  // One seesaw after the other: cut the rope; a few seconds later take the
  // fallen weight away; once the plank has tipped back, put the ball in its
  // seat again and hang up a new weight.
  for (int i = 0; i < balls.length; i++) {
    _hangWeight(ctx, i);
    ctx.every(_period, delay: 0.3 + i * _period / balls.length, () {
      // Removing a constraint from the world is all it takes to cut a rope.
      if (ropes[i] case final Constraint cord) ctx.world.remove(cord);
      ropes[i] = null;
      peaks[i] = balls[i].position.y;
      ctx.after(_stay, () => _clearWeights(ctx, i));
      ctx.after(_stay + 0.6, () => _reload(ctx, i, planks[i], balls[i]));
    });
  }
}

Body _weight(double x, double y) {
  return Bodies.circle(
    x,
    y,
    _weightRadius,
    // Fifty times the default density: the weight far outweighs plank and ball.
    BodyOptions(label: _weightLabel, density: 0.05, friction: 0.6, render: solid(_weightColor)),
  );
}

void _dropWeight(DemoContext ctx, double x, double y) => ctx.world.add(_weight(x, y));

/// Hangs a weight from the ceiling, straight above its seat on seesaw [i].
void _hangWeight(DemoContext ctx, int i) {
  final Vector seat = _onPlank(i, _restAngle(i), _weightArm(i), _weightRadius);
  final Body weight = _weight(seat.x, seat.y - _dropHeight);
  // With no length given, the rope is as long as the distance between its
  // two ends is now. pointA is a world position because there is no bodyA.
  final cord = Constraint(
    pointA: Vector(seat.x, ctx.layout.innerTop),
    bodyB: weight,
    render: rope(kRopeColor, lineWidth: 1.5),
  );
  ctx.world.add([weight, cord]);
  (ctx.data['ropes']! as List<Constraint?>)[i] = cord;
}

/// Removes the fallen weights from the column of seesaw [i]. The longer arm
/// then tips the plank back; where the arms are equal the ball will.
void _clearWeights(DemoContext ctx, int i) {
  final ropes = ctx.data['ropes']! as List<Constraint?>;
  final double column = ctx.layout.innerWidth / _armRatios.length;

  for (final weight in _labelled(ctx, _weightLabel)) {
    final bool here = ((weight.position.x - ctx.layout.innerLeft) / column).floor() == i;
    final bool hanging = ropes.any((cord) => identical(cord?.bodyB, weight));
    if (here && !hanging && !identical(weight, ctx.draggedBody)) ctx.world.remove(weight);
  }
}

/// Puts the [ball] of seesaw [i] back in its seat on the [plank] and hangs up
/// the next weight.
void _reload(DemoContext ctx, int i, Body plank, Body ball) {
  _hangWeight(ctx, i);
  if (identical(ball, ctx.draggedBody)) return;
  ball
    ..setPosition(_onPlank(i, plank.angle, -_ballArm(i), _ballRadius))
    ..setVelocity(Vector(0, 0))
    ..setAngularVelocity(0);
}

/// Remembers the highest point each ball has reached since its last weight.
void _trackPeaks(DemoContext ctx, double delta) {
  final balls = ctx.data['balls']! as List<Body>;
  final peaks = ctx.data['peaks']! as List<double>;
  for (int i = 0; i < balls.length; i++) {
    if (!identical(balls[i], ctx.draggedBody)) peaks[i] = math.min(peaks[i], balls[i].position.y);
  }
}

void _paintPeaks(DemoContext ctx, Canvas canvas) {
  final peaks = ctx.data['peaks']! as List<double>;
  final double floor = ctx.layout.innerBottom;
  final guide =
      Paint()
        ..color = const Color(0x14FFFFFF)
        ..strokeWidth = 1;
  final tick =
      Paint()
        ..color = shade(_accent, 0.25)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;

  for (int i = 0; i < peaks.length; i++) {
    final double x = _hinge(i).x - _ballArm(i);
    final double top = peaks[i] - _ballRadius;
    canvas.drawLine(Offset(x, ctx.layout.innerTop), Offset(x, floor), guide);
    canvas.drawLine(Offset(x - 20, top), Offset(x + 20, top), tick);

    // The lever: ball's arm to weight's arm.
    final String label = '${_armRatios[i].toStringAsFixed(1)} : 1';
    drawLabel(canvas, label, Offset(_hinge(i).x, floor + 15), color: shade(_accent, 0.3));
  }
}
