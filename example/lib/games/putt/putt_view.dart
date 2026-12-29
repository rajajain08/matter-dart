import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'putt_course.dart';
import 'putt_game.dart';
import 'putt_hole.dart';

/// The playfield of Putt: the green, the scorecard and the pull-back gesture.
///
/// A hole is always simulated upright (tee at the bottom). On a stage that is wider than it is tall the green is
/// simply laid on its side with a [RotatedBox], tee on the left: the physics, the painter and even the pointer
/// positions stay in the hole's own upright coordinates. The scorecard goes above an upright green and below one
/// on its side, which fills both a phone and a wide window.
class PuttStage extends StatefulWidget {
  const PuttStage({super.key, required this.game});

  final PuttGame game;

  @override
  State<PuttStage> createState() => _PuttStageState();
}

/// Lays the stage out for the space it is given and turns a drag into a pull.
class _PuttStageState extends State<PuttStage> {
  /// Where the pointer went down, in world units.
  Vector _pressed = Vector(0, 0);

  @override
  Widget build(BuildContext context) {
    final PuttGame game = widget.game;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = constraints.biggest;
        final bool sideways = size.width > size.height;
        // Everything is laid out in world units and scaled to fit as one.
        final double cardHeight = sideways ? 84 : 58;
        final Size green = sideways ? const Size(kHoleHeight, kHoleWidth) : const Size(kHoleWidth, kHoleHeight);
        final double scale = math.min(size.width / green.width, size.height / (green.height + cardHeight));
        final double left = (size.width - green.width * scale) / 2;
        final double top = (size.height - (green.height + cardHeight) * scale) / 2;
        final Rect greenRect = Rect.fromLTWH(
          left,
          top + (sideways ? 0 : cardHeight * scale),
          green.width * scale,
          green.height * scale,
        );
        final Rect cardRect = Rect.fromLTWH(
          left,
          sideways ? greenRect.bottom : top,
          green.width * scale,
          cardHeight * scale,
        );
        // Pointer positions arrive in the upright coordinates of the rotated child, so one transform serves both
        // layouts.
        final WorldTransform toHole = WorldTransform.fit(
          size: Size(kHoleWidth * scale, kHoleHeight * scale),
          worldWidth: kHoleWidth,
          worldHeight: kHoleHeight,
          fit: BoxFit.contain,
        );

        return Stack(
          children: <Widget>[
            Positioned.fromRect(
              rect: greenRect,
              child: RotatedBox(
                quarterTurns: sideways ? 1 : 0,
                child: PhysicsView(
                  engine: game.engine,
                  worldWidth: kHoleWidth,
                  worldHeight: kHoleHeight,
                  running: game.isRunning,
                  enableDrag: false,
                  onBeforeUpdate: game.beforeStep,
                  onTick: game.afterFrame,
                  painterBuilder: (Engine engine, Listenable repaint) => _GreenPainter(game, sideways: sideways),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanDown: (DragDownDetails details) => _pressed = toHole.toWorld(details.localPosition),
                    onPanUpdate: (DragUpdateDetails details) {
                      game.pull(toHole.toWorld(details.localPosition) - _pressed);
                    },
                    onPanEnd: (DragEndDetails details) => game.release(),
                    onPanCancel: game.cancelPull,
                  ),
                ),
              ),
            ),
            Positioned.fromRect(
              rect: cardRect,
              child: RepaintBoundary(child: CustomPaint(painter: _ScorecardPainter(game, sideways: sideways))),
            ),
            if (!game.preview)
              Positioned.fromRect(
                rect: greenRect,
                child: IgnorePointer(child: CustomPaint(painter: _BannerPainter(game))),
              ),
          ],
        );
      },
    );
  }
}

const Color _accent = Color(0xFFA3E635);
const Color _feltColor = Color(0xFF1B5A3E);
const Color _railColor = Color(0xFF3B405E);
const Color _sandColor = Color(0xFFD9B96F);
const Color _waterColor = Color(0xFF1E88C9);
const Color _bumperColor = Color(0xFFF472B6);
const Color _gateColor = Color(0xFFFBBF24);
const Color _bladeColor = Color(0xFFF87171);

/// Draws one hole in its own upright world coordinates: felt and rails, the patches, the cup, the obstacles, the
/// aim line and the ball.
///
/// The green and its patches are drawn from the hole's data. Whatever moves or gets hit is drawn from the bodies
/// themselves (`position`, `vertices`, `circleRadius`), so what is seen is what the ball collides with.
class _GreenPainter extends CustomPainter {
  _GreenPainter(this.game, {required this.sideways}) : super(repaint: game.frame);

