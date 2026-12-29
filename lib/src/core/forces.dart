import 'dart:math' as math;

import 'package:matter_dart/src/body/body.dart';
import 'package:matter_dart/src/core/sleeping.dart';
import 'package:matter_dart/src/geometry/bounds.dart';
import 'package:matter_dart/src/geometry/vector.dart';

/// Ready-made forces for the effects games reach for first: explosions, magnets and gravity wells, wind, orbits,
/// floating in water, and worlds that wrap around at the edges.
///
/// Every method is a few lines built on `Body.applyForce` and `Body.setVelocity`, so read the source when you
/// need a variation. Forces act for one update: call the continuous ones ([accelerate], [attract], [gravitate],
/// [buoyancy], [brake]) once per step, from `engine.onBeforeUpdate` or `PhysicsView.onBeforeUpdate`.
///
/// ```dart
/// engine.onBeforeUpdate(() {
///   for (final body in engine.world.allBodies()) {
///     Forces.attract(body, Vector(200, 300), strength: 0.0005); // a gravity well
///     Forces.buoyancy(body, surfaceY: 420); // water below y = 420
///   }
/// });
///
/// // Once, when the bomb goes off:
/// Forces.explosion(engine.world.allBodies(), bomb.position, radius: 180, speed: 14);
/// ```
///
/// Accelerations are in the units of `engine.gravity`: `0.001` is as strong as the default gravity. They do not
/// depend on a body's mass, so a feather and an anvil accelerate alike, as they do under gravity.
abstract final class Forces {
  /// Accelerates [body] by [acceleration] for this update, whatever its mass.
  ///
  /// `Vector(0, 0.001)` equals the default gravity; `Vector(0.0004, 0)` is a steady wind from the left.
  ///
  /// ```dart
  /// // Wind that blows only inside a zone.
  /// if (windZone.contains(body.position)) Forces.accelerate(body, Vector(0.0008, 0));
  /// ```
  static void accelerate(Body body, Vector acceleration) {
    if (body.isStatic) return;
    body.applyForce(body.position, Vector(acceleration.x * body.mass, acceleration.y * body.mass));
  }

  /// Slows [body] by a fixed amount of speed, [deceleration] units per step, until it stands still: the rolling
  /// resistance of a ball on felt, or a crate sliding to a halt seen from above. Call it every step.
  ///
  /// `frictionAir` cannot do this: it takes a fraction of the speed, so a body only ever gets slower and never
  /// quite stops. Use the two together for a ball that coasts, then comes to rest.
  ///
  /// ```dart
  /// engine.gravity.scale = 0; // seen from above
  /// engine.onBeforeUpdate(() => Forces.brake(ball, 0.03));
  /// ```
  ///
  /// [angular] does the same for spin, in radians per step. Returns true once the body has stopped.
  static bool brake(Body body, double deceleration, {double angular = 0}) {
    if (body.isStatic) return true;
    final double speed = body.speed;
    if (speed > 0) {
      final double keep = speed <= deceleration ? 0 : (speed - deceleration) / speed;
      body.setVelocity(Vector(body.velocity.x * keep, body.velocity.y * keep));
    }
    if (angular > 0 && body.angularVelocity != 0) {
      final double spin = body.angularVelocity;
      body.setAngularVelocity(spin.abs() <= angular ? 0 : spin - angular * spin.sign);
    }
    return body.speed == 0 && (angular <= 0 || body.angularVelocity == 0);
  }

  /// Pulls [body] towards [point] for this update: a gravity well, a magnet, a tractor beam. A negative
  /// [strength] pushes it away.
  ///
  /// [strength] is the acceleration, in gravity units (`0.001` is as strong as the default gravity). With no
  /// [radius] it is the same at any distance. With a [radius] nothing beyond it is affected, and inside it the
  /// pull grows from nothing at the edge to full [strength] at the point, as a magnet's does.
  ///
  /// ```dart
  /// engine.gravity.scale = 0; // no ordinary gravity
  /// engine.onBeforeUpdate(() {
  ///   for (final body in engine.world.allBodies()) {
  ///     Forces.attract(body, planet.position, strength: 0.0006);
  ///   }
  /// });
  /// ```
  static void attract(Body body, Vector point, {double strength = 0.001, double? radius}) {
    if (body.isStatic) return;
    final double dx = point.x - body.position.x, dy = point.y - body.position.y;
    final double distance = math.sqrt(dx * dx + dy * dy);
    if (distance < 1e-9) return;

    double pull = strength;
    if (radius != null) {
      if (distance >= radius) return;
      pull *= 1 - distance / radius;
    }
    final double scale = pull * body.mass / distance;
    body.applyForce(body.position, Vector(dx * scale, dy * scale));
  }

