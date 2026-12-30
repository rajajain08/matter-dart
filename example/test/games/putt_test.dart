import 'dart:math' as math;

import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/putt/putt_caddie.dart';
import 'package:example/games/putt/putt_course.dart';
import 'package:example/games/putt/putt_game.dart';
import 'package:example/games/putt/putt_hole.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// Straight up the green, towards the far end.
const double up = -math.pi / 2;

HoleSpec holeNamed(String name) => kCourse.firstWhere((HoleSpec hole) => hole.name == name);

int indexOf(String name) => kCourse.indexWhere((HoleSpec hole) => hole.name == name);

/// Steps [hole] the way the game does (the rules, then the engine) until the ball has stopped or dropped, and
/// returns what happened on the way.
List<HoleEvent> roll(PuttHole hole, {int limit = 1500}) {
  final List<HoleEvent> seen = <HoleEvent>[];
  for (int i = 0; i < limit; i++) {
    hole.step();
    seen.addAll(hole.events);
    hole.events.clear();
    if (hole.holed || hole.atRest) return seen;
    hole.engine.update();
  }
  fail('the ball was still rolling after $limit steps');
}

bool has(List<HoleEvent> events, HoleEventKind kind) => events.any((HoleEvent event) => event.kind == kind);

/// Whether [point] is inside the outline of [spec] (in world units).
bool onTheGreen(HoleSpec spec, Vector point) {
  bool inside = false;
  final List<(double, double)> outline = spec.outline;
  for (int i = 0, j = outline.length - 1; i < outline.length; j = i++) {
    final double xi = outline[i].$1 * kCell, yi = outline[i].$2 * kCell;
    final double xj = outline[j].$1 * kCell, yj = outline[j].$2 * kCell;
    if ((yi > point.y) != (yj > point.y) && point.x < (xj - xi) * (point.y - yi) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

/// A started game on hole [name].
PuttGame gameOn(String name) {
  final PuttGame game = PuttGame(preview: false, firstHole: indexOf(name))..restart();
  addTearDown(game.dispose);
  game.start();
  return game;
}

/// Plays [game] until the ball has stopped (or the hole has been finished).
void letItRoll(PuttGame game) {
  final int played = game.holesPlayed;
  for (int i = 0; i < 1500; i++) {
    game.advance();
    if (game.holesPlayed != played || game.hole.atRest) return;
  }
  fail('the ball was still rolling after 25 seconds');
}

/// Holes out on the first green with one straight putt, and stops there with the result on show.
void aceTheFirstHole(PuttGame game) {
  expect(game.hole.spec.name, 'First Putt');
  game.aim(up, 0.6);
  expect(game.putt(), isTrue);
  for (int i = 0; i < 600 && game.card.first == null; i++) {
    game.advance();
  }
  expect(game.card.first, 1, reason: 'a straight putt at 0.6 used to drop: has the rolling changed?');
}

/// Plays [game] until the next putt can be made (the ball has stopped, or the next hole has arrived).
void untilReady(PuttGame game) {
  for (int i = 0; i < 1500 && !game.canPutt && !game.phase.isOver; i++) {
    game.advance();
  }
}

/// For every hole, putts that finish it in par or better: (direction in degrees, power, the hole's clock at the
/// moment of the putt). They were found by a search that only kept putts which still do the same when hit a degree
/// or a few percent of power off, so they survive small changes to the engine.
const List<List<(double, double, int)>> parPutts = <List<(double, double, int)>>[
  [(-90, 0.6, 30)], // straight in
  [(-74, 1.0, 30)], // off the angled rail and round the corner
  [(-70, 0.3, 30), (-53, 0.8, 151)], // up beside the first bumper, then between the others
  [(-53, 0.85, 30), (-167, 0.35, 138)], // along the clean strip, then back across to the cup
  [(-110, 0.7, 30)], // straight at the cup, through the gap while the door is away
  [(-66, 1.0, 67), (-126, 0.5, 144)],
  [(-56, 0.3, 30), (-96, 0.3, 151), (-146, 0.25, 272)], // up to the bridge, over it, and back to the cup
  [(-70, 1.0, 30)],
  [(-116, 1.0, 30), (-61, 0.3, 105), (29, 0.35, 219), (65, 0.55, 340)],
];

/// Plays hole [index] through the game with its [parPutts]. Returns the strokes it took, or null if the ball did
/// not drop.
int? strokesWithParPutts(int index) {
  final PuttGame game = gameOn(kCourse[index].name);
  for (final (double degrees, double power, int clock) in parPutts[index]) {
    for (int i = 0; i < 2000 && game.hole.clock < clock; i++) {
      game.advance();
    }
    game.aim(degrees * math.pi / 180, power);
    if (!game.putt()) return null;
  }
  for (int i = 0; i < 900 && game.card[index] == null; i++) {
    game.advance();
  }
  return game.hole.holed ? game.card[index] : null;
}

/// Lets the caddie play [spec] on its own, hitting exactly what it plans. Returns the strokes it took.
int strokesWithCaddie(HoleSpec spec) {
  final PuttHole hole = PuttHole(spec);
  final PuttCaddie caddie = PuttCaddie(spec, quick: false);
  int strokes = 0;
  while (!hole.holed && strokes < kStrokeLimit) {
    // The putt will be made at the next step; the caddie tries its ideas for that very moment.
    caddie.study(hole.ball.position, hole.clock + 1);
    for (int i = 0; i < 1000 && !caddie.think(1000); i++) {}
    hole.step();
    hole.strike(caddie.choice!.angle, caddie.choice!.power);
    strokes++;
    for (int i = 0; i < 1500 && !hole.holed; i++) {
      hole.engine.update();
      hole.step();
      if (has(hole.events, HoleEventKind.splash)) strokes++;
      hole.events.clear();
      if (hole.atRest) break;
    }
    // Keep the pairing of one step per update that the caddie's own trials have.
    hole.engine.update();
  }
  return hole.holed ? strokes : kStrokeLimit + 1;
}

void main() {
  group('the green', () {
    test('is built from the data of its hole, in a world without gravity', () {
      for (final HoleSpec spec in kCourse) {
        final PuttHole hole = PuttHole(spec);
        expect(hole.engine.gravity.y, 0, reason: spec.name);
        expect(hole.rails.length, spec.outline.length, reason: '${spec.name}: one rail per edge');
        expect(hole.bumpers.length, spec.bumpers.length);
        expect(hole.zones.length, spec.zones.length);
        expect(hole.zones.every((Body zone) => zone.isSensor && zone.isStatic), isTrue);
        expect(hole.gates.length, spec.gates.length);
        expect(hole.windmills.length, spec.windmills.length);
        expect(onTheGreen(spec, hole.tee) && onTheGreen(spec, hole.cup), isTrue, reason: spec.name);
        // The ball is the only thing the engine moves.
        final List<Body> bodies = hole.engine.world.allBodies();
        expect(bodies.where((Body body) => !body.isStatic), <Body>[hole.ball]);
        expect(bodies.length, lessThan(40), reason: '${spec.name} has ${bodies.length} bodies');
        expect(spec.par, inInclusiveRange(2, 5));
      }
      expect(kCourse.length, 9);
      expect(kCoursePar, kCourse.fold<int>(0, (int sum, HoleSpec hole) => sum + hole.par));
    });

    test('a putt rolls as far as rollDistance() says and then lies still', () {
      final PuttHole hole = PuttHole(holeNamed('First Putt'));
      expect(hole.atRest, isTrue);
      hole.strike(up, 0.25);
      expect(hole.atRest, isFalse);
      expect(hole.ball.speed, closeTo(PuttHole.speedFor(0.25), 1e-9));
      roll(hole);
      final double rolled = hole.tee.y - hole.ball.position.y;
      expect(rolled, closeTo(PuttHole.rollDistance(PuttHole.speedFor(0.25)), 4));
      expect(hole.ball.position.x, closeTo(hole.tee.x, 1e-6));
      expect(hole.ball.speed, 0);
      // And the power for a distance is the inverse of that.
      expect(PuttHole.rollDistance(PuttHole.speedFor(PuttHole.powerFor(300))), closeTo(300, 1));
    });

    test('the dotted line shows the bounce the ball then makes', () {
      final PuttHole hole = PuttHole(holeNamed('Dogleg'));
      final List<Vector> line = hole.sightLine(up);
      expect(line.length, 3, reason: 'ball, first bounce, a short way on');
      // Straight up from the tee the angled rail is in the way; the bounce goes off to the right.
      expect(line[1].x, closeTo(hole.tee.x, 1e-6));
      expect(onTheGreen(hole.spec, line[1]), isTrue);
      expect(line[2].x - line[1].x, greaterThan(50));
      final double promised = Vector.angle(line[1], line[2]);

      hole.strike(up, 0.8);
      double? taken;
      for (int i = 0; i < 200 && taken == null; i++) {
        hole.step();
        hole.engine.update();
        if (hole.ball.velocity.x > 1) taken = math.atan2(hole.ball.velocity.y, hole.ball.velocity.x);
      }
      expect(taken, isNotNull, reason: 'the ball never bounced');
      expect(taken! * 180 / math.pi, closeTo(promised * 180 / math.pi, 2));
    });

    test('a slow ball bounces off a rail too, through a setting of this engine alone', () {
      final PuttHole hole = PuttHole(holeNamed('First Putt'));
      final double shared = Resolver.restingThresh;
      expect(hole.engine.restingThreshold, isNotNull);
      expect(hole.engine.restingThreshold!, lessThan(shared), reason: 'the hole lowers the limit for its own engine');
      // Gently at the right-hand rail, from close by: slower than the two units a step below which the solver
      // gives no bounce.
      hole.rewind(Vector(hole.tee.x + 100, hole.tee.y), 0);
      hole.strike(0, 0.02);
      expect(hole.ball.speed, lessThan(math.sqrt(shared)));
      double arriving = 0, leaving = 0;
      for (int i = 0; i < 120 && leaving == 0; i++) {
        hole.step();
        hole.engine.update();
        expect(Resolver.restingThresh, shared, reason: 'the default shared by every engine is never touched');
        if (hole.ball.velocity.x > 0) arriving = hole.ball.velocity.x;
        if (hole.ball.velocity.x < 0) leaving = -hole.ball.velocity.x;
      }
      expect(arriving, inInclusiveRange(0.5, 1.5));
      expect(leaving, closeTo(0.75 * arriving, 0.1), reason: 'it came back off the rail');
    });

    test('sand stops a ball short', () {
      final PuttHole hole = PuttHole(holeNamed('Bunker'));
      final ZoneSpec sand = hole.spec.zones.first;
      // From just below the big bunker, straight into it.
      final Vector start = Vector(sand.x * kCell, (sand.y + sand.height / 2) * kCell + 30);
      hole.rewind(start, 0);
      final double grass = hole.ball.frictionAir;
      hole.strike(up, 0.6);
      double inSand = 0;
      for (int i = 0; i < 1500 && !hole.atRest; i++) {
        hole.step();
        hole.engine.update();
        if (hole.ball.speed > 3) inSand = math.max(inSand, hole.ball.frictionAir);
      }
      expect(hole.atRest, isTrue);
      final double rolled = start.y - hole.ball.position.y;
      expect(rolled, lessThan(0.4 * PuttHole.rollDistance(PuttHole.speedFor(0.6))));
      expect(rolled, lessThan(sand.height * kCell), reason: 'it should still be in the bunker');
      expect(inSand, greaterThan(0.05), reason: 'the sand raises frictionAir');
      expect(grass, greaterThan(0), reason: 'a ball at rest is held by the grass');
    });

    test('a bumper gives back more speed than came in, once per charge', () {
      final PuttHole hole = PuttHole(holeNamed('Pinball'));
      final Body bumper = hole.bumpers.first;
      hole.rewind(Vector(bumper.position.x, bumper.position.y + 80), 0);
      hole.strike(up, 0.5);
      HoleEvent? hit;
      for (int i = 0; i < 60 && hit == null; i++) {
        hole.step();
        hole.events.clear();
        hole.engine.update();
        hit = hole.events.where((HoleEvent event) => event.kind == HoleEventKind.bumper).firstOrNull;
      }
      expect(hit, isNotNull, reason: 'the ball never reached the bumper');
      expect(hit!.speed, greaterThan(5));
      expect(hole.ball.velocity.y, greaterThan(hit.speed * 1.2), reason: 'kicked back down the green');
      expect(hole.bumperGlow.first, 1);
      // Lit, it has no kick left; half a second later it has charged again.
      hole.step();
      expect(bumper.restitution, lessThan(1));
      for (int i = 0; i < 40; i++) {
        hole.engine.update();
        hole.step();
      }
      expect(hole.bumperGlow.first, 0);
      expect(bumper.restitution, greaterThan(1));
    });

    test('the sliding door follows the clock and shoves a ball out of its way', () {
      final PuttHole hole = PuttHole(holeNamed('Sliding Door'));
      final PuttGate gate = hole.gates.single;
      final int cycle = hole.spec.cycle;
      expect(gate.bar.position.x, closeTo(gate.home.x, 1e-9));
      // A ball lying just right of the door, which is on its way to the right.
      final double gap = gate.bar.bounds.max.x + kBallRadius + 6;
      hole.rewind(Vector(gap, gate.home.y), 0);
      double fastest = 0;
      for (int i = 0; i < cycle ~/ 4; i++) {
        hole.step();
        hole.engine.update();
        fastest = math.max(fastest, hole.ball.speed);
      }
      expect(gate.bar.position.x, closeTo(gate.home.x + gate.travel, 1e-6), reason: 'a quarter of the cycle');
      expect(fastest, greaterThan(1.5), reason: 'the door carries its velocity into the ball');
      expect(hole.ball.position.x, greaterThan(gap + 40));
      expect(hole.ball.position.y, closeTo(gate.home.y, 3), reason: 'pushed along, not squeezed aside');
      for (int i = 0; i < cycle * 3 ~/ 4; i++) {
        hole.step();
        hole.engine.update();
      }
      expect(gate.bar.position.x, closeTo(gate.home.x, 1e-6), reason: 'back after a full cycle');
    });

    test('the windmill bats a resting ball away', () {
      final PuttHole hole = PuttHole(holeNamed('Windmill'));
      final PuttWindmill mill = hole.windmills.single;
      // Below the hub, inside the circle the blade sweeps. The blade starts level and comes round to it.
      final Vector spot = Vector(mill.hub.position.x, mill.hub.position.y + 60);
      hole.rewind(spot, 0);
      final List<HoleEvent> seen = <HoleEvent>[];
      double fastest = 0;
      for (int i = 0; i < hole.spec.cycle ~/ 2; i++) {
        hole.step();
        seen.addAll(hole.events);
        hole.events.clear();
        hole.engine.update();
        fastest = math.max(fastest, hole.ball.speed);
      }
      expect(mill.blade.angle, closeTo(math.pi, 1e-6), reason: 'half a turn in half a cycle');
      expect(has(seen, HoleEventKind.wall), isTrue);
      expect(fastest, greaterThan(1));
      expect(Vector.distance(hole.ball.position, spot), greaterThan(30));
    });

    test('water sends the ball back to where it was struck from', () {
      final PuttHole hole = PuttHole(holeNamed('Pond'));
      hole.strike(up, 0.5);
      final List<HoleEvent> seen = roll(hole);
      expect(has(seen, HoleEventKind.splash), isTrue);
      expect(Vector.distance(hole.ball.position, hole.tee), lessThan(1e-9));
      expect(hole.atRest, isTrue);
      expect(hole.holed, isFalse);
      // The splash is reported where the ball went in: over the pond, not at the tee.
      final HoleEvent splash = seen.firstWhere((HoleEvent event) => event.kind == HoleEventKind.splash);
      expect(splash.at.y, lessThan(hole.tee.y - 100));
    });

    test('a slope bends a putt downhill', () {
      double driftOn(String name) {
        final PuttHole hole = PuttHole(holeNamed(name));
        hole.strike(up, 0.75);
        for (int i = 0; i < 200 && hole.ball.position.y > 6 * kCell; i++) {
          hole.step();
          hole.engine.update();
        }
        return hole.ball.position.x - hole.tee.x;
      }

      expect(driftOn('First Putt'), closeTo(0, 1e-6));
      expect(driftOn('Sidehill'), greaterThan(25), reason: 'the slope pushes to the right');
    });

    test('the cup takes a slow ball and lets a fast one skip over', () {
      final PuttHole hole = PuttHole(holeNamed('First Putt'));
      final Vector below = Vector(hole.cup.x, hole.cup.y + 90);

      hole.rewind(below, 0);
      hole.strike(up, PuttHole.powerFor(90 + 25));
      List<HoleEvent> seen = roll(hole);
      expect(hole.holed, isTrue);
      expect(has(seen, HoleEventKind.holed), isTrue);
      expect(Vector.distance(hole.ball.position, hole.cup), lessThan(1e-9));
      expect(hole.ball.isSleeping, isTrue, reason: 'parked: nothing can knock it out again');

      hole.rewind(below, 0);
      expect(hole.holed, isFalse);
      hole.strike(up, 0.9);
      seen = <HoleEvent>[];
      for (int i = 0; i < 20; i++) {
        hole.step();
        seen.addAll(hole.events);
        hole.events.clear();
        hole.engine.update();
      }
      expect(hole.holed, isFalse);
      expect(has(seen, HoleEventKind.lipOut), isTrue);
      expect(hole.ball.position.y, lessThan(hole.cup.y), reason: 'it went on past the cup');
    });

    test('a slow ball that would just miss is drawn into the cup', () {
      bool holes(double offLine) {
        final PuttHole hole = PuttHole(holeNamed('First Putt'));
        hole.rewind(Vector(hole.cup.x + offLine, hole.cup.y + 90), 0);
        hole.strike(up, PuttHole.powerFor(90 + 5));
        roll(hole);
        return hole.holed;
      }

      expect(holes(kCupRadius + 5), isTrue, reason: 'dying just outside the rim');
      expect(holes(kCupRadius + 11), isFalse, reason: 'well wide');
    });

    test('no putt leaves the green, gets stuck in a wall or rolls for ever', () {
      final math.Random random = math.Random(42);
      for (final HoleSpec spec in kCourse) {
        final PuttHole hole = PuttHole(spec);
        int longest = 0;
        for (int putt = 0; putt < 60 && !hole.holed; putt++) {
          // Mostly hard: those are the ones that might tunnel.
          hole.strike(random.nextDouble() * 2 * math.pi, putt.isEven ? 1 : random.nextDouble());
          int steps = 0;
          while (!hole.atRest && !hole.holed) {
            hole.step();
            hole.events.clear();
            hole.engine.update();
            steps++;
            final Vector at = hole.ball.position;
            if (!onTheGreen(spec, at)) fail('${spec.name}: the ball left the green at $at on putt $putt');
            if (steps > 1500) fail('${spec.name}: putt $putt never stopped');
          }
          longest = math.max(longest, steps);
          expect(hole.ball.speed, lessThanOrEqualTo(PuttHole.maxSpeed));
          // It did not come to rest inside anything solid.
          expect(Query.point(hole.obstacles, hole.ball.position), isEmpty, reason: '${spec.name}, putt $putt');
        }
        expect(longest, lessThan(900), reason: '${spec.name}: a putt took ${longest / 60} s');
      }
    });
  });

  group('the rules', () {
    test('nothing happens before the game is started, while it is paused or after it is over', () {
      final PuttGame game = PuttGame(preview: false)..restart();
      addTearDown(game.dispose);
      expect(game.phase, GamePhase.ready);
      expect(game.canPutt, isFalse);

      void expectIgnored() {
        final double angle = game.aimAngle, power = game.aimPower;
        final Vector ball = game.hole.ball.position.clone();
        game.aim(1, 0.9);
        game.pull(Vector(0, 80));
        game.release();
        expect(game.putt(), isFalse);
        expect(
          game.handleKey(
            const KeyDownEvent(
              physicalKey: PhysicalKeyboardKey.space,
              logicalKey: LogicalKeyboardKey.space,
              timeStamp: Duration.zero,
            ),
          ),
          isFalse,
        );
        game.advance(steps: 30);
        expect(game.aimAngle, angle);
        expect(game.aimPower, power);
        expect(Vector.distance(game.hole.ball.position, ball), 0);
        expect(game.strokes, 0);
      }

      expectIgnored();
      game.start();
      expect(game.canPutt, isTrue);
      game.pause();
      expectIgnored();
      game.resume();

      // Let the round play itself to the end, then try again.
      game.autoplay = true;
      for (int second = 0; second < 300 && !game.phase.isOver; second++) {
        game.advance(steps: 60);
      }
      expect(game.phase, GamePhase.won);
      final int score = game.score;
      game.aim(1, 0.9);
      expect(game.putt(), isFalse);
      expect(game.score, score);
    });

    test('a putt is a stroke, and the next one has to wait until the ball has stopped', () {
      final PuttGame game = gameOn('First Putt');
      expect(game.stats.map((GameStat stat) => '${stat.label} ${stat.value}'), ['Hole 1/9', 'Par 2', 'Shots 0']);
      game.aim(up, 0.2);
      expect(game.isAiming, isTrue);
      expect(game.putt(), isTrue);
      expect(game.strokes, 1);
      expect(game.score, 1);
      expect(game.isAiming, isFalse);

      game.advance(steps: 20);
      expect(game.hole.ball.position.y, lessThan(game.hole.tee.y - 30), reason: 'it is on its way up the green');
      expect(game.canPutt, isFalse);
      expect(game.putt(), isFalse);
      expect(game.strokes, 1);

      letItRoll(game);
      expect(game.canPutt, isTrue);
      // With nobody aiming, the aim swings round to the cup for the next putt.
      expect(game.aimAngle, closeTo(Vector.angle(game.hole.ball.position, game.hole.cup), 1e-9));
      expect(game.putt(), isTrue);
      expect(game.score, 2);
      expect(game.stats.last.value, '2');
    });

    test('pulling back aims the other way; a short pull is called off', () {
      final PuttGame game = gameOn('First Putt');
      // Down and a little to the right: the putt goes up and a little to the left.
      game.pull(Vector(10, 55));
      expect(game.isAiming, isTrue);
      expect(game.aimAngle, closeTo(math.atan2(-55, -10), 1e-9));
      expect(game.aimPower, closeTo(math.sqrt(10 * 10 + 55 * 55) / PuttGame.fullPull, 1e-9));
      game.pull(Vector(0, 500));
      expect(game.aimPower, 1, reason: 'no more than full power');

      game.pull(Vector(0, 3));
      game.release();
      expect(game.strokes, 0, reason: 'too short to mean it');
      expect(game.isAiming, isFalse);

      game.pull(Vector(0, 60));
      game.cancelPull();
      game.release();
      expect(game.strokes, 0, reason: 'called off');

      game.pull(Vector(0, 60));
      game.release();
      expect(game.strokes, 1);
      game.advance(steps: 10);
      expect(game.hole.ball.velocity.y, lessThan(-3), reason: 'rolling up the green');
      expect(game.hole.ball.velocity.x.abs(), lessThan(1e-6));
    });

    test('the arrow keys turn the aim and set the power, Space putts', () {
      final PuttGame game = gameOn('First Putt');
      KeyEvent down(LogicalKeyboardKey key) {
        return KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
      }

      KeyEvent release(LogicalKeyboardKey key) {
        return KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
      }

      final double angle = game.aimAngle, power = game.aimPower;
      // A tap answers at once, and only a little: fine aiming.
      expect(game.handleKey(down(LogicalKeyboardKey.arrowRight)), isTrue);
      expect(game.aimAngle, greaterThan(angle));
      expect(game.aimAngle - angle, lessThan(0.02));
      // Held down, it keeps turning, faster after a moment.
      game.advance(steps: 60);
      expect(game.aimAngle - angle, greaterThan(0.5));
      game.handleKey(release(LogicalKeyboardKey.arrowRight));
      final double turned = game.aimAngle;
      game.advance(steps: 10);
      expect(game.aimAngle, turned);

      game.handleKey(down(LogicalKeyboardKey.keyA));
      game.handleKey(release(LogicalKeyboardKey.keyA));
      expect(game.aimAngle, lessThan(turned), reason: 'A is left');

      game.handleKey(down(LogicalKeyboardKey.arrowDown));
      game.advance(steps: 10);
      game.handleKey(release(LogicalKeyboardKey.arrowDown));
      expect(game.aimPower, lessThan(power));
      game.handleKey(down(LogicalKeyboardKey.arrowUp));
      game.advance(steps: 200);
      game.handleKey(release(LogicalKeyboardKey.arrowUp));
      expect(game.aimPower, 1);

      expect(game.handleKey(down(LogicalKeyboardKey.keyQ)), isFalse, reason: 'not one of ours');
      expect(game.handleKey(down(LogicalKeyboardKey.space)), isTrue);
      expect(game.strokes, 1);
      expect(game.hole.ball.speed, closeTo(PuttHole.maxSpeed, 1e-9));
      expect(game.handleKey(down(LogicalKeyboardKey.space)), isFalse, reason: 'the ball is rolling');
    });

    for (int i = 0; i < kCourse.length; i++) {
      final HoleSpec spec = kCourse[i];
      test('hole ${i + 1}, ${spec.name}, can be played in par (${spec.par})', () {
        // The putts in [parPutts] are the proof. They are exact numbers, though, and a change to the engine may
        // move a ball by enough to spoil one; then a search has to find another way round in par.
        int? strokes = strokesWithParPutts(i);
        if (strokes == null) {
          // ignore: avoid_print
          print('putt_test: the putts listed for hole ${i + 1} no longer hole out; searching for others');
          strokes = strokesWithCaddie(spec);
        }
        expect(strokes, lessThanOrEqualTo(spec.par));
      });
    }

    test('holing out names the result, keeps the score and brings on the next hole', () {
      final PuttGame game = gameOn('First Putt');
      final Engine first = game.engine;
      aceTheFirstHole(game);
      expect(game.bannerTitle, 'Hole in one!');
      expect(game.bannerIsResult, isTrue);
      expect(game.hole.holed, isTrue);
      expect(game.canPutt, isFalse, reason: 'between holes');
      expect(game.holeIndex, 0);

      // The result stays up for a moment, then the green slides out and the next one in.
      bool slid = false;
      for (int i = 0; i < 400 && !game.canPutt; i++) {
        game.advance();
        slid = slid || game.slide != 0;
      }
      expect(slid, isTrue);
      expect(game.slide, 0);
      expect(game.holeIndex, 1);
      expect(game.hole.spec.name, 'Dogleg');
      expect(game.engine, isNot(same(first)), reason: 'every hole is a world of its own');
      expect(game.strokes, 0);
      expect(game.score, 1);
      expect(game.holesPlayed, 1);
      expect(game.bannerTitle, 'Hole 2');
      expect(Vector.distance(game.hole.ball.position, game.hole.tee), 0);
    });

    test('the result says how the round compares with par', () {
      final PuttGame game = PuttGame(preview: false)..restart();
      addTearDown(game.dispose);
      game.score = kCoursePar - 3;
      expect(game.resultTitle, 'Under par!');
      expect(game.resultDetail, '3 under the par of $kCoursePar');
      game.score = kCoursePar;
      expect(game.resultTitle, 'Level par');
      expect(game.resultDetail, 'Exactly the par of $kCoursePar');
      game.score = kCoursePar + 5;
      expect(game.resultTitle, 'Round complete');
      expect(game.resultDetail, '5 over the par of $kCoursePar');
    });

    test('par, a bogey and the rest are named after the strokes taken', () {
      // Two taps short of the cup and then in: three strokes on a par two.
      final PuttGame game = gameOn('First Putt');
      game.aim(up, 0.1);
      game.putt();
      letItRoll(game);
      game.aim(up, 0.1);
      game.putt();
      letItRoll(game);
      expect(game.strokes, 2);
      final double left = Vector.distance(game.hole.ball.position, game.hole.cup);
      game.aim(Vector.angle(game.hole.ball.position, game.hole.cup), PuttHole.powerFor(left + 20));
      game.putt();
      letItRoll(game);
      expect(game.card.first, 3);
      expect(game.bannerTitle, 'Bogey');
      expect(game.bannerDetail, contains('3 strokes'));
    });

    test('water costs a stroke and puts the ball back', () {
      final PuttGame game = gameOn('Pond');
      game.aim(up, 0.5);
      game.putt();
      letItRoll(game);
      expect(game.strokes, 2, reason: 'the putt and the penalty');
      expect(game.score, 2);
      expect(game.bannerTitle, 'Splash!');
      expect(Vector.distance(game.hole.ball.position, game.hole.tee), lessThan(1e-9));
      expect(game.canPutt, isTrue);
      expect(game.trail, isEmpty);
    });

    test('a hole is picked up after eight strokes and scored as eight', () {
      final PuttGame game = gameOn('Pond');
      final int pond = game.holeIndex;
      for (int putt = 1; putt <= kStrokeLimit ~/ 2; putt++) {
        expect(game.canPutt, isTrue, reason: 'before putt $putt');
        game.aim(up, 0.5);
        game.putt();
        letItRoll(game);
      }
      expect(game.card[pond], kStrokeLimit);
      expect(game.bannerTitle, 'Picked up');
      expect(game.score, kStrokeLimit);
      expect(game.canPutt, isFalse);
      // The round goes on with the next hole.
      for (int i = 0; i < 400 && !game.canPutt; i++) {
        game.advance();
      }
      expect(game.holeIndex, pond + 1);
      expect(game.phase, GamePhase.playing);
      expect(game.score, kStrokeLimit);

      // Without water it takes eight putts: tap the ball about on the first green.
      final PuttGame taps = gameOn('First Putt');
      for (int putt = 1; putt <= kStrokeLimit; putt++) {
        taps.aim(putt.isEven ? 0 : math.pi, 0.1);
        expect(taps.putt(), isTrue, reason: 'putt $putt');
        letItRoll(taps);
      }
      expect(taps.card.first, kStrokeLimit);
      expect(taps.putt(), isFalse);
    });

    test('restart puts everything back to the first tee', () {
      final PuttGame game = gameOn('First Putt');
      aceTheFirstHole(game);
      untilReady(game);
      game.aim(up, 1);
      game.putt();
      game.advance(steps: 20);
      expect(game.holeIndex, 1);
      expect(game.score, 2);

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect(game.score, 0);
      expect(game.strokes, 0);
      expect(game.holeIndex, 0);
      expect(game.holesPlayed, 0);
      expect(game.card, everyElement(isNull));
      expect(game.trail, isEmpty);
      expect(game.slide, 0);
      expect(game.isAiming, isFalse);
      expect(game.aimPower, 0.5);
      expect(game.hole.clock, 0);
      expect(Vector.distance(game.hole.ball.position, game.hole.tee), 0);
      expect(game.bannerTitle, 'Hole 1');
    });
  });

  group('autoplay', () {
    test('the caddie, hitting exactly what it plans, finishes every hole in par or better', () {
      for (final HoleSpec spec in kCourse) {
        expect(strokesWithCaddie(spec), lessThanOrEqualTo(spec.par), reason: spec.name);
      }
    });

    test('plays the whole course inside the stroke limit, the same way every time', () {
      List<int?> play(int seed) {
        final PuttGame game =
            PuttGame(preview: false, seed: seed)
              ..autoplay = true
              ..restart();
        game.start();
        for (int second = 0; second < 240 && !game.phase.isOver; second++) {
          game.advance(steps: 60);
        }
        expect(game.phase, GamePhase.won, reason: 'seed $seed: not finished after four minutes');
        final List<int?> card = List<int?>.of(game.card);
        expect(game.score, card.fold<int>(0, (int sum, int? strokes) => sum + strokes!));
        game.dispose();
        return card;
      }

      for (final int seed in <int>[7, 21, 99]) {
        final List<int?> card = play(seed);
        expect(card.every((int? strokes) => strokes! < kStrokeLimit), isTrue, reason: 'seed $seed: $card');
        final int total = card.fold<int>(0, (int sum, int? strokes) => sum + strokes!);
        expect(total, lessThanOrEqualTo(kCoursePar + 4), reason: 'seed $seed: $card');
        if (seed == 7) expect(play(seed), card);
      }
    });

    test('the miniature starts on the windmill, keeps scoring and stays cheap', () {
      final PuttGame game = PuttGame(preview: true)..restart();
      addTearDown(game.dispose);
      expect(game.phase, GamePhase.playing);
      expect(game.hole.spec.name, 'Windmill');
      int holes = 0;
      int played = 0;
      final Stopwatch watch = Stopwatch()..start();
      for (int step = 0; step < 60 * 90; step++) {
        game.advance();
        if (game.holesPlayed != played) {
          played = game.holesPlayed;
          holes++;
        }
        expect(game.engine.world.allBodies().length, lessThan(40));
      }
      expect(holes, greaterThanOrEqualTo(5), reason: 'holes finished in ninety seconds');
      // Ninety seconds of game, trial putts included, in a fraction of that.
      expect(watch.elapsedMilliseconds, lessThan(9000));
    });
  });

  group('the stage', () {
    Future<PuttGame> pumpStage(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final PuttGame game = PuttGame(preview: false)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ListenableBuilder(listenable: game, builder: (context, _) => game.buildStage(context))),
        ),
      );
      game.start();
      await tester.pump();
      return game;
    }

    testWidgets('on a phone a drag down and release putts up the green', (WidgetTester tester) async {
      final PuttGame game = await pumpStage(tester, const Size(390, 640));
      expect(tester.takeException(), isNull);

      final TestGesture gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(0, 30));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(game.isAiming, isTrue);
      expect(game.aimAngle, closeTo(up, 1e-6));
      expect(game.aimPower, inInclusiveRange(0.5, 0.8));
      expect(game.strokes, 0, reason: 'nothing happens until the finger lifts');
      await gesture.up();
      expect(game.strokes, 1);

      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(game.hole.ball.position.y, lessThan(game.hole.tee.y - 40));
      expect(game.hole.ball.position.x, closeTo(game.hole.tee.x, 1e-6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a wide screen the green lies on its side and a drag to the left putts to the right', (
      WidgetTester tester,
    ) async {
      final PuttGame game = await pumpStage(tester, const Size(960, 640));
      expect(find.byType(RotatedBox), findsOneWidget);
      expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);

      // The tee is on the left and the cup on the right: pull back to the left.
      await tester.dragFrom(const Offset(500, 250), const Offset(-90, 0));
      expect(game.strokes, 1);
      // To the right on the screen is up the green in the hole's own coordinates.
      expect(game.aimAngle, closeTo(up, 1e-6));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(game.hole.ball.position.y, lessThan(game.hole.tee.y - 40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('holes change under the widget, and it survives any size', (WidgetTester tester) async {
      final PuttGame game = await pumpStage(tester, const Size(390, 640));
      aceTheFirstHole(game);
      for (int i = 0; i < 400 && game.holeIndex == 0; i++) {
        game.advance();
        if (i % 10 == 0) await tester.pump(const Duration(milliseconds: 16));
      }
      expect(game.holeIndex, 1);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<PhysicsView>(find.byType(PhysicsView)).engine, same(game.engine));

      for (final Size size in const <Size>[Size(300, 230), Size(640, 640), Size(1400, 500), Size(200, 900)]) {
        tester.view.physicalSize = size;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull, reason: '$size');
      }
    });

    testWidgets('keys reach the game through its page', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final PuttGame game = PuttGame(preview: false)..restart();
      addTearDown(game.dispose);
      await tester.pumpWidget(MaterialApp(home: GamePage(info: puttGame, game: game)));
      await tester.pump();

      // Space starts the game (the page's key); from then on it putts (ours).
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 300));
      expect(game.phase, GamePhase.playing);
      expect(game.strokes, 0);

      final double angle = game.aimAngle;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(game.aimAngle, lessThan(angle));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 16));
      expect(game.strokes, 1);
      expect(find.bySemanticsLabel('Strokes 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Shots 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
