import 'dart:math' as math;

import 'package:matter_dart/matter_dart.dart';

import 'bricks_game.dart';
import 'bricks_world.dart';

/// The player made of code that the home page miniature, the screenshots and the tests use.
///
/// It sees what a player sees, the public state of the game, and has the same two hands:
/// [BricksGame.movePaddleTo] and [BricksGame.launch]. It gets under the ball that comes down first, catches it
/// off-centre so that it leaves towards a brick, and steps out from under rubble when the ball leaves it the time.
class BricksAutoplay {
  BricksAutoplay(this.game);

  final BricksGame game;

  int _waited = 0; // Steps spent with the ball on the paddle.
  int _steps = 0;
  bool _wasComing = false;
  double? _shot; // The angle off the paddle it is playing for.
  double _scatter = 0; // The unsteadiness of its hand for this catch, from -0.5 to 0.5.

  BricksField get _field => game.field;
  Body get _paddle => game.paddle;

  /// Makes the move for this step.
  void play() {
    if (game.isServing) {
      if (++_waited >= 36) game.launch();
      return;
    }
    _waited = 0;

    // Where and when the next ball reaches the paddle: a straight line, folded at the side walls. (It ignores the
    // bricks, which is right once the ball is below them.)
    final double line = _field.paddleTop - BricksField.ballRadius;
    double steps = double.infinity;
    double landing = _field.centre;
    for (final BrickBall ball in game.balls) {
      final Body body = ball.body;
      if (body.velocity.y <= 0 || body.position.y > line) {
        // Not on its way down to the paddle: wait under it, unless another ball is.
        if (steps.isInfinite && !ball.isOut) landing = body.position.x;
        continue;
      }
      final double ballSteps = (line - body.position.y) / body.velocity.y;
      if (ballSteps < steps) {
        steps = ballSteps;
        landing = _fold(body.position.x + body.velocity.x * ballSteps);
      }
    }

    double goal = landing;
    final bool coming = steps.isFinite;
    if (coming) {
      // A hand is never quite steady: the scatter is drawn afresh for every catch. (From the game's own generator,
      // so that a game replays exactly.)
      if (!_wasComing) _scatter = game.rng.nextDouble() - 0.5;
      // Choosing a shot costs a few dozen ray casts: a fresh one every few steps is plenty.
      if (_steps++ % 6 == 0) _shot = _findShot(Vector(landing, line));
      // With no shot to be found, try anything.
      final double? shot = _shot;
      final double angle = shot == null ? _scatter * 1.6 : shot + _scatter * 0.1;
      goal = landing - (angle / BricksGame.steerAngle).clamp(-0.8, 0.8) * game.paddleWidth / 2;
    }
    _wasComing = coming;
    goal = _sidestep(goal, steps);

    // A human hand, not a teleport.
    final double reach = _field.keyStep * 1.3;
    game.movePaddleTo(_paddle.position.x + (goal - _paddle.position.x).clamp(-reach, reach));
  }

  /// [x] folded back into the field, as a ball's path is by the side walls.
  double _fold(double x) {
    final double low = _field.left + BricksField.ballRadius;
    final double span = _field.right - BricksField.ballRadius - low;
    final double along = (x - low) % (2 * span);
    return low + (along > span ? 2 * span - along : along);
  }

  /// The angle off the paddle that takes a ball from [from] to a brick that can break by the shortest way, or null
  /// if none gets there. A fan of shots is traced with `Query.raycast`, bounces off walls and steel included.
  double? _findShot(Vector from) {
    // Everything a ball bounces off, bar the paddle: the walls and the bricks still standing.
    final List<Body> solids = <Body>[
      for (final Body body in game.engine.world.allBodies())
        if (body.isStatic && !identical(body, _paddle)) body,
    ];
    double? best;
    double shortest = double.infinity;
    for (int i = -6; i <= 6; i++) {
      final double angle = i * 0.13;
      Vector at = from;
      Vector heading = Vector(math.sin(angle), -math.cos(angle));
      double length = 0;
      for (int leg = 0; leg < 4 && length < shortest; leg++) {
        final RaycastHit? hit = Query.raycast(solids, at, at + heading * 1000);
        if (hit == null) break; // Out through the open bottom.
        length += 1000 * hit.fraction;
        final Object? struck = hit.body.userData;
        if (struck is Brick && struck.kind.breakable) {
          if (length < shortest) {
            shortest = length;
            best = angle;
          }
          break;
        }
        // Off a wall or a steel brick: mirror the heading in that surface and carry on from just outside it.
        final Vector normal = hit.normal;
        final double into = heading.x * normal.x + heading.y * normal.y;
        heading = Vector(heading.x - 2 * into * normal.x, heading.y - 2 * into * normal.y);
        at = hit.point + normal * 0.5;
      }
    }
    return best;
  }

  /// Moves [goal] out from under falling rubble, if the next ball is [ballSteps] away and that leaves the time.
  double _sidestep(double goal, double ballSteps) {
    // What the rubble's gravity adds to its speed every step.
    const double pull = BricksField.rubbleGravity * (1000 / 60) * (1000 / 60);
    const int horizon = 60;
    final double half = game.paddleWidth / 2;
    final double clear = half + _field.brickWidth / 2 + 4;
    for (final Brick brick in game.rubble) {
      final Body body = brick.body;
      if (brick.isSpent || body.position.y > _field.paddleTop) continue;
      // Step its fall forward to the paddle: gravity and drag, as the engine will apply them.
      double y = body.position.y;
      double speed = body.velocity.y;
      int rubbleSteps = 0;
      while (y < _field.paddleTop && rubbleSteps < horizon) {
        speed += pull - BricksField.rubbleDrag * speed;
        y += speed;
        rubbleSteps++;
      }
      // Still far off, or the ball is due at about the same time: the ball comes first.
      if (rubbleSteps == horizon || ballSteps < rubbleSteps + 18) continue;
      final double x = body.position.x + body.velocity.x * rubbleSteps * 0.6;
      if ((x - goal).abs() >= clear) continue;
      // Step out on the side the paddle is already on, unless the wall leaves no room there.
      double away = _paddle.position.x >= x ? clear + 6 : -clear - 6;
      if (x + away < _field.left + half || x + away > _field.right - half) away = -away;
      goal = x + away;
    }
    return goal;
  }
}
