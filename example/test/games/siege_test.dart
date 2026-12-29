import 'dart:math' as math;

import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/siege/siege_game.dart';
import 'package:example/games/siege/siege_levels.dart';
import 'package:example/games/siege/siege_view.dart';
import 'package:example/games/siege/siege_world.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// A shot: degrees above the horizon, and how far the sling is drawn (0 to 1).
typedef Shot = (double angle, double power);

/// One way to clear each level, found by searching the (angle, power) plane for shots that still work when they
/// are a degree and a few percent off. The first shot usually does it; the others are there for when it does not.
const List<List<Shot>> scriptedShots = <List<Shot>>[
  [(-2.5, 1.0)],
  [(-7.5, 1.0)],
  [(-2.5, 0.95)],
  [(10, 1.0)],
  [(15, 0.75), (5, 1.0), (-10, 0.75)],
  [(27.5, 0.9), (40, 0.75), (7.5, 0.95), (7.5, 0.95)],
  [(12.5, 0.85), (22.5, 0.8), (62.5, 0.8)],
];

SiegeGame newGame({int level = 0, bool start = true}) {
  final SiegeGame game = SiegeGame(preview: false, startLevel: level)..restart();
  addTearDown(game.dispose);
  if (start) game.start();
  return game;
}

/// Whether every piece and crystal of the stronghold is asleep.
bool atRest(SiegeGame game) {
  return game.pieces.every((Body body) => body.isStatic || body.isSleeping) &&
      game.crystals.every((Crystal crystal) => crystal.body.isSleeping);
}

/// Runs the game until a stone is in the sling and nothing moves, the level is cleared, or the game is over.
void rest(SiegeGame game) {
  for (int i = 0; i < 1500; i++) {
    if (game.isCleared || game.phase.isOver) return;
    if (i > 20 && game.state == SiegeState.loaded && atRest(game)) return;
    game.advance();
  }
  fail('the world did not come to rest within 25 seconds');
}

/// Waits for a still world, then slings a stone at [angle] degrees with [power].
void shoot(SiegeGame game, double angle, double power) {
  rest(game);
  expect(game.state, SiegeState.loaded);
  game.aim(Sling.pullFor(angle, power));
  game.fire();
}

/// Plays [shots] until the level is cleared or they run out. Returns how many stones it took.
int playLevel(SiegeGame game, List<Shot> shots) {
  int used = 0;
  for (final (double angle, double power) in shots) {
    rest(game);
    if (game.isCleared || game.state != SiegeState.loaded) break;
    shoot(game, angle, power);
    used++;
  }
  rest(game);
  return used;
}

/// How many crystals of [level] are left after [shots].
int crystalsLeftAfter(int level, List<Shot> shots) {
  final SiegeGame game = SiegeGame(preview: false, startLevel: level)..restart();
  game.start();
  playLevel(game, shots);
  final int left = game.crystals.length;
  game.dispose();
  return left;
}

final Map<int, List<Shot>> _solved = <int, List<Shot>>{};

/// Shots that clear [level]: the scripted ones, as long as they still work.
///
/// A scripted shot depends on every contact of a collapse, so a change to the engine's collision code can make
/// it miss. Whether the level can be won does not depend on that: if the script fails, a new one is searched for
/// the same way the scripted one was found (stone by stone, the shot from a grid that leaves the fewest crystals),
/// and printed so that [scriptedShots] can be brought up to date.
List<Shot> solve(int level) {
  return _solved.putIfAbsent(level, () {
    if (crystalsLeftAfter(level, scriptedShots[level]) == 0) return scriptedShots[level];
    final List<Shot> shots = <Shot>[];
    for (int stone = 0; stone < siegeLevels[level].stones; stone++) {
      Shot? best;
      int fewest = 1 << 30;
      for (double angle = -10; angle <= 80; angle += 5) {
        for (final double power in <double>[0.6, 0.7, 0.8, 0.9, 1]) {
          final int left = crystalsLeftAfter(level, <Shot>[...shots, (angle, power)]);
          if (left < fewest) {
            fewest = left;
            best = (angle, power);
          }
        }
      }
      shots.add(best!);
      if (fewest == 0) break;
    }
    // ignore: avoid_print
    print('siege: the scripted shots no longer clear "${siegeLevels[level].name}". These do: $shots');
    return shots;
  });
}

/// Shatters every crystal by hand: each is put below its perch, as if it had fallen off.
void shatterAll(SiegeGame game) {
  for (final Crystal crystal in List<Crystal>.of(game.crystals)) {
    crystal.body.setPosition(Vector(crystal.body.position.x, crystal.homeY + SiegeGame.fallLimit + 4));
  }
  game.advance();
}

KeyEvent keyDown(LogicalKeyboardKey key) {
  return KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
}

KeyEvent keyUp(LogicalKeyboardKey key) {
  return KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
}

