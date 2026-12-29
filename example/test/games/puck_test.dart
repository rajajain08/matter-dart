import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/puck/puck_game.dart';
import 'package:example/games/puck/puck_pilot.dart';
import 'package:example/games/puck/puck_table.dart';
import 'package:example/games/puck/puck_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

const double _w = PuckTable.width;
const double _l = PuckTable.length;
const double _r = PuckTable.puckRadius;

/// A game that has been started, with its machine at [level].
PuckGame _playing({int level = 1}) {
  final PuckGame game = PuckGame(preview: false, level: level)..restart();
  addTearDown(game.dispose);
  game.start();
  return game;
}

/// Puts the puck at ([x], [y]) moving at ([vx], [vy]).
void _send(PuckGame game, double x, double y, double vx, double vy) {
  game.puck!
    ..setPosition(Vector(x, y))
    ..setVelocity(Vector(vx, vy));
}

/// Steps until there is a puck on the table again (after a goal there is none for about a second).
void _awaitPuck(PuckGame game) {
  for (int i = 0; i < 200 && game.puck == null && game.isRunning; i++) {
    game.advance();
  }
}

/// Shoots the puck into the goal that [conceding] defends, from just in front of it and well away from the mallet,
/// and steps until the goal is counted.
void _scoreAgainst(PuckGame game, Side conceding) {
  _awaitPuck(game);
  final int before = game.score + game.machineScore;
  _send(game, PuckTable.postRight - 24, conceding.yAt(16), 0, -conceding.forward * 10);
  for (int i = 0; i < 10 && game.score + game.machineScore == before; i++) {
    game.advance();
  }
  expect(game.score + game.machineScore, before + 1, reason: 'the shot went in');
}

/// Plays a whole match that ends [player] : [machine].
void _playMatch(PuckGame game, {required int player, required int machine}) {
  final bool playerWins = player > machine;
  for (int i = 0; i < (playerWins ? machine : player); i++) {
    _scoreAgainst(game, playerWins ? Side.player : Side.machine);
  }
  for (int i = 0; i < PuckGame.goalsToWin; i++) {
    _scoreAgainst(game, playerWins ? Side.machine : Side.player);
  }
  game.advance(steps: 90); // the last celebration
  expect(game.phase, playerWins ? GamePhase.won : GamePhase.lost);
  expect((game.score, game.machineScore), (player, machine));
}

/// A first-to-seven match between the machine at [level] and a clumsy player, whose mallet simply goes for where
/// the puck was a fifth of a second ago, wherever that is. Such a player never defends, hits the puck from
/// whichever side it comes at it, and knocks a fair number into its own goal. Returns the goals of the player and
/// of the machine, and how long the match took in seconds.
(int, int, double) _clumsyMatch(int level, int seed) {
  final PuckGame game = PuckGame(preview: false, level: level, seed: seed)..restart();
  game.start();
  final List<Vector> seen = <Vector>[];
  // Five minutes at most: a match that is still open then counts for neither side.
  while (game.isRunning && game.elapsed < 300) {
    final Body? puck = game.puck;
    if (puck == null) {
      seen.clear();
    } else {
      seen.add(puck.position.clone());
      game.aimAt(seen[seen.length > 12 ? seen.length - 12 : 0]);
    }
    game.advance();
  }
  final (int, int, double) result = (game.score, game.machineScore, game.elapsed);
  game.dispose();
  return result;
}

