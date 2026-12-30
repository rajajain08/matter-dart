import 'dart:math' as math;

import 'package:example/games/bricks/bricks_game.dart';
import 'package:example/games/bricks/bricks_world.dart';
import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The rules of Bricks, proved by playing it without widgets (`advance`) through the same three input methods the
/// stage uses, and then through the real stage with pointer and key events.
void main() {
  const double phone = 0.585; // 374 x 640
  const double desktop = 1.43; // 930 x 650

  BricksGame newGame({double? aspect, bool autoplay = false}) {
    final BricksGame game =
        BricksGame(preview: false)
          ..autoplay = autoplay
          ..restart();
    addTearDown(game.dispose);
    if (aspect != null) game.fitStage(aspect);
    return game;
  }

  /// A started game, its ball still on the paddle.
  BricksGame started({double? aspect}) => newGame(aspect: aspect)..start();

  Body ballOf(BricksGame game) => game.balls.first.body;

  /// Whether the collision filters let the ball meet [body].
  bool ballMeets(BricksGame game, Body body) => ballOf(game).collisionFilter.canCollideWith(body.collisionFilter);

  /// Puts the ball at ([x], [y]), heading along ([dx], [dy]) at the speed of the level.
  void aim(BricksGame game, double x, double y, double dx, double dy) {
    if (game.isServing) game.launch();
    final Vector heading = Vector(dx, dy).normalise();
    ballOf(game)
      ..setPosition(Vector(x, y))
      ..setVelocity(heading * game.ballSpeed);
    // It has been picked up and put down: whatever it was touching, it no longer is.
    game.balls.first.touching.clear();
  }

  /// Shoots the ball straight up into [brick] from just below it, and plays until the hit has counted.
  void strike(BricksGame game, Brick brick) {
    final int before = brick.hitsLeft;
    aim(game, brick.body.position.x, brick.body.position.y + 24, 0, -1);
    for (int i = 0; i < 10; i++) {
      game.advance();
      if (brick.hitsLeft != before) return;
    }
  }

  /// A brick of [kind] with no brick of the wall under it, so the ball can reach it from below.
  Brick exposed(BricksGame game, BrickKind kind) {
    return game.wall.firstWhere((brick) {
      final Vector at = brick.body.position;
      return brick.kind == kind &&
          !game.wall.any((other) => (other.body.position.x - at.x).abs() < 1 && other.body.position.y > at.y);
    });
  }

  /// Knocks every breakable brick loose (capsules taken out first), as often as it takes to stand before wall number
  /// [level], then lets the rubble fall out of the field. The paddle sweeps to and fro meanwhile: on the move it
  /// bats rubble away instead of being chipped by it.
  void skipToLevel(BricksGame game, int level) {
    while (game.level < level) {
      for (final Brick brick in List<Brick>.of(game.wall)) {
        brick.capsule = null;
        if (brick.kind.breakable) game.knockLoose(brick);
      }
      game.advance();
    }
    for (int step = 0; game.rubble.isNotEmpty; step++) {
      game.movePaddleTo(game.field.centre + ((step ~/ 6).isEven ? 70 : -70));
      game.advance();
    }
    game.movePaddleTo(game.field.centre);
    game.advance(steps: 10);
    expect(game.chips, 0);
  }

  /// Knocks a brick loose with [capsule] hidden in it, and follows the capsule with the paddle until it is caught.
  void collect(BricksGame game, CapsuleKind capsule) {
    final Brick brick = exposed(game, BrickKind.soft)..capsule = capsule;
    game.knockLoose(brick);
    final Capsule dropped = game.capsules.last;
    for (int i = 0; i < 600 && game.capsules.contains(dropped); i++) {
      game.movePaddleTo(dropped.body.position.x);
      game.advance();
    }
    expect(game.capsules, isNot(contains(dropped)), reason: 'the paddle never caught the capsule');
  }

  /// Width of [body], from its outline. (Its bounds also reach ahead of a moving body.)
  double widthOf(Body body) {
    final Iterable<double> xs = body.vertices.map((vertex) => vertex.x);
    return xs.reduce(math.max) - xs.reduce(math.min);
  }

  group('levels', () {
    test('there are five walls, written for eleven columns, each one more work than the last', () {
      expect(brickLevels.length, greaterThanOrEqualTo(5));
      int previous = 0;
      for (final BrickLevel level in brickLevels) {
        for (final String row in level.rows) {
          expect(row.length, 11, reason: '${level.name}: "$row"');
        }
        final int hits = level.hitsToClear(11);
        expect(hits, greaterThan(previous), reason: '${level.name} is not harder than the wall before it');
        expect(level.capsules, greaterThanOrEqualTo(3));
        previous = hits;
      }
      // Rows, a pyramid, a checkerboard with tough bricks, a steel core and a wall with hanging columns.
      expect(brickLevels[0].rows.every((row) => !row.contains('.')), isTrue);
      expect(brickLevels[1].rows.first.replaceAll('.', '').length, 1);
      expect(brickLevels[2].rows.join(), allOf(contains('3'), contains('.')));
      expect(brickLevels[3].rows.join(), contains('#'));
      expect(brickLevels[4].rows.first.contains('.'), isFalse);
      expect(brickLevels[4].rows.last, contains('.'));
    });

    test('on a wider field a shape stays centred and a wall carries its pattern on', () {
      String row(BrickLevel level, int row, int columns) {
        const Map<BrickKind?, String> symbols = <BrickKind?, String>{
          null: '.',
          BrickKind.soft: '1',
          BrickKind.firm: '2',
          BrickKind.tough: '3',
          BrickKind.steel: '#',
        };
        return <String>[for (int c = 0; c < columns; c++) symbols[level.kindAt(row, c, columns)]!].join();
      }

      final BrickLevel pyramid = brickLevels[1];
      expect(row(pyramid, 5, 11), '11223332211');
      expect(row(pyramid, 5, 17), '...11223332211...');

      final BrickLevel checkerboard = brickLevels[2];
      expect(row(checkerboard, 0, 17), '.3.3.3.3.3.3.3.3.');
      expect(row(checkerboard, 1, 17), '2.2.2.2.2.2.2.2.2');

      final BrickLevel overhang = brickLevels[4];
      expect(row(overhang, 6, 11), '#.1.#.1.#.1');
      expect(row(overhang, 6, 17), '.1.#.1.#.1.#.1.#.');
      expect(overhang.hitsToClear(17), greaterThan(overhang.hitsToClear(11)));
    });
  });

  group('field', () {
    test('it has the shape of the stage: eleven columns on a phone, more of the same bricks on a wide screen', () {
      final BricksField tall = BricksField.forStage(phone);
      expect(tall.columns, 11);
      expect(tall.width / tall.height, closeTo(phone, 1e-9));

      final BricksField wide = BricksField.forStage(desktop);
      expect(wide.columns, 17);
      expect(wide.width / wide.height, closeTo(desktop, 1e-9));
      // The same bricks, not stretched ones.
      expect(wide.brickWidth, closeTo(tall.brickWidth, 3));

      for (final BricksField field in <BricksField>[tall, wide, BricksField.preview]) {
        final Body first = field.brick(BrickKind.soft, 0, 0).body;
        final Body last = field.brick(BrickKind.soft, 7, field.columns - 1).body;
        expect(first.bounds.min.x, greaterThanOrEqualTo(field.left));
        expect(last.bounds.max.x, lessThanOrEqualTo(field.right));
        expect(last.bounds.max.y, lessThan(field.paddleTop - 150 * field.height / 400 * 0.5), reason: 'room to play');
      }
    });

    test('the world is rebuilt for the stage while the game waits, and not once it is under way', () {
      final BricksGame game = newGame();
      expect(game.field.columns, 11);
      final int phoneBricks = game.wall.length;

      game.fitStage(desktop);
      expect(game.phase, GamePhase.ready);
      expect(game.field.columns, 17);
      expect(game.wall.length, greaterThan(phoneBricks));
      expect(game.engine.world.allBodies().length, game.wall.length + 4, reason: 'three walls and the paddle');

      game.start();
      game.launch();
      final Engine engine = game.engine;
      game.fitStage(phone);
      expect(game.field.columns, 17, reason: 'a game in progress keeps its field');
      expect(game.engine, same(engine));

      game.restart();
      expect(game.field.columns, 11, reason: 'the next game takes the new shape');
    });
  });

  group('input', () {
    test('nothing answers until the game is running, nor while it is paused', () {
      final BricksGame game = newGame();
      final double centre = game.paddle.position.x;

      game
        ..movePaddleTo(40)
        ..steer(1)
        ..launch();
      game.advance(steps: 30);
      expect(game.paddle.position.x, centre);
      expect(game.isServing, isTrue);
      expect(game.balls, isEmpty);

      game.start();
      game.pause();
      game
        ..movePaddleTo(40)
        ..steer(-1)
        ..launch();
      game.resume();
      game.advance(steps: 30);
      expect(game.paddle.position.x, centre);
      expect(game.isServing, isTrue);
    });

    test('the paddle follows the pointer as a body moved by hand: bounded, with a velocity, stopped by the walls', () {
      final BricksGame game = started();
      final BricksField field = game.field;
      final Body paddle = game.paddle;
      expect(paddle.isStatic, isTrue);
      // What the engine sees of the paddle as each step begins.
      double velocity = 0;
      game.engine.onBeforeUpdate(() => velocity = paddle.velocity.x);

      game.movePaddleTo(field.right);
      game.advance();
      // One step at full stretch, and the move counts as the static body's velocity.
      expect(paddle.position.x - field.centre, BricksField.paddleMaxStep);
      expect(velocity, closeTo(BricksField.paddleMaxStep, 1e-9));

      game.advance(steps: 30);
      expect(paddle.position.x + game.paddleWidth / 2, closeTo(field.right, 1e-6), reason: 'against the right wall');
      expect(velocity, 0, reason: 'at rest again');
      expect(paddle.position.y, field.paddleY);

      game.movePaddleTo(-500);
      game.advance(steps: 40);
      expect(paddle.position.x - game.paddleWidth / 2, closeTo(field.left, 1e-6), reason: 'against the left wall');
      // The ball waits on the paddle wherever it goes.
      expect(game.servePosition.x, paddle.position.x);
    });

    test('the keys steer it: Left / Right, A / D, and letting go stops it', () {
      final BricksGame game = started();
      final Body paddle = game.paddle;
      KeyEvent down(LogicalKeyboardKey key) {
        return KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
      }

      KeyEvent up(LogicalKeyboardKey key) {
        return KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
      }

      double x = paddle.position.x;
      expect(game.handleKey(down(LogicalKeyboardKey.arrowLeft)), isTrue);
      game.advance(steps: 10);
      expect(paddle.position.x, lessThan(x - 30));

      expect(game.handleKey(up(LogicalKeyboardKey.arrowLeft)), isTrue);
      x = paddle.position.x;
      game.advance(steps: 10);
      expect(paddle.position.x, x, reason: 'released');

      game.handleKey(down(LogicalKeyboardKey.keyD));
      game.advance(steps: 10);
      expect(paddle.position.x, greaterThan(x + 30));
      game.handleKey(up(LogicalKeyboardKey.keyD));

      // A tap on a key is a nudge: the paddle eases in.
      x = paddle.position.x;
      game.handleKey(down(LogicalKeyboardKey.keyA));
      game.advance();
      game.handleKey(up(LogicalKeyboardKey.keyA));
      game.advance(steps: 5);
      expect(x - paddle.position.x, inExclusiveRange(0, game.field.keyStep));

      expect(game.handleKey(down(LogicalKeyboardKey.keyQ)), isFalse, reason: 'not a key of this game');
      expect(game.handleKey(down(LogicalKeyboardKey.space)), isTrue);
      expect(game.isServing, isFalse);
    });

    test('launch sends the ball up at the speed of the level; a paddle on the move throws it its way', () {
      final BricksGame still = started();
      still.advance(steps: 5);
      still.launch();
      expect(still.isServing, isFalse);
      final Body ball = ballOf(still);
      expect(ball.speed, closeTo(still.ballSpeed, 1e-9));
      expect(ball.velocity.y, lessThan(-0.9 * still.ballSpeed));
      still.launch();
      expect(still.balls.length, 1, reason: 'there is only one ball to launch');

      final BricksGame moving = started();
      moving.movePaddleTo(moving.field.right);
      moving.advance(steps: 3);
      moving.launch();
      expect(ballOf(moving).velocity.x, greaterThan(0.5 * moving.ballSpeed));
      expect(ballOf(moving).velocity.y, lessThan(0));
    });
  });

  group('ball', () {
    test('it is weightless and keeps its speed through two minutes of bouncing', () {
      final BricksGame game = newGame(autoplay: true)..start();
      final BricksField field = game.field;
      expect(game.engine.gravity.scale, 0);

      // Going into every step, each ball has exactly the speed of the level: the game sees to that.
      game.engine.onBeforeUpdate(() {
        for (final BrickBall ball in game.balls) {
          expect(ball.body.speed, closeTo(field.ballSpeed, 1e-9));
        }
      });
      // And coming out of it, bounces off walls and bricks included, it still has: a restitution of 1 with no
      // friction gives all of the speed back. (Down at the paddle the game sets the bounce itself.)
      double slowest = double.infinity;
      double fastest = 0;
      int bounces = 0;
      for (int step = 0; step < 120 * 60 && game.level == 1; step++) {
        game.advance();
        for (final BrickBall ball in game.balls) {
          if (ball.body.position.y > field.paddleTop - 30) continue;
          slowest = math.min(slowest, ball.body.speed);
          fastest = math.max(fastest, ball.body.speed);
          bounces += ball.touching.length;
        }
      }
      expect(bounces, greaterThan(50));
      expect(fastest, closeTo(field.ballSpeed, 1e-6));
      // The solver does not bounce a contact that closes at under two units a step (the game finishes those
      // bounces on the next step), so that closing speed is the most a surface can take off the ball in a step.
      // It can meet two surfaces at once: a wall and the brick beside it.
      expect(slowest, greaterThan(math.sqrt(field.ballSpeed * field.ballSpeed - 2 * 4) - 1e-6));
    });

    test('where it lands on the paddle sets its angle, and a moving paddle adds to it', () {
      /// Drops the ball onto the paddle [reach] of the way from its middle to its end; returns the angle it leaves
      /// at, in radians from straight up.
      double bounce(double reach, {double paddleSpeed = 0}) {
        final BricksGame game = started();
        final BricksField field = game.field;
        final double half = game.paddleWidth / 2;
        double paddleX = field.centre;
        aim(game, paddleX + reach * half, field.paddleTop - 40, 0, 1);
        for (int i = 0; i < 20 && ballOf(game).velocity.y > 0; i++) {
          // The ball keeps its place over a paddle that slides along under it.
          paddleX += paddleSpeed;
          game.movePaddleTo(paddleX);
          if (paddleSpeed != 0) ballOf(game).setPosition(Vector(paddleX + reach * half, ballOf(game).position.y));
          game.advance();
        }
        final Vector velocity = ballOf(game).velocity;
        expect(velocity.y, lessThan(0), reason: 'it came back up');
        expect(ballOf(game).speed, closeTo(game.ballSpeed, 1e-6));
        return math.atan2(velocity.x, -velocity.y);
      }

      // The ball is given a slight drift on the way down, so "straight up" is within a few degrees.
      expect(bounce(0), closeTo(0, 0.08));
      expect(bounce(0.5), closeTo(0.5 * BricksGame.steerAngle, 0.08));
      expect(bounce(-0.5), closeTo(-0.5 * BricksGame.steerAngle, 0.08));
      expect(bounce(0.9), greaterThan(bounce(0.5)));
      // English: the same landing spot, further over with the paddle's motion.
      expect(bounce(0, paddleSpeed: 8), greaterThan(0.15));
      expect(bounce(0, paddleSpeed: -8), lessThan(-0.15));
    });

    test('a ball that grazes a wall leaves it as steeply as it came, instead of sliding along it', () {
      final BricksGame game = started();
      final BricksField field = game.field;
      // Closing on the wall at a tenth of its speed: far below what the solver bounces by default (see the engine
      // tests at the end of this file).
      aim(game, field.right - 20, field.paddleTop - 60, 0.1, -1);
      final Vector heading = ballOf(game).velocity.clone();
      double furthest = 0;
      for (int i = 0; i < 40; i++) {
        game.advance();
        furthest = math.max(furthest, ballOf(game).position.x);
      }
      expect(furthest, closeTo(field.right - BricksField.ballRadius, 1), reason: 'it reached the wall');
      expect(ballOf(game).position.x, lessThan(field.right - BricksField.ballRadius - 5), reason: 'and left it');
      // A mirror image of the way in.
      expect(ballOf(game).velocity.x, closeTo(-heading.x, 1e-6));
      expect(ballOf(game).velocity.y, closeTo(heading.y, 1e-6));

      // The same off a flat face: the underside of a steel brick, met at a shallow angle.
      skipToLevel(game, 5);
      final Brick steel = game.wall.where((b) => b.kind == BrickKind.steel).elementAt(1);
      aim(game, steel.body.position.x - 30, steel.body.position.y + 20, 1, -0.25);
      final Vector slanting = ballOf(game).velocity.clone();
      game.advance(steps: 8);
      expect(ballOf(game).velocity.x, closeTo(slanting.x, 1e-6));
      expect(ballOf(game).velocity.y, closeTo(-slanting.y, 1e-6));
    });

    test('it is never left dead level or dead upright, the two loops that trap a ball for ever', () {
      final BricksGame game = started();
      final BricksField field = game.field;
      final double open = (game.wall.last.body.bounds.max.y + field.paddleTop) / 2;

      // Level, between the side walls: it would cross the field for ever.
      aim(game, field.centre, open, 1, 0);
      game.advance();
      expect(ballOf(game).velocity.y.abs(), closeTo(BricksGame.minRise * game.ballSpeed, 1e-6));
      expect(ballOf(game).speed, closeTo(game.ballSpeed, 1e-6));
      final double startY = ballOf(game).position.y;
      game.advance(steps: 300);
      expect(game.balls.isEmpty || (ballOf(game).position.y - startY).abs() > 20, isTrue, reason: 'it moved on');

      // Upright, between the paddle and the wall above it: it would bounce on one spot.
      final BricksGame second = started();
      aim(second, field.centre - 50, open, 0, -1);
      second.advance();
      expect(ballOf(second).velocity.x.abs(), closeTo(BricksGame.minDrift * second.ballSpeed, 1e-6));
      expect(ballOf(second).velocity.x, greaterThan(0), reason: 'towards the middle of the field');
    });

    test('a ball that has dropped past the paddle is out: the end of the paddle cannot swat it back', () {
      final BricksGame game = started();
      final BricksField field = game.field;
      game.movePaddleTo(field.centre);
      // Coming down just beyond the right-hand end of the paddle.
      aim(game, field.centre + game.paddleWidth / 2 + 12, field.paddleTop - 20, 0, 1);
      game.advance(steps: 4);
      final BrickBall ball = game.balls.single;
      expect(ball.body.position.y, greaterThan(field.paddleTop));
      expect(ball.isOut, isTrue);
      expect(ball.body.collisionFilter.canCollideWith(game.paddle.collisionFilter), isFalse);

      // The paddle sweeps over it at full speed, and it falls on as if nothing had happened.
      final Vector velocity = ball.body.velocity.clone();
      game.movePaddleTo(field.right);
      game.advance(steps: 3);
      expect(game.paddle.position.x, greaterThan(ball.body.position.x));
      expect(ball.body.velocity.x, closeTo(velocity.x, 1e-9));
      expect(ball.body.velocity.y, closeTo(velocity.y, 1e-9));
      game.advance(steps: 20);
      expect(game.balls, isEmpty);
      expect(game.lives, BricksGame.startLives - 1);
    });

    test('no tunnelling: fast balls fired at everything stay between the walls and out of the bricks', () {
      for (final double aspect in <double>[phone, desktop]) {
        final BricksGame game = started(aspect: aspect);
        skipToLevel(game, brickLevels.length); // The fastest ball, and steel to bounce off.
        final BricksField field = game.field;
        final math.Random random = math.Random(3);
        final BallWatch watch = BallWatch();
        expect(game.ballSpeed, greaterThan(game.field.ballSpeed * 1.2));
        // What the claim rests on: one step of the ball is shorter than anything it could get through.
        expect(game.ballSpeed, lessThan(BricksField.brickHeight));
        expect(game.ballSpeed, lessThan(BricksField.paddleHeight));

        for (int shot = 0; shot < 60; shot++) {
          final double angle = (random.nextDouble() - 0.5) * 2.6; // Up to 75 degrees off upright, either way.
          final double x = field.left + 10 + random.nextDouble() * (field.right - field.left - 20);
          aim(game, x, field.paddleTop - 20 - random.nextDouble() * 60, math.sin(angle), -math.cos(angle));
          for (int step = 0; step < 240 && game.balls.isNotEmpty; step++) {
            // The paddle sweeps to and fro under it all, fast.
            game.movePaddleTo(step ~/ 20 % 2 == 0 ? field.right : field.left);
            game.advance();
            watch.check(game, 'shot $shot, step $step');
            if (game.phase.isOver) break;
          }
          if (game.phase.isOver) break;
        }
      }
    });

    test('no tunnelling: a ball coming down on the paddle always goes back up', () {
      final BricksGame game = started();
      skipToLevel(game, brickLevels.length);
      final BricksField field = game.field;
      final BallWatch watch = BallWatch();
      int returned = 0;
      for (int i = -9; i <= 9; i++) {
        for (final double lean in <double>[-1.2, -0.6, 0, 0.6, 1.2]) {
          game.movePaddleTo(field.centre);
          game.advance(steps: 12);
          // It touches down at x: its centre is one radius above the paddle there, after a descent of 24.
          final double x = field.centre + i / 10 * game.paddleWidth / 2;
          final double y = field.paddleTop - BricksField.ballRadius - 24;
          aim(game, x - math.tan(lean) * 24, y, math.sin(lean), math.cos(lean));
          for (int step = 0; step < 12; step++) {
            game.advance();
            watch.check(game, 'landing at $i/10 leaning $lean, step $step');
          }
          expect(ballOf(game).velocity.y, lessThan(0), reason: 'landing at $i/10 leaning $lean');
          expect(ballOf(game).position.y, lessThan(field.paddleTop));
          returned++;
        }
      }
      expect(returned, 95);
    });
  });

  group('bricks', () {
    test('a soft brick comes loose at the first hit: static to dynamic, scored, and out of the ball\'s way', () {
      final BricksGame game = started()..launch();
      final Brick brick = exposed(game, BrickKind.soft);
      final Body body = brick.body;
      final double y = body.position.y;
      expect(body.isStatic, isTrue);
      expect(body.mass, double.infinity);
      expect(ballMeets(game, body), isTrue);

      strike(game, brick);
      expect(brick.isLoose, isTrue);
      expect(body.isStatic, isFalse);
      // It has the mass of its size again, and the material it was created with.
      expect(body.mass, closeTo(game.field.brickWidth * BricksField.brickHeight * 0.001, 1e-9));
      expect(body.restitution, 0.25);
      expect(body.frictionAir, BricksField.rubbleDrag);
      expect(game.score, BrickKind.soft.points);
      expect(game.rubble, contains(brick));
      expect(game.wall, isNot(contains(brick)));
      expect(ballMeets(game, body), isFalse, reason: 'rubble is on a layer the ball does not collide with');
      expect(ballOf(game).velocity.y, greaterThan(0), reason: 'the ball bounced off it while it was still static');

      // It falls under the game's own gravity (the world has none), turning as it goes.
      game.advance(steps: 60);
      expect(body.position.y, greaterThan(y + 40));
      expect(body.angle.abs(), greaterThan(0.01));
      // And once it is out of the bottom, it is taken out of the world.
      game.advance(steps: 400);
      expect(game.rubble, isEmpty);
      expect(game.engine.world.allBodies(), isNot(contains(body)));
    });

    test('firm bricks take two hits and tough ones three, with a crack for each; steel takes any number', () {
      final BricksGame game = started();
      skipToLevel(game, 2); // The pyramid: its bottom row has all three kinds.
      final int score = game.score;

      final Brick firm = exposed(game, BrickKind.firm);
      strike(game, firm);
      expect((firm.isLoose, firm.hitsLeft, firm.damage), (false, 1, 1));
      expect(game.score, score, reason: 'points come when it comes loose');
      strike(game, firm);
      expect(firm.isLoose, isTrue);
      expect(game.score, score + BrickKind.firm.points);

      final Brick tough = exposed(game, BrickKind.tough);
      strike(game, tough);
      strike(game, tough);
      expect((tough.isLoose, tough.damage), (false, 2));
      strike(game, tough);
      expect(tough.isLoose, isTrue);

      skipToLevel(game, 5); // Steel hangs at the bottom of this one.
      final Brick steel = exposed(game, BrickKind.steel);
      final int before = game.score;
      for (int i = 0; i < 5; i++) {
        strike(game, steel);
      }
      expect(steel.isLoose, isFalse);
      expect(steel.body.isStatic, isTrue);
      expect(game.score, before);
    });

    test('the ball flies straight through rubble, and rubble drops behind the bricks still standing', () {
      final BricksGame game = started();
      // A brick of the top row, with two rows of the wall under it.
      final Brick brick = game.wall.first;
      final double top = brick.body.position.y;
      game.knockLoose(brick, direction: Vector(0, 1));
      game.advance(steps: 60);
      expect(brick.body.position.y, greaterThan(top + 3 * BricksField.rowPitch), reason: 'the wall did not hold it');
      expect(brick.body.position.x, closeTo(game.wall.first.body.position.x - 31.6, 3), reason: 'it fell straight');

      // The ball comes up from under the rubble, on a line through its middle.
      final Vector rubble = brick.body.position;
      aim(game, rubble.x - 12, rubble.y + 60, 0.2, -1);
      final Vector heading = ballOf(game).velocity.normalise();
      bool overlapped = false;
      for (int i = 0; i < 8; i++) {
        game.advance();
        overlapped = overlapped || Query.point(<Body>[brick.body], ballOf(game).position).isNotEmpty;
        expect(Vector.dot(ballOf(game).velocity.normalise(), heading), closeTo(1, 1e-9), reason: 'step $i');
      }
      expect(overlapped, isTrue, reason: 'the test did not send the ball through the rubble');
    });

    test('rubble that lands on a still paddle chips it: once a piece, four at most, and crumbles away', () {
      final BricksGame game = started();
      final double whole = game.paddleWidth;
      final Body paddle = game.paddle;

      void dropOnPaddle(Brick brick) {
        final int chips = game.chips;
        brick.capsule = null; // A wide-paddle capsule would mend the paddle again.
        game.movePaddleTo(brick.body.position.x);
        game.advance(steps: 40); // The paddle gets there and stands still.
        game.knockLoose(brick, direction: Vector(0, 1));
        for (int i = 0; i < 400 && !brick.isSpent; i++) {
          game.advance();
        }
        expect(brick.isSpent, isTrue, reason: 'it landed');
        expect(game.chips, math.min(chips + 1, BricksGame.maxChips));
      }

      final Brick first = exposed(game, BrickKind.soft);
      dropOnPaddle(first);
      expect(game.paddleFlash, greaterThan(0.9));
      game.advance(steps: 30);
      expect(game.paddleWidth, closeTo(whole * 0.9, 1e-6));
      expect(widthOf(paddle), closeTo(whole * 0.9, 1e-6), reason: 'the body itself is narrower');
      expect(game.score, 10, reason: 'nothing for being hit');

      // The same piece lies on the paddle for a moment and does no more harm, then it is gone.
      game.advance(steps: 90);
      expect(game.chips, 1);
      expect(game.rubble, isNot(contains(first)));
      expect(game.engine.world.allBodies(), isNot(contains(first.body)));

      for (int i = 0; i < 5; i++) {
        dropOnPaddle(exposed(game, BrickKind.soft));
      }
      game.advance(steps: 30);
      expect(game.chips, BricksGame.maxChips);
      expect(game.paddleWidth, closeTo(whole * 0.6, 1e-6));
    });

    test('a paddle on the move bats rubble away instead, for points', () {
      final BricksGame game = started();
      final BricksField field = game.field;
      final Brick brick = exposed(game, BrickKind.soft);
      game.knockLoose(brick, direction: Vector(0, 1));
      final int score = game.score;

      // The rubble is about to touch down beside the paddle, which then sweeps in under it.
      game.movePaddleTo(field.centre);
      game.advance(steps: 20);
      brick.body
        ..setPosition(Vector(field.centre + 70, field.paddleTop - 16))
        ..setAngle(0)
        ..setAngularVelocity(0)
        ..setVelocity(Vector(0, 3));
      for (int i = 0; i < 12 && !brick.isSpent; i++) {
        game.movePaddleTo(field.right);
        game.advance();
      }
      expect(brick.isSpent, isTrue);
      expect(game.chips, 0);
      expect(game.paddleWidth, game.field.paddleWidth);
      expect(game.score, score + BricksGame.batPoints);
      // The kick is real: the moving static body has knocked it along.
      expect(brick.body.velocity.x, greaterThan(1));
    });

    test('rubble that misses the paddle leaves through the open bottom and is removed', () {
      final BricksGame game = started();
      final Brick brick = exposed(game, BrickKind.soft);
      game.movePaddleTo(brick.body.position.x < game.field.centre ? game.field.right : game.field.left);
      game.knockLoose(brick, direction: Vector(0, 1));
      final int bodies = game.engine.world.allBodies().length;
      game.advance(steps: 400);
      expect(game.rubble, isEmpty);
      expect(game.chips, 0);
      expect(game.engine.world.allBodies().length, bodies - 1);
    });

    test('bricks knocked loose in a row are worth more, until the ball is back at the paddle', () {
      final BricksGame game = started();
      expect(game.multiplier, 1);
      for (int i = 0; i < 4; i++) {
        game.knockLoose(exposed(game, BrickKind.soft));
      }
      expect(game.score, 4 * BrickKind.soft.points);
      expect(game.multiplier, 2);
      game.knockLoose(exposed(game, BrickKind.soft));
      expect(game.score, 6 * BrickKind.soft.points);

      // Back to the paddle (kept clear of the falling rubble): the run is over.
      game.movePaddleTo(game.field.right);
      game.advance(steps: 20);
      aim(game, game.paddle.position.x, game.field.paddleTop - 20, 0, 1);
      game.advance(steps: 6);
      expect(ballOf(game).velocity.y, lessThan(0));
      expect(game.multiplier, 1);
    });
  });

  group('capsules', () {
    test('a capsule is a sensor that sinks at a steady speed; caught, it scores; missed, it is removed', () {
      final BricksGame game = started();
      final Brick brick = exposed(game, BrickKind.soft)..capsule = CapsuleKind.slow;
      game.movePaddleTo(brick.body.position.x < game.field.centre ? game.field.right : game.field.left);
      game.knockLoose(brick);
      final Capsule capsule = game.capsules.single;
      expect(capsule.kind, CapsuleKind.slow);
      expect(capsule.body.isSensor, isTrue);
      for (int i = 0; i < 100; i++) {
        game.advance();
        expect(capsule.body.velocity.y, closeTo(BricksField.capsuleSpeed, 1e-9), reason: 'no gravity, no drag');
      }
      game.advance(steps: 400);
      expect(game.capsules, isEmpty, reason: 'it fell out of the bottom');
      expect(game.engine.world.allBodies(), isNot(contains(capsule.body)));
      expect(game.effectLeft(CapsuleKind.slow), 0);
      expect(game.score, BrickKind.soft.points);

      collect(game, CapsuleKind.slow);
      expect(game.score, 2 * BrickKind.soft.points + BricksGame.capsulePoints);
      expect(game.effectLeft(CapsuleKind.slow), closeTo(CapsuleKind.slow.seconds, 0.05));
    });

    test('wide: the paddle grows by half and is mended, for twelve seconds', () {
      final BricksGame game = started();
      final double whole = game.paddleWidth;
      collect(game, CapsuleKind.wide);
      expect(game.chips, 0);
      game.advance(steps: 40);
      expect(game.paddleWidth, closeTo(whole * BricksGame.wideFactor, 1e-6));
      expect(widthOf(game.paddle), closeTo(whole * BricksGame.wideFactor, 1e-6));
      // It still stops at the walls.
      game.movePaddleTo(game.field.right + 100);
      game.advance(steps: 40);
      expect(game.paddle.position.x + game.paddleWidth / 2, closeTo(game.field.right, 1e-6));

      game.advance(steps: 6 * 60);
      expect(game.effectLeft(CapsuleKind.wide), inExclusiveRange(4, 6), reason: 'the time left is counted down');
      game.advance(steps: 6 * 60);
      expect(game.effectLeft(CapsuleKind.wide), 0);
      expect(game.paddleWidth, closeTo(whole, 1e-6));
    });

    test('slow: every ball drops to 70 % speed for eight seconds', () {
      final BricksGame game = started();
      final double full = game.ballSpeed;
      collect(game, CapsuleKind.slow);
      expect(game.ballSpeed, closeTo(full * BricksGame.slowFactor, 1e-9));
      game.launch();
      game.advance(steps: 40); // The change of speed is eased in.
      expect(ballOf(game).speed, closeTo(full * BricksGame.slowFactor, 0.02));
      // (With no ball in flight the clock still runs.)
      final BricksGame waiting = started();
      collect(waiting, CapsuleKind.slow);
      waiting.advance(steps: 8 * 60 + 2);
      expect(waiting.effectLeft(CapsuleKind.slow), 0);
      expect(waiting.ballSpeed, closeTo(full, 1e-9));
    });

    test('heavy: one hit knocks any breakable brick loose', () {
      final BricksGame game = started();
      skipToLevel(game, 2);
      collect(game, CapsuleKind.heavy);
      final Brick tough = exposed(game, BrickKind.tough);
      strike(game, tough);
      expect(tough.isLoose, isTrue);
      expect(game.effectLeft(CapsuleKind.heavy), inExclusiveRange(0, CapsuleKind.heavy.seconds));

      skipToLevel(game, 5);
      collect(game, CapsuleKind.heavy);
      final Brick steel = exposed(game, BrickKind.steel);
      strike(game, steel);
      expect(steel.isLoose, isFalse, reason: 'steel stays steel');
    });

    test('multi: every ball in flight becomes three, nine at the most', () {
      final BricksGame game = started();
      aim(game, game.field.centre, game.field.paddleTop - 200, 0.3, -1);

      /// Drops a multi-ball capsule and brings it straight down to the paddle, while the balls are still in the air.
      void catchOne() {
        final Brick brick = exposed(game, BrickKind.soft)..capsule = CapsuleKind.multi;
        game.knockLoose(brick);
        final Capsule capsule = game.capsules.last;
        capsule.body.setPosition(Vector(game.paddle.position.x, game.field.paddleTop - 12));
        for (int i = 0; i < 12 && game.capsules.contains(capsule); i++) {
          game.advance();
        }
      }

      catchOne();
      expect(game.balls.length, 3);
      final Set<String> headings = <String>{
        for (final BrickBall ball in game.balls) ball.body.velocity.x.toStringAsFixed(1),
      };
      expect(headings.length, 3, reason: 'they fan out');
      for (final BrickBall ball in game.balls) {
        expect(ball.body.speed, closeTo(game.ballSpeed, 0.01));
      }

      catchOne();
      expect(game.balls.length, BricksGame.maxBalls);
      catchOne();
      expect(game.balls.length, BricksGame.maxBalls);
    });

    test('multi: caught with the ball still on the paddle, it launches it first', () {
      final BricksGame game = started();
      collect(game, CapsuleKind.multi);
      expect(game.isServing, isFalse);
      expect(game.balls.length, 3);
    });
  });

  group('lives and levels', () {
    test('a ball out of the bottom costs a life and clears the capsules at work; the third ends the game', () {
      final BricksGame game = started();
      collect(game, CapsuleKind.wide);
      expect((game.lives, game.stats.first.value), (3, '3'));

      for (int life = 3; life > 0; life--) {
        expect(game.lives, life);
        expect(game.isServing, isTrue);
        game.movePaddleTo(game.field.left);
        game.advance(steps: 30);
        aim(game, game.field.right - 30, game.field.paddleTop - 30, 0, 1);
        for (int i = 0; i < 40 && game.balls.isNotEmpty; i++) {
          game.advance();
        }
      }
      expect(game.lives, 0);
      expect(game.effectLeft(CapsuleKind.wide), 0);
      expect(game.phase, GamePhase.lost);
      expect(game.resultTitle, 'Out of balls');
      expect(game.resultDetail, contains('Level 1 of 5'));

      // Over is over: nothing moves any more.
      final double x = game.paddle.position.x;
      game.movePaddleTo(game.field.centre);
      game.advance(steps: 10);
      expect(game.paddle.position.x, x);
    });

    test('a cleared wall brings the next one, a faster ball and a bonus; the fifth wins the game', () {
      final BricksGame game = started();
      final double speed = game.ballSpeed;
      final List<String> walls = <String>[];
      int score = 0;

      for (int level = 1; level <= brickLevels.length; level++) {
        expect(game.level, level);
        expect(game.stats.last.value, '$level/${brickLevels.length}');
        expect(game.isServing, isTrue, reason: 'every wall starts with a ball on the paddle');
        expect(game.ballSpeed, closeTo(speed * (1 + BricksGame.levelSpeedUp * (level - 1)), 1e-9));
        expect(game.wall.where((b) => b.kind.breakable).length, greaterThan(20));
        walls.add(game.currentLevel.name);

        // Leave one brick for the ball, so that the wall is cleared by play. (No capsules: one of them slows the
        // ball down.)
        game.launch();
        final Brick last = exposed(game, BrickKind.soft);
        for (final Brick brick in List<Brick>.of(game.wall)) {
          brick.capsule = null;
          if (brick.kind.breakable && brick != last) game.knockLoose(brick);
        }
        expect(game.level, level, reason: 'one brick is still standing');
        score = game.score;
        final int worth = BrickKind.soft.points * game.multiplier;
        strike(game, last);
        game.advance();
        expect(game.score, score + worth + BricksGame.levelBonus * level);
      }

      expect(walls.toSet().length, brickLevels.length);
      expect(game.phase, GamePhase.won);
      expect(game.resultTitle, 'All five walls down');
      expect(game.resultDetail, '3 balls to spare');
    });

    test('the paddle is mended, and steel swept away, when a wall is cleared', () {
      final BricksGame game = started();
      skipToLevel(game, 4);
      expect(game.wall.where((b) => b.kind == BrickKind.steel), isNotEmpty);
      final Brick brick = exposed(game, BrickKind.soft);
      game.movePaddleTo(brick.body.position.x);
      game.advance(steps: 40);
      game.knockLoose(brick, direction: Vector(0, 1));
      for (int i = 0; i < 400 && game.chips == 0; i++) {
        game.advance();
      }
      expect(game.chips, 1);
      game.advance(steps: 30);
      expect(game.paddleWidth, closeTo(game.field.paddleWidth * 0.9, 1e-6));

      skipToLevel(game, 5);
      expect(game.chips, 0);
      expect(game.paddleWidth, closeTo(game.field.paddleWidth, 1e-6));
      // Only the new wall is standing: no brick of the old one is left in the world.
      final Iterable<Body> bricks = game.engine.world.allBodies().where((body) => body.userData is Brick);
      expect(bricks.toSet(), <Body>{for (final Brick b in game.wall) b.body});
      expect(game.wall.where((b) => b.kind == BrickKind.steel).length, 3);
    });

    test('restart puts everything back', () {
      final BricksGame game = started();
      final int bricks = game.wall.length;
      final Engine engine = game.engine;
      collect(game, CapsuleKind.wide);
      collect(game, CapsuleKind.heavy);
      skipToLevel(game, 3);
      game.launch();
      game.movePaddleTo(30);
      game.steer(-1);
      game.advance(steps: 50);
      expect(game.score, greaterThan(0));

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect((game.score, game.elapsed, game.lives, game.level, game.chips, game.multiplier), (0, 0, 3, 1, 0, 1));
      expect(game.isServing, isTrue);
      expect(game.balls, isEmpty);
      expect(game.rubble, isEmpty);
      expect(game.capsules, isEmpty);
      expect(game.wall.length, bricks);
      expect(game.wall.every((b) => b.hitsLeft == b.kind.hits && !b.isLoose && b.body.isStatic), isTrue);
      for (final CapsuleKind kind in CapsuleKind.values) {
        expect(game.effectLeft(kind), 0);
      }
      expect(game.paddleWidth, game.field.paddleWidth);
      expect(game.paddle.position.x, game.field.centre);
      expect(game.engine, isNot(same(engine)));
      expect(game.engine.world.allBodies().length, bricks + 4);

      // And the held key is forgotten.
      game.start();
      game.advance(steps: 10);
      expect(game.paddle.position.x, game.field.centre);
    });
  });

  group('autoplay', () {
    for (final (String name, double aspect) in const <(String, double)>[('phone', phone), ('wide', desktop)]) {
      test('it clears the first wall on a $name stage, and nothing ever leaves through a wall', () {
        final BricksGame game = newGame(aspect: aspect, autoplay: true)..start();
        final BallWatch watch = BallWatch();
        int mostBodies = 0;
        for (int step = 0; step < 5 * 60 * 60 && game.level == 1 && !game.phase.isOver; step++) {
          game.advance();
          watch.check(game, 'step $step');
          mostBodies = math.max(mostBodies, game.engine.world.allBodies().length);
        }
        expect(game.level, 2, reason: 'five minutes were not enough');
        expect(game.score, greaterThan(400));
        expect(game.lives, greaterThanOrEqualTo(2));
        expect(mostBodies, lessThan(150));
      });
    }

    test('a quarter of an hour of it: balls stay in the field, rubble is cleared away, the game goes on', () {
      final BricksGame game = newGame(autoplay: true)..start();
      final BricksField field = game.field;
      final BallWatch watch = BallWatch();
      int highest = 1;
      for (int step = 0; step < 15 * 60 * 60; step++) {
        if (game.phase.isOver) {
          game
            ..restart()
            ..start();
        }
        game.advance();
        watch.check(game, 'step $step');
        highest = math.max(highest, game.level);
        if (step % 600 != 0) continue;
        expect(game.engine.world.allBodies().length, lessThan(150));
        for (final Brick brick in game.rubble) {
          final Vector at = brick.body.position;
          expect(at.x.isFinite && at.y.isFinite, isTrue);
          expect(at.x, inInclusiveRange(field.left - 2, field.right + 2), reason: 'rubble stays between the walls');
          expect(at.y, greaterThan(0));
        }
      }
      expect(highest, greaterThanOrEqualTo(3));
    });

    test('the preview plays a small wall of its own, lightly, and keeps scoring', () {
      final BricksGame game = BricksGame(preview: true)..restart();
      addTearDown(game.dispose);
      expect(game.phase, GamePhase.playing);
      expect(game.field, BricksField.preview);
      expect(game.currentLevel, previewLevel);
      expect(game.engine.world.allBodies().length, lessThan(40));

      game.fitStage(desktop);
      expect(game.field, BricksField.preview, reason: 'the miniature has one shape');

      int best = 0;
      for (int second = 0; second < 60; second++) {
        game.advance(steps: 60);
        best = math.max(best, game.score);
      }
      expect(best, greaterThan(100));
      expect(game.phase, GamePhase.playing);
    });
  });

  group('stage', () {
    Future<BricksGame> pumpStage(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final BricksGame game = BricksGame(preview: false)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(
        MaterialApp(home: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context))),
      );
      return game;
    }

    Future<void> play(WidgetTester tester, int frames) async {
      for (int i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
    }

    testWidgets('on a phone: eleven columns fill the stage; a drag moves the paddle and a tap launches', (
      tester,
    ) async {
      const Size size = Size(374, 640);
      final BricksGame game = await pumpStage(tester, size);
      final BricksField field = game.field;
      expect(field.columns, 11);
      expect(field.width / field.height, closeTo(size.aspectRatio, 1e-9), reason: 'no bars');
      final double scale = size.width / field.width;

      // Before the game starts the stage does not listen.
      await tester.tapAt(const Offset(100, 500));
      await play(tester, 5);
      expect(game.isServing, isTrue);
      expect(game.paddle.position.x, field.centre);

      game.start();
      await tester.pump();

      // A finger goes down and drags: the paddle goes where it is, and the ball stays put.
      final TestGesture finger = await tester.startGesture(const Offset(300, 600));
      await play(tester, 20);
      expect(game.paddle.position.x, closeTo(300 / scale, 0.5));
      await finger.moveTo(const Offset(80, 610));
      await play(tester, 20);
      expect(game.paddle.position.x, closeTo(80 / scale, 0.5));
      await finger.up();
      await play(tester, 2);
      expect(game.isServing, isTrue, reason: 'a drag is not a tap');

      await tester.tapAt(const Offset(80, 400));
      await play(tester, 30);
      expect(game.isServing, isFalse);
      expect(game.balls.single.body.position.y, lessThan(field.paddleTop - 100), reason: 'the ball is on its way');
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a wide screen: more columns fill the stage; the mouse steers by hovering and launches by a click', (
      tester,
    ) async {
      const Size size = Size(930, 650);
      final BricksGame game = await pumpStage(tester, size);
      final BricksField field = game.field;
      expect(field.columns, 17);
      expect(field.width / field.height, closeTo(size.aspectRatio, 1e-9), reason: 'no bars');
      expect(game.wall.length, 17 * 3);
      final double scale = size.width / field.width;

      game.start();
      await tester.pump();
      final TestGesture mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(465, 300));
      await mouse.moveTo(const Offset(700, 300));
      await play(tester, 30);
      expect(game.paddle.position.x, closeTo(700 / scale, 0.5));

      await mouse.down(const Offset(700, 300));
      await mouse.up();
      await play(tester, 10);
      expect(game.isServing, isFalse);
      expect(game.balls, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('in the page: the keys steer and Space launches, on a phone and on a wide screen', (tester) async {
      for (final Size size in const <Size>[Size(390, 780), Size(1280, 760)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final BricksGame game = BricksGame(preview: false)..restart();
        addTearDown(game.dispose);
        await tester.pumpWidget(MaterialApp(home: GamePage(info: bricksGame, game: game)));
        await tester.pump();
        expect(game.field.columns, size.width > 900 ? greaterThan(11) : 11);

        // Space starts the game (the page's doing), then launches the ball (the game's).
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 300));
        expect(game.phase, GamePhase.playing);
        expect(game.isServing, isTrue);

        final double centre = game.paddle.position.x;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        await play(tester, 15);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        final double right = game.paddle.position.x;
        expect(right, greaterThan(centre + 40));
        await play(tester, 10);
        expect(game.paddle.position.x, right);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await play(tester, 15);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        expect(game.paddle.position.x, lessThan(right - 40));

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await play(tester, 10);
        expect(game.isServing, isFalse);
        expect(game.balls, hasLength(1));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('engine: a perfectly bouncy ball that meets a wall at a shallow angle', () {
    /// A ball crossing the field at (1, -5) a step meets a wall whose face is at x = 200, closing at one unit a
    /// step. Returns the ball after it has had time to bounce.
    Body graze({double? restingThreshold}) {
      final Engine engine = Engine.create(
        EngineOptions(gravity: EngineGravityOptions(scale: 0), restingThreshold: restingThreshold),
      );
      final Body wall = Bodies.rectangle(220, 200, 40, 400, BodyOptions(isStatic: true));
      final Body ball = Bodies.circle(
        150,
        300,
        6,
        BodyOptions(
          restitution: 1,
          friction: 0,
          frictionStatic: 0,
          frictionAir: 0,
          inertia: double.infinity,
          velocity: Vector(1, -5),
        ),
      );
      engine.world.add(<Body>[wall, ball]);
      for (int i = 0; i < 80; i++) {
        engine.update();
      }
      return ball;
    }

    test('is held by the wall by default: contacts slower than two units a step are resting ones', () {
      // This is what lets piles settle under gravity, and why BricksGame finishes such bounces itself (_steady).
      final Body ball = graze();
      expect(ball.velocity.x, closeTo(0, 0.05), reason: 'it lost the unit a step it had towards the wall');
      expect(ball.velocity.y, closeTo(-5, 1e-6), reason: 'and slides up the wall');
      expect(ball.position.x, greaterThan(193));
    });

    test('leaves the wall as it came when the engine is told to bounce slow contacts too', () {
      final Body ball = graze(restingThreshold: 0.01);
      expect(ball.velocity.x, closeTo(-1, 1e-6));
      expect(ball.velocity.y, closeTo(-5, 1e-6));
      expect(ball.position.x, lessThan(190));
    });
  });
}

/// Watches the balls of a game, step by step, for one that is where no ball can be: beyond a wall, inside a brick of
/// the wall, or through the top of the paddle.
///
/// A ball moves less than the thickness of a brick or of the paddle per step, so one that passed through either
/// would be seen inside it on the way.
class BallWatch {
  // Where each ball was a step ago, relative to the middle of the paddle, and half the paddle's width then.
  final Map<BrickBall, Vector> _before = <BrickBall, Vector>{};
  double _halfBefore = 0;

  /// Checks the balls of [game]; call it after every step. [when] names the step in a failure.
  void check(BricksGame game, String when) {
    final BricksField field = game.field;
    final Vector paddle = game.paddle.position;
    final double half = game.paddleWidth / 2;
    const double halfHeight = BricksField.paddleHeight / 2;

    _before.removeWhere((ball, _) => !game.balls.contains(ball));
    for (final BrickBall ball in game.balls) {
      final Vector at = ball.body.position;
      expect(at.x, inInclusiveRange(field.left, field.right), reason: '$when: through a side wall at $at');
      expect(at.y, greaterThanOrEqualTo(BricksField.wall), reason: '$when: through the top wall at $at');
      for (final Brick brick in game.wall) {
        expect(brick.body.bounds.contains(at), isFalse, reason: '$when: inside a ${brick.kind.name} brick at $at');
      }

      // Inside the paddle now, having been over it a step ago: it came through the top face. (A ball that was
      // already beside the paddle when the paddle's end swept over it is lost, not tunnelling.)
      final Vector now = Vector(at.x - paddle.x, at.y - paddle.y);
      final Vector? before = _before[ball];
      if (before != null && now.x.abs() < half && now.y.abs() < halfHeight) {
        final bool wasOverIt = before.y <= -halfHeight && before.x.abs() < _halfBefore;
        expect(wasOverIt, isFalse, reason: '$when: through the top of the paddle at $at');
      }
      _before[ball] = now;
    }
    _halfBefore = half;
  }
}
