import 'dart:math' as math;

import 'package:example/games/core/game.dart';
import 'package:example/games/core/game_page.dart';
import 'package:example/games/rover/rover_course.dart';
import 'package:example/games/rover/rover_game.dart';
import 'package:example/games/rover/rover_bodies.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// The engine as the game sets it up: moon gravity, two sub-steps.
Engine roverEngine() =>
    Engine.create(EngineOptions(subSteps: 2, constraintIterations: 4, gravity: EngineGravityOptions(scale: 0.0005)));

/// A game that has been started, ready for input.
RoverGame startedGame({int seed = 7, bool autoplay = false}) {
  final RoverGame game =
      RoverGame(preview: false, seed: seed)
        ..autoplay = autoplay
        ..restart();
  addTearDown(game.dispose);
  game.start();
  return game;
}

/// Puts the rover of [game] down at [x], standing still on its wheels ([lift] units above that, if given).
void placeRover(RoverGame game, double x, {double lift = 0, double turn = 0}) {
  final RoverVehicle rover = game.rover;
  final Vector pivot = Vector(rover.position.x, rover.position.y);
  final Vector move = Vector(x - pivot.x, game.course.surfaceY(x) - 44 - lift - pivot.y);
  for (final Body body in rover.bodies) {
    if (turn != 0) body.rotate(turn, pivot);
    body
      ..translate(move)
      ..setVelocity(Vector(0, 0))
      ..setAngularVelocity(0);
  }
}

/// The first feature of [kind] on the course of [game], which is planned far enough ahead to have one.
RoverFeature featureOf(RoverGame game, RoverFeatureKind kind) {
  game.course.surfaceY(12000);
  return game.course.features.firstWhere((feature) => feature.kind == kind);
}

/// Advances [game] until [done], for at most [seconds].
void playUntil(RoverGame game, bool Function() done, {double seconds = 60}) {
  for (int i = 0; i < seconds * 60 && game.isRunning && !done(); i++) {
    game.advance();
  }
}