  final PuttGame game;

  /// Whether the green is shown turned a quarter clockwise. Only the flag cares: it stays upright.
  final bool sideways;

  @override
  void paint(Canvas canvas, Size size) {
    final PuttHole hole = game.hole;
    final WorldTransform view = WorldTransform.fit(
      size: size,
      worldWidth: kHoleWidth,
      worldHeight: kHoleHeight,
      fit: BoxFit.contain,
    );
    canvas.save();
    canvas.translate(view.offsetX, view.offsetY);
    canvas.scale(view.scaleX, view.scaleY);
    // Between holes the green slides off towards the tee and the next one comes in from the far end: slowly at
    // first on its way out, slowing down on its way in.
    final double slide = game.slide;
    canvas.translate(game.fx.shakeOffset.dx, game.fx.shakeOffset.dy + slide * slide.abs() * kHoleHeight);

    _paintGreen(canvas, hole);
    _paintZones(canvas, hole);
    _paintCup(canvas, hole);
    _paintTrail(canvas);
    _paintObstacles(canvas, hole);
    if (game.canPutt) _paintAim(canvas, hole);
    _paintBall(canvas, hole);
    game.fx.paint(canvas);
    canvas.restore();
  }

  void _paintGreen(Canvas canvas, PuttHole hole) {
    final Path outline =
        Path()..addPolygon(<Offset>[
          for (final (double x, double y) in hole.spec.outline) Offset(x * kCell, y * kCell),
        ], true);
    // The rail is a thick line along the outline; the felt then covers its inner half.
    canvas.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = kRail * 2
        ..strokeJoin = StrokeJoin.round
        ..color = _railColor,
    );
    canvas.drawPath(outline, Paint()..color = _feltColor);
    if (!game.preview) {
      // Mown stripes.
      canvas.save();
      canvas.clipPath(outline);
      final Paint stripe = Paint()..color = const Color(0x0BFFFFFF);
      for (int row = 0; row < kRows; row += 2) {
        canvas.drawRect(Rect.fromLTWH(0, row * kCell, kHoleWidth, kCell), stripe);
      }
      canvas.restore();
    }
    canvas.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = shade(_railColor, 0.4),
    );
    // The tee: a mat with a spot for the ball.
    final Offset tee = hole.tee.toOffset();
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: tee, width: 34, height: 34), const Radius.circular(7)),
      Paint()..color = const Color(0x12FFFFFF),
    );
    canvas.drawCircle(tee, 2.5, Paint()..color = const Color(0x40FFFFFF));
  }

  void _paintZones(Canvas canvas, PuttHole hole) {
    for (int i = 0; i < hole.spec.zones.length; i++) {
      final ZoneSpec zone = hole.spec.zones[i];
      final Rect rect = Rect.fromCenter(
        center: Offset(zone.x * kCell, zone.y * kCell),
        width: zone.width * kCell,
        height: zone.height * kCell,
      );
      final RRect shape = RRect.fromRectAndRadius(rect, const Radius.circular(13));
      switch (zone.kind) {
        case ZoneKind.sand:
          canvas.drawRRect(shape, Paint()..color = _sandColor);
          if (game.preview) continue;
          // Grains, scattered the same way every frame.
          final Paint grain = Paint()..color = const Color(0x38785A1E);
          for (int n = 0; n < rect.width * rect.height / 240; n++) {
            final Offset at = Offset(
              rect.left + 7 + _scatter(i * 977 + n * 2) * (rect.width - 14),
              rect.top + 7 + _scatter(i * 977 + n * 2 + 1) * (rect.height - 14),
            );
            canvas.drawCircle(at, 1.1, grain);
          }
        case ZoneKind.water:
          canvas.drawRRect(shape, Paint()..color = _waterColor);
          final Paint ripple =
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.3;
          canvas.drawRRect(shape.deflate(2.5), ripple..color = const Color(0x59BAE6FD));
          if (game.preview) continue;
          // Rings that open and fade, here and there.
          for (int n = 0; n < rect.width * rect.height / 1500; n++) {
            final double t = (hole.clock / 110 + _scatter(i * 977 + n * 3)) % 1;
            final Offset at = Offset(
              rect.left + 14 + _scatter(i * 977 + n * 3 + 1) * (rect.width - 28),
              rect.top + 14 + _scatter(i * 977 + n * 3 + 2) * (rect.height - 28),
            );
            canvas.drawCircle(at, 2 + 8 * t, ripple..color = const Color(0xFFBAE6FD).withValues(alpha: 0.55 * (1 - t)));
          }
        case ZoneKind.slope:
          canvas.drawRRect(shape, Paint()..color = const Color(0x12FFFFFF));
          canvas.save();
          canvas.clipRRect(shape);
          // Chevrons drifting downhill.
          final double length = math.sqrt(zone.pushX * zone.pushX + zone.pushY * zone.pushY);
          final Offset down = Offset(zone.pushX / length, zone.pushY / length);
          final Offset across = Offset(-down.dy, down.dx);
          final double gap = game.preview ? 44 : 30;
          final Offset drift = down * (hole.clock * 0.45 % gap);
          final Paint chevron =
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = game.preview ? 3 : 1.8
                ..strokeCap = StrokeCap.round
                ..color = const Color(0x4DD9F99D);
          for (double y = rect.top - gap; y < rect.bottom + gap; y += gap) {
            for (double x = rect.left - gap; x < rect.right + gap; x += gap) {
              final Offset tip = Offset(x, y) + drift + down * 4;
              canvas.drawLine(tip, tip - down * 7 + across * 6, chevron);
              canvas.drawLine(tip, tip - down * 7 - across * 6, chevron);
            }
          }
          canvas.restore();
      }
    }
  }

  /// A number from 0 to 1 that is always the same for the same [n].
  static double _scatter(int n) {
    final double wave = math.sin(n * 12.9898) * 43758.5453;
    return wave - wave.floorToDouble();
  }

  void _paintCup(Canvas canvas, PuttHole hole) {
    final Offset cup = hole.cup.toOffset();
    canvas.drawCircle(cup, kCupRadius + 2, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(cup, kCupRadius, Paint()..color = const Color(0xFF0B0C14));
    if (hole.holed) {
      // Rings spreading from the cup when the ball drops.
      for (int ring = 0; ring < 3; ring++) {
        final double t = (hole.stepsInCup - ring * 9) / 45;
        if (t <= 0 || t >= 1) continue;
        canvas.drawCircle(
          cup,
          kCupRadius + t * 46,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * (1 - t)
            ..color = _accent.withValues(alpha: 1 - t),
        );
      }
    }
    // The flag, upright whichever way the green lies.
    canvas.save();
    canvas.translate(cup.dx, cup.dy);
    if (sideways) canvas.rotate(-math.pi / 2);
    final double tall = game.preview ? 46 : 36;
    canvas.drawLine(
      Offset.zero,
      Offset(0, -tall),
      Paint()
        ..strokeWidth = game.preview ? 3 : 2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE5E7EB),
    );
    final double wide = tall * 0.5;
    canvas.drawPath(
      Path()
        ..moveTo(0, -tall)
        ..lineTo(wide, -tall + wide * 0.38)
        ..lineTo(0, -tall + wide * 0.76)
        ..close(),
      Paint()..color = _accent,
    );
    canvas.restore();
  }

  void _paintTrail(Canvas canvas) {
    final List<Vector> trail = game.trail;
    final Paint paint = Paint();
    for (int i = 0; i < trail.length; i++) {
      final double t = (i + 1) / (trail.length + 1);
      paint.color = Colors.white.withValues(alpha: 0.28 * t);
      canvas.drawCircle(trail[i].toOffset(), kBallRadius * (0.35 + 0.6 * t), paint);
    }
  }

  void _paintObstacles(Canvas canvas, PuttHole hole) {
    final Paint fill = Paint();
    final Paint edge =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round;

    for (final Body wall in hole.walls) {
      final Path path = _outlineOf(wall);
      canvas.drawPath(path, fill..color = _railColor);
      canvas.drawPath(path, edge..color = shade(_railColor, 0.4));
    }

    for (int i = 0; i < hole.bumpers.length; i++) {
      final Body bumper = hole.bumpers[i];
      final double glow = hole.bumperGlow[i];
      final Offset centre = bumper.position.toOffset();
      final double radius = bumper.circleRadius!;
      if (glow > 0) {
        canvas.drawCircle(
          centre,
          radius + (1 - glow) * 16,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * glow
            ..color = Colors.white.withValues(alpha: glow),
        );
      }
      canvas.drawCircle(centre, radius, fill..color = Color.lerp(_bumperColor, Colors.white, glow * 0.8)!);
      canvas.drawCircle(centre, radius * 0.62, fill..color = shade(_bumperColor, glow > 0 ? 0.5 : -0.25));
      canvas.drawCircle(centre, radius - 1, edge..color = shade(_bumperColor, 0.5));
    }

    for (final PuttGate gate in hole.gates) {
      // A plain rectangle that never turns: its first and third corners span it.
      final Rect bar = Rect.fromPoints(gate.bar.vertices[0].toOffset(), gate.bar.vertices[2].toOffset());
      if (!game.preview) {
        // The track it runs on, from one end of its travel to the other.
        final Offset reach = Offset(gate.travel + bar.width / 2, 0);
        final Paint track =
            Paint()
              ..strokeWidth = 1.5
              ..color = _gateColor.withValues(alpha: 0.3);
        canvas.drawLine(gate.home.toOffset() - reach, gate.home.toOffset() + reach, track);
      }
      final RRect shape = RRect.fromRectAndRadius(bar, const Radius.circular(4));
      canvas.drawRRect(shape, fill..color = _gateColor);
      // Hazard stripes.
      canvas.save();
      canvas.clipRRect(shape);
      final Paint stripe =
          Paint()
            ..strokeWidth = 5
            ..color = const Color(0xFF1F2937);
      for (double x = bar.left - bar.height; x < bar.right; x += 16) {
        canvas.drawLine(Offset(x, bar.bottom + 2), Offset(x + bar.height + 4, bar.top - 2), stripe);
      }
      canvas.restore();
    }

    for (final PuttWindmill mill in hole.windmills) {
      final Offset hub = mill.hub.position.toOffset();
      if (!game.preview) {
        // The circle the blade sweeps.
        canvas.drawCircle(
          hub,
          mill.spec.radius * kCell,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = _bladeColor.withValues(alpha: 0.22),
        );
      }
      final Path blade = _outlineOf(mill.blade);
      canvas.drawPath(blade, fill..color = _bladeColor);
      canvas.drawPath(blade, edge..color = shade(_bladeColor, 0.45));
      canvas.drawCircle(hub, 9, fill..color = const Color(0xFFE5E7EB));
      canvas.drawCircle(hub, 4, fill..color = _bladeColor);
    }
  }

  /// The outline of a polygon body. Its `vertices` are already in world coordinates, turned with the body.
  static Path _outlineOf(Body body) {
    return Path()..addPolygon(<Offset>[for (final Vector vertex in body.vertices) vertex.toOffset()], true);
  }

  void _paintAim(Canvas canvas, PuttHole hole) {
    final Offset ball = hole.ball.position.toOffset();
    final bool live = game.isAiming;
    if (!game.autoplay) {
      // "Your turn": a ring breathing round the ball.
      canvas.drawCircle(
        ball,
        kBallRadius + 5 + 2 * math.sin(hole.clock / 9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = _accent.withValues(alpha: 0.7),
      );
    }
    if (game.autoplay && !live) return;

    // The dotted line: the way the ball sets off, as far as the first bounce and a little beyond.
    final List<Vector> line = hole.sightLine(game.aimAngle);
    final Paint dot = Paint();
    final double gap = game.preview ? 16 : 11;
    double next = kBallRadius + 8;
    for (int i = 0; i + 1 < line.length; i++) {
      final Offset from = line[i].toOffset(), to = line[i + 1].toOffset();
      final double length = (to - from).distance;
      // The bounce is drawn fainter, so that a ball sent straight back does not hide the way in.
      dot.color = _accent.withValues(alpha: (live ? 0.95 : 0.32) * (i == 0 ? 1 : 0.55));
      for (; next < length; next += gap) {
        canvas.drawCircle(Offset.lerp(from, to, next / length)!, game.preview ? 3.2 : 2.1, dot);
      }
      next -= length;
    }
    if (!live) return;

    // The putter drawn back: the further, the harder, from lime through amber to red.
    final double power = game.aimPower;
    final Offset back = Offset(-math.cos(game.aimAngle), -math.sin(game.aimAngle));
    final Offset side = Offset(-back.dy, back.dx);
    final Offset grip = ball + back * (kBallRadius + 6 + power * 64);
    final Color heat =
        power < 0.6
            ? Color.lerp(_accent, _gateColor, power / 0.6)!
            : Color.lerp(_gateColor, _bladeColor, (power - 0.6) / 0.4)!;
    canvas.drawPath(
      Path()
        ..moveTo(ball.dx + side.dx * 5, ball.dy + side.dy * 5)
        ..lineTo(grip.dx, grip.dy)
        ..lineTo(ball.dx - side.dx * 5, ball.dy - side.dy * 5)
        ..close(),
      Paint()..color = heat.withValues(alpha: 0.55),
    );
    canvas.drawCircle(grip, game.preview ? 7 : 5, Paint()..color = heat);
  }

  void _paintBall(Canvas canvas, PuttHole hole) {
    Offset at = hole.ball.position.toOffset();
    double radius = kBallRadius * (game.preview ? 1.35 : 1);
    if (hole.holed) {
      // Tipping in: from where it dropped to the middle of the cup, shrinking.
      final double t = Curves.easeOut.transform((hole.stepsInCup / 10).clamp(0.0, 1.0));
      at = Offset.lerp(hole.droppedFrom!.toOffset(), at, t)!;
      radius *= 1 - 0.4 * t;
      canvas.drawCircle(at, radius, Paint()..color = Colors.white.withValues(alpha: 1 - 0.55 * t));
      return;
    }
    canvas.drawCircle(at + const Offset(1.5, 2.5), radius, Paint()..color = const Color(0x55000000));
    canvas.drawCircle(at, radius, Paint()..color = Colors.white);
    canvas.drawCircle(at - Offset(radius * 0.3, radius * 0.3), radius * 0.3, Paint()..color = const Color(0x33A3E635));
  }

  @override
  bool shouldRepaint(_GreenPainter oldDelegate) => oldDelegate.sideways != sideways || oldDelegate.game != game;
}