void main() {
  group('the table', () {
    test('keeps a mallet in its own half, off the rails and out of the rounded corners', () {
      const double r = PuckTable.malletRadius;
      final Vector deep = PuckTable.reach(Side.player, Vector(_w / 2, _l + 500));
      expect(deep.y, _l - r);
      final Vector across = PuckTable.reach(Side.player, Vector(_w / 2, 0));
      expect(across.y, _l / 2 + r, reason: 'the edge of the mallet stops at the centre line');
      expect(PuckTable.reach(Side.machine, Vector(_w / 2, _l)).y, _l / 2 - r);
      expect(PuckTable.reach(Side.machine, Vector(-99, 100)).x, r);

      // In a corner the mallet follows the arc: it stays inside the circle the corner is part of.
      final Vector corner = PuckTable.reach(Side.player, Vector(0, _l));
      final Vector arc = Vector(PuckTable.corner, _l - PuckTable.corner);
      expect(Vector.distance(corner, arc), closeTo(PuckTable.corner - r, 1e-9));
      // A point that is already allowed is left alone.
      final Vector free = Vector(200, 400);
      expect(Vector.distance(PuckTable.reach(Side.player, free), free), 0);
    });

    test('knows what is on it: the surface and the goal mouths, not the rails', () {
      expect(PuckTable.holds(PuckTable.centre, _r), isTrue);
      expect(PuckTable.holds(Vector(_r, _l / 2), _r), isTrue, reason: 'touching the side rail');
      expect(PuckTable.holds(Vector(_r - 2, _l / 2), _r), isFalse, reason: 'two units into the side rail');
      expect(PuckTable.holds(Vector(_r - 2, _l / 2), _r, slack: 3), isTrue);
      expect(PuckTable.holds(Vector(20, 20), _r), isFalse, reason: 'in the rounded corner');
      expect(PuckTable.holds(Vector(60, 6), _r), isFalse, reason: 'in the end wall beside the goal');
      expect(PuckTable.holds(Vector(_w / 2, -20), _r), isTrue, reason: 'inside the far goal');
      expect(PuckTable.holds(Vector(_w / 2, _l + 20), _r), isTrue, reason: 'inside the near goal');
      expect(PuckTable.holds(Vector(_w / 2, -PuckTable.goalDepth), _r), isFalse, reason: 'through the back of it');
      expect(PuckTable.holds(Vector(PuckTable.postLeft + 4, -20), _r), isFalse, reason: 'in the side of the goal');
    });

    test('is made of static walls, two goal sensors, two static mallets and nothing else', () {
      final PuckTable table = PuckTable();
      expect(table.walls.every((Body wall) => wall.isStatic && !wall.isSensor), isTrue);
      expect(table.walls.length, 2 + 4 + 2 + 4 * 3, reason: 'sides, end pieces, goal backs and three flats a corner');
      expect(table.goals.values.every((Body goal) => goal.isSensor && goal.isStatic), isTrue);
      expect(table.mallets.values.every((Body mallet) => mallet.isStatic && mallet.isCircle), isTrue);
      expect(table.goals[Side.player]!.position.y, greaterThan(_l));
      expect(table.goals[Side.machine]!.position.y, lessThan(0));
    });
  });

  group('a match', () {
    test('starts at 0 : 0 on level 1 with a slow serve towards the player, and nothing falls', () {
      final PuckGame game = PuckGame(preview: false)..restart();
      addTearDown(game.dispose);
      expect((game.score, game.machineScore, game.level), (0, 0, 1));
      expect(game.engine.gravity.x, 0);
      expect(game.engine.gravity.y, 0);
      expect(Vector.distance(game.puck!.position, PuckTable.centre), 0);
      expect(game.puck!.velocity.y, greaterThan(0), reason: 'towards the near end');
      expect(game.puck!.speed, closeTo(2.6, 1e-9));
      expect(game.stats.map((GameStat stat) => '${stat.label} ${stat.value}'), ['Machine 0', 'Level 1']);
    });

    test('a serve that nobody touches never ends up in the goal of the side it was meant for', () {
      for (final int level in [1, 2, 3, PilotSkill.levels]) {
        for (int seed = 0; seed < 12; seed++) {
          final PuckGame game = PuckGame(preview: false, level: level, seed: seed)..restart();
          addTearDown(game.dispose);
          game.start();
          final double across = game.puck!.velocity.x.abs() / game.puck!.speed;
          // On the first two levels the serve goes by way of the side rail; after that, straighter down the table.
          expect(across, level <= 2 ? inInclusiveRange(0.78, 0.89) : inInclusiveRange(0.43, 0.59));

          // Until it has all but stopped. The player does nothing, and the machine cannot reach into this half.
          double furthest = 0;
          for (int step = 0; step < 900 && game.puck != null && game.puck!.speed > 0.35; step++) {
            game.advance();
            if (game.puck != null && game.puck!.position.y > furthest) furthest = game.puck!.position.y;
          }
          expect(game.machineScore, 0, reason: 'level $level, serve $seed');
          if (level <= 2) {
            expect(furthest, inExclusiveRange(_l / 2 + 100, _l - _r), reason: 'it stops short of the end wall');
          } else {
            expect(furthest, greaterThan(_l - 2 * _r), reason: 'it meets the end wall, beside the goal');
          }
        }
      }
    });

    test('the puck in the far goal is one goal for the player, and the machine gets the serve', () {
      final PuckGame game = _playing();
      _send(game, PuckTable.postRight - 24, 16, 0, -10);
      game.advance(steps: 4);
      expect(game.score, 1);
      expect(game.machineScore, 0);
      expect(game.puck, isNull, reason: 'the puck is taken off the table');
      expect(game.lastScorer, Side.player);
      expect(game.celebration, greaterThan(0.9));

      // Nothing more is counted while the table is empty, and the celebration fades.
      game.advance(steps: 40);
      expect(game.score, 1);
      expect(game.puck, isNull);
      expect(game.celebration, lessThan(0.5));

      _awaitPuck(game);
      expect(game.elapsed, closeTo(4 / 60 + 1.1, 0.1), reason: 'served about a second after the goal');
      expect(game.puck!.velocity.y, lessThan(0), reason: 'towards the machine, which let it in');
      expect(Vector.distance(game.puck!.position, PuckTable.centre), lessThan(4));
    });

    test('the puck in the near goal is one goal for the machine, and the player gets the serve', () {
      final PuckGame game = _playing();
      _send(game, PuckTable.postLeft + 24, _l - 16, 0, 10);
      game.advance(steps: 4);
      expect(game.machineScore, 1);
      expect(game.score, 0);
      expect(game.stats.first.value, '1');
      _awaitPuck(game);
      expect(game.puck!.velocity.y, greaterThan(0));
    });

    test('a puck that only slides across the mouth of a goal does not score', () {
      final PuckGame game = _playing();
      // The player's mallet out of the way, then the puck along the near end wall, its edge on the goal line.
      game.aimAt(Vector(300, 330));
      game.advance(steps: 40);
      _send(game, 50, _l - _r - 1, 9, 0);
      game.advance(steps: 28);
      expect(game.machineScore, 0);
      expect(game.puck!.position.x, greaterThan(PuckTable.postRight), reason: 'it is past the far post');
    });

    test('a goal is counted once, however long the puck would have stayed in it', () {
      final PuckGame game = _playing();
      int notified = 0;
      game.addListener(() => notified++);
      // Slowly into the far goal: it would be touching the sensor for many steps.
      _send(game, PuckTable.postRight - 24, 6, 0, -1.5);
      game.advance(steps: 30);
      expect(game.score, 1);
      expect(notified, 1);
    });

    test('seven goals win the match, and a clear win raises the level', () {
      final PuckGame game = _playing();
      int notified = 0;
      game.addListener(() => notified++);
      _playMatch(game, player: 7, machine: 0);
      expect(notified, greaterThanOrEqualTo(8), reason: 'the score bar hears of every goal and of the end');
      expect(game.resultTitle, 'You win 7–0');
      expect(game.resultDetail, contains('level 2'));
      expect(game.level, 1, reason: 'the finished match keeps its level');

      game.restart();
      expect(game.level, 2);
      expect((game.score, game.machineScore), (0, 0));
    });

    test('a narrow win keeps the level', () {
      final PuckGame game = _playing(level: 3);
      _playMatch(game, player: 7, machine: 5);
      expect(game.resultTitle, 'You win 7–5');
      expect(game.resultDetail, contains('Win by three'));
      game.restart();
      expect(game.level, 3);
    });

    test('seven goals against lose it, and a heavy defeat lowers the level', () {
      final PuckGame game = _playing(level: 3);
      _playMatch(game, player: 1, machine: 7);
      expect(game.resultTitle, 'You lose 1–7');
      expect(game.resultDetail, contains('level 2'));
      game.restart();
      expect(game.level, 2);
    });

    test('the level never leaves 1 to ${PilotSkill.levels}', () {
      final PuckGame low = _playing();
      _playMatch(low, player: 0, machine: 7);
      expect(low.resultDetail, isNot(contains('level')));
      low.restart();
      expect(low.level, 1);

      final PuckGame high = _playing(level: PilotSkill.levels);
      _playMatch(high, player: 7, machine: 0);
      expect(high.resultDetail, contains('at its best'));
      high.restart();
      expect(high.level, PilotSkill.levels);
    });

    test('restart clears the match and keeps the level', () {
      final PuckGame game = _playing(level: 4);
      _scoreAgainst(game, Side.machine);
      _scoreAgainst(game, Side.player);
      game.aimAt(Vector(40, 400));
      game.steer(1, 0);
      game.advance(steps: 30);
      final Engine before = game.engine;

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect((game.score, game.machineScore, game.level), (0, 0, 4));
      expect(game.engine, isNot(same(before)), reason: 'a new world');
      expect(game.lastScorer, isNull);
      expect(game.celebration, 0);
      expect(game.trail.points, isEmpty);
      expect(Vector.distance(game.puck!.position, PuckTable.centre), 0);
      for (final Side side in Side.values) {
        expect(Vector.distance(game.mallet(side).position, PuckTable.guardPosition(side)), 0);
      }
      // Neither the pointer nor the keys of the last match are remembered.
      game.start();
      game.advance(steps: 20);
      expect(Vector.distance(game.mallet(Side.player).position, PuckTable.guardPosition(Side.player)), 0);
    });
  });

  group('the mallet of the player', () {
    test('goes to where the pointer is, at 14 units a step at most, and stops there', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      final Vector from = mallet.position.clone();
      game.aimAt(Vector(60, 380));
      game.advance();
      expect(Vector.distance(mallet.position, from), closeTo(PuckGame.maxMalletSpeed, 1e-9));
      game.advance(steps: 40);
      expect(Vector.distance(mallet.position, Vector(60, 380)), lessThan(1e-9));
    });

    test('stays in its own half whatever the pointer does', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      for (final Vector point in [Vector(180, -400), Vector(-300, 300), Vector(900, 900), Vector(0, _l)]) {
        game.aimAt(point);
        for (int i = 0; i < 80; i++) {
          game.advance();
          final Vector at = mallet.position;
          expect(Vector.distance(PuckTable.reach(Side.player, at), at), lessThan(1e-9), reason: 'at $at');
        }
      }
    });

    test('follows the arrow keys and WASD, the right way round on an upright table', () {
      final PuckGame game = _playing()..landscape = false;
      final Body mallet = game.mallet(Side.player);
      Vector moved(LogicalKeyboardKey key) {
        final Vector from = mallet.position.clone();
        expect(
          game.handleKey(
            KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero),
          ),
          isTrue,
        );
        game.advance(steps: 5);
        game.handleKey(KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero));
        final Vector step = mallet.position - from;
        game.advance(steps: 3);
        expect(Vector.distance(mallet.position, from + step), 0, reason: 'it stops when the key is let go');
        return step;
      }

      const double far = 5 * PuckGame.keySpeed;
      expect(moved(LogicalKeyboardKey.arrowUp).y, closeTo(-far, 1e-9));
      expect(moved(LogicalKeyboardKey.arrowLeft).x, closeTo(-far, 1e-9));
      expect(moved(LogicalKeyboardKey.keyD).x, closeTo(far, 1e-9));
      expect(moved(LogicalKeyboardKey.keyS).y, closeTo(far, 1e-9));
      expect(
        game.handleKey(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyQ,
            logicalKey: LogicalKeyboardKey.keyQ,
            timeStamp: Duration.zero,
          ),
        ),
        isFalse,
        reason: 'other keys are left to the page',
      );
    });

    test('on a table turned on its side the keys still mean the screen directions', () {
      final PuckGame game = _playing()..landscape = true;
      final Body mallet = game.mallet(Side.player);
      KeyEvent down(LogicalKeyboardKey key) =>
          KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
      KeyEvent up(LogicalKeyboardKey key) =>
          KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);

      // The player is on the left: screen right is up the table, towards the machine.
      Vector from = mallet.position.clone();
      game.handleKey(down(LogicalKeyboardKey.arrowRight));
      game.advance(steps: 4);
      game.handleKey(up(LogicalKeyboardKey.arrowRight));
      expect(mallet.position.y, closeTo(from.y - 4 * PuckGame.keySpeed, 1e-9));
      expect(mallet.position.x, closeTo(from.x, 1e-9));

      // Screen down is across the table.
      from = mallet.position.clone();
      game.handleKey(down(LogicalKeyboardKey.arrowDown));
      game.advance(steps: 4);
      game.handleKey(up(LogicalKeyboardKey.arrowDown));
      expect(mallet.position.x, closeTo(from.x + 4 * PuckGame.keySpeed, 1e-9));
      expect(mallet.position.y, closeTo(from.y, 1e-9));

      // Two keys at once move it diagonally, no faster.
      from = mallet.position.clone();
      game.handleKey(down(LogicalKeyboardKey.keyW));
      game.handleKey(down(LogicalKeyboardKey.keyA));
      game.advance(steps: 4);
      expect(Vector.distance(mallet.position, from), closeTo(4 * PuckGame.keySpeed, 1e-9));
      expect(mallet.position.x, lessThan(from.x));
      expect(mallet.position.y, greaterThan(from.y));
    });

    test('steer pushes it along the table axes and takes over from the pointer', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      final Vector from = mallet.position.clone();
      game.aimAt(Vector(300, 320));
      game.steer(-1, 0);
      game.advance(steps: 6);
      expect(mallet.position.x, closeTo(from.x - 6 * PuckGame.keySpeed, 1e-9));
      expect(mallet.position.y, from.y);
      game.steer(0, 0);
      game.advance(steps: 10);
      expect(
        mallet.position.x,
        closeTo(from.x - 6 * PuckGame.keySpeed, 1e-9),
        reason: 'the old pointer target is gone',
      );
    });

    test('ignores input while the game is not running', () {
      final PuckGame game = PuckGame(preview: false)..restart();
      addTearDown(game.dispose);
      final Vector home = PuckTable.guardPosition(Side.player);

      game.aimAt(Vector(40, 320)); // ready
      game.steer(1, 0);
      game.start();
      game.advance(steps: 20);
      expect(Vector.distance(game.mallet(Side.player).position, home), 0, reason: 'input before the start');

      game.pause();
      game.aimAt(Vector(40, 320));
      game.steer(1, 0);
      game.advance(steps: 20);
      game.resume();
      game.advance(steps: 20);
      expect(Vector.distance(game.mallet(Side.player).position, home), 0, reason: 'input while paused');

      _playMatch(game, player: 0, machine: 7);
      final Vector end = game.mallet(Side.player).position.clone();
      game.aimAt(Vector(40, 320));
      game.advance(steps: 20);
      expect(Vector.distance(game.mallet(Side.player).position, end), 0, reason: 'input after the end');
    });

    test('a key let go during a pause counts as let go', () {
      final PuckGame game = _playing();
      const KeyEvent down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.arrowLeft,
        logicalKey: LogicalKeyboardKey.arrowLeft,
        timeStamp: Duration.zero,
      );
      const KeyEvent up = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.arrowLeft,
        logicalKey: LogicalKeyboardKey.arrowLeft,
        timeStamp: Duration.zero,
      );
      game.handleKey(down);
      game.advance(steps: 3);
      game.pause();
      game.handleKey(up);
      game.resume();
      final Vector at = game.mallet(Side.player).position.clone();
      game.advance(steps: 10);
      expect(Vector.distance(game.mallet(Side.player).position, at), 0);
    });
  });

  group('mallet against puck', () {
    test('a mallet that stands still returns the puck like a wall and is not moved by it', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      final Vector home = mallet.position.clone();
      _send(game, home.x, home.y - 120, 0, 9);
      double fastestBack = 0;
      for (int i = 0; i < 30; i++) {
        game.advance();
        if (game.puck!.velocity.y < fastestBack) fastestBack = game.puck!.velocity.y;
        expect(Vector.distance(mallet.position, home), 0, reason: 'a static body is never pushed');
      }
      // Restitution 0.96, less a little air on the way.
      expect(-fastestBack, closeTo(9 * 0.96, 0.6));
    });

    test('a mallet that moves hands its velocity on: a swing is a shot', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      // A puck at rest up the table from the mallet, and the mallet driven through it at 5 units a step.
      _send(game, mallet.position.x, mallet.position.y - 100, 0, 0);
      double puckSpeed = 0;
      for (int i = 0; i < 20 && puckSpeed == 0; i++) {
        game.aimAt(mallet.position + Vector(0, -5));
        game.advance();
        if (game.puck!.speed > 1) puckSpeed = game.puck!.speed;
      }
      // The solver gives the puck (1 + restitution) times the speed of the mallet along the line of the blow.
      expect(puckSpeed, closeTo(5 * 1.96, 0.05));
      expect(game.puck!.velocity.y, lessThan(0), reason: 'away up the table');
      expect(game.puck!.velocity.x.abs(), lessThan(1e-9), reason: 'straight: nothing grips the puck');

      // Without `true` in setPosition the same move is a teleport: the puck is pushed out of the way, not struck.
      final PuckGame other = _playing();
      final Body teleported = other.mallet(Side.machine);
      other.mallet(Side.player).setPosition(Vector(40, 540));
      _send(other, 300, 400, 0, 0);
      teleported.setPosition(Vector(300, 400 - 30));
      other.engine.update();
      expect(other.puck!.speed, lessThan(0.5));
    });

    test('however hard the hit, the puck never moves faster than the limit', () {
      final PuckGame game = _playing();
      final Body mallet = game.mallet(Side.player);
      // Head on: the puck at full speed into a mallet coming the other way at full speed, which then keeps
      // chasing it up the table.
      _send(game, mallet.position.x, mallet.position.y - 150, 0, PuckTable.fastest);
      game.aimAt(Vector(mallet.position.x, 0));

      // The speed the engine is about to move the puck at, on every step.
      game.engine.onBeforeUpdate(() {
        final Body? puck = game.puck;
        if (puck != null) expect(puck.speed, lessThanOrEqualTo(PuckTable.fastest + 1e-9));
      });

      double afterTheHit = 0;
      for (int i = 0; i < 40; i++) {
        game.advance();
        final Body? puck = game.puck;
        if (puck == null) break; // it went in at the far end
        if (afterTheHit == 0 && puck.velocity.y < 0) afterTheHit = puck.speed;
        expect(puck.speed, lessThanOrEqualTo(PuckTable.fastest + 1e-9), reason: 'step $i');
      }
      // The collision asked for (1 + 0.96) x (13 + 14) - 13 = 40 units a step. The game cut that down to the limit.
      expect(afterTheHit, closeTo(PuckTable.fastest, 1e-9));
    });

    test('a mallet at full speed never gets through the puck, whatever the timing', () {
      // The worst case for an engine without continuous collision detection: mallet and puck flying at each
      // other as fast as they go, starting every possible fraction of a step apart.
      for (double gap = 0; gap < PuckTable.fastest + PuckGame.maxMalletSpeed; gap += 0.25) {
        final PuckGame game = _playing();
        final Body mallet = game.mallet(Side.player);
        final double touching = PuckTable.malletRadius + _r;
        _send(game, mallet.position.x, mallet.position.y - touching - gap, 0, PuckTable.fastest);
        game.aimAt(Vector(mallet.position.x, 0));
        for (int i = 0; i < 12; i++) {
          game.advance();
          final Body? puck = game.puck;
          if (puck == null) break;
          expect(
            puck.position.y,
            lessThan(mallet.position.y),
            reason: 'gap $gap, step $i: the puck is past the mallet',
          );
        }
        expect(game.machineScore, 0, reason: 'gap $gap');
      }
    });

    test('a puck squeezed against a rail stops the mallet instead of being driven into the rail', () {
      for (final Vector spot in [Vector(_r, 420), Vector(_w - _r, 500), Vector(60, _l - _r), Vector(26, _l - 26)]) {
        final PuckGame game = _playing();
        _send(game, spot.x, spot.y, 0, 0);
        // Lean on it for two seconds, pushing straight at the rail behind it.
        final Vector towards = spot + (spot - Vector(_w / 2, 420)) * 3;
        for (int i = 0; i < 120; i++) {
          game.aimAt(towards);
          game.advance();
          final Body? puck = game.puck;
          if (puck == null) break;
          expect(PuckTable.holds(puck.position, _r, slack: 4), isTrue, reason: 'at $spot, step $i: ${puck.position}');
        }
      }
    });
  });

  group('the puck', () {
    test('glides: no gravity, a little air friction and nothing else', () {
      final PuckGame game = _playing();
      _send(game, 60, 480, 2, 0);
      game.mallet(Side.player).setPosition(Vector(300, 540));
      game.advance(steps: 60);
      final Body puck = game.puck!;
      expect(puck.velocity.y, 0, reason: 'nothing pulls it down the table');
      expect(puck.position.y, 480);
      expect(puck.speed, closeTo(2 * 0.7, 0.02), reason: '0.6% of the speed goes every step: 0.994^60 = 0.70');
    });

    test('comes off a rail at the angle it went in at, with nearly all of its speed', () {
      final PuckGame game = _playing();
      _send(game, 60, 440, -6, -3);
      game.advance(steps: 14);
      final Body puck = game.puck!;
      expect(puck.velocity.x, greaterThan(0), reason: 'it has bounced off the left rail');
      // The rail takes 4% of the speed across it and none of the speed along it (the puck has no friction).
      expect(puck.velocity.x / -puck.velocity.y, closeTo(0.96 * 2, 0.05));
      expect(puck.angularVelocity, 0, reason: 'and it does not spin up');
    });

    test('is turned round a rounded corner instead of sticking in it', () {
      final PuckGame game = _playing();
      // Along the left rail into the near left corner.
      _send(game, _r + 1, 480, 0, 9);
      game.mallet(Side.player).setPosition(Vector(300, 400));
      game.advance(steps: 40);
      final Body puck = game.puck!;
      expect(puck.speed, greaterThan(5), reason: 'still moving');
      expect(puck.position.x, greaterThan(60), reason: 'and out of the corner, along the end wall');
      expect(PuckTable.holds(puck.position, _r, slack: 2), isTrue);
    });

    test('that has stopped gets a push after three seconds', () {
      final PuckGame game = _playing();
      // At rest in the player's half, and the player does nothing.
      _send(game, 90, 430, 0, 0);
      game.advance(steps: 170);
      expect(game.puck!.speed, lessThan(0.01));
      game.advance(steps: 20);
      expect(game.puck!.speed, greaterThan(2.5));
      expect(game.puck!.velocity.y, lessThan(0), reason: 'towards the middle of the table');
    });

    test('never leaves the table: kept at full speed for two minutes of play, four times over', () {
      // A preview plays itself and starts a new match when one ends, so this runs for as long as it is stepped.
      // On every step the puck is put back to the speed limit, whichever way it is going: every bounce off a rail,
      // a corner, a post or a mallet is as hard as it can ever be.
      for (int run = 0; run < 4; run++) {
        final PuckGame game = PuckGame(preview: true, level: 1 + 2 * run)..restart();
        addTearDown(game.dispose);
        int goals = 0, before = 0;
        for (int step = 0; step < 7200; step++) {
          final Body? puck = game.puck;
          if (puck != null) {
            // Its centre never gets as far as the face of a rail (and so never to the far side of one).
            expect(PuckTable.holds(puck.position, _r, slack: _r), isTrue, reason: 'run $run step $step');
            if (puck.speed > 0.01) puck.setSpeed(PuckTable.fastest);
          }
          game.advance();
          final int now = game.score + game.machineScore;
          if (now > before) goals++;
          before = now;
        }
        expect(goals, greaterThan(2), reason: 'the only way off the table is into a goal');
      }
    });

    test('never leaves the table: hammered by a mallet at full speed for three minutes', () {
      // The hardest hits there are: the player's mallet chases the puck at 14 units a step, runs it into the
      // rails, the corners and the other mallet, and leans on it there. The machine plays its best.
      final PuckGame game = _playing(level: PilotSkill.levels);
      double deepest = 0;
      int goals = 0, shown = 0;
      for (int step = 0; step < 10800; step++) {
        if (game.phase.isOver) {
          game.restart();
          game.start();
        }
        if (game.score + game.machineScore > shown) goals++;
        shown = game.score + game.machineScore;
        final Body? puck = game.puck;
        if (puck != null) {
          game.aimAt(puck.position);
          // Its centre never gets as far as the face of a rail, let alone to the far side of one.
          expect(PuckTable.holds(puck.position, _r, slack: _r), isTrue, reason: 'step $step: ${puck.position}');
          // How far into a rail it is.
          for (double slack = 0; slack <= _r; slack += 0.5) {
            if (PuckTable.holds(puck.position, _r, slack: slack)) {
              if (slack > deepest) deepest = slack;
              break;
            }
          }
        }
        game.advance();
        expect(game.puck?.speed ?? 0, lessThanOrEqualTo(PuckTable.fastest + 1e-9), reason: 'step $step');
      }
      expect(goals, greaterThan(0), reason: 'it was a game all the while');
      // A puck arriving at 13 units a step can be 13 units into a rail when the engine first sees it there. In
      // practice it is a few, and a mallet leaning on it does not make it more.
      expect(deepest, lessThan(10));
    });
  });

  group('the machine', () {
    test('gets better with the level in every respect', () {
      for (int level = 1; level < PilotSkill.levels; level++) {
        final PilotSkill lower = PilotSkill.level(level.toDouble());
        final PilotSkill higher = PilotSkill.level(level + 1.0);
        expect(higher.speed, greaterThan(lower.speed));
        expect(higher.guard, greaterThan(lower.guard));
        expect(higher.swing, greaterThan(lower.swing));
        expect(higher.reaction, lessThan(lower.reaction));
        expect(higher.foresight, greaterThan(lower.foresight));
        expect(higher.aimError, lessThan(lower.aimError));
        expect(higher.daring, greaterThan(lower.daring));
        expect(higher.roam, lessThan(lower.roam));
      }
      // A beginner waits far out of its goal; from level 4 on the keeper is on its line.
      expect(PilotSkill.level(1).roam, greaterThan(100));
      expect(PilotSkill.level(4).roam, lessThan(1));
      // Even the best is slower across its goal than a hard shot, and the stand-in is a notch below the machine.
      expect(PilotSkill.level(7).guard, lessThan(PuckTable.fastest / 2));
      expect(PilotSkill.level(0.4).speed, lessThan(PilotSkill.level(1).speed));
    });

    test('steps out and strikes a slow puck in its half, harder on a higher level', () {
      double shotSpeed(int level) {
        final PuckGame game = _playing(level: level);
        _send(game, 150, 170, 0, 0);
        for (int i = 0; i < 300; i++) {
          game.advance();
          final Body puck = game.puck!;
          if (puck.speed > 3) {
            expect(puck.velocity.y, greaterThan(0), reason: 'level $level shoots down the table');
            return puck.speed;
          }
        }
        fail('level $level never touched a puck lying in its half');
      }

      // The puck leaves at up to 1.96 times the speed of the swing: 5.2 a step on level 1, 9 on level 7, where
      // the speed limit cuts in.
      final double easy = shotSpeed(1);
      final double hard = shotSpeed(PilotSkill.levels);
      expect(easy, lessThanOrEqualTo(1.96 * PilotSkill.level(1).swing + 1e-9));
      expect(hard, greaterThan(11));
      expect(hard, lessThanOrEqualTo(PuckTable.fastest + 1e-9));
    });

    test('stands in the way of a shot at its goal', () {
      final PuckGame game = _playing(level: PilotSkill.levels);
      // Straight at the far goal from the player's half, at a speed it has time for.
      _send(game, 230, 420, -0.6, -8);
      bool returned = false;
      for (int i = 0; i < 90 && !returned; i++) {
        game.advance();
        returned = game.puck!.velocity.y > 0;
      }
      expect(returned, isTrue, reason: 'the machine sent it back');
      expect(game.score, 0);
      expect(game.puck!.position.y, greaterThan(PuckTable.malletRadius), reason: 'from in front of its goal');
    });

    test('never leaves its half, and neither does the stand-in', () {
      final PuckGame game =
          PuckGame(preview: false, level: 5)
            ..autoplay = true
            ..restart();
      addTearDown(game.dispose);
      game.start();
      for (int step = 0; step < 3600 && game.isRunning; step++) {
        game.advance();
        for (final Side side in Side.values) {
          final Vector at = game.mallet(side).position;
          expect(Vector.distance(PuckTable.reach(side, at), at), lessThan(1e-9), reason: '${side.name} at $at');
        }
      }
    });

    test('sweeps a puck that lies against its own end wall into the corner, not into its goal', () {
      for (final int level in [1, 4, PilotSkill.levels]) {
        for (final double x in [30.0, 60.0, 90.0, 270.0, 300.0, 330.0]) {
          final PuckGame game = _playing(level: level);
          _send(game, x, _r + 0.5, 0, 0);
          bool cleared = false;
          for (int i = 0; i < 400 && !cleared; i++) {
            game.advance();
            expect(game.score, 0, reason: 'level $level, puck at x = $x: knocked into its own goal');
            cleared = game.puck!.position.y > 120;
          }
          expect(cleared, isTrue, reason: 'level $level, puck at x = $x: still there');
        }
      }
    });

    test('keeps its hands off a puck that lies on its own goal line', () {
      final PuckGame game = _playing(level: 4);
      // In front of the goal and against the line: whatever a mallet did to it now would knock it in.
      _send(game, 130, _r + 1, 0, 0);
      game.advance(steps: 170);
      expect(game.score, 0);
      expect(game.puck!.speed, lessThan(0.01), reason: 'untouched');
      // The push that every stopped puck gets takes it away from there.
      game.advance(steps: 40);
      expect(game.puck!.position.y, greaterThan(40));
      expect(game.score, 0);
    });
  });

  group('autoplay', () {
    test('plays lively matches: goals at both ends, and the puck always in play', () {
      final PuckGame game =
          PuckGame(preview: false)
            ..autoplay = true
            ..restart();
      addTearDown(game.dispose);
      game.start();
      int standIn = 0, machine = 0, matches = 0, still = 0, longestStill = 0;
      (int, int) shown = (0, 0);
      for (int step = 0; step < 60 * 300; step++) {
        if (game.phase.isOver) {
          matches++;
          game.restart();
          game.start();
          shown = (0, 0);
        }
        game.advance();
        if (game.score > shown.$1) standIn++;
        if (game.machineScore > shown.$2) machine++;
        shown = (game.score, game.machineScore);

        final Body? puck = game.puck;
        if (puck == null) continue;
        expect(PuckTable.holds(puck.position, _r, slack: _r), isTrue, reason: 'step $step: ${puck.position}');
        still = puck.speed < 0.35 ? still + 1 : 0;
        if (still > longestStill) longestStill = still;
      }
      // Five minutes: about two matches, and a goal every nine seconds or so.
      expect(matches, greaterThan(0));
      expect(standIn, greaterThan(5), reason: 'the stand-in scores');
      expect(machine, greaterThan(5), reason: 'the machine scores');
      expect(longestStill, lessThan(3.2 * 60), reason: 'a puck at rest is pushed on');
    });

    test('is played at level ${PuckGame.demoLevel} at least, and does not change the level of the next match', () {
      final PuckGame game =
          PuckGame(preview: false, level: 2)
            ..autoplay = true
            ..restart();
      addTearDown(game.dispose);
      expect(game.level, PuckGame.demoLevel);
      game.start();
      _playMatch(game, player: 7, machine: 0);
      game.restart();
      expect(game.level, PuckGame.demoLevel);

      // Without autoplay the same game is back on the level it was created with.
      game
        ..autoplay = false
        ..restart();
      expect(game.level, 2);

      final PuckGame higher = PuckGame(preview: true, level: 6)..restart();
      addTearDown(higher.dispose);
      expect(higher.level, 6);
    });

    test('a preview keeps playing match after match', () {
      final PuckGame game = PuckGame(preview: true)..restart();
      addTearDown(game.dispose);
      int goals = 0, last = 0, matches = 0;
      for (int second = 0; second < 300; second++) {
        game.advance(steps: 60);
        expect(game.phase, GamePhase.playing);
        final int now = game.score + game.machineScore;
        if (now < last) matches++;
        if (now > last) goals += now - last;
        last = now;
      }
      expect(goals, greaterThan(12), reason: 'five minutes of preview');
      expect(matches, greaterThan(0), reason: 'a finished match starts the next one');
    });
  });

  // The balance of the seven levels, kept as numbers so that a change to the engine or to the pilot that upsets it
  // is noticed. When the levels were tuned, the clumsy player of [_clumsyMatch] won 30, 16, 11, 12, 3, 1 and 1 of
  // forty matches against levels 1 to 7, a goal came every 9 to 13 seconds in those matches, and every 8 to 12
  // seconds when the game played itself. The bounds below are loose on purpose: forty matches a level leave a few
  // matches of luck either way.
  group('the levels', () {
    test('a clumsy player usually beats level 1, wins about half as often on level 2, and loses at the top', () {
      const int matches = 40;
      final List<int> wins = <int>[];
      for (int level = 1; level <= PilotSkill.levels; level++) {
        int won = 0, goals = 0;
        double seconds = 0;
        for (int seed = 0; seed < matches; seed++) {
          final (int player, int machine, double time) = _clumsyMatch(level, 100 + seed);
          if (player >= PuckGame.goalsToWin) won++;
          goals += player + machine;
          seconds += time;
        }
        wins.add(won);
        // No level makes for a slow game.
        expect(seconds / goals, lessThan(25), reason: 'level $level: seconds per goal');
      }
      printOnFailure('wins of the clumsy player in $matches matches, by level: $wins');

      expect(wins[0], greaterThanOrEqualTo(matches * 0.5), reason: 'level 1 is there to be beaten');
      expect(wins[1], inInclusiveRange(matches * 0.2, matches * 0.65), reason: 'level 2 is a step up, not a wall');
      expect(wins[1], lessThanOrEqualTo(wins[0]));
      for (int level = 3; level <= PilotSkill.levels; level++) {
        // A higher level is never clearly easier than any level below it.
        for (int lower = 1; lower < level; lower++) {
          expect(wins[level - 1], lessThanOrEqualTo(wins[lower - 1] + matches * 0.25), reason: '$level and $lower');
        }
        expect(wins[level - 1], lessThanOrEqualTo(matches * 0.5), reason: 'level $level');
      }
      expect(wins[5] + wins[6], lessThanOrEqualTo(matches * 0.15), reason: 'the top two levels');
    });

    test('a goal comes every few seconds when the game plays itself, whatever the level', () {
      for (int level = PuckGame.demoLevel; level <= PilotSkill.levels; level++) {
        int goals = 0;
        double seconds = 0;
        for (int seed = 0; seed < 8; seed++) {
          final PuckGame game =
              PuckGame(preview: false, level: level, seed: 200 + seed)
                ..autoplay = true
                ..restart();
          game.start();
          while (game.isRunning && game.elapsed < 240) {
            game.advance();
          }
          goals += game.score + game.machineScore;
          seconds += game.elapsed;
          game.dispose();
        }
        expect(seconds / goals, inInclusiveRange(3, 25), reason: 'level $level: seconds per goal');
      }
    });

    test('the first smash at a serve does not usually score on the first two levels', () {
      for (final int level in [1, 2]) {
        // Every serve of forty matches, to whichever side: did the receiver score before the other side touched
        // the puck?
        int serves = 0, smashed = 0;
        for (int seed = 0; seed < 40; seed++) {
          final PuckGame game = PuckGame(preview: false, level: level, seed: 100 + seed)..restart();
          game.start();
          final List<Vector> seen = <Vector>[];
          Side? receiver, firstTouch;
          bool onlyTheReceiver = true;
          game.engine.onCollisionStart((pairs) {
            final Body? puck = game.puck;
            if (puck == null) return;
            for (final Pair pair in pairs) {
              for (final Side side in Side.values) {
                if (!identical(pair.other(puck), game.mallet(side))) continue;
                firstTouch ??= side;
                if (side != receiver) onlyTheReceiver = false;
              }
            }
          });
          (int, int) shown = (0, 0);
          while (game.isRunning && game.elapsed < 300) {
            final Body? puck = game.puck;
            if (puck == null) {
              seen.clear();
              receiver = null;
            } else {
              if (receiver == null) {
                // A new serve, towards whoever it is moving.
                receiver = puck.velocity.y > 0 ? Side.player : Side.machine;
                firstTouch = null;
                onlyTheReceiver = true;
                serves++;
              }
              seen.add(puck.position.clone());
              game.aimAt(seen[seen.length > 12 ? seen.length - 12 : 0]);
            }
            game.advance();
            if ((game.score, game.machineScore) != shown) {
              final Side scorer = game.score > shown.$1 ? Side.player : Side.machine;
              if (scorer == receiver && firstTouch == receiver && onlyTheReceiver) smashed++;
              shown = (game.score, game.machineScore);
            }
          }
          game.dispose();
        }
        expect(serves, greaterThan(200));
        expect(smashed / serves, lessThan(0.35), reason: 'level $level: $smashed of $serves serves');
      }
    });
  });

  group('the view', () {
    test('lays the table upright on a tall stage and on its side on a wide one', () {
      final TableView tall = TableView(const Size(390, 640));
      expect(tall.landscape, isFalse);
      // The player's end is at the bottom.
      expect(tall.toWorld(const Offset(195, 620)).y, greaterThan(_l - 30));
      expect(tall.toWorld(const Offset(195, 320)).x, closeTo(_w / 2, 1e-9));
      expect(tall.toWorld(const Offset(195, 320)).y, closeTo(_l / 2, 1e-9));

      final TableView wide = TableView(const Size(960, 640));
      expect(wide.landscape, isTrue);
      final Vector centre = wide.toWorld(const Offset(480, 320));
      expect(centre.x, closeTo(_w / 2, 1e-9));
      expect(centre.y, closeTo(_l / 2, 1e-9));
      // The player's end is on the left, and the top of the screen is the left rail.
      expect(wide.toWorld(const Offset(60, 320)).y, greaterThan(_l - 30));
      expect(wide.toWorld(const Offset(480, 60)).x, lessThan(40));
      // Both fill the stage in one direction and leave even bars in the other.
      expect(wide.toWorld(Offset.zero).y, closeTo(_l + TableView.rail, 1e-9));
      expect(tall.toWorld(Offset.zero).x, closeTo(-TableView.rail, 2));
    });

    for (final (String name, Size size) in const [('phone', Size(374, 640)), ('wide', Size(930, 650))]) {
      testWidgets('the stage takes touch and mouse on a $name screen', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final PuckGame game = PuckGame(preview: false)..restart();
        addTearDown(game.dispose);
        await tester.pumpWidget(
          MaterialApp(home: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context))),
        );
        expect(find.byType(PuckStage), findsOneWidget);
        expect(game.landscape, size.width > size.height);
        game.start();
        await tester.pump();

        // Where on the screen is a point in the player's half? Ask the view, then check the mallet gets there.
        final TableView view = TableView(size);
        Offset onScreen(Vector world) {
          // Search the inverse: toWorld is exact, so a coarse grid and a check is enough for a test.
          for (double x = 0; x < size.width; x += 2) {
            for (double y = 0; y < size.height; y += 2) {
              if (Vector.distance(view.toWorld(Offset(x, y)), world) < 3) return Offset(x, y);
            }
          }
          fail('$world is not on the screen');
        }

        // A finger: press, then drag.
        final Vector first = Vector(80, 470);
        final TestGesture finger = await tester.startGesture(onScreen(first));
        for (int i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(Vector.distance(game.mallet(Side.player).position, first), lessThan(4));
        final Vector second = Vector(280, 360);
        await finger.moveTo(onScreen(second));
        for (int i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(Vector.distance(game.mallet(Side.player).position, second), lessThan(4));
        await finger.up();

        // A mouse that only moves.
        final TestGesture mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: onScreen(second));
        addTearDown(mouse.removePointer);
        final Vector third = Vector(150, 520);
        await mouse.moveTo(onScreen(third));
        for (int i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(Vector.distance(game.mallet(Side.player).position, third), lessThan(4));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the page passes the arrow keys on, on a $name screen', (tester) async {
        // The page adds its bars round the stage.
        final Size page = size.width > size.height ? const Size(1280, 760) : const Size(390, 780);
        tester.view.physicalSize = page;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final PuckGame game = PuckGame(preview: false)..restart();
        addTearDown(game.dispose);
        await tester.pumpWidget(MaterialApp(home: GamePage(info: puckGame, game: game)));
        await tester.pump();
        expect(find.text('Puck Duel'), findsWidgets);
        expect(find.text('Machine'), findsOneWidget);
        expect(find.text('Level'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 300));
        expect(game.phase, GamePhase.playing);
        final bool landscape = game.landscape;
        expect(landscape, page.width > page.height);

        // Screen right: across an upright table, up a table on its side (towards the machine).
        final Vector from = game.mallet(Side.player).position.clone();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        final Vector moved = game.mallet(Side.player).position - from;
        if (landscape) {
          expect(moved.y, lessThan(-20));
          expect(moved.x.abs(), lessThan(1e-6));
        } else {
          expect(moved.x, greaterThan(20));
          expect(moved.y.abs(), lessThan(1e-6));
        }

        // Screen up, with W.
        final Vector before = game.mallet(Side.player).position.clone();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
        final Vector up = game.mallet(Side.player).position - before;
        if (landscape) {
          expect(up.x, lessThan(-20));
        } else {
          expect(up.y, lessThan(-20));
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