void main() {
  group('the sling', () {
    test('a held stone is static and stays exactly where it is put', () {
      final SiegeGame game = newGame();
      game.advance(steps: 60);
      expect(game.state, SiegeState.loaded);
      expect(game.stone!.isStatic, isFalse, reason: 'a waiting stone hangs on the elastic');
      // It hangs a little below the anchor: gravity against a very soft elastic.
      expect(game.pull.x.abs(), lessThan(2));
      expect(game.pull.y, inInclusiveRange(4, 12));

      game.aim(Vector(-50, 20));
      expect(game.state, SiegeState.aiming);
      expect(game.stone!.isStatic, isTrue);
      game.advance(steps: 45);
      expect(game.stone!.position.x, closeTo(Sling.anchorX - 50, 1e-9));
      expect(game.stone!.position.y, closeTo(Sling.anchorY + 20, 1e-9));
      expect(game.stone!.speed, 0);
      expect(game.stones, siegeLevels[0].stones, reason: 'aiming does not use a stone');
    });

    test('the pull is limited to the reach of the sling and to shots that go forwards', () {
      final SiegeGame game = newGame();
      game.aim(Vector(-500, 0));
      expect(game.pull.magnitude(), closeTo(Sling.maxPull, 1e-9));
      expect(game.aimPower, closeTo(1, 1e-9));
      expect(game.aimAngle, closeTo(0, 1e-9));

      // Pulled to the right of the anchor, the shot would go backwards: the pull is turned to the steepest angle.
      game.aim(Vector(40, 40));
      expect(game.aimAngle, closeTo(Sling.maxAngle, 1e-9));
      expect(game.pull.x, lessThan(0));
      // Pulled up, the shot would go into the ground: the flattest angle.
      game.aim(Vector(-30, -60));
      expect(game.aimAngle, closeTo(Sling.minAngle, 1e-9));
      expect(game.pull.magnitude(), closeTo(math.sqrt(30 * 30 + 60 * 60), 1e-9), reason: 'the length is kept');
    });

    test('the elastic launches the stone, and speed is proportional to the pull', () {
      Vector launchVelocity(double power) {
        final SiegeGame game = newGame();
        game.aim(Sling.pullFor(0, power));
        game.fire();
        expect(game.state, SiegeState.launching);
        expect(game.isStoneAttached, isTrue);
        int steps = 0;
        while (game.state == SiegeState.launching) {
          game.advance();
          steps++;
        }
        expect(game.state, SiegeState.flying);
        expect(game.isStoneAttached, isFalse, reason: 'the elastic lets go at the anchor');
        expect(steps, inInclusiveRange(6, 12), reason: 'the elastic takes a moment to do its work');
        return game.stone!.velocity.clone();
      }

      final Vector half = launchVelocity(0.5), full = launchVelocity(1);
      expect(full.x / half.x, closeTo(2, 0.01));
      expect(full.y, closeTo(half.y, 0.01), reason: 'the sag gravity adds does not depend on the pull');
      expect(full.x, inInclusiveRange(13, 19), reason: 'fast enough to reach the far end, slow enough not to tunnel');
      expect(full.magnitude(), lessThan(Body.maxVelocity));

      final Sling sling = Sling();
      expect(full.x, closeTo(sling.speedPerPull * Sling.maxPull, 1e-6), reason: 'the sling measured itself right');
      expect(full.y, closeTo(sling.sag, 1e-6));
    });

    test('the stone follows the predicted arc exactly until it hits something', () {
      for (final int wait in <int>[3, 40, 200]) {
        final SiegeGame game = newGame();
        // However long the stone has been swinging in the sling, the launch depends on the pull alone.
        game.advance(steps: wait);
        game.aim(Sling.pullFor(42, 0.7));
        final List<Vector> arc = List<Vector>.of(game.predictedArc);
        expect(arc.length, 14);
        game.advance(steps: 7);
        game.fire();
        expect(game.predictedArc, isEmpty);
        while (game.state == SiegeState.launching) {
          game.advance();
        }
        // The elastic was cut in the step just taken: the stone is at the arc's second point.
        for (int i = 1; i < arc.length; i++) {
          expect(Vector.distance(game.stone!.position, arc[i]), lessThan(1e-9), reason: 'step $i after $wait');
          game.advance();
        }
        expect(game.trail, isNotEmpty, reason: 'the flight is recorded');
      }
    });

    test('a barely pulled stone is not fired, and a cancelled pull drops back into the sling', () {
      final SiegeGame game = newGame();
      game.advance(steps: 60);
      game.aim(Vector(-6, 4));
      expect(game.predictedArc, isEmpty, reason: 'too short a pull to be a shot');
      game.fire();
      expect(game.state, SiegeState.loaded);
      expect(game.stones, siegeLevels[0].stones);

      game.aim(Vector(-80, 30));
      expect(game.predictedArc, isNotEmpty);
      game.cancelAim();
      expect(game.state, SiegeState.loaded);
      expect(game.stone!.isStatic, isFalse);
      expect(game.predictedArc, isEmpty);
      game.advance(steps: 240);
      expect(game.pull.magnitude(), lessThan(12), reason: 'the elastic has pulled it back and it has stopped swinging');
      expect(game.stone!.speed, lessThan(0.2));
      expect(game.stones, siegeLevels[0].stones);
    });

    test('a pull too weak to bring the stone back up to the anchor still lets it go', () {
      final SiegeGame game = newGame();
      game.advance(steps: 60);
      // Straight down, just long enough to count as a shot: the stone hangs lower than the elastic can lift it.
      game.aim(Sling.pullFor(Sling.maxAngle, 0.16));
      expect(game.predictedArc, isNotEmpty);
      game.fire();
      expect(game.state, SiegeState.launching);
      game.advance(steps: Sling.maxLaunchSteps - 2);
      expect(game.state, SiegeState.launching, reason: 'it swings under the anchor without reaching it');
      game.advance(steps: 4);
      expect(game.state, SiegeState.flying);
      expect(game.isStoneAttached, isFalse);
      rest(game);
      expect(game.state, SiegeState.loaded, reason: 'the dud is gone and the next stone is in the sling');
      expect(game.stones, siegeLevels[0].stones - 1);
    });

    test('the next stone loads only when the last one has stopped or left', () {
      final SiegeGame game = newGame();
      // Over everything and out of the world.
      shoot(game, 50, 1);
      expect(game.stones, siegeLevels[0].stones - 1);
      final Body first = game.stone!;
      int flight = 0;
      while (game.state == SiegeState.launching || game.state == SiegeState.flying) {
        expect(game.stone, same(first));
        expect(first.position.x, lessThan(SiegeWorld.width + 60), reason: 'it is removed as soon as it has left');
        game.advance();
        flight++;
      }
      expect(flight, greaterThan(40));
      expect(game.state, SiegeState.resting);
      expect(game.stone, isNull);
      expect(game.engine.world.allBodies(), isNot(contains(first)));
      game.advance(steps: 25);
      expect(game.stone, isNull, reason: 'half a second passes before the next stone');
      game.advance(steps: 10);
      expect(game.state, SiegeState.loaded);
      expect(game.stone, isNot(same(first)));

      // A stone that stays in the world is retired once it lies still.
      shoot(game, 80, 0.3);
      final Body second = game.stone!;
      while (game.state != SiegeState.resting) {
        game.advance();
      }
      expect(second.position.x, inInclusiveRange(0, SiegeWorld.width));
      expect(second.speed, lessThan(0.5));
      expect(game.engine.world.allBodies(), isNot(contains(second)));
    });
  });

  group('crystals and score', () {
    test('crystals pay 100, 150, 200... until the next stone is fired, and unused stones 250 each', () {
      final SiegeGame game = newGame(level: 2);
      rest(game);
      final List<Crystal> crystals = List<Crystal>.of(game.crystals);
      expect(crystals.length, 3);
      final List<int> paid = <int>[];
      for (final Crystal crystal in crystals) {
        final int before = game.score;
        // Put it below its perch, as if it had fallen off.
        crystal.body.setPosition(Vector(crystal.body.position.x, crystal.homeY + SiegeGame.fallLimit + 4));
        game.advance();
        expect(game.crystals, isNot(contains(crystal)));
        expect(game.engine.world.allBodies(), isNot(contains(crystal.body)));
        paid.add(game.score - before);
      }
      // The last crystal also ends the level: three stones were not needed.
      expect(paid, <int>[100, 150, 200 + 3 * SiegeGame.stoneBonus]);
      expect(game.isCleared, isTrue);
      expect(game.score, 100 + 150 + 200 + 750);
    });

    test('every stone starts a new chain, and every shot that clears a level is paid as the rules say', () {
      for (int level = 0; level < siegeLevels.length; level++) {
        final SiegeGame game = newGame(level: level);
        int expected = 0;
        for (final (double angle, double power) in solve(level)) {
          rest(game);
          if (game.isCleared) break;
          shoot(game, angle, power);
          // Follow this stone: what it breaks, directly or by what it brings down, is one chain.
          int chain = 0;
          int crystals = game.crystals.length;
          while (!game.isCleared && !(game.state == SiegeState.loaded && atRest(game))) {
            game.advance();
            for (; crystals > game.crystals.length; crystals--) {
              expected += SiegeGame.crystalPoints + SiegeGame.chainPoints * chain++;
            }
          }
        }
        expect(game.isCleared, isTrue);
        expected += game.stones * SiegeGame.stoneBonus;
        expect(game.score, expected, reason: siegeLevels[level].name);
        expect(game.score % 50, 0);
      }
    });

    test('a stone that hits a crystal shatters it', () {
      final SiegeGame game = newGame();
      rest(game);
      // The crystal on the first stack, and a level shot that passes through its middle: launched level, a stone
      // drops by the sling's sag plus gravity on the way.
      final Crystal crystal = game.crystals.first;
      final Vector target = crystal.body.position;
      final List<Vector> path = game.sling.flight(Sling.pullFor(0, 1), steps: 40);
      final Vector hit = path.firstWhere((Vector point) => point.x >= target.x - Sling.stoneRadius);
      // Raise the aim by what the level shot is low by at that distance.
      final double lift = math.atan2(hit.y - target.y, target.x - Sling.anchorX) * 180 / math.pi;
      shoot(game, lift, 1);
      int steps = 0;
      while (game.crystals.contains(crystal)) {
        game.advance();
        expect(++steps, lessThan(60), reason: 'the stone missed');
      }
      expect(Vector.distance(game.stone!.position, crystal.body.position), lessThan(40), reason: 'a direct hit');
      expect(game.stone!.speed, greaterThan(SiegeGame.breakSpeed));
      expect(game.score, SiegeGame.crystalPoints);
    });

    test('a crystal that falls off its perch shatters before it reaches the ground', () {
      final SiegeGame game = newGame();
      rest(game);
      final Crystal crystal = game.crystals.first;
      final Body body = crystal.body;
      expect(SiegeWorld.groundY - body.bounds.max.y, closeTo(120, 2), reason: 'it stands on three blocks');
      // Put it beside the stack, in the air: no impact, only the fall.
      body.setPosition(Vector(body.position.x + 45, body.position.y));
      Sleeping.set(body, false);
      int steps = 0;
      while (game.crystals.contains(crystal)) {
        game.advance();
        expect(++steps, lessThan(60));
      }
      final double fallen = body.position.y - crystal.homeY;
      expect(fallen, greaterThan(SiegeGame.fallLimit));
      expect(fallen, lessThan(SiegeGame.fallLimit + 8), reason: 'it broke in the air');
      expect(game.score, SiegeGame.crystalPoints);
    });

    test('a crystal survives a nudge, and breaks when something lands on it', () {
      final SiegeGame game = newGame(level: 2);
      rest(game);
      // The crystal between the towers stands on the ground: it cannot fall.
      final Crystal crystal = game.crystals.firstWhere((Crystal c) => c.homeY > SiegeWorld.groundY - 40);
      Sleeping.set(crystal.body, false);
      crystal.body.setVelocity(Vector(2.5, 0));
      game.advance(steps: 120);
      expect(game.crystals, contains(crystal), reason: 'sliding along the ground is not a hit');
      expect(game.score, 0);

      // A block dropped from 60 above it arrives at about 5.8 a step, well over breakSpeed.
      final Body block = BlockMaterial.granite.block(crystal.body.position.x, crystal.body.bounds.min.y - 75, 30, 30);
      game.engine.world.add(block);
      game.advance(steps: 40);
      expect(game.crystals, isNot(contains(crystal)));
      expect(block.position.y, greaterThan(crystal.homeY - 40), reason: 'the block went through to the ground');
      expect(game.score, SiegeGame.crystalPoints);
    });

    test('pieces knocked far out of the playfield are removed', () {
      final SiegeGame game = newGame();
      rest(game);
      final Body block = game.pieces.last;
      block.setPosition(Vector(SiegeWorld.width + 300, block.position.y));
      game.advance();
      expect(game.pieces, isNot(contains(block)));
      expect(game.engine.world.allBodies(), isNot(contains(block)));
    });
  });

  group('levels', () {
    test('there are at least six, each with crystals and enough stones', () {
      expect(siegeLevels.length, greaterThanOrEqualTo(6));
      expect(scriptedShots.length, siegeLevels.length);
      for (int level = 0; level < siegeLevels.length; level++) {
        final SiegeGame game = newGame(level: level);
        expect(game.crystals.length, inInclusiveRange(2, 5), reason: siegeLevels[level].name);
        expect(game.stones, siegeLevels[level].stones);
        expect(scriptedShots[level].length, lessThanOrEqualTo(game.stones), reason: 'the script fits the stones');
        expect(game.engine.world.allBodies().length, lessThan(40), reason: 'a level is a few dozen bodies at most');
      }
    });

    for (int level = 0; level < siegeLevels.length; level++) {
      final String name = siegeLevels[level].name;

      test('"$name" stands by itself and falls asleep', () {
        final SiegeGame game = newGame(level: level);
        final int crystals = game.crystals.length;
        final List<Vector> before = <Vector>[for (final Body body in game.pieces) body.position.clone()];
        game.advance(steps: 360);
        expect(atRest(game), isTrue, reason: 'six seconds after it was built, nothing moves');
        game.advance(steps: 600);
        expect(game.crystals.length, crystals);
        expect(game.score, 0);
        for (int i = 0; i < before.length; i++) {
          // A tall stack settles by a few units as its contacts close; nothing slides or tips.
          expect(Vector.distance(before[i], game.pieces[i].position), lessThan(10), reason: game.pieces[i].label);
        }
      });

      test('"$name" can be cleared with the stones it gives', () {
        final List<Shot> shots = solve(level);
        final SiegeGame game = newGame(level: level);
        final int used = playLevel(game, shots);
        expect(game.isCleared, isTrue, reason: '${game.crystals.length} crystals left after $used stones');
        expect(game.crystals, isEmpty);
        expect(used, lessThanOrEqualTo(siegeLevels[level].stones));
        expect(game.stones, siegeLevels[level].stones - used);
        expect(game.phase, GamePhase.playing);
      });
    }

    test('a cleared level is followed by the next one, with its own stones', () {
      final SiegeGame game = newGame();
      rest(game);
      shatterAll(game);
      expect(game.isCleared, isTrue);
      expect(game.canAim, isFalse, reason: 'the stone in the sling is not for this level any more');
      final int score = game.score;
      game.advance(steps: SiegeGame.clearedSteps - 1);
      expect(game.level, 0);
      game.advance(steps: 3);
      expect(game.level, 1);
      expect(game.isCleared, isFalse);
      expect(game.stones, siegeLevels[1].stones);
      expect(game.crystals.length, 2);
      expect(game.state, SiegeState.loaded);
      expect(game.canAim, isTrue);
      expect(game.score, score, reason: 'the score is kept');
      // The first level is gone: what is left is the ground, three pieces, two crystals and a stone.
      expect(game.pieces.length, 3);
      expect(game.engine.world.allBodies().length, 1 + 3 + 2 + 1);
      expect(game.engine.world.allConstraints().length, 1);
      expect(game.stats.map((GameStat stat) => stat.value), <String>['2/${siegeLevels.length}', '3']);
    });

    test('a level cleared while the player is aiming takes the stone out of their hand', () {
      final SiegeGame game = newGame();
      rest(game);
      game.aim(Vector(-70, 10));
      shatterAll(game);
      expect(game.isCleared, isTrue);
      expect(game.state, SiegeState.loaded);
      expect(game.stones, siegeLevels[0].stones, reason: 'the stone was not fired: it counts as unused');
      expect(game.score, 100 + 150 + 3 * SiegeGame.stoneBonus);
      game.aim(Vector(-70, 10));
      game.fire();
      expect(game.state, SiegeState.loaded);
    });

    test('clearing the last level wins the game', () {
      final SiegeGame game = newGame(level: siegeLevels.length - 1);
      rest(game);
      shatterAll(game);
      expect(game.phase, GamePhase.playing, reason: 'a moment to look at it first');
      game.advance(steps: SiegeGame.clearedSteps + 1);
      expect(game.phase, GamePhase.won);
      expect(game.resultTitle, 'Siege complete');
      expect(game.resultDetail, 'All 7 strongholds fell, with 4 stones to spare.');
    });

    test('the whole game can be won, level after level', () {
      final SiegeGame game = newGame();
      int stones = 0;
      for (int level = 0; level < siegeLevels.length; level++) {
        expect(game.level, level);
        stones += playLevel(game, solve(level));
        expect(game.isCleared, isTrue, reason: 'level $level, "${siegeLevels[level].name}"');
        while (game.isCleared && game.phase == GamePhase.playing) {
          game.advance();
        }
      }
      expect(game.phase, GamePhase.won);
      final int budget = siegeLevels.fold(0, (int sum, SiegeLevel level) => sum + level.stones);
      expect(game.resultDetail, contains('with ${budget - stones} stones to spare'));
      expect(game.score, greaterThanOrEqualTo(20 * SiegeGame.crystalPoints + (budget - stones) * SiegeGame.stoneBonus));
      expect(game.elapsed, lessThan(180), reason: 'a good run takes well under three minutes');

      // Over: input does nothing any more.
      final int score = game.score;
      game.aim(Vector(-60, 0));
      game.fire();
      game.advance(steps: 60);
      expect(game.score, score);
    });

    test('the game is lost when the stones run out, but only once everything has come to rest', () {
      final SiegeGame game = newGame(level: 4);
      final int stones = siegeLevels[4].stones;
      for (int i = 0; i < stones; i++) {
        expect(game.phase, GamePhase.playing);
        // Nearly straight up, weakly: it comes down next to the sling.
        shoot(game, 84, 0.35);
        expect(game.stones, stones - 1 - i);
      }
      expect(game.phase, GamePhase.playing, reason: 'the last stone is still in the air');
      int steps = 0;
      while (game.phase == GamePhase.playing) {
        game.advance();
        steps++;
        if (game.state == SiegeState.resting) expect(game.stone, isNull, reason: 'there is no stone left to load');
      }
      expect(game.phase, GamePhase.lost);
      expect(steps, greaterThan(100), reason: 'the flight, and then the wait for the world to rest');
      expect(atRest(game), isTrue);
      expect(game.crystals.length, 3);
      expect(game.resultTitle, 'Out of stones');
      expect(game.resultDetail, '3 crystals still standing at stronghold 5, "Shelter".');
    });
  });

  group('input', () {
    test('is ignored before the start, while paused and after the end', () {
      final SiegeGame game = newGame(start: false);
      expect(game.phase, GamePhase.ready);
      expect(game.canAim, isFalse);
      game.aim(Vector(-60, 20));
      game.nudge(angle: 10);
      game.fire();
      expect(game.handleKey(keyDown(LogicalKeyboardKey.space)), isTrue, reason: 'space is a key of the game');
      expect(game.state, SiegeState.loaded);
      expect(game.stones, siegeLevels[0].stones);
      expect(game.stone!.isStatic, isFalse);

      game.start();
      game.aim(Vector(-60, 20));
      expect(game.state, SiegeState.aiming);
      game.pause();
      game.aim(Vector(-90, 0));
      game.fire();
      expect(game.state, SiegeState.aiming);
      expect(game.pull.x, -60);
      game.resume();
      game.fire();
      expect(game.state, SiegeState.launching);
      // A stone in flight cannot be aimed.
      game.aim(Vector(-60, 20));
      expect(game.state, SiegeState.launching);
    });

    test('arrow keys turn and draw the sling for as long as they are held, space fires', () {
      final SiegeGame game = newGame();
      game.advance(steps: 30);
      final double angle = game.aimAngle, power = game.aimPower;

      expect(game.handleKey(keyDown(LogicalKeyboardKey.arrowUp)), isTrue);
      expect(game.state, SiegeState.aiming, reason: 'the first key press draws the sling to the last aim');
      expect(game.aimAngle, closeTo(angle + 0.6, 1e-9), reason: 'a tap acts at once');
      expect(game.predictedArc, isNotEmpty);
      game.advance(steps: 10);
      expect(game.aimAngle, closeTo(angle + 11 * 0.6, 1e-6), reason: 'held: it keeps turning');
      expect(game.handleKey(keyUp(LogicalKeyboardKey.arrowUp)), isTrue);
      game.advance(steps: 10);
      expect(game.aimAngle, closeTo(angle + 11 * 0.6, 1e-6));

      game.handleKey(keyDown(LogicalKeyboardKey.arrowDown));
      game.handleKey(keyUp(LogicalKeyboardKey.arrowDown));
      expect(game.aimAngle, closeTo(angle + 10 * 0.6, 1e-6));

      game.handleKey(keyDown(LogicalKeyboardKey.keyD));
      game.advance(steps: 5);
      game.handleKey(keyUp(LogicalKeyboardKey.keyD));
      expect(game.aimPower, closeTo(power + 6 * 0.008, 1e-6));
      game.handleKey(keyDown(LogicalKeyboardKey.arrowLeft));
      game.handleKey(keyUp(LogicalKeyboardKey.arrowLeft));
      expect(game.aimPower, closeTo(power + 5 * 0.008, 1e-6));
      expect(Sling.angleOf(game.pull), closeTo(game.aimAngle, 1e-6), reason: 'the stone is held at the aim');

      expect(game.handleKey(keyDown(LogicalKeyboardKey.keyQ)), isFalse, reason: 'not a key of this game');
      expect(game.handleKey(keyDown(LogicalKeyboardKey.space)), isTrue);
      expect(game.state, SiegeState.launching);
      expect(game.stones, siegeLevels[0].stones - 1);

      // The aim is remembered: with the next stone, space alone repeats the shot.
      final double lastAngle = game.aimAngle, lastPower = game.aimPower;
      rest(game);
      game.handleKey(keyDown(LogicalKeyboardKey.space));
      expect(game.state, SiegeState.launching);
      expect(game.aimAngle, closeTo(lastAngle, 1e-9));
      expect(game.aimPower, closeTo(lastPower, 1e-9));
    });
  });

  group('the run as a whole', () {
    test('restart rebuilds the first level exactly', () {
      List<double> snapshot(SiegeGame game) => <double>[
        for (final Body body in game.engine.world.allBodies()) ...<double>[
          body.position.x,
          body.position.y,
          body.angle,
        ],
        game.level.toDouble(),
        game.stones.toDouble(),
        game.crystals.length.toDouble(),
        game.aimAngle,
        game.aimPower,
        game.camera.focus,
        game.camera.lookX,
        game.camera.skyY,
      ];

      final SiegeGame fresh = newGame(start: false);
      final SiegeGame game = newGame();
      rest(game);
      shatterAll(game);
      game.advance(steps: SiegeGame.clearedSteps + 30);
      shoot(game, 60, 0.6);
      game.advance(steps: 50);
      game.handleKey(keyDown(LogicalKeyboardKey.arrowUp)); // and never released
      expect(game.level, 1);
      expect(game.score, greaterThan(0));
      expect(game.trail, isNotEmpty);

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect(game.score, 0);
      expect(game.state, SiegeState.loaded);
      expect(game.isCleared, isFalse);
      expect(game.trail, isEmpty);
      expect(game.predictedArc, isEmpty);
      expect(snapshot(game), snapshot(fresh));

      // And it plays the same: the key that was down is forgotten, and a shot does what it does in a new game.
      for (final SiegeGame each in <SiegeGame>[game, fresh]) {
        each.start();
        each.advance(steps: 90);
        expect(each.state, SiegeState.loaded);
        shoot(each, 20, 0.9);
        each.advance(steps: 200);
      }
      expect(snapshot(game), snapshot(fresh));
      expect(game.score, fresh.score);
    });

    test('autoplay clears the first levels and scores', () {
      final List<int> scores = <int>[];
      final List<int> levels = <int>[];
      for (int seed = 1; seed <= 5; seed++) {
        final SiegeGame game =
            SiegeGame(preview: false, seed: seed)
              ..autoplay = true
              ..restart();
        addTearDown(game.dispose);
        game.start();
        for (int second = 0; second < 150 && !game.phase.isOver; second++) {
          game.advance(steps: 60);
        }
        scores.add(game.score);
        levels.add(game.level);
      }
      // It aims well but never corrects a miss, so some runs end early. Most do not.
      expect(scores.every((int score) => score >= 300), isTrue, reason: 'every run shatters crystals: $scores');
      expect(scores.where((int score) => score >= 1000).length, greaterThanOrEqualTo(3), reason: '$scores');
      expect(levels.where((int level) => level >= 2).length, greaterThanOrEqualTo(2), reason: 'levels $levels');
      expect(levels.reduce(math.max), greaterThanOrEqualTo(3), reason: 'the best run reaches the fourth stronghold');
    });

    test('nothing tunnels, escapes or piles up in five minutes of autoplay', () {
      final SiegeGame game = SiegeGame(preview: true)..restart();
      addTearDown(game.dispose);
      int shots = 0;
      SiegeState last = game.state;
      for (int step = 0; step < 5 * 60 * 60; step++) {
        game.advance();
        if (game.state == SiegeState.launching && last != SiegeState.launching) shots++;
        last = game.state;
        if (step % 20 != 0) continue;
        final List<Body> bodies = game.engine.world.allBodies();
        expect(bodies.length, lessThan(40));
        for (final Body body in bodies) {
          if (body.isStatic) continue;
          expect(body.position.y, lessThan(SiegeWorld.groundY), reason: '${body.label} is under the ground');
          expect(body.position.x, inInclusiveRange(-300, SiegeWorld.width + 300), reason: '${body.label} got away');
          expect(body.speed, lessThanOrEqualTo(Body.maxVelocity + 1e-6));
        }
        expect(game.engine.world.allConstraints().length, lessThanOrEqualTo(1));
      }
      expect(game.phase, GamePhase.playing, reason: 'a preview never ends');
      expect(shots, greaterThan(40));
    });

    test('the preview plays the same game, without floating texts or shake', () {
      final SiegeGame game = SiegeGame(preview: true)..restart();
      addTearDown(game.dispose);
      expect(game.phase, GamePhase.playing);
      expect(game.level, 2, reason: 'the card shows the twin towers');
      int best = 0;
      for (int step = 0; step < 1200; step++) {
        game.advance();
        best = math.max(best, game.score);
        expect(game.fx.shakeOffset, Offset.zero);
        expect(game.camera.focus, 0, reason: 'the card always shows the whole scene');
      }
      expect(best, greaterThan(0), reason: 'twenty seconds of preview score');
    });
  });

  group('the camera', () {
    const Size wide = Size(930, 650), phone = Size(374, 640);

    test('a wide stage shows the whole playfield and never zooms', () {
      final SiegeCamera camera = SiegeCamera();
      final Rect view = siegeViewport(wide, camera);
      expect(view.width / view.height, closeTo(wide.width / wide.height, 1e-9), reason: 'no distortion');
      expect(view.left, lessThanOrEqualTo(0));
      expect(view.right, greaterThanOrEqualTo(SiegeWorld.width));
      expect(view.top, lessThanOrEqualTo(SiegeWorld.skyY));
      expect(view.bottom, greaterThan(SiegeWorld.groundY + 20), reason: 'a strip of ground');
      expect(wide.width / view.width, greaterThan(1.2), reason: 'pixels per world unit');

      camera
        ..focus = 1
        ..lookX = 520;
      expect(siegeViewport(wide, camera), view);
    });

    test('a phone shows the whole playfield to aim, and closes in when the stone flies', () {
      final SiegeCamera camera = SiegeCamera();
      final Rect overview = siegeViewport(phone, camera);
      expect(overview.left, 0);
      expect(overview.width, SiegeWorld.width);
      expect(overview.top, lessThan(0), reason: 'the spare height goes mostly to the sky');
      final double groundLine = (SiegeWorld.groundY - overview.top) / overview.height;
      expect(groundLine, inInclusiveRange(0.7, 0.85));

      camera
        ..focus = 1
        ..lookX = 330;
      final Rect close = siegeViewport(phone, camera);
      expect(close.width, lessThan(overview.width * 0.85));
      expect(close.center.dx, closeTo(330, 1e-9));
      expect(close.width / close.height, closeTo(phone.width / phone.height, 1e-9));
      expect(close.bottom, greaterThan(SiegeWorld.groundY + 20));

      // It never looks past the edge of the world.
      camera.lookX = 690;
      expect(siegeViewport(phone, camera).right, SiegeWorld.width);
      camera.lookX = 0;
      expect(siegeViewport(phone, camera).left, 0);
    });

    test('a lobbed stone stays in the picture', () {
      final SiegeGame game = newGame();
      shoot(game, 78, 1);
      double highest = double.infinity;
      while (game.state == SiegeState.launching || game.state == SiegeState.flying) {
        game.advance();
        final Body? stone = game.stone;
        if (stone == null) break;
        highest = math.min(highest, stone.position.y);
        for (final Size size in <Size>[wide, phone]) {
          final Rect view = siegeViewport(size, game.camera).inflate(1);
          if (stone.position.x < SiegeWorld.width) {
            expect(stone.position.y, greaterThan(view.top), reason: 'above the $size view');
          }
        }
      }
      expect(highest, lessThan(SiegeWorld.skyY - 50), reason: 'the shot went well above the resting sky line');
      game.advance(steps: 240);
      expect(game.camera.skyY, closeTo(SiegeWorld.skyY, 1), reason: 'the camera comes back down');
    });

    test('follows the action on a phone and returns for the next shot', () {
      final SiegeGame game = newGame();
      rest(game);
      expect(game.camera.focus, lessThan(0.01));
      shoot(game, 60, 0.75);
      game.advance(steps: 70);
      expect(game.camera.focus, greaterThan(0.9));
      rest(game);
      game.advance(steps: 120);
      expect(game.state, SiegeState.loaded);
      expect(game.camera.focus, lessThan(0.05));
    });
  });

  group('the stage', () {
    for (final (String name, Size size) in const <(String, Size)>[
      ('phone', Size(390, 780)),
      ('wide', Size(1280, 760)),
    ]) {
      testWidgets('on a $name screen a drag pulls the stone and letting go fires it', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final SiegeGame game = SiegeGame(preview: false)..restart();
        addTearDown(game.dispose);

        await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: GamePage(info: siegeGame, game: game)));
        final Finder stage = find.byType(SiegeStage);
        expect(stage, findsOneWidget);
        final Offset centre = tester.getCenter(stage);
        final Size stageSize = tester.getSize(stage);

        // Not started yet: the card is in the way and the game ignores input anyway.
        await tester.dragFrom(centre, const Offset(-60, 30));
        expect(game.phase, GamePhase.ready);
        expect(game.state, SiegeState.loaded);

        await tester.tap(find.text('Play'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        for (int i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(game.phase, GamePhase.playing);
        expect(tester.takeException(), isNull);

        // Press anywhere: the stone is held where it hangs. Drag: it moves with the pointer.
        final Vector hanging = game.pull;
        final TestGesture gesture = await tester.startGesture(centre);
        await tester.pump();
        expect(game.state, SiegeState.aiming);
        await gesture.moveBy(const Offset(-60, 30));
        await tester.pump(const Duration(milliseconds: 16));
        final Vector pulled = Vector.sub(game.pull, hanging);
        final double pixelsPerUnit = stageSize.width / siegeViewport(stageSize, game.camera).width;
        if (name == 'wide') {
          expect(pixelsPerUnit, greaterThan(1.2));
          expect(pulled.x * pixelsPerUnit, closeTo(-60, 2.5), reason: 'the stone moves as far as the pointer');
          expect(pulled.y * pixelsPerUnit, closeTo(30, 2.5));
        } else {
          expect(pixelsPerUnit, lessThan(0.6));
          expect(pulled.x, closeTo(-60 / 0.9, 2.5), reason: 'on a small screen the drag is geared down');
          expect(pulled.y, closeTo(30 / 0.9, 2.5));
        }
        expect(game.predictedArc, isNotEmpty);

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 16));
        expect(game.state, anyOf(SiegeState.launching, SiegeState.flying));
        expect(game.stones, siegeLevels[0].stones - 1);
        for (int i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(game.state, SiegeState.flying);
        expect(game.stone!.position.x, greaterThan(Sling.anchorX + 100), reason: 'the view steps the game');
        expect(game.trail, isNotEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('keys reach the game through the page, and a cancelled touch does not shoot', (tester) async {
      tester.view.physicalSize = const Size(1280, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final SiegeGame game = SiegeGame(preview: false)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: GamePage(info: siegeGame, game: game)));

      // Space starts the game (the page's key), then belongs to the sling.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 300));
      expect(game.phase, GamePhase.playing);
      expect(game.state, SiegeState.loaded, reason: 'the key that starts the game does not also fire');
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final TestGesture gesture = await tester.startGesture(tester.getCenter(find.byType(SiegeStage)));
      await gesture.moveBy(const Offset(-70, 10));
      await tester.pump(const Duration(milliseconds: 16));
      expect(game.state, SiegeState.aiming);
      await gesture.cancel();
      await tester.pump(const Duration(milliseconds: 16));
      expect(game.state, SiegeState.loaded);
      expect(game.stones, siegeLevels[0].stones);

      final double angle = game.aimAngle;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      expect(game.state, SiegeState.aiming);
      expect(game.aimAngle, greaterThan(angle + 3));

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 16));
      expect(game.state, anyOf(SiegeState.launching, SiegeState.flying));
      expect(game.stones, siegeLevels[0].stones - 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('what the game needs from the engine', () {
    test('a sleeping body is woken when the body under it falls away', () {
      // A table: two legs, a top, a box on the top. Everything falls asleep. The legs are then knocked out
      // sideways. The top wakes and drops to the floor, and the box has to follow it: a spire is nothing but
      // tables on tables. (When the game was written the box stayed asleep, hanging in the air.)
      final Engine engine = Engine.create(EngineOptions(enableSleeping: true));
      final Body floor = Bodies.rectangle(0, 110, 2000, 20, BodyOptions(isStatic: true));
      final Body left = Bodies.rectangle(-40, 70, 12, 60);
      final Body right = Bodies.rectangle(40, 70, 12, 60);
      final Body top = Bodies.rectangle(0, 34, 120, 12);
      final Body box = Bodies.rectangle(0, 13, 30, 30);
      engine.world.add(<Body>[floor, left, right, top, box]);
      for (int i = 0; i < 300; i++) {
        engine.update();
      }
      expect(<bool>[left.isSleeping, right.isSleeping, top.isSleeping, box.isSleeping], everyElement(isTrue));

      final double before = box.position.y;
      Sleeping.set(left, false);
      Sleeping.set(right, false);
      left.setVelocity(Vector(-15, 0));
      right.setVelocity(Vector(15, 0));
      for (int i = 0; i < 200; i++) {
        engine.update();
      }
      expect(top.position.y, greaterThan(90), reason: 'the top has dropped to the floor');
      expect(box.position.y - before, greaterThan(50), reason: 'and the box with it');
    });

    test('Body.velocity inside a collision callback is per 1/60 s, whatever the number of sub-steps', () {
      double impactSpeed(int subSteps) {
        final Engine engine = Engine.create(EngineOptions(subSteps: subSteps));
        final Body ball = Bodies.circle(0, 0, 10, BodyOptions(frictionAir: 0))..setVelocity(Vector(0, 6));
        engine.world.add(<Body>[Bodies.rectangle(0, 110, 400, 20, BodyOptions(isStatic: true)), ball]);
        double? seen;
        engine.onCollisionStart((List<Pair> pairs) => seen ??= ball.velocity.y);
        for (int i = 0; i < 60 && seen == null; i++) {
          engine.update();
        }
        return seen!;
      }

      expect(impactSpeed(1), closeTo(9.33, 0.01));
      expect(impactSpeed(2), closeTo(9.33, 0.1));
      expect(impactSpeed(4), closeTo(9.33, 0.1));
    });

    test('a body made static and dynamic again starts from rest', () {
      // Two identical stones on identical elastics. One is held (made static) for a while first, like a stone in
      // a sling; both are then released from the same place. They should fly alike.
      Body released({required bool heldFirst}) {
        final Engine engine = Engine.create();
        final Body stone = Bodies.circle(0, 40, 10, BodyOptions(frictionAir: 0.05));
        engine.world.add(<Object>[stone, Constraint(pointA: Vector(0, 0), bodyB: stone, length: 0, stiffness: 0.01)]);
        if (heldFirst) {
          for (int i = 0; i < 20; i++) {
            engine.update();
          }
          stone.setStatic(true);
        }
        stone.setPosition(Vector(-50, 0));
        stone.setStatic(false);
        stone.frictionAir = 0;
        stone.setVelocity(Vector(0, 0));
        engine.update();
        return stone;
      }

      // Holding the stone static used to leave the elastic's warm start in `constraintImpulse`, which kicked it
      // by 0.1 to 1.4 units on release. The engine now clears it; the game relies on that in fire().
      final Body fresh = released(heldFirst: false), held = released(heldFirst: true);
      expect(Vector.distance(fresh.position, held.position), lessThan(1e-9));
    });
  });
}