  /// Newton's gravity between [a] and [b] for this update: each pulls the other with a force proportional to both
  /// masses and falling with the square of the distance. With the engine's own gravity switched off this makes
  /// moons orbit planets.
  ///
  /// [constant] scales the pull; [minDistance] is the closest distance the formula is evaluated at, so that
  /// bodies that touch are not flung apart by a near-infinite force.
  ///
  /// ```dart
  /// engine.gravity.scale = 0;
  /// final sun = Bodies.circle(300, 300, 40, BodyOptions(isStatic: true));
  /// // Launched sideways at the speed of a circular orbit 180 units out.
  /// final planet = Bodies.circle(300, 120, 10, BodyOptions(frictionAir: 0, velocity: Vector(2.8, 0)));
  /// engine.world.add([sun, planet]);
  /// engine.onBeforeUpdate(() => Forces.gravitate(sun, planet));
  /// ```
  ///
  /// A static body attracts but is not moved. Being immovable it has no mass of its own, so it counts as a body
  /// of its size and the default density (0.001); use [constant] to make it heavier or lighter.
  static void gravitate(Body a, Body b, {double constant = 1, double minDistance = 20}) {
    final double dx = b.position.x - a.position.x, dy = b.position.y - a.position.y;
    final double distance = math.max(math.sqrt(dx * dx + dy * dy), minDistance);
    if (distance < 1e-9) return;

    // Force over distance cubed, times the offset, is the inverse-square force along the offset.
    final double scale = constant * _gravitationalMass(a) * _gravitationalMass(b) / (distance * distance * distance);
    if (!a.isStatic) a.applyForce(a.position, Vector(dx * scale, dy * scale));
    if (!b.isStatic) b.applyForce(b.position, Vector(-dx * scale, -dy * scale));
  }

  static double _gravitationalMass(Body body) => body.mass.isFinite ? body.mass : body.area * 0.001;

  /// A blast at [centre]: every moving body within [radius] is thrown outwards, hardest at the centre and not at
  /// all at the edge. Returns the bodies it reached, for effects.
  ///
  /// [speed] is the speed added to a body at the centre, in the usual units per step (1/60 s); it is the same for
  /// light and heavy bodies. Sleeping bodies are woken.
  ///
  /// ```dart
  /// final hit = Forces.explosion(engine.world.allBodies(), bomb.position, radius: 180, speed: 14);
  /// engine.world.remove(bomb);
  /// print('${hit.length} bodies thrown');
  /// ```
  static List<Body> explosion(Iterable<Body> bodies, Vector centre, {double radius = 150, double speed = 10}) {
    final List<Body> reached = <Body>[];
    for (final Body body in bodies) {
      if (body.isStatic) continue;
      final double dx = body.position.x - centre.x, dy = body.position.y - centre.y;
      final double distance = math.sqrt(dx * dx + dy * dy);
      if (distance >= radius) continue;

      final double kick = speed * (1 - distance / radius);
      // A body exactly at the centre has no direction to go: send it up.
      final double nx = distance < 1e-9 ? 0 : dx / distance, ny = distance < 1e-9 ? -1 : dy / distance;
      Sleeping.set(body, false);
      body.setVelocity(Vector(body.velocity.x + nx * kick, body.velocity.y + ny * kick));
      reached.add(body);
    }
    return reached;
  }