/// The scorecard: par and strokes for all nine holes, drawn in world units next to the green. The miniature on
/// the home page shows a row of dots instead.
class _ScorecardPainter extends CustomPainter {
  // Repainted when the game says so (a stroke, a new hole), not every frame.
  _ScorecardPainter(this.game, {required this.sideways}) : super(repaint: game);

  final PuttGame game;
  final bool sideways;

  static Color _colorFor(int strokes, int par) {
    if (strokes >= kStrokeLimit) return _bladeColor;
    return strokes < par ? _accent : (strokes == par ? Colors.white : const Color(0xFFFB923C));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double width = sideways ? kHoleHeight : kHoleWidth;
    final double scale = size.width / width;
    canvas.save();
    canvas.scale(scale);
    final double height = size.height / scale;
    final int holes = kCourse.length;

    if (game.preview) {
      // Nine dots: filled in the colour of the result, ringed for the hole being played.
      const double gap = 44;
      for (int i = 0; i < holes; i++) {
        final Offset at = Offset(width / 2 + (i - (holes - 1) / 2) * gap, height / 2);
        final int? strokes = game.card[i];
        if (strokes != null) {
          canvas.drawCircle(at, 11, Paint()..color = _colorFor(strokes, kCourse[i].par));
        } else {
          canvas.drawCircle(
            at,
            10,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = i == game.holeIndex ? _accent : const Color(0x33FFFFFF),
          );
        }
      }
      canvas.restore();
      return;
    }

    final Rect panel = Rect.fromLTWH(kRail, 5, width - 2 * kRail, height - 10);
    canvas.drawRRect(
      RRect.fromRectAndRadius(panel, const Radius.circular(9)),
      Paint()..color = const Color(0xFF12131C),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(panel, const Radius.circular(9)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x1FFFFFFF),
    );

    // A column of row names, one column per hole, and a wider one for the totals.
    final double nameWidth = sideways ? 74 : 44;
    final double totalWidth = sideways ? 70 : 40;
    final double column = (panel.width - nameWidth - totalWidth) / holes;
    final double row = panel.height / 3;
    final double small = sideways ? 11.5 : 9.5;
    final double large = sideways ? 15 : 11.5;
    double rowY(int index) => panel.top + row * (index + 0.5);
    double columnX(int index) => panel.left + nameWidth + column * (index + 0.5);

    // The hole being played.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(columnX(game.holeIndex) - column / 2 + 1, panel.top + 2, column - 2, panel.height - 4),
        const Radius.circular(6),
      ),
      Paint()..color = _accent.withValues(alpha: 0.16),
    );

    const Color faint = Color(0x80FFFFFF);
    final List<String> names =
        sideways ? const <String>['HOLE', 'PAR', 'STROKES'] : const <String>['HOLE', 'PAR', 'YOU'];
    for (int i = 0; i < 3; i++) {
      drawLabel(
        canvas,
        names[i],
        Offset(panel.left + 10, rowY(i)),
        color: faint,
        fontSize: small,
        fontWeight: FontWeight.w700,
        anchor: Alignment.centerLeft,
      );
    }
    for (int i = 0; i < holes; i++) {
      final bool current = i == game.holeIndex;
      final int par = kCourse[i].par;
      // A finished hole shows its strokes; the one being played, the strokes so far.
      final int? strokes = game.card[i] ?? (current && game.strokes > 0 ? game.strokes : null);
      drawLabel(
        canvas,
        '${i + 1}',
        Offset(columnX(i), rowY(0)),
        color: current ? _accent : faint,
        fontSize: small,
        fontWeight: FontWeight.w700,
      );
      drawLabel(canvas, '$par', Offset(columnX(i), rowY(1)), color: const Color(0xB3FFFFFF), fontSize: large);
      drawLabel(
        canvas,
        strokes == null ? '·' : '$strokes',
        Offset(columnX(i), rowY(2)),
        color: strokes == null ? faint : (game.card[i] == null ? Colors.white : _colorFor(strokes, par)),
        fontSize: large,
        fontWeight: FontWeight.w800,
      );
    }
    final double totalX = panel.right - totalWidth / 2;
    drawLabel(canvas, 'ALL', Offset(totalX, rowY(0)), color: faint, fontSize: small, fontWeight: FontWeight.w700);
    drawLabel(canvas, '$kCoursePar', Offset(totalX, rowY(1)), color: const Color(0xB3FFFFFF), fontSize: large);
    drawLabel(
      canvas,
      '${game.score}',
      Offset(totalX, rowY(2)),
      color: Colors.white,
      fontSize: large,
      fontWeight: FontWeight.w800,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScorecardPainter oldDelegate) => oldDelegate.sideways != sideways || oldDelegate.game != game;
}

