import 'dart:math' as math;

import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/tower/tower_game.dart';
import 'package:example/games/tower/tower_view.dart';
import 'package:example/games/tower/tower_world.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The rules of Tower, proved with numbers by playing it without any widget, and its stage driven through real
/// pointer and key events.
void main() {
  /// A full-size game, started, that only does what the test tells it to.
  TowerGame play({int seed = 7}) {
    final TowerGame game = TowerGame(preview: false, seed: seed)..restart();
    addTearDown(game.dispose);
    game.start();
    return game;
  }

  /// A full-size game that plays itself.
  TowerGame autoplay({int seed = 7}) {
    final TowerGame game =
        TowerGame(preview: false, seed: seed)
          ..autoplay = true
          ..restart();
    addTearDown(game.dispose);
    game.start();
    return game;
  }

  /// Waits for a block on the rope, then for the moment its predicted landing point is [offset] away from the
  /// middle of the top of the tower, lets it go and returns it. The stand-in for a player with perfect timing.
  TowerBlock dropAt(TowerGame game, double offset, {double maxSpeed = 3}) {
    for (int step = 0; step < 60 * 30; step++) {
      game.advance();
      if (!game.isLoaded) continue;
      final TowerBlock block = game.hanging!;
      final double landing = game.landingX!;
      // Not a block that a gust has whipped up.
      final double speed = block.body.velocity.x.abs();
      if (speed > maxSpeed) continue;
      if ((landing - game.topBody.position.x - offset).abs() > math.max(0.8, speed * 0.5)) continue;
      expect(game.drop(), isTrue);
      return block;
    }
    fail('no chance to drop a block $offset from the middle of the tower within 30 s');
  }

  /// Plays on until [block] has been counted or has fallen off.
  void settle(TowerGame game, TowerBlock block) {
    for (int step = 0; step < 60 * 12; step++) {
      game.advance();
      if (!game.isRunning || block.state == BlockState.resting || !game.blocks.contains(block)) return;
    }
    fail('the block neither came to rest nor fell off within 12 s');
  }

  group('the crane', () {
    test('starts with one block on the rope, three lives and nothing scored', () {
      final TowerGame game = TowerGame(preview: false)..restart();
      addTearDown(game.dispose);

      expect(game.phase, GamePhase.ready);
      expect(game.lives, 3);
      expect(game.score, 0);
      expect(game.height, 0);
      expect(game.drops, 0);
      expect(game.blocks, isEmpty);
      expect(game.hanging, isNotNull);
      expect(game.hanging!.state, BlockState.hanging);
      expect(game.engine.world.allConstraints(), hasLength(1), reason: 'the rope');
      // Roof, trolley and the block.
      expect(game.engine.world.allBodies(), hasLength(3));
      expect(game.towerTop, 0);
      expect(game.topBody.label, 'roof');
    });

    test('the block swings under the moving trolley on a rope of constant length', () {
      final TowerGame game = play();
      final Constraint rope = game.engine.world.allConstraints().single;
      double left = 0, right = 0;
      for (int step = 0; step < 60 * 8; step++) {
        game.advance();
        final double x = game.hanging!.body.position.x;
        left = math.min(left, x);
        right = math.max(right, x);
        expect(rope.currentLength, closeTo(game.level.ropeLength, 0.5), reason: 'step $step');
        expect(game.hanging!.body.angle.abs(), lessThan(0.01), reason: 'the block hangs level');
      }
      // The trolley only travels `trolleyReach` to either side: the rest is the swing of the pendulum.
      expect(-left, greaterThan(game.level.trolleyReach + 5));
      expect(right, greaterThan(game.level.trolleyReach + 5));
      expect(game.drops, 0, reason: 'nothing is dropped unless the player says so');
    });

    test('drop removes the rope and a new block is lowered soon after', () {
      final TowerGame game = play();
      game.advance(steps: 40);
      final TowerBlock first = game.hanging!;

      expect(game.drop(), isTrue);
      expect(game.hanging, isNull);
      expect(game.engine.world.allConstraints(), isEmpty);
      expect(first.state, BlockState.falling);
      expect(game.blocks.single, same(first));
      expect(game.drops, 1);
      expect(game.drop(), isFalse, reason: 'there is nothing on the rope now');
      expect(game.landingX, isNull);

      game.advance(steps: 30);
      final TowerBlock? next = game.hanging;
      expect(next, isNotNull, reason: 'the next block appears within half a second');
      expect(next, isNot(same(first)));
      final Constraint rope = game.engine.world.allConstraints().single;
      expect(rope.length, lessThan(game.level.ropeLength), reason: 'the winch is still paying out');
      expect(game.isLoaded, isFalse);
      expect(game.drop(), isFalse, reason: 'a block cannot be let go while it is being lowered');
      expect(game.hanging, same(next));

      game.advance(steps: 40);
      expect(rope.length, closeTo(game.level.ropeLength, 1e-9));
      expect(game.isLoaded, isTrue);
      expect(game.drop(), isTrue);
      expect(game.drops, 2);
    });

    test('a dropped block keeps its swing: it lands ahead of where it was let go', () {
      final TowerGame game = play();
      // Wait for the block to cross the middle of its swing going right, where it is fastest.
      TowerBlock block = game.hanging!;
      for (int step = 0; step < 600; step++) {
        game.advance();
        block = game.hanging!;
        if (block.body.velocity.x > 1.5 && block.body.position.x > -60) break;
      }
      final double releasedAt = block.body.position.x;
      final double speed = block.body.velocity.x;
      final double predicted = game.landingX!;
      expect(speed, greaterThan(1.5));
      game.drop();
      while (block.state == BlockState.falling) {
        game.advance();
      }
      final double carried = block.body.position.x - releasedAt;
      expect(carried, greaterThan(20), reason: 'about $speed units a step for a third of a second');
      expect(block.body.position.x, closeTo(predicted, 3), reason: 'and where the game predicted it');
    });

    test('the rail climbs smoothly with the tower and keeps the same clearance', () {
      final TowerGame game = autoplay();
      final double start = game.railY;
      double previous = start;
      while (game.height < 8 && game.isRunning) {
        game.advance();
        expect((game.railY - previous).abs(), lessThanOrEqualTo(2.5 + 1e-9), reason: 'the camera never jumps');
        previous = game.railY;
      }
      expect(game.height, 8);
      // Stop dropping and let the rail catch up with whatever is still settling.
      game.autoplay = false;
      for (int step = 0; step < 360; step++) {
        game.advance();
        expect((game.railY - previous).abs(), lessThanOrEqualTo(2.5 + 1e-9));
        previous = game.railY;
      }
      // As far up as the tower is tall, plus what the rope has grown.
      expect(game.climb, closeTo(-game.towerTop + game.level.ropeLength - TowerLevel(0).ropeLength, 1));
      expect(game.climb, greaterThan(8 * TowerSite.blockHeight));
      expect(game.trolley.position.y, game.railY);
      // The block hangs the same free fall above the tower as the first one did above the roof.
      final Body load = game.hanging!.body;
      final double lowest = game.railY + TowerSite.trolleyHeight / 2 + game.level.ropeLength + TowerSite.blockHeight;
      expect(game.towerTop - lowest, closeTo(TowerSite.dropGap, 1));
      expect(load.position.y + TowerSite.blockHeight / 2, lessThanOrEqualTo(lowest + 0.5));
    });
  });

  group('scoring', () {
    test('a block that comes to rest on the roof scores and raises the tower', () {
      final TowerGame game = play();
      final TowerBlock block = dropAt(game, 20);
      settle(game, block);

      expect(block.state, BlockState.resting);
      expect(block.support!.label, 'roof');
      expect(game.height, 1);
      expect(game.peak, 1);
      expect(game.score, 1, reason: '20 units off centre is no perfect drop');
      expect(game.streak, 0);
      expect(game.lives, 3);
      expect(game.towerTop, closeTo(-TowerSite.blockHeight, 1));
      expect(game.topBody, same(block.body));
      expect(block.body.position.y, closeTo(-TowerSite.blockHeight / 2, 1), reason: 'it sits on the roof, not in it');
    });

    test('perfect drops in a row are worth more each time, and a sloppy one ends the streak', () {
      final TowerGame game = play();

      final TowerBlock first = dropAt(game, 0);
      settle(game, first);
      expect(first.body.position.x.abs(), lessThanOrEqualTo(TowerGame.perfectOffset));
      expect(game.streak, 1);
      expect(game.score, 2, reason: '1 for the block, 1 for the perfect drop');

      final TowerBlock second = dropAt(game, 0);
      settle(game, second);
      expect((second.body.position.x - first.body.position.x).abs(), lessThanOrEqualTo(TowerGame.perfectOffset));
      expect(game.streak, 2);
      expect(game.score, 5, reason: '1 + a bonus of 2');

      final TowerBlock third = dropAt(game, 0);
      settle(game, third);
      expect(game.streak, 3);
      expect(game.score, 9, reason: '1 + a bonus of 3');
      expect(game.stats.map((GameStat s) => '${s.label} ${s.value}'), contains('Streak x3'));

      final TowerBlock sloppy = dropAt(game, 18);
      settle(game, sloppy);
      expect(sloppy.state, BlockState.resting);
      expect((sloppy.body.position.x - third.body.position.x).abs(), greaterThan(TowerGame.perfectOffset));
      expect(game.streak, 0);
      expect(game.score, 10);
      expect(game.height, 4);
      expect(game.stats.map((GameStat s) => '${s.label} ${s.value}'), containsAll(<String>['Height 4', 'Lives 3']));
    });

    test('the streak bonus stops growing at five', () {
      final TowerGame game = play();
      int previous = 0;
      final List<int> gains = <int>[];
      for (int i = 0; i < 7; i++) {
        settle(game, dropAt(game, 0));
        gains.add(game.score - previous);
        previous = game.score;
      }
      expect(game.streak, 7);
      expect(gains, <int>[2, 3, 4, 5, 6, 6, 6]);
    });
  });

  group('losing', () {
    /// Lets the next block go and bats it clear of the tower: a miss, whatever the swing was doing.
    TowerBlock miss(TowerGame game) {
      while (!game.isLoaded) {
        game.advance();
      }
      final TowerBlock block = game.hanging!;
      expect(game.drop(), isTrue);
      block.body.setVelocity(Vector(block.body.position.x < 0 ? -9 : 9, 0));
      settle(game, block);
      return block;
    }

    test('a block that lands too far off the block below tips over the edge and costs a life', () {
      final TowerGame game = play();
      final TowerBlock first = dropAt(game, 0);
      settle(game, first);
      final int score = game.score;

      // Two thirds of a block to the side: it touches down on the corner of the first block and cannot stay.
      final TowerBlock missed = dropAt(game, first.width * 0.72);
      settle(game, missed);
      expect(missed.support, same(first.body), reason: 'it did touch the tower');
      expect(game.blocks, isNot(contains(missed)));
      expect(game.engine.world.allBodies(), isNot(contains(missed.body)));
      expect(game.lives, 2);
      expect(game.height, 1, reason: 'the block already on the roof is still there');
      expect(game.score, score, reason: 'no points for a miss, none taken away either');
      expect(game.streak, 0, reason: 'a miss ends the streak');
      expect(game.phase, GamePhase.playing);
    });

    test('three misses end the game and the result says how tall the tower got', () {
      final TowerGame game = play();
      settle(game, dropAt(game, 0));
      settle(game, dropAt(game, 0));
      for (int lives = 2; lives >= 0; lives--) {
        expect(game.phase, GamePhase.playing);
        miss(game);
        expect(game.lives, lives);
      }
      expect(game.phase, GamePhase.lost);
      expect(game.resultTitle, 'Out of lives');
      expect(game.resultDetail, 'Your tower stood 2 blocks tall.');
      expect(game.drop(), isFalse, reason: 'the game is over');
    });

    test('blocks that come down together cost one life between them', () {
      final TowerGame game = autoplay();
      while (game.height < 6) {
        game.advance();
      }
      game.autoplay = false;
      // A shove that takes the top two blocks off the tower.
      final List<TowerBlock> top = game.blocks.toList()..sort((a, b) => a.top.compareTo(b.top));
      for (final TowerBlock block in top.take(2)) {
        Sleeping.set(block.body, false);
        block.body.setVelocity(Vector(10, -4));
      }
      game.advance(steps: 60 * 5);

      expect(game.lives, 2, reason: 'one mishap, one life');
      expect(game.height, 4);
      expect(game.peak, 6);
      expect(game.phase, GamePhase.playing, reason: 'two blocks are not a collapse');
    });

    test('four blocks coming down at once is a collapse, which ends the game with lives to spare', () {
      final TowerGame game = autoplay();
      while (game.height < 7) {
        game.advance();
      }
      game.autoplay = false;
      expect(game.lives, 3);
      final List<TowerBlock> top = game.blocks.toList()..sort((a, b) => a.top.compareTo(b.top));
      for (final TowerBlock block in top.take(TowerGame.collapseSize)) {
        expect(block.body.isStatic, isFalse, reason: 'the top of the tower is loose');
        Sleeping.set(block.body, false);
        block.body.setVelocity(Vector(10, -4));
      }
      game.advance(steps: 60 * 5);

      expect(game.phase, GamePhase.lost);
      expect(game.lives, 2);
      expect(game.resultTitle, 'The tower collapsed');
      expect(game.resultDetail, 'Your tower stood 7 blocks tall.');
    });

    test('the result is worded for a tower of nothing and of one block too', () {
      final TowerGame none = play();
      for (int i = 0; i < 3; i++) {
        miss(none);
      }
      expect(none.phase, GamePhase.lost);
      expect(none.resultDetail, 'Nothing stayed on the roof.');

      final TowerGame one = play();
      settle(one, dropAt(one, 0));
      for (int i = 0; i < 3; i++) {
        miss(one);
      }
      expect(one.phase, GamePhase.lost);
      expect(one.resultDetail, 'Your tower was a single block.');
    });
  });

  group('difficulty', () {
    test('the crane gets faster, the rope longer and the blocks narrower, up to a limit', () {
      TowerLevel previous = TowerLevel(0);
      for (int drops = 1; drops <= TowerLevel.hardest; drops++) {
        final TowerLevel level = TowerLevel(drops);
        expect(level.trolleySpeed, greaterThan(previous.trolleySpeed));
        expect(level.trolleyReach, greaterThan(previous.trolleyReach));
        expect(level.ropeLength, greaterThan(previous.ropeLength));
        expect(level.blockWidth, lessThan(previous.blockWidth));
        previous = level;
      }
      final TowerLevel later = TowerLevel(TowerLevel.hardest + 20);
      expect(later.trolleySpeed, previous.trolleySpeed);
      expect(later.blockWidth, previous.blockWidth);
      expect(TowerLevel(7).gusts, isFalse);
      expect(TowerLevel(8).gusts, isTrue);
      // The trolley must stay well below the natural frequency of the pendulum, or the swing runs away.
      final double natural = math.sqrt(1000 / previous.ropeLength);
      expect(previous.trolleySpeed, lessThan(0.7 * natural));
    });

    test('in play, later blocks are narrower and hang lower under the trolley', () {
      final TowerGame game = autoplay();
      final double firstWidth = game.hanging!.width;
      final double firstRope = game.level.ropeLength;
      while (game.drops < 10 && game.isRunning) {
        game.advance();
      }
      game.advance(steps: 90);
      expect(game.drops, greaterThanOrEqualTo(10));
      expect(game.hanging!.width, lessThan(firstWidth - 10));
      expect(game.level.ropeLength, greaterThan(firstRope + 15));
      expect(game.engine.world.allConstraints().single.length, closeTo(game.level.ropeLength, 1e-9));
    });

    test('a gust is announced, then pushes the hanging block sideways, then is over', () {
      final Gust gust = Gust(-1);
      expect(gust.strength, 0);
      gust.age = Gust.warning - 1;
      expect(gust.strength, 0, reason: 'only a warning so far');
      gust.age = Gust.warning + Gust.blowing / 2;
      expect(gust.strength, closeTo(1, 1e-9));
      expect(gust.isOver, isFalse);
      gust.age = Gust.warning + Gust.blowing;
      expect(gust.isOver, isTrue);
    });

    test('no wind before the eighth block; after it, gusts push the block on the rope and nothing else', () {
      final TowerGame game = autoplay();
      // The force the game applied is still on the body when the engine's beforeUpdate event fires.
      double strongest = 0;
      int pushes = 0;
      void watch() {
        final Gust? gust = game.gust;
        if (gust == null) return;
        expect(game.level.gusts, isTrue, reason: 'a gust at drop ${game.drops}');
        final Body? load = game.hanging?.body;
        // (A block that came onto the rope during this very step has not been pushed yet.)
        if (load != null && load.force.x != 0) {
          expect(gust.strength, greaterThan(0), reason: 'no push during the warning');
          expect(load.force.x.sign, gust.direction, reason: 'pushed the way the wind blows');
          strongest = math.max(strongest, load.force.x.abs() / load.mass);
          pushes++;
        }
        for (final TowerBlock block in game.blocks) {
          if (block.state == BlockState.resting) expect(block.body.force.x, 0, reason: 'the wind spares the tower');
        }
      }

      game.engine.onBeforeUpdate(watch);
      for (int step = 0; step < 60 * 60 && game.isRunning; step++) {
        game.advance();
        if (game.drops < 8) expect(game.gust, isNull);
      }
      expect(game.drops, greaterThan(8));
      expect(pushes, greaterThan(30));
      // A fifth of gravity at its peak.
      expect(strongest, closeTo(0.2 * game.engine.gravity.scale, 0.02 * game.engine.gravity.scale));
    });
  });

  group('a tall tower', () {
    test('only the top few blocks stay loose; the rest are static, and the deepest leave the world', () {
      // Perfect timing builds a tower that stands, even with the crane at full speed and the wind blowing.
      final TowerGame game = play();
      int mostBodies = 0;
      while (game.height < 42) {
        settle(game, dropAt(game, 0, maxSpeed: 4.4));
        expect(game.isRunning, isTrue, reason: 'at height ${game.height}');
        mostBodies = math.max(mostBodies, game.engine.world.allBodies().length);

        final List<TowerBlock> loose = game.blocks.where((TowerBlock b) => !b.body.isStatic).toList();
        expect(loose.length, inInclusiveRange(1, 6), reason: 'at height ${game.height}');
        for (final TowerBlock block in game.blocks) {
          final bool deep = block.top > game.towerTop + TowerSite.liveDepth + TowerSite.blockHeight;
          if (deep) expect(block.body.isStatic, isTrue, reason: 'a block deep in the tower is static');
          if (block.body.isStatic) expect(block.state, BlockState.resting);
        }
      }
      expect(game.lives, 3);
      expect(game.streak, 42, reason: 'every drop was a perfect one');
      expect(game.blocks.length, lessThan(game.height), reason: 'the deepest blocks have left the world');
      expect(mostBodies, lessThan(40));
      // The tower is as tall as its blocks, to within the slop of forty-two contacts.
      expect(game.towerTop, closeTo(-42 * TowerSite.blockHeight, 8));
    });

    test('once the tower has come to rest, its loose blocks are put to sleep', () {
      final TowerGame game = play();
      for (int i = 0; i < 3; i++) {
        settle(game, dropAt(game, 0));
      }
      expect(game.blocks.every((TowerBlock b) => b.body.isSleeping), isFalse, reason: 'it has only just landed');
      game.advance(steps: 60 * 4);
      expect(game.blocks, hasLength(3));
      expect(game.blocks.every((TowerBlock b) => b.body.isSleeping && !b.body.isStatic), isTrue);
      // A new block wakes them up again, in the step in which it lands.
      final TowerBlock next = dropAt(game, 0);
      while (next.state == BlockState.falling) {
        game.advance();
      }
      game.advance();
      expect(game.blocks.any((TowerBlock b) => b.body.isSleeping), isFalse);
    });

    test('nothing tunnels, sinks into the tower or drifts away in three minutes of play', () {
      for (final int seed in <int>[1, 2, 5]) {
        final TowerGame game =
            TowerGame(preview: true, seed: seed)
              ..autoplay = true
              ..restart();
        addTearDown(game.dispose);
        for (int tick = 0; tick < 60 * 180 / 20; tick++) {
          game.advance(steps: 20);
          final Body roof = game.engine.world.allBodies().firstWhere((Body b) => b.label == 'roof');
          expect(roof.position.x, 0);
          expect(roof.bounds.min.y, closeTo(0, 1e-9));
          for (final TowerBlock block in game.blocks) {
            final Vector at = block.body.position;
            expect(at.x.isFinite && at.y.isFinite && block.body.angle.isFinite, isTrue);
            expect(at.y, lessThan(game.railY + TowerSite.fallLimit + 400), reason: 'lost blocks are removed');
            // Inside the building means through its roof.
            final bool inside = at.x.abs() < TowerSite.roofWidth / 2 - 4 && at.y > 4;
            expect(inside, isFalse, reason: 'seed $seed: a block at $at is inside the building');
          }
          final Body? load = game.hanging?.body;
          if (load != null) {
            expect(load.position.y, greaterThan(game.railY), reason: 'the block never swings over the rail');
            expect(load.position.x.abs(), lessThan(260));
          }
        }
      }
    });

    test('autoplay regularly builds past eight blocks, and scores perfect drops on the way', () {
      final List<int> peaks = <int>[];
      for (int seed = 1; seed <= 8; seed++) {
        final TowerGame game = autoplay(seed: seed);
        for (int second = 0; second < 240 && game.isRunning; second++) {
          game.advance(steps: 60);
        }
        expect(game.phase, GamePhase.lost, reason: 'seed $seed: it is good, not perfect, so every game ends');
        expect(game.score, greaterThan(game.peak), reason: 'seed $seed: some drops were perfect');
        peaks.add(game.peak);
      }
      peaks.sort();
      expect(peaks.first, greaterThanOrEqualTo(6), reason: '$peaks');
      expect(peaks[1], greaterThan(8), reason: 'seven games out of eight pass eight blocks: $peaks');
      expect(peaks[4], greaterThanOrEqualTo(14), reason: 'and half of them get well beyond: $peaks');
    });

    test('the same seed plays the same game, another seed a different one', () {
      (int, int, double) run(int seed) {
        final TowerGame game = autoplay(seed: seed);
        game.advance(steps: 60 * 40);
        return (game.score, game.drops, game.topBody.position.x);
      }

      expect(run(11), run(11));
      expect(run(11), isNot(run(12)));
    });
  });

  group('input', () {
    test('drop is ignored unless the game is being played', () {
      final TowerGame game = TowerGame(preview: false)..restart();
      addTearDown(game.dispose);
      expect(game.drop(), isFalse, reason: 'ready');
      expect(game.hanging, isNotNull);

      game.start();
      game.pause();
      expect(game.drop(), isFalse, reason: 'paused');
      game.resume();
      expect(game.drop(), isTrue);
      expect(game.drops, 1);
    });

    test('Space, Enter, the down arrow and S drop; other keys and key releases do not', () {
      final TowerGame game = play();
      KeyDownEvent down(LogicalKeyboardKey key) =>
          KeyDownEvent(physicalKey: PhysicalKeyboardKey.space, logicalKey: key, timeStamp: Duration.zero);

      int expected = 0;
      for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.keyS,
      ]) {
        game.advance(steps: 90);
        expect(game.hanging, isNotNull);
        expect(game.handleKey(down(key)), isTrue, reason: key.debugName);
        expect(game.drops, ++expected, reason: key.debugName);
      }

      game.advance(steps: 90);
      expect(game.handleKey(down(LogicalKeyboardKey.arrowLeft)), isFalse);
      expect(
        game.handleKey(
          const KeyUpEvent(
            physicalKey: PhysicalKeyboardKey.space,
            logicalKey: LogicalKeyboardKey.space,
            timeStamp: Duration.zero,
          ),
        ),
        isFalse,
      );
      expect(game.drops, expected);
    });

    test('restart puts everything back', () {
      final TowerGame game = autoplay();
      game.advance(steps: 60 * 45);
      expect(game.height, greaterThan(5));
      final double climbed = game.climb;
      expect(climbed, greaterThan(100));

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect(game.score, 0);
      expect(game.lives, 3);
      expect(game.height, 0);
      expect(game.peak, 0);
      expect(game.streak, 0);
      expect(game.drops, 0);
      expect(game.gust, isNull);
      expect(game.blocks, isEmpty);
      expect(game.climb, 0);
      expect(game.towerTop, 0);
      expect(game.level.blockWidth, TowerLevel(0).blockWidth);
      expect(game.engine.world.allBodies(), hasLength(3));
      expect(game.engine.world.allConstraints(), hasLength(1));
      expect(game.fx.isBusy, isFalse);
      expect(game.hanging!.body.position.x, closeTo(-TowerLevel(0).trolleyReach, 1e-9));
    });
  });

  group('the stage', () {
    test('the camera hangs from the rail and shows a world the shape of the stage', () {
      final TowerGame game = autoplay();
      game.advance(steps: 60 * 30);
      for (final Size size in const <Size>[Size(374, 640), Size(930, 650), Size(320, 700)]) {
        final Rect view = towerView(game, size);
        expect(view.width / view.height, closeTo(size.width / size.height, 1e-9), reason: 'no letterbox at $size');
        expect(view.width, greaterThanOrEqualTo(380), reason: 'the whole swing fits');
        expect(view.center.dx, closeTo(0, 6), reason: 'centred on the tower, give or take a shake');
        expect(view.top, lessThan(game.railY - 20), reason: 'the rail is in view');
        expect(view.bottom, greaterThan(game.towerTop + 3 * TowerSite.blockHeight), reason: 'so is the tower');
      }
      // The miniature looks closer.
      final TowerGame preview = TowerGame(preview: true)..restart();
      addTearDown(preview.dispose);
      expect(towerView(preview, const Size(250, 190)).height, lessThan(towerView(game, const Size(250, 190)).height));
    });

    for (final (String name, Size size) in const <(String, Size)>[
      ('phone', Size(390, 780)),
      ('wide', Size(1280, 760)),
    ]) {
      testWidgets('plays with real taps and keys on a $name screen', (WidgetTester tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final TowerGame game = TowerGame(preview: false)..restart();
        addTearDown(game.dispose);
        await tester.pumpWidget(MaterialApp(home: GamePage(info: towerGame, game: game)));
        await tester.pump();
        expect(find.byType(TowerStage), findsOneWidget);

        Future<void> frames(int count) async {
          for (int i = 0; i < count; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        // A tap on the stage while the "ready" card is up starts the game; it does not drop anything.
        final Offset middle = tester.getCenter(find.byType(TowerStage));
        await tester.tapAt(middle);
        await frames(20);
        expect(game.phase, GamePhase.playing);
        expect(game.drops, 0);

        // The camera follows the crane: the view is rebuilt with the rail's height.
        final PhysicsView before = tester.widget<PhysicsView>(find.byType(PhysicsView));
        expect(before.worldTop, closeTo(game.railY - 46, 6));
        expect(before.enableDrag, isFalse);

        // Press, not release, lets go.
        final TestGesture finger = await tester.startGesture(middle);
        expect(game.drops, 1);
        expect(game.hanging, isNull);
        await finger.up();
        expect(game.drops, 1);

        await frames(70);
        expect(game.hanging, isNotNull, reason: 'the next block is on the rope');
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        expect(game.drops, 2);

        await frames(70);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(game.drops, 3);

        // Paused, neither a tap nor a key drops anything.
        await frames(70);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await frames(20);
        expect(game.phase, GamePhase.paused);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(game.drops, 3);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await frames(20);
        expect(game.phase, GamePhase.playing, reason: 'Space resumes');
        expect(game.drops, 3);

        // The score bar shows the game's own read-outs.
        await frames(120);
        expect(find.text('Height'), findsOneWidget);
        expect(find.text('Lives'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the home page miniature plays itself at thumbnail size', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(250, 190);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final TowerGame game = TowerGame(preview: true)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(
        MaterialApp(home: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context))),
      );
      game.advance(steps: 60 * 30);
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(game.phase, GamePhase.playing);
      expect(game.score, greaterThan(3));
      expect(tester.takeException(), isNull);
    });
  });

  group('engine behaviour worth knowing about', () {
    /// A box on a rope over a floor is cut loose and lands. Returns the number of steps until it is asleep.
    int stepsUntilAsleep({required bool anotherConstraint}) {
      final Engine engine = Engine.create(EngineOptions(enableSleeping: true));
      final Body box = Bodies.rectangle(0, 60, 40, 40);
      final Constraint rope = Constraint(pointA: Vector(0, 0), bodyB: box);
      engine.world.add(<Object>[Bodies.rectangle(0, 110, 400, 20, BodyOptions(isStatic: true)), box, rope]);
      if (anotherConstraint) {
        // Any other constraint, anywhere in the world.
        final Body other = Bodies.rectangle(300, 60, 40, 40);
        engine.world.add(<Object>[other, Constraint(pointA: Vector(300, 0), bodyB: other)]);
      }
      for (int i = 0; i < 60; i++) {
        engine.update();
      }
      engine.world.remove(rope);
      for (int step = 1; step <= 1000; step++) {
        engine.update();
        if (box.isSleeping) return step;
      }
      return -1;
    }

    test('a body cut loose from its only constraint falls asleep about a second after it lands', () {
      expect(stepsUntilAsleep(anotherConstraint: false), inInclusiveRange(60, 100));
    });

    test('so does one cut loose while the world holds other constraints', () {
      // This used to take about 450 steps: the body kept the warm-start share of the removed constraint in
      // `constraintImpulse`, and with any constraint left in the world it was woken every step while that share
      // faded. The engine now clears the share when a constraint is removed; the game relies on it in drop().
      expect(stepsUntilAsleep(anotherConstraint: true), inInclusiveRange(60, 100));
    });
  });
}