  /// Makes [body] float, bob or sink in a fluid whose surface is the horizontal line [surfaceY], for this update.
  ///
  /// The part of the body below the surface is pushed up with the weight of the fluid it displaces, at the centre
  /// of that part, as Archimedes found. So a body lighter than the fluid rises until just enough of it is under
  /// water, a heavier one sinks, a boat hull rights itself and a plank ends up lying flat. [fluidDensity] is in
  /// the units of `BodyOptions.density`: with the default 0.002 an ordinary body (density 0.001) floats half
  /// submerged. [gravity] must match the engine's (`engine.gravity.scale`, 0.001 by default). [drag] is the
  /// fraction of its speed and spin a fully submerged body loses per step, which is what makes it settle instead
  /// of bobbing for ever.
  ///
  /// ```dart
  /// const double waterline = 420;
  /// engine.onBeforeUpdate(() {
  ///   for (final body in engine.world.allBodies()) {
  ///     Forces.buoyancy(body, surfaceY: waterline);
  ///   }
  /// });
  /// final cork = Bodies.circle(120, 300, 18, BodyOptions(density: 0.0005)); // rides high
  /// final crate = Bodies.rectangle(200, 300, 50, 50); // half under water
  /// final anvil = Bodies.rectangle(280, 300, 40, 30, BodyOptions(density: 0.004)); // sinks
  /// ```
  ///
  /// Returns the share of the body that is under water, from 0 (dry) to 1 (submerged), which is handy for
  /// splashes.
  static double buoyancy(
    Body body, {
    required double surfaceY,
    double fluidDensity = 0.002,
    double gravity = 0.001,
    double drag = 0.04,
  }) {
    if (body.isStatic || body.bounds.max.y <= surfaceY) return 0;

    // Cut every convex piece of the body at the waterline and add up what is below it.
    double wholeArea = 0, wetArea = 0, momentX = 0, momentY = 0;
    for (int index = body.parts.length == 1 ? 0 : 1; index < body.parts.length; index++) {
      final List<Vector> outline = body.parts[index].vertices;
      final int count = outline.length;
      double whole = 0, wet = 0, mx = 0, my = 0;
      // The corner before the current one, and the last corner of the submerged outline (the cut polygon is
      // walked edge by edge, so only its previous corner has to be remembered).
      Vector previous = outline[count - 1];
      double firstX = 0, firstY = 0, lastX = 0, lastY = 0;
      bool hasWet = false;

      void addWet(double x, double y) {
        if (hasWet) {
          final double cross = lastX * y - x * lastY;
          wet += cross;
          mx += (lastX + x) * cross;
          my += (lastY + y) * cross;
        } else {
          firstX = x;
          firstY = y;
          hasWet = true;
        }
        lastX = x;
        lastY = y;
      }

      for (int i = 0; i < count; i++) {
        final Vector current = outline[i];
        whole += previous.x * current.y - current.x * previous.y;

        final bool previousUnder = previous.y > surfaceY, currentUnder = current.y > surfaceY;
        if (previousUnder != currentUnder) {
          // The edge crosses the surface: the crossing point is a corner of the submerged outline.
          final double t = (surfaceY - previous.y) / (current.y - previous.y);
          addWet(previous.x + (current.x - previous.x) * t, surfaceY);
        }
        if (currentUnder) addWet(current.x, current.y);
        previous = current;
      }
      if (hasWet) addWet(firstX, firstY); // close the submerged outline

      wholeArea += whole.abs() / 2;
      wetArea += wet.abs() / 2;
      // The moments carry the sign of the winding; dividing by the signed area below removes it again.
      if (wet != 0) {
        momentX += mx / (3 * wet) * (wet.abs() / 2);
        momentY += my / (3 * wet) * (wet.abs() / 2);
      }
    }
    if (!(wetArea > 0) || !(wholeArea > 0)) return 0;

    final double submerged = (wetArea / wholeArea).clamp(0.0, 1.0);
    // Archimedes: the weight of the displaced fluid, pushing up at the centre of the submerged part.
    body.applyForce(
      Vector(momentX / wetArea, momentY / wetArea),
      Vector(0, -fluidDensity * body.area * submerged * gravity),
    );

    final double keep = 1 - (drag * submerged).clamp(0.0, 1.0);
    if (keep < 1 && (body.speed > 0 || body.angularSpeed > 0)) {
      body.setVelocity(Vector(body.velocity.x * keep, body.velocity.y * keep));
      body.setAngularVelocity(body.angularVelocity * keep);
    }
    return submerged;
  }

  /// Makes the world wrap around: when [body] has left [bounds] completely on one side it re-enters from the
  /// opposite side, keeping its velocity. Call it every step for each body that should wrap.
  ///
  /// ```dart
  /// final screen = Bounds.fromLTRB(0, 0, 400, 600);
  /// engine.onAfterUpdate(() {
  ///   for (final body in engine.world.allBodies()) {
  ///     Forces.wrap(body, screen);
  ///   }
  /// });
  /// ```
  ///
  /// Returns true if the body was moved.
  static bool wrap(Body body, Bounds bounds) {
    if (body.isStatic) return false;
    // `body.bounds` reaches ahead by the body's velocity, but never behind: the trailing edge tested here is exact.
    final bool pastRight = body.bounds.min.x > bounds.max.x, pastLeft = body.bounds.max.x < bounds.min.x;
    final bool pastBottom = body.bounds.min.y > bounds.max.y, pastTop = body.bounds.max.y < bounds.min.y;
    if (!pastRight && !pastLeft && !pastBottom && !pastTop) return false;

    // The body's real extent, without that reach.
    double left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
    for (int index = body.parts.length == 1 ? 0 : 1; index < body.parts.length; index++) {
      final Body part = body.parts[index];
      final double? radius = part.circleRadius;
      if (radius != null) {
        left = math.min(left, part.position.x - radius);
        right = math.max(right, part.position.x + radius);
        top = math.min(top, part.position.y - radius);
        bottom = math.max(bottom, part.position.y + radius);
      } else {
        for (final Vector vertex in part.vertices) {
          left = math.min(left, vertex.x);
          right = math.max(right, vertex.x);
          top = math.min(top, vertex.y);
          bottom = math.max(bottom, vertex.y);
        }
      }
    }

    // Put it just outside the opposite edge, so that it slides in instead of popping up.
    double dx = 0, dy = 0;
    if (pastRight) dx = bounds.min.x - right;
    if (pastLeft) dx = bounds.max.x - left;
    if (pastBottom) dy = bounds.min.y - bottom;
    if (pastTop) dy = bounds.max.y - top;

    body.setPosition(Vector(body.position.x + dx, body.position.y + dy));
    return true;
  }
}