/// The messages over the green: a line at the top for the name of a new hole, "Splash!" and "Lip out!", and a
/// card in the middle for the result of a hole. They are drawn outside the rotated green, so they read the right
/// way up on a wide stage too.
class _BannerPainter extends CustomPainter {
  _BannerPainter(this.game) : super(repaint: game.frame);

  final PuttGame game;

  /// Steps a message stays up.
  static const int _life = 110;

  @override
  void paint(Canvas canvas, Size size) {
    final int age = game.bannerAge;
    if (age >= _life || game.bannerTitle.isEmpty) return;
    // In quickly, out slowly.
    final double alpha = age < 8 ? age / 8 : (age > _life - 30 ? (_life - age) / 30 : 1);
    final Color panel = const Color(0xFF0B0C14).withValues(alpha: 0.8 * alpha);
    final Color soft = Colors.white.withValues(alpha: 0.8 * alpha);

    if (game.bannerIsResult) {
      final Offset centre = Offset(size.width / 2, size.height * 0.46 - 6 * Curves.easeOut.transform(alpha));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: centre, width: 236, height: 70), const Radius.circular(16)),
        Paint()..color = panel,
      );
      drawLabel(
        canvas,
        game.bannerTitle,
        centre - const Offset(0, 11),
        color: _accent.withValues(alpha: alpha),
        fontSize: 25,
        fontWeight: FontWeight.w800,
      );
      drawLabel(canvas, game.bannerDetail, centre + const Offset(0, 17), color: soft, fontSize: 12.5);
      return;
    }

    // One line, as wide as its text.
    final TextPainter line = TextPainter(
      text: TextSpan(
        style: TextStyle(fontFamily: kSceneFont, fontSize: 12.5, color: soft),
        children: <TextSpan>[
          TextSpan(
            text: game.bannerTitle,
            style: TextStyle(color: _accent.withValues(alpha: alpha), fontWeight: FontWeight.w800),
          ),
          TextSpan(text: '   ${game.bannerDetail}'),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final Rect pill = Rect.fromCenter(
      center: Offset(size.width / 2, 20),
      width: line.width + 28,
      height: line.height + 12,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2)), Paint()..color = panel);
    line.paint(canvas, pill.center - Offset(line.width / 2, line.height / 2));
    line.dispose();
  }

  @override
  bool shouldRepaint(_BannerPainter oldDelegate) => oldDelegate.game != game;
}