void main() {
  group('the course', () {
    test('is the same for the same seed, and different for another', () {
      RoverCourse build(int seed) => RoverCourse(world: Engine.create().world, seed: seed)..extendTo(9000);
      final RoverCourse a = build(3), b = build(3), c = build(4);

      List<double> heights(RoverCourse course) => [for (double x = 0; x < 9000; x += 50) course.surfaceY(x)];
      expect(heights(a), heights(b));
      expect(heights(a), isNot(heights(c)));
      expect([for (final f in a.features) (f.kind, f.start)], [for (final f in b.features) (f.kind, f.start)]);
      expect(
        [for (final p in a.pickups) (p.kind, p.body.position.x, p.body.position.y)],
        [for (final p in b.pickups) (p.kind, p.body.position.x, p.body.position.y)],
      );
      expect([for (final g in a.ground) g.right], [for (final g in b.ground) g.right]);
    });

    test('does not depend on how it is driven: built in one go or a little at a time', () {
      final RoverCourse once = RoverCourse(world: Engine.create().world, seed: 5)..extendTo(12000);
      final RoverCourse piecewise = RoverCourse(world: Engine.create().world, seed: 5);
      for (double x = 0; x <= 12000; x += 37) {
        piecewise.surfaceY(x + 900); // what a camera or an autopilot would ask
        piecewise.extendTo(x);
      }

      // Whatever lies before 11000 is finished in both, and must be the same.
      List<double> slabs(RoverCourse course) => [
        for (final g in course.ground)
          if (g.right < 11000) g.right,
      ];
      List<(double, double)> pickups(RoverCourse course) => [
        for (final p in course.pickups)
          if (p.body.position.x < 11000) (p.body.position.x, p.body.position.y),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      expect(slabs(once).length, greaterThan(60));
      expect(slabs(piecewise), slabs(once));
      expect(pickups(once).length, greaterThan(20));
      expect(pickups(piecewise), pickups(once));
    });

    test('starts flat, then the hills grow steeper with the distance', () {
      final RoverCourse course = RoverCourse(world: Engine.create().world, seed: 7, hillsOnly: true);
      double steepest(double from, double to) {
        double worst = 0;
        for (double x = from; x < to; x += 12) {
          worst = math.max(worst, course.slopeAt(x).abs());
        }
        return worst;
      }

      expect(steepest(-250, 100), lessThan(0.001), reason: 'room to get going');
      final double early = steepest(1000, 6000), late = steepest(21000, 26000);
      expect(early, inInclusiveRange(0.15, 0.45));
      expect(late, greaterThan(early + 0.1));
      expect(late, lessThan(0.85), reason: 'never steeper than the rover can climb with a run-up');
      expect(RoverCourse.difficultyAt(0), 0);
      expect(RoverCourse.difficultyAt(1e6), 1);
    });

    test('every slab is one convex body, and slabs meet only in dips with their corners buried', () {
      final RoverCourse course = RoverCourse(world: Engine.create().world, seed: 7, hillsOnly: true)..extendTo(30000);
      expect(course.ground.length, greaterThan(150));

      for (int i = 1; i < course.ground.length; i++) {
        final Body slab = course.ground[i].body;
        expect(slab.parts.length, 1, reason: 'slab $i is a single convex body, not a decomposed one');
        expect(Vertices.isConvex(slab.vertices), isTrue, reason: 'slab $i');
        if (i == 1) continue;

        // The surfaces meet at one point...
        final RoverGround before = course.ground[i - 1], after = course.ground[i];
        expect(after.left, before.right);
        // ...and each slab's top corner lies inside the other, deeper than a resting wheel sinks in (0.15), so
        // the wheel cannot touch it.
        final Vertex endOfBefore = before.body.vertices.reduce((a, b) => a.x - a.y * 1e-6 > b.x - b.y * 1e-6 ? a : b);
        final Vertex startOfAfter = after.body.vertices.reduce((a, b) => a.x + a.y * 1e-6 < b.x + b.y * 1e-6 ? a : b);
        expect(
          Vertices.contains(after.body.vertices, Vector(endOfBefore.x, endOfBefore.y - 0.18)),
          isTrue,
          reason: 'joint $i',
        );
        expect(
          Vertices.contains(before.body.vertices, Vector(startOfAfter.x, startOfAfter.y - 0.18)),
          isTrue,
          reason: 'joint $i',
        );
      }
    });

    test('a wheel rolls across a hundred slab joints without a jolt', () {
      final Engine engine = roverEngine();
      final RoverCourse course = RoverCourse(world: engine.world, seed: 7, hillsOnly: true)..extendTo(16000);
      final Body wheel = Bodies.circle(0, course.surfaceY(0) - 18.1, 18, BodyOptions(friction: 1, density: 0.0011));
      engine.world.add(wheel);
      bool touching = false;
      engine.onCollisionActive((pairs) => touching = true);
      engine.onCollisionStart((pairs) => touching = true);

      // A motor turns the wheel at a steady, modest rate: slow enough to stay on the ground over every crest, so
      // that any time in the air is the fault of a joint.
      const double spin = 0.14, pace = spin * 18;
      int steps = 0, airborne = 0;
      double slowest = pace, hardestKick = 0;
      Vector last = Vector(pace, 0);
      while (wheel.position.x < 15000 && steps < 9000) {
        wheel.setAngularVelocity(spin);
        touching = false;
        engine.update();
        steps++;
        if (steps < 60) continue; // getting up to speed
        if (!touching) airborne++;
        slowest = math.min(slowest, wheel.speed);
        hardestKick = math.max(hardestKick, (wheel.velocity - last).magnitude());
        last = Vector(wheel.velocity.x, wheel.velocity.y);
      }

      final int joints = course.ground.where((slab) => slab.left > 0 && slab.right < 15000).length;
      expect(joints, greaterThan(100));
      expect(wheel.position.x, greaterThan(15000), reason: 'it got there');
      expect(airborne, lessThan(steps * 0.01), reason: 'it stays on the ground');
      expect(slowest, greaterThan(pace * 0.8), reason: 'no joint holds it up');
      // The sharpest dip turns the wheel by about ten degrees: a fifth of its speed, not more.
      expect(hardestKick, lessThan(pace * 0.3));
    });

    test('is built ahead of the rover and taken apart behind it', () {
      final RoverGame game = startedGame(autoplay: true);
      int most = 0;
      for (int second = 0; second < 80 && game.isRunning; second++) {
        game.advance(steps: 60);
        // As wide as a stage gets, at full zoom-out.
        final Rect view = game.camera.viewFor(const Size(1900, 700));
        expect(game.course.builtFrom, lessThan(view.left), reason: 'second $second: the left edge of the world shows');
        expect(game.course.builtTo, greaterThan(view.right), reason: 'second $second: the right edge shows');
        most = math.max(most, game.engine.world.allBodies().length);
      }
      expect(game.metres, greaterThan(500));
      expect(most, lessThan(150), reason: 'the body count stays bounded');
      expect(game.course.ground.first.left, greaterThan(0), reason: 'the start has long been removed');
    });
  });

  group('the rover', () {
    late Engine engine;
    late RoverVehicle rover;

    /// A rover on a long flat floor (or in empty space), settled on its springs.
    void build({bool floor = true}) {
      engine = roverEngine();
      if (floor) engine.world.add(Bodies.rectangle(4000, 100, 12000, 200, BodyOptions(isStatic: true)));
      rover = RoverVehicle(Vector(0, 0), accent: Colors.blue);
      engine.world.add(rover.parts);
      for (int i = 0; i < 60 && floor; i++) {
        engine.update();
      }
    }

    /// Where a hub is in the frame of the chassis: y is how far it hangs below the centre of the chassis.
    Vector hub(Body wheel) => (wheel.position - rover.chassis.position).rotate(-rover.chassis.angle);

    test('hangs on its springs, and they give under a landing', () {
      build();
      final double rest = hub(rover.rearWheel).y;
      expect(rest, inInclusiveRange(20, 32));
      expect(rover.tilt.abs(), lessThan(0.03));
      expect(rover.suspension.length, 4);
      for (final Constraint spring in rover.suspension) {
        expect(spring.currentLength, lessThan(spring.length), reason: 'the weight squeezes every spring');
        expect(spring.stiffness, lessThan(0.05), reason: 'soft');
      }

      // Drop it from four wheel heights.
      for (final Body body in rover.bodies) {
        body.translate(Vector(0, -140));
      }
      double deepest = rest;
      for (int i = 0; i < 240; i++) {
        engine.update();
        deepest = math.min(deepest, hub(rover.rearWheel).y);
      }
      expect(deepest, lessThan(rest - 4), reason: 'the wheels came up towards the chassis');
      expect(hub(rover.rearWheel).y, closeTo(rest, 1), reason: 'and went back down');
    });

    test('is driven by its wheels: spinning them in mid-air moves nothing', () {
      build();
      for (int i = 0; i < 120; i++) {
        rover.drive(1);
        engine.update();
      }
      expect(rover.speed, greaterThan(4.5));
      expect(rover.speed, lessThan(RoverVehicle.topSpeed));
      // Rolling, not skidding: the rim moves at the speed of the ground.
      expect(rover.rearWheel.angularVelocity * RoverVehicle.wheelRadius, closeTo(rover.speed, 0.4));

      build(floor: false);
      for (int i = 0; i < 60; i++) {
        rover.drive(1);
        engine.update();
      }
      expect(rover.rearWheel.angularVelocity, closeTo(RoverVehicle.topSpin, 0.02));
      expect(rover.speed.abs(), lessThan(0.05), reason: 'nothing pushes the chassis');
    });

    test('brakes to a stop, then backs up slowly', () {
      build();
      for (int i = 0; i < 120; i++) {
        rover.drive(1);
        engine.update();
      }
      int steps = 0;
      while (rover.speed > 0 && steps < 300) {
        rover.drive(-1);
        engine.update();
        steps++;
      }
      expect(steps, inInclusiveRange(20, 120), reason: 'a firm brake, not a wall');
      for (int i = 0; i < 180; i++) {
        rover.drive(-1);
        engine.update();
      }
      expect(rover.speed, inInclusiveRange(-RoverVehicle.topSpeed * 0.6, -1));
    });

    test('lifts its nose under power: the motors turn the chassis the other way', () {
      build();
      double highest = 0;
      for (int i = 0; i < 40; i++) {
        rover.drive(1);
        engine.update();
        highest = math.min(highest, rover.tilt);
      }
      expect(highest, inInclusiveRange(-0.3, -0.04), reason: 'a visible squat, not a wheelie, on the flat');
    });

    test('leans in the air: gas lifts the nose, brake drops it', () {
      build(floor: false);
      for (int i = 0; i < 25; i++) {
        rover.lean(1);
        engine.update();
      }
      expect(rover.tilt, lessThan(-0.3));
      final double nose = rover.tilt;
      for (int i = 0; i < 50; i++) {
        rover.lean(-1);
        engine.update();
      }
      expect(rover.tilt, greaterThan(nose + 0.3));
      expect(rover.chassis.angularVelocity.abs(), lessThan(0.12), reason: 'a lean, never a spin-up');
    });

    test('keeps its wheels under it however it lands', () {
      for (final double height in <double>[120, 400, 900]) {
        for (final double turn in <double>[0, 0.5, -0.5, 1.2, -1.2, 2.4]) {
          build();
          final Vector pivot = Vector(rover.position.x, rover.position.y);
          for (final Body body in rover.bodies) {
            body
              ..rotate(turn, pivot)
              ..translate(Vector(0, -height))
              ..setVelocity(Vector(4, 0));
          }
          for (int i = 0; i < 420; i++) {
            engine.update();
            expect(rover.chassis.speed, lessThan(RoverVehicle.speedLimit + 6), reason: 'nothing explodes');
          }
          // A hub that got above the spring mounts would stay there, with the wheel through the roof.
          for (final Body wheel in rover.wheels) {
            expect(hub(wheel).y, greaterThan(0), reason: 'dropped $height, turned $turn');
            expect(hub(wheel).x.abs(), inInclusiveRange(15, 55), reason: 'dropped $height, turned $turn');
          }
        }
      }
    });

    test('cannot stay standing on its tail or its nose', () {
      for (final double turn in <double>[-math.pi / 2, math.pi / 2]) {
        build();
        final Vector pivot = Vector(rover.position.x, rover.position.y);
        for (final Body body in rover.bodies) {
          body
            ..rotate(turn, pivot)
            ..translate(Vector(0, -30));
        }
        for (int i = 0; i < 600; i++) {
          engine.update();
        }
        expect(rover.tilt.abs(), lessThan(0.1), reason: 'stood on its ${turn < 0 ? 'tail' : 'nose'}');
      }
    });
  });

  group('the rules', () {
    test('input is ignored until the game is being played, and the brake wins over the gas', () {
      final RoverGame game = RoverGame(preview: false)..restart();
      addTearDown(game.dispose);
      game.press(RoverPedal.gas);
      expect(game.throttle, 0, reason: 'not started');

      game.start();
      game.press(RoverPedal.gas, 'finger');
      expect(game.throttle, 1);
      game.press(RoverPedal.brake, 'key');
      expect(game.throttle, -1);
      game.release('key');
      expect(game.throttle, 1);
      game.press(RoverPedal.brake, 'finger'); // the same finger slides to the other pedal
      expect(game.throttle, -1);
      game.release('finger');
      expect(game.throttle, 0);

      game.pause();
      game.press(RoverPedal.gas);
      expect(game.throttle, 0, reason: 'paused');
    });

    test('without input the rover stays where it is; the gas drives it away', () {
      final RoverGame game = startedGame();
      final double parked = game.rover.position.x;
      game.advance(steps: 600);
      expect(game.rover.position.x, closeTo(parked, 0.2));
      expect(game.metres, 0);

      game.press(RoverPedal.gas);
      game.advance(steps: 240);
      expect(game.metres, greaterThan(25));
      expect(game.score, game.metres + game.coins * RoverGame.coinValue);
      expect(game.kmh, inInclusiveRange(25, 50));

      // Backing up does not take metres away.
      game.press(RoverPedal.brake);
      playUntil(game, () => game.rover.speed < -1, seconds: 10);
      final int reached = game.metres;
      final double turnedAt = game.rover.position.x;
      game.advance(steps: 120);
      expect(game.rover.position.x, lessThan(turnedAt - 100));
      expect(game.metres, reached);
    });

    test('the battery drains all the time, faster on a pedal, and not at all once it is flat', () {
      final RoverGame coasting = startedGame();
      coasting.advance(steps: 300);
      final double idle = 1 - coasting.battery;
      expect(idle, closeTo(0.075, 0.005), reason: '1.5% a second');

      final RoverGame driving = startedGame()..press(RoverPedal.gas);
      driving.advance(steps: 300);
      expect(1 - driving.battery, greaterThan(idle * 2));
      expect(driving.stats.first.value, '${(driving.battery * 100).ceil()}%');
    });

    test('a coin is worth ten points and does not slow the rover down', () {
      final RoverGame game = startedGame()..press(RoverPedal.gas);
      final RoverPickup first = game.course.pickups.firstWhere((pickup) => pickup.kind == RoverPickupKind.coin);
      expect(first.body.isSensor && first.body.isStatic, isTrue);
      expect(game.engine.world.allBodies(), contains(first.body));

      double slowest = double.infinity;
      playUntil(game, () {
        if (game.metres > 8) slowest = math.min(slowest, game.rover.speed);
        return game.coins == 3;
      });
      expect(game.coins, 3);
      expect(game.score, game.metres + 30);
      expect(game.course.pickups, isNot(contains(first)));
      expect(game.engine.world.allBodies(), isNot(contains(first.body)), reason: 'a collected coin leaves the world');
      expect(slowest, greaterThan(3), reason: 'a sensor reports the touch but does not push back');
      expect(game.stats[1].value, '3');
    });

    test('a cell gives back 40% of the battery, but never more than a full charge', () {
      final RoverGame game = startedGame();
      game.course.extendTo(4000);
      final RoverPickup cell = game.course.pickups.firstWhere((pickup) => pickup.kind == RoverPickupKind.cell);
      expect(cell.body.isSensor, isTrue);

      placeRover(game, cell.body.position.x - 150);
      game
        ..battery = 0.3
        ..press(RoverPedal.gas);
      playUntil(game, () => !game.course.pickups.contains(cell), seconds: 8);
      expect(game.course.pickups, isNot(contains(cell)));
      expect(game.battery, closeTo(0.3 + RoverGame.cellCharge, 0.08));

      // The next one arrives with the battery nearly full.
      game.course.extendTo(cell.body.position.x + 5000);
      final RoverPickup next = game.course.pickups.firstWhere((pickup) => pickup.kind == RoverPickupKind.cell);
      placeRover(game, next.body.position.x - 150);
      game.battery = 0.9;
      playUntil(game, () => !game.course.pickups.contains(next), seconds: 8);
      expect(game.battery, inInclusiveRange(0.97, 1.0));
    });

    test('cells come further and further apart', () {
      final RoverCourse course = RoverCourse(world: Engine.create().world, seed: 7)..extendTo(30000);
      final List<double> cells = [
        for (final RoverPickup pickup in course.pickups)
          if (pickup.kind == RoverPickupKind.cell) pickup.body.position.x / kUnitsPerMetre,
      ];
      expect(cells.length, greaterThan(5));
      expect(cells.first, closeTo(75, 15));
      for (int i = 2; i < cells.length; i++) {
        expect(cells[i] - cells[i - 1], greaterThan(cells[i - 1] - cells[i - 2] - 12), reason: 'gap $i');
      }
      expect(cells.last - cells[cells.length - 2], greaterThan(cells[1] - cells[0] + 40));
    });

    test('a flat battery cuts the motors, and the run ends when the rover has rolled to a stop', () {
      final RoverGame game = startedGame()..press(RoverPedal.gas);
      game.advance(steps: 90);
      expect(game.rover.speed, greaterThan(3));

      game.battery = 0;
      final double spin = game.rover.rearWheel.angularVelocity;
      game.advance(steps: 30);
      expect(game.phase, GamePhase.playing, reason: 'still rolling');
      expect(game.rover.rearWheel.angularVelocity, lessThanOrEqualTo(spin + 0.001), reason: 'no more power');
      expect(game.battery, 0);

      playUntil(game, () => false, seconds: 120);
      expect(game.phase, GamePhase.lost);
      expect(game.ending, RoverEnding.batteryFlat);
      expect(game.resultTitle, 'Battery flat');
      expect(game.resultDetail, '${game.metres} m driven, ${game.coins} ${game.coins == 1 ? 'coin' : 'coins'}');
      expect(game.rover.speed, lessThan(0.6));
      expect(game.score, game.metres + game.coins * RoverGame.coinValue);
      expect(game.throttle, 0, reason: 'the pedals are let go');
    });

    test('two seconds on its back end the run; getting up in time does not', () {
      final RoverGame game = startedGame();
      placeRover(game, 0, lift: 30, turn: math.pi);
      game.advance(steps: 100);
      expect(game.rover.isOnItsBack, isTrue);
      expect(game.flippedFor, greaterThan(1.2));
      expect(game.phase, GamePhase.playing);

      // Back on its wheels with a moment to spare: the clock starts again.
      placeRover(game, 0, lift: 10, turn: math.pi);
      game.advance(steps: 30);
      expect(game.flippedFor, 0);
      expect(game.phase, GamePhase.playing);

      placeRover(game, 0, lift: 30, turn: math.pi);
      game.advance(steps: 125);
      expect(game.phase, GamePhase.lost);
      expect(game.ending, RoverEnding.flipped);
      expect(game.resultTitle, 'Flipped over');
    });

    test('driving into a gap too slowly ends the run; with a run-up the rover clears it', () {
      final RoverGame slow = startedGame();
      final RoverFeature gap = featureOf(slow, RoverFeatureKind.gap);
      expect(gap.holeEnd - gap.holeStart, inInclusiveRange(100, 200));
      expect(slow.course.isOverHole((gap.holeStart + gap.holeEnd) / 2), isTrue);

      // From a standing start on the lip itself there is no room to get up to speed.
      placeRover(slow, gap.holeStart - 60);
      slow.advance(steps: 30); // the ground is built around the rover's new place
      slow.press(RoverPedal.gas);
      playUntil(slow, () => false, seconds: 20);
      expect(slow.phase, GamePhase.lost);
      expect(slow.ending, RoverEnding.fell);
      expect(slow.resultTitle, 'Lost in a gap');

      final RoverGame fast = startedGame(autoplay: true);
      placeRover(fast, gap.start - 500);
      playUntil(fast, () => fast.rover.position.x > gap.end, seconds: 20);
      expect(fast.phase, GamePhase.playing);
      expect(fast.rover.position.x, greaterThan(gap.end));
    });

    test('crates break up when rammed instead of piling up in front of the rover', () {
      final RoverGame game = startedGame();
      final RoverFeature pile = featureOf(game, RoverFeatureKind.crates);
      placeRover(game, pile.start - 400);
      game.advance(steps: 20);
      int crates() => game.engine.world.allBodies().where((body) => body.label == 'crate').length;
      int splinters() => game.engine.world.allBodies().where((body) => body.label == 'splinter').length;
      expect(crates(), 6);

      game.press(RoverPedal.gas);
      int most = 0;
      playUntil(game, () {
        most = math.max(most, splinters());
        return game.rover.position.x > pile.end + 300;
      }, seconds: 12);
      expect(game.rover.position.x, greaterThan(pile.end + 300), reason: 'the rover got through');
      expect(crates(), lessThan(6));
      expect(most, greaterThanOrEqualTo(3), reason: 'broken crates turn into boards');
      game.advance(steps: 120);
      expect(splinters(), 0, reason: 'which are cleared away');
    });

    test('a bridge of pinned planks carries the rover over a hole, and sags under it', () {
      final RoverGame game = startedGame();
      final RoverFeature bridge = featureOf(game, RoverFeatureKind.bridge);
      placeRover(game, bridge.start - 300);
      game.advance(steps: 20);
      final List<Body> planks = game.engine.world.allBodies().where((body) => body.label == 'plank').toList();
      expect(planks.length, ((bridge.holeEnd - bridge.holeStart) / 36).round());
      expect(
        game.engine.world.allConstraints().length,
        4 + planks.length + 1,
        reason: 'springs, then one pin per joint',
      );

      game.press(RoverPedal.gas);
      double sag = 0;
      playUntil(game, () {
        for (final Body plank in planks) {
          sag = math.max(sag, plank.position.y - bridge.level);
        }
        return game.rover.position.x > bridge.end + 100;
      }, seconds: 12);
      expect(game.phase, GamePhase.playing);
      expect(game.rover.position.x, greaterThan(bridge.end + 100));
      expect(sag, inInclusiveRange(6, 70), reason: 'it gives, but holds');
    });

    test('a seesaw tips over as the rover crosses it', () {
      final RoverGame game = startedGame();
      final RoverFeature seesaw = featureOf(game, RoverFeatureKind.seesaw);
      placeRover(game, seesaw.start - 300);
      game.advance(steps: 60);
      final Body plank = game.engine.world.allBodies().firstWhere((body) => body.label == 'seesaw');
      expect(plank.angle, lessThan(-0.1), reason: 'the near end rests on the ground');

      game.press(RoverPedal.gas);
      double tipped = plank.angle;
      playUntil(game, () {
        tipped = math.max(tipped, plank.angle);
        return game.rover.position.x > seesaw.end + 100;
      }, seconds: 12);
      expect(game.rover.position.x, greaterThan(seesaw.end + 100));
      expect(tipped, greaterThan(0.1), reason: 'the far end came down');
    });

    test('restart begins a new run on a new course, with nothing left of the old one', () {
      final RoverGame game = startedGame(autoplay: true);
      final List<double> first = [for (double x = 600; x < 3000; x += 100) game.course.surfaceY(x)];
      game.advance(steps: 900);
      expect(game.metres, greaterThan(50));
      expect(game.battery, lessThan(1));

      game.restart();
      expect(game.phase, GamePhase.ready);
      expect(game.score, 0);
      expect(game.metres, 0);
      expect(game.coins, 0);
      expect(game.battery, 1);
      expect(game.ending, isNull);
      expect(game.flippedFor, 0);
      expect(game.throttle, 0);
      expect(game.rover.position.x.abs(), lessThan(1));
      expect(game.rover.chassis.speed, lessThan(0.05), reason: 'settled on its springs already');
      expect(game.camera.lead, 0);
      expect([for (double x = 600; x < 3000; x += 100) game.course.surfaceY(x)], isNot(first));

      // A second game with the same seed drives the same first course.
      final RoverGame twin = startedGame();
      expect([for (double x = 600; x < 3000; x += 100) twin.course.surfaceY(x)], first);
    });
  });

  group('autoplay', () {
    test('usually gets past 300 m, and far further than a driver who never lifts', () {
      int past = 0, better = 0;
      for (int seed = 1; seed <= 5; seed++) {
        final RoverGame auto = startedGame(seed: seed, autoplay: true);
        playUntil(auto, () => false, seconds: 240);
        expect(auto.phase, GamePhase.lost, reason: 'seed $seed: the battery always runs out in the end');
        if (auto.metres >= 300) past++;

        final RoverGame flatOut = startedGame(seed: seed)..press(RoverPedal.gas);
        playUntil(flatOut, () => false, seconds: 240);
        if (auto.metres > flatOut.metres) better++;
      }
      expect(past, greaterThanOrEqualTo(4));
      expect(better, greaterThanOrEqualTo(4));
    });

    test('nothing tunnels, explodes or escapes in a two-minute run', () {
      for (final int seed in <int>[2, 9]) {
        final RoverGame game = startedGame(seed: seed, autoplay: true);
        for (int step = 0; step < 7200 && game.isRunning; step++) {
          game.advance();
          final RoverVehicle rover = game.rover;
          for (final Body body in rover.bodies) {
            expect(body.speed, lessThan(RoverVehicle.speedLimit + 4), reason: 'seed $seed, step $step');
          }
          if (step % 10 != 0) continue;
          for (final Body wheel in rover.wheels) {
            final double x = wheel.position.x;
            if (game.course.isOverHole(x)) continue;
            // A wheel's hub is never below the surface, bridges (which sag) aside.
            final bool onBridge = game.course.features.any(
              (feature) => feature.kind == RoverFeatureKind.bridge && x > feature.start && x < feature.end,
            );
            expect(
              wheel.position.y,
              lessThan(game.course.surfaceY(x) + (onBridge ? 80 : 3)),
              reason: 'seed $seed, step $step',
            );
          }
          for (final Body body in game.engine.world.allBodies()) {
            expect(body.position.y.isFinite && body.position.y < rover.position.y + 1000, isTrue, reason: body.label);
          }
        }
      }
    });

    test('a preview drives a lighter course and starts again when its run is over', () {
      final RoverGame game = RoverGame(preview: true)..restart();
      addTearDown(game.dispose);
      expect(game.phase, GamePhase.playing);
      expect(game.course.sparse, isTrue);

      game.advance(steps: 600);
      expect(game.metres, greaterThan(30));
      game.battery = 0;
      game.advance(steps: 1200);
      expect(game.phase, GamePhase.playing, reason: 'a preview never ends');
      expect(game.battery, greaterThan(0), reason: 'it is on a fresh run');
    });
  });

  group('the camera', () {
    test('keeps the rover in view, looks ahead at speed and zooms out', () {
      final RoverGame game = startedGame(autoplay: true);
      const Size phone = Size(374, 640), wide = Size(930, 650);
      final Rect still = game.camera.viewFor(wide);
      expect(still.width / still.height, closeTo(wide.width / wide.height, 1e-9), reason: 'no bars');
      expect(game.camera.viewFor(phone).width, lessThan(still.width), reason: 'a phone sees less of the road');

      double widest = 0, furthestAhead = 0, jump = 0;
      Rect last = game.camera.viewFor(wide);
      for (int step = 0; step < 3000 && game.isRunning; step++) {
        game.advance();
        for (final Size size in <Size>[phone, wide]) {
          final Rect view = game.camera.viewFor(size);
          final double across = (game.rover.position.x - view.left) / view.width;
          final double down = (game.rover.position.y - view.top) / view.height;
          expect(across, inInclusiveRange(0.15, 0.5), reason: 'step $step');
          expect(down, inInclusiveRange(0.3, 0.85), reason: 'step $step');
        }
        final Rect view = game.camera.viewFor(wide);
        widest = math.max(widest, view.width);
        furthestAhead = math.max(furthestAhead, game.camera.lead);
        // Relative to the rover the view never moves by more than a few units in a step: nothing pops.
        jump = math.max(jump, ((view.left - game.rover.position.x) - (last.left - game.rover.position.x + 0)).abs());
        last = view.shift(Offset(game.rover.chassis.velocity.x, 0));
      }
      expect(widest, greaterThan(still.width * 1.12));
      expect(widest, lessThan(still.width * 1.23));
      expect(furthestAhead, inInclusiveRange(0.1, 0.2));
      expect(jump, lessThan(12));
    });
  });

  group('on screen', () {
    for (final (String name, Size size) in const [('phone', Size(390, 780)), ('wide', Size(1280, 760))]) {
      testWidgets('the halves of the stage are the pedals, and so are the arrow keys ($name)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final RoverGame game = RoverGame(preview: false)..restart();
        addTearDown(game.dispose);
        await tester.pumpWidget(MaterialApp(home: GamePage(info: roverGame, game: game)));
        await tester.pump();
        expect(find.byType(PhysicsView), findsOneWidget);

        // A touch before the game starts drives nothing (the card takes the tap and starts the game).
        final Rect stage = tester.getRect(find.byType(PhysicsView));
        expect(stage.width, greaterThan(size.width * 0.5));
        game.start();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300)); // the card fades out
        await tester.pump();

        final TestGesture finger = await tester.startGesture(stage.centerRight - const Offset(40, 0));
        expect(game.throttle, 1);
        for (int i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(game.rover.speed, greaterThan(1), reason: 'the rover drives off');
        expect(game.rover.position.x, greaterThan(10));

        await finger.moveTo(stage.centerLeft + const Offset(40, 0));
        expect(game.throttle, -1, reason: 'sliding to the left half brakes');
        await finger.up();
        expect(game.throttle, 0);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        expect(game.throttle, 1);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        expect(game.throttle, -1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        expect(game.throttle, 0);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
        expect(game.throttle, 1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);

        // The bar shows the battery, the coins and the speed.
        expect(find.text('Battery'), findsOneWidget);
        expect(find.text('Coins'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Flat battery: the result card says why.
        game.battery = 0;
        for (int i = 0; i < 600 && game.isRunning; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Battery flat'), findsOneWidget);
        expect(find.text('Play again'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the stage follows the camera: the view rectangle of the PhysicsView moves with the rover', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final RoverGame game = startedGame(autoplay: true);
      await tester.pumpWidget(
        MaterialApp(home: ListenableBuilder(listenable: game, builder: (c, _) => game.buildStage(c))),
      );
      PhysicsView view() => tester.widget<PhysicsView>(find.byType(PhysicsView));
      final double left = view().worldLeft, width = view().worldWidth;
      expect(width / view().worldHeight, closeTo(900 / 600, 1e-6));

      game.advance(steps: 300);
      await tester.pump();
      expect(view().worldLeft, greaterThan(left + 500));
      expect(view().worldWidth, greaterThan(width), reason: 'zoomed out at speed');
      expect(game.rover.position.x, inExclusiveRange(view().worldLeft, view().worldLeft + view().worldWidth));
      expect(tester.takeException(), isNull);
    });
  });

  // What the game had to work around. Each of these states what one would expect of the engine and fails today.
  group('engine', () {
    test('a ball rolling over boxes laid end to end keeps its speed', () {
      final Engine engine = Engine.create();
      for (int i = 0; i < 100; i++) {
        engine.world.add(Bodies.rectangle(15 + i * 30, 100, 30, 200, BodyOptions(isStatic: true)));
      }
      final Body ball = Bodies.circle(40, -18, 18, BodyOptions(friction: 1, frictionAir: 0));
      engine.world.add(ball);
      for (int i = 0; i < 30; i++) {
        engine.update();
      }
      ball
        ..setVelocity(Vector(7, 0))
        ..setAngularVelocity(7 / 18);
      double highest = 0;
      final double rest = ball.position.y;
      for (int i = 0; i < 300; i++) {
        engine.update();
        highest = math.max(highest, rest - ball.position.y);
      }
      // On one long box it rolls on at 6.98 and never leaves the ground. Over flush boxes it used to hop up to 6
      // units into the air and be down to 4.3 after 56 of them, running into the corner of each next box. The
      // engine now lets a circle roll over a corner that is buried between two flush static bodies.
      expect(highest, lessThan(0.5));
      expect(ball.velocity.x, greaterThan(6.5));
    });

    test(
      'a box pushed with twenty times the force of its friction slides away',
      () {
        final Engine engine = Engine.create();
        engine.world.add(Bodies.rectangle(0, 100, 8000, 200, BodyOptions(isStatic: true)));
        final Body box = Bodies.rectangle(0, -13, 26, 26, BodyOptions(density: 0.0004)); // friction 0.1, the default
        final Body pusher = Bodies.rectangle(-45, -30, 60, 60, BodyOptions(density: 0.0003, friction: 0));
        engine.world.add([box, pusher]);
        for (int i = 0; i < 240; i++) {
          // Half the pusher's weight, sideways. Coulomb friction under the box is a twentieth of that.
          pusher.applyForce(pusher.position, Vector(pusher.mass * 0.0005, 0));
          engine.update();
        }
        // With friction 0 on the box the pair travels 1636 units in these four seconds, and 289 with friction 0.5.
        // With 0.1 it creeps 82 units at a tenth of a unit per step: while a polygon slides slower than its
        // friction limit the solver cancels its whole tangential velocity each iteration, whatever the force, and
        // a pusher that is not much heavier than the box loses its own momentum to that every step.
        expect(box.position.x, greaterThan(1000));
      },
      skip:
          'engine: polygon friction is a velocity clamp, not a force limit; a light pusher cannot shove a resting box',
    );
  });
}
