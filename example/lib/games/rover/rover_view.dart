import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'rover_bodies.dart';
import 'rover_course.dart';
import 'rover_game.dart';

const Color _gold = Color(0xFFFBBF24);
const Color _green = Color(0xFF34D399);
const Color _red = Color(0xFFF87171);
const Color _groundColor = Color(0xFF222A40);

/// The playfield of [RoverGame]: the world seen through the game's camera.
///
/// Three layers share one view rectangle. The backdrop (sky, distant hills, the ground itself) is painted first;
/// a `PhysicsView` draws the bodies and constraints, scrolled and zoomed by giving it that rectangle as
/// `worldLeft`, `worldTop`, `worldWidth` and `worldHeight`; its foreground painter adds the pickups, the rover's
/// trim, the effects and the read-outs.
///
/// The left half of the stage is the brake and the right half the gas, for fingers and for the mouse.
class RoverStage extends StatelessWidget {
  const RoverStage({super.key, required this.game});

  final RoverGame game;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size size = constraints.biggest.isFinite ? constraints.biggest : const Size(960, 640);
        Rect view() => game.camera.viewFor(size, close: game.preview).shift(game.fx.shakeOffset);

        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _BackdropPainter(game, view))),
            // The camera moves every step, so the view is rebuilt on the game's frame signal with the new
            // rectangle. Nothing else is rebuilt.
            ListenableBuilder(
              listenable: game.frame,
              builder: (context, _) {
                final Rect rect = view();
                return PhysicsView(
                  engine: game.engine,
                  worldLeft: rect.left,
                  worldTop: rect.top,
                  worldWidth: rect.width,
                  worldHeight: rect.height,
                  running: game.isRunning,
                  enableDrag: false,
                  onBeforeUpdate: game.beforeStep,
                  onTick: game.afterFrame,
                  // The view reports where in the world a pointer is: left of the middle of what is shown is the
                  // brake, right of it the gas. A finger that slides across the middle changes pedal.
                  onPointerEvent: (event, position) {
                    if (event is PointerDownEvent || event is PointerMoveEvent) {
                      game.press(position.x < rect.center.dx ? RoverPedal.brake : RoverPedal.gas, event.pointer);
                    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
                      game.release(event.pointer);
                    }
                  },
                  foregroundPainter: _OverlayPainter(game, rect),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Puts [canvas] into world coordinates for a stage of [size] that shows [view].
void _enterWorld(Canvas canvas, Size size, Rect view) {
  // The same transform PhysicsView uses for the same rectangle, so the layers line up exactly.
  final WorldTransform transform = WorldTransform.fit(
    size: size,
    worldWidth: view.width,
    worldHeight: view.height,
    worldLeft: view.left,
    worldTop: view.top,
    fit: BoxFit.contain,
  );
  canvas
    ..translate(transform.offsetX, transform.offsetY)
    ..scale(transform.scaleX, transform.scaleY);
}

/// Everything behind the bodies: sky, stars, three ranges of distant hills that scroll slower the further away
/// they are, speed streaks, and the ground with its distance markers.
class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.game, this.view) : super(repaint: game.frame);

  final RoverGame game;
  final Rect Function() view;

  // How fast each range scrolls compared with the ground, how high on the stage it stands, and its colour: the
  // furthest is the palest.
  static const List<(double, double, Color)> _ranges = <(double, double, Color)>[
    (0.06, 0.47, Color(0xFF242C4F)),
    (0.16, 0.56, Color(0xFF1F2745)),
    (0.34, 0.66, Color(0xFF1B223B)),
  ];

  static final List<Offset> _stars = _scatter(40);

  /// [count] fixed points in the unit square: where the stars (and the speed streaks) are.
  static List<Offset> _scatter(int count) {
    final math.Random rng = math.Random(11);
    return <Offset>[for (int i = 0; i < count; i++) Offset(rng.nextDouble(), rng.nextDouble())];
  }

  final Path _path = Path();
  final Paint _fill = Paint();
  final Paint _line =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect view = this.view();
    final double scale = size.width / view.width;
    final Rect screen = Offset.zero & size;

    _fill.shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height * 0.62), const <Color>[
      Color(0xFF0D0E17),
      Color(0xFF1A2244),
    ]);
    canvas.drawRect(screen, _fill);
    _fill.shader = null;

    // Stars barely move at all.
    _fill.color = const Color(0x66FFFFFF);
    final int stars = game.preview ? 12 : _stars.length;
    for (int i = 0; i < stars; i++) {
      final double x = (_stars[i].dx * size.width - view.left * scale * 0.02) % size.width;
      canvas.drawCircle(Offset(x, _stars[i].dy * size.height * 0.5), i % 3 == 0 ? 1.4 : 0.9, _fill);
    }
    _paintPlanet(canvas, size);

    for (int i = 0; i < _ranges.length; i++) {
      final (double pace, double height, Color color) = _ranges[i];
      final double shift = view.left * pace;
      // A climbing rover sees the distant hills sink, but less than the ground does.
      final double base = size.height * height - (view.top + view.height * 0.6) * scale * pace * 0.6;
      _path
        ..reset()
        ..moveTo(0, size.height);
      for (double x = 0; x <= size.width + 12; x += 12) {
        final double at = shift + x / scale * (0.5 + pace);
        final double rise = math.sin(at / (150 + 60 * i) + i * 2.1) * 0.6 + math.sin(at / (47 + 19 * i) + i) * 0.4;
        _path.lineTo(x, base - rise * size.shortestSide * (0.085 - 0.012 * i));
      }
      _path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(_path, _fill..color = color);
    }

    // Streaks of air that rush past faster than the ground, when the rover is really moving.
    final double pace = ((game.rover.speed.abs() / RoverVehicle.topSpeed - 0.62) / 0.3).clamp(0.0, 1.0);
    if (pace > 0 && !game.preview) {
      _line.strokeWidth = 1.5;
      for (int i = 0; i < 6; i++) {
        final double length = size.width * (0.07 + 0.02 * (i % 3));
        final double x = (_stars[i].dx * size.width * 3 - view.left * scale * 1.7) % (size.width + length) - length;
        final double y = size.height * (0.26 + 0.058 * i);
        _line.shader = ui.Gradient.linear(Offset(x, y), Offset(x + length, y), <Color>[
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: 0.2 * pace),
        ]);
        canvas.drawLine(Offset(x, y), Offset(x + length, y), _line);
      }
      _line.shader = null;
    }

    canvas.save();
    _enterWorld(canvas, size, view);
    _paintGround(canvas, view);
    _paintMarkers(canvas, view);
    canvas.restore();
  }

  /// A ringed planet low in the sky. It does not move: it is very far away.
  void _paintPlanet(Canvas canvas, Size size) {
    final double radius = size.shortestSide * 0.085;
    final Offset centre = Offset(size.width * 0.74, size.height * 0.2);
    final Rect disc = Rect.fromCircle(center: centre, radius: radius);
    _fill.shader = ui.Gradient.linear(disc.topLeft, disc.bottomRight, const <Color>[
      Color(0xFF3B4A7A),
      Color(0xFF1C2444),
    ]);
    canvas.drawCircle(centre, radius, _fill);
    _fill.shader = null;
    canvas.save();
    canvas
      ..translate(centre.dx, centre.dy)
      ..rotate(-0.35);
    _line
      ..color = const Color(0x664F63A6)
      ..strokeWidth = radius * 0.09;
    // Only the near half of the ring, so that it passes in front of the planet.
    canvas.drawArc(
      Rect.fromCenter(center: Offset.zero, width: radius * 3.6, height: radius * 0.9),
      0,
      math.pi,
      false,
      _line,
    );
    canvas.restore();
  }

  void _paintGround(Canvas canvas, Rect view) {
    final List<RoverGround> visible = <RoverGround>[
      for (final RoverGround slab in game.course.ground)
        if (slab.right > view.left && slab.left < view.right) slab,
    ];

    _fill.color = _groundColor;
    for (final RoverGround slab in visible) {
      canvas.drawPath(slab.fill, _fill);
    }
    // The slabs overlap, so each layer is drawn for all of them before the next: soil, two strata, then the
    // bright surface line on top.
    void layer(double depth, double width, Color color, {StrokeCap cap = StrokeCap.butt}) {
      _line
        ..color = color
        ..strokeWidth = width
        ..strokeCap = cap;
      canvas.save();
      canvas.translate(0, depth);
      for (final RoverGround slab in visible) {
        canvas.drawPath(slab.edge, _line);
      }
      canvas.restore();
    }

    layer(7, 14, shade(_groundColor, 0.07));
    if (!game.preview) {
      layer(46, 3, shade(_groundColor, -0.22));
      layer(98, 5, shade(_groundColor, -0.3));
    }
    layer(0, game.preview ? 5 : 3.5, RoverGame.accent, cap: StrokeCap.round);
  }

  /// A post every 100 m.
  void _paintMarkers(Canvas canvas, Rect view) {
    const double spacing = 100 * kUnitsPerMetre;
    final RoverCourse course = game.course;
    for (double x = math.max(1, (view.left / spacing).ceilToDouble()) * spacing; x < view.right; x += spacing) {
      if (course.isOverHole(x)) continue;
      final double y = course.surfaceY(x);
      _line
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 3;
      canvas.drawLine(Offset(x, y), Offset(x, y - 78), _line);
      _fill.color = const Color(0xFF334155);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 2, y - 84, 62, 26), const Radius.circular(5)), _fill);
      if (game.preview) continue;
      drawLabel(
        canvas,
        '${(x / kUnitsPerMetre).round()} m',
        Offset(x + 29, y - 71),
        fontSize: 14,
        color: const Color(0xFFE2E8F0),
        fontWeight: FontWeight.w700,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) => true;
}

/// Everything in front of the bodies: pickups, the rover's trim and battery gauge, the effects, and (drawn in
/// screen space) the pedals and warnings.
class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.game, this.view);

  final RoverGame game;
  final Rect view;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    _enterWorld(canvas, size, view);
    _paintPickups(canvas);
    _paintRover(canvas);
    game.fx.paint(canvas);
    _paintGauge(canvas);
    canvas.restore();

    if (game.preview) return;
    _paintPedal(canvas, size, RoverPedal.brake);
    _paintPedal(canvas, size, RoverPedal.gas);
    _paintWarning(canvas, size);
  }

  void _paintPickups(Canvas canvas) {
    final Paint paint = Paint();
    for (final RoverPickup pickup in game.course.pickups) {
      final Vector at = pickup.body.position;
      if (at.x < view.left - 30 || at.x > view.right + 30) continue;
      final Offset centre = Offset(at.x, at.y);
      switch (pickup.kind) {
        case RoverPickupKind.coin:
          // A coin spinning about its upright axis: an ellipse that keeps changing width.
          final double turn = math.cos(game.elapsed * 4 + at.x * 0.03).abs();
          final double width = 20 * (0.3 + 0.7 * turn);
          canvas.drawOval(Rect.fromCenter(center: centre, width: width, height: 20), paint..color = _gold);
          canvas.drawOval(
            Rect.fromCenter(center: centre, width: width * 0.55, height: 11),
            paint..color = shade(_gold, -0.3),
          );
        case RoverPickupKind.cell:
          final double pulse = 0.5 + 0.5 * math.sin(game.elapsed * 5);
          canvas.drawCircle(centre, 21 + 3 * pulse, paint..color = _green.withValues(alpha: 0.16 + 0.1 * pulse));
          final Rect cell = Rect.fromCenter(center: centre.translate(0, 2), width: 17, height: 25);
          canvas.drawRRect(RRect.fromRectAndRadius(cell, const Radius.circular(4)), paint..color = _green);
          canvas.drawRect(Rect.fromCenter(center: centre.translate(0, -12.5), width: 8, height: 4), paint);
          // The bolt.
          final Path bolt =
              Path()
                ..moveTo(centre.dx + 2, centre.dy - 6)
                ..lineTo(centre.dx - 4, centre.dy + 3)
                ..lineTo(centre.dx, centre.dy + 3)
                ..lineTo(centre.dx - 2, centre.dy + 10)
                ..lineTo(centre.dx + 4, centre.dy + 1)
                ..lineTo(centre.dx, centre.dy + 1)
                ..close();
          canvas.drawPath(bolt, paint..color = const Color(0xFF064E3B));
      }
    }
  }

  /// The parts of the rover that are only for show: window, solar panel, mast, headlight and hub caps.
  void _paintRover(Canvas canvas) {
    final RoverVehicle rover = game.rover;
    final Paint paint = Paint();
    final bool powered = game.battery > 0;

    canvas.save();
    // Into the chassis's own frame, with the origin at the middle of the deck.
    canvas
      ..translate(rover.chassis.position.x, rover.chassis.position.y)
      ..rotate(rover.chassis.angle)
      ..translate(-rover.hullCentre.x, -rover.hullCentre.y);

    if (powered && !game.preview) {
      paint.shader = ui.Gradient.linear(const Offset(64, 3), const Offset(226, 3), const <Color>[
        Color(0x30FFF3C4),
        Color(0x00FFF3C4),
      ]);
      canvas.drawPath(
        Path()
          ..moveTo(62, 3)
          ..lineTo(226, -36)
          ..lineTo(226, 62)
          ..close(),
        paint,
      );
      paint.shader = null;
    }
    canvas.drawCircle(
      const Offset(52, 0),
      3.5,
      paint..color = powered ? const Color(0xFFFFF3C4) : const Color(0xFF64748B),
    );

    // Window.
    canvas.drawPath(
      Path()
        ..moveTo(12, -15)
        ..lineTo(35, -15)
        ..lineTo(45, -7.5)
        ..lineTo(12, -7.5)
        ..close(),
      paint..color = const Color(0xFFDBEAFE),
    );
    // Solar panel on the roof, and a camera mast behind it.
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTRB(-28, -24, 8, -19.5), const Radius.circular(2)),
      paint..color = const Color(0xFF1E3A8A),
    );
    final Paint line =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5
          ..color = const Color(0xFFCBD5E1);
    canvas.drawLine(const Offset(-37, -19), const Offset(-37, -40), line);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTRB(-43, -46, -29, -38), const Radius.circular(2.5)),
      paint..color = const Color(0xFFE2E8F0),
    );
    canvas.drawCircle(const Offset(-31.5, -42), 1.8, paint..color = const Color(0xFF0F172A));
    canvas.restore();

    // Spokes and hub caps, turning with the wheels.
    line
      ..strokeWidth = 3
      ..color = const Color(0xFF475569);
    for (final Body wheel in rover.wheels) {
      final Offset hub = Offset(wheel.position.x, wheel.position.y);
      for (int i = 0; i < 3; i++) {
        final double angle = wheel.angle + i * math.pi / 3;
        final Offset reach = Offset(math.cos(angle), math.sin(angle)) * 12.5;
        canvas.drawLine(hub - reach, hub + reach, line);
      }
      canvas.drawCircle(hub, 5.5, paint..color = RoverGame.accent);
    }
  }

  /// The battery gauge that floats above the rover.
  void _paintGauge(Canvas canvas) {
    final Vector at = game.rover.position;
    final double charge = game.battery;
    final Color color =
        charge > 0.5
            ? _green
            : charge > 0.2
            ? _gold
            : _red;
    final Rect frame = Rect.fromCenter(center: Offset(at.x, at.y - 80), width: 54, height: 12);
    final Paint paint = Paint()..color = const Color(0xB30B0C14);
    canvas.drawRRect(RRect.fromRectAndRadius(frame, const Radius.circular(4)), paint);
    canvas.drawRect(Rect.fromLTWH(frame.right, frame.top + 3.5, 3, 5), paint..color = const Color(0xB3E2E8F0));
    // A nearly flat battery blinks.
    final bool lit = charge > 0.2 || (game.elapsed * 4).floor().isEven;
    if (lit && charge > 0) {
      final Rect level = Rect.fromLTWH(frame.left + 2, frame.top + 2, (frame.width - 4) * charge, frame.height - 4);
      canvas.drawRRect(RRect.fromRectAndRadius(level, const Radius.circular(2.5)), paint..color = color);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(4)),
      paint
        ..color = const Color(0xB3E2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  /// A pedal in a bottom corner: a hint for fingers, and it lights up while its half of the stage (or its key)
  /// is held.
  void _paintPedal(Canvas canvas, Size size, RoverPedal pedal) {
    final bool gas = pedal == RoverPedal.gas;
    final bool held = gas ? game.input > 0 : game.input < 0;
    final double side = size.shortestSide < 420 ? 62 : 72;
    final Rect box = Rect.fromLTWH(gas ? size.width - side - 14 : 14, size.height - side - 14, side, side);
    final Color color = gas ? RoverGame.accent : const Color(0xFFE2E8F0);
    final RRect shape = RRect.fromRectAndRadius(box, const Radius.circular(16));
    final Paint paint = Paint()..color = color.withValues(alpha: held ? 0.34 : 0.08);
    canvas.drawRRect(shape, paint);
    canvas.drawRRect(
      shape,
      paint
        ..color = color.withValues(alpha: held ? 0.95 : 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    // An arrow in the direction the pedal drives.
    final double way = gas ? 1 : -1;
    final Offset middle = box.center.translate(0, -7);
    canvas.drawPath(
      Path()
        ..moveTo(middle.dx + way * 11, middle.dy)
        ..lineTo(middle.dx - way * 8, middle.dy - 11)
        ..lineTo(middle.dx - way * 8, middle.dy + 11)
        ..close(),
      paint
        ..style = PaintingStyle.fill
        ..color = color.withValues(alpha: held ? 1 : 0.6),
    );
    drawLabel(
      canvas,
      gas ? 'GAS' : 'BRAKE',
      box.center.translate(0, side * 0.3),
      fontSize: 10.5,
      color: color.withValues(alpha: held ? 1 : 0.65),
      fontWeight: FontWeight.w800,
    );
  }

  void _paintWarning(Canvas canvas, Size size) {
    final String text;
    Color color = _red;
    if (game.flippedFor > 0.15) {
      text = 'On its back!  ${math.max(0, RoverGame.flipLimit - game.flippedFor).toStringAsFixed(1)}';
    } else if (game.battery <= 0) {
      text = 'Battery flat';
    } else if (game.battery < 0.2 && (game.elapsed * 3).floor().isEven) {
      text = 'Battery low';
      color = _gold;
    } else {
      return;
    }
    final Offset at = Offset(size.width / 2, 30);
    final Rect pill = Rect.fromCenter(center: at, width: text.length * 9.5 + 30, height: 30);
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, const Radius.circular(15)),
      Paint()..color = const Color(0xCC0B0C14),
    );
    drawLabel(canvas, text, at, fontSize: 15, color: color, fontWeight: FontWeight.w800);
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter oldDelegate) => true;
}
