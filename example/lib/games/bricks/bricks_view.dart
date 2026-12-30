import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'bricks_game.dart';
import 'bricks_world.dart';

/// The playfield of [BricksGame]: it tells the game the shape of the stage, turns the pointer into paddle moves
/// and draws the world with [BricksPainter].
class BricksStage extends StatefulWidget {
  const BricksStage({super.key, required this.game});

  final BricksGame game;

  @override
  State<BricksStage> createState() => _BricksStageState();
}

class _BricksStageState extends State<BricksStage> {
  Offset? _pressedAt;

  @override
  Widget build(BuildContext context) {
    final BricksGame game = widget.game;
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size size = constraints.biggest;
        if (size.isFinite && !size.isEmpty) game.fitStage(size.aspectRatio);
        final BricksField field = game.field;

        final Widget view = PhysicsView(
          engine: game.engine,
          worldWidth: field.width,
          worldHeight: field.height,
          running: game.isRunning,
          enableDrag: false,
          onBeforeUpdate: game.beforeStep,
          onTick: game.afterFrame,
          painterBuilder: (engine, repaint) => BricksPainter(game, Listenable.merge(<Listenable>[repaint, game.frame])),
        );
        if (game.preview) return view;

        // Raw pointer events, not gestures: the paddle follows on the same frame, with no drag threshold, and a
        // mouse steers it just by hovering.
        final WorldTransform toWorld = WorldTransform.fit(
          size: size,
          worldWidth: field.width,
          worldHeight: field.height,
          fit: BoxFit.contain,
        );
        void follow(PointerEvent event) => game.movePaddleTo(toWorld.toWorld(event.localPosition).x);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerHover: follow,
          onPointerMove: follow,
          onPointerDown: (event) {
            _pressedAt = event.localPosition;
            follow(event);
          },
          onPointerUp: (event) {
            // A press that went nowhere is a tap, and a tap launches the ball.
            final Offset? pressedAt = _pressedAt;
            _pressedAt = null;
            if (pressedAt != null && (event.localPosition - pressedAt).distance < 12) game.launch();
          },
          child: view,
        );
      },
    );
  }
}

/// Draws the game from the bodies of its engine: every position, angle and size on screen is read from a body.
class BricksPainter extends CustomPainter {
  BricksPainter(this.game, Listenable repaint) : super(repaint: repaint);

  final BricksGame game;

  static const Color _accent = Color(0xFFC084FC);
  static const Color _wallColor = Color(0xFF1E2030);
  static const Color _ink = Color(0xFF14151F);
  static const Color _danger = Color(0xFFF87171);
  static const Radius _brickCorner = Radius.circular(2.5);

  final Paint _fill = Paint();
  final Paint _line =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
  final Paint _glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

  // The background grid, worked out on the first paint. (A painter lives until the stage is next rebuilt.)
  Float32List? _dots;

  @override
  void paint(Canvas canvas, Size size) {
    final BricksField field = game.field;
    final WorldTransform view = WorldTransform.fit(
      size: size,
      worldWidth: field.width,
      worldHeight: field.height,
      fit: BoxFit.contain,
    );
    canvas.drawRect(Offset.zero & size, _fill..color = kStageColor);
    canvas.save();
    canvas.translate(view.offsetX, view.offsetY);
    canvas.scale(view.scaleX, view.scaleY);
    // From here on the canvas is in world units. The shake moves the whole world, walls included.
    canvas.translate(game.fx.shakeOffset.dx, game.fx.shakeOffset.dy);

    _paintField(canvas, field);
    // Rubble first: it drops out of the wall behind the bricks that are still standing.
    for (final Brick brick in game.rubble) {
      _paintBrick(canvas, brick, field.brickWidth);
    }
    for (final Brick brick in game.wall) {
      _paintBrick(canvas, brick, field.brickWidth);
    }
    for (final Capsule capsule in game.capsules) {
      _paintCapsule(canvas, capsule);
    }
    _paintPaddle(canvas, field);
    for (final BrickBall ball in game.balls) {
      _paintTrail(canvas, ball);
      _paintBall(canvas, ball.body.position.toOffset(), lit: !ball.isOut);
    }
    if (game.isServing) _paintBall(canvas, game.servePosition.toOffset());
    game.fx.paint(canvas);
    if (!game.preview) _paintReadouts(canvas, field);
    canvas.restore();
  }

  /// The three walls, and a faint grid of dots that gives the dark field some depth.
  void _paintField(Canvas canvas, BricksField field) {
    const double depth = BricksField.wallDepth;
    final double bottom = field.height + depth;
    _line
      ..color = const Color(0x12FFFFFF)
      ..strokeWidth = 1.6;
    canvas.drawRawPoints(PointMode.points, _dots ??= _dotGrid(field), _line);

    _fill.color = _wallColor;
    canvas.drawRect(Rect.fromLTRB(-depth, -depth, field.width + depth, field.left), _fill);
    canvas.drawRect(Rect.fromLTRB(-depth, -depth, field.left, bottom), _fill);
    canvas.drawRect(Rect.fromLTRB(field.right, -depth, field.width + depth, bottom), _fill);
    // A bright inner edge, so the ball visibly has something to bounce off.
    _line
      ..color = _accent.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    final Path edge =
        Path()
          ..moveTo(field.left, bottom)
          ..lineTo(field.left, field.left)
          ..lineTo(field.right, field.left)
          ..lineTo(field.right, bottom);
    canvas.drawPath(edge, _line);
  }

  void _paintBrick(Canvas canvas, Brick brick, double width) {
    const double height = BricksField.brickHeight;
    final Body body = brick.body;
    final double halfWidth = width / 2;
    const double halfHeight = height / 2;
    // Rubble fades as it crumbles.
    final double alpha = (brick.crumbleIn / 0.4).clamp(0.0, 1.0);

    canvas.save();
    canvas.translate(body.position.x, body.position.y);
    if (body.angle != 0) canvas.rotate(body.angle);

    Color color = brick.kind.color;
    if (brick.isLoose) color = shade(color, brick.isSpent ? -0.7 : -0.4);
    if (brick.flash > 0) color = Color.lerp(color, Colors.white, 0.85 * brick.flash / Brick.flashSeconds)!;
    final RRect shape = RRect.fromLTRBR(-halfWidth, -halfHeight, halfWidth, halfHeight, _brickCorner);
    canvas.drawRRect(shape, _fill..color = color.withValues(alpha: alpha));

    // A lit top edge on the bricks of the wall, an outline on rubble.
    _line.strokeWidth = 1;
    if (brick.isLoose) {
      canvas.drawRRect(
        shape,
        _line..color = shade(brick.kind.color, brick.isSpent ? -0.3 : 0.15).withValues(alpha: alpha),
      );
    } else {
      _line.color = Colors.white.withValues(alpha: 0.38);
      canvas.drawLine(Offset(-halfWidth + 2.5, -halfHeight + 1.5), Offset(halfWidth - 2.5, -halfHeight + 1.5), _line);
    }

    if (brick.kind == BrickKind.steel) {
      // Rivets: this one is not coming loose.
      _fill.color = shade(color, 0.45);
      canvas.drawCircle(Offset(-halfWidth + 4.5, 0), 1.4, _fill);
      canvas.drawCircle(Offset(halfWidth - 4.5, 0), 1.4, _fill);
    }

    // One crack per hit taken. Mirrored on every other brick, so that a damaged wall does not look stamped.
    final int cracks = brick.damage;
    if (cracks > 0) {
      final double flip = body.id.isEven ? 1 : -1;
      _line
        ..color = _ink.withValues(alpha: 0.75 * alpha)
        ..strokeWidth = 1.1;
      final Path path = Path();
      void crack(double from, List<double> turns) {
        path.moveTo(flip * from * width, -halfHeight);
        for (int i = 0; i < turns.length; i += 2) {
          path.lineTo(flip * turns[i] * width, turns[i + 1] * height);
        }
      }

      crack(-0.2, const <double>[-0.1, -0.12, -0.25, 0.14, -0.14, 0.5]);
      if (cracks > 1) crack(0.24, const <double>[0.12, -0.05, 0.27, 0.2, 0.16, 0.5]);
      if (cracks > 2) crack(0.02, const <double>[0.07, -0.2, -0.03, 0.08, 0.05, 0.5]);
      canvas.drawPath(path, _line);
    }

    // The light of a brick that hides a capsule.
    final CapsuleKind? capsule = brick.capsule;
    if (capsule != null && !brick.isLoose) {
      final double pulse = 0.5 + 0.5 * math.sin(game.elapsed * 5 + body.id);
      canvas.drawCircle(Offset.zero, 3.6 + pulse, _glow..color = Colors.white.withValues(alpha: 0.55));
      canvas.drawCircle(Offset.zero, 2.2, _fill..color = Colors.white);
    }
    canvas.restore();
  }

  void _paintCapsule(Canvas canvas, Capsule capsule) {
    final Vector at = capsule.body.position;
    final Color color = capsule.kind.color;
    final double pulse = 0.5 + 0.5 * math.sin(game.elapsed * 7 + capsule.body.id);
    final RRect shape = RRect.fromRectAndRadius(
      Rect.fromCenter(center: at.toOffset(), width: BricksField.capsuleWidth, height: BricksField.capsuleHeight),
      const Radius.circular(BricksField.capsuleHeight / 2),
    );
    canvas.drawRRect(shape.inflate(2.5 + 2.5 * pulse), _glow..color = color.withValues(alpha: 0.4 + 0.3 * pulse));
    canvas.drawRRect(shape, _fill..color = color);
    canvas.drawRRect(
      shape.deflate(1),
      _line
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    if (!game.preview) {
      drawLabel(canvas, capsule.kind.letter, at.toOffset(), color: _ink, fontSize: 8.5, fontWeight: FontWeight.w900);
    }
  }

  void _paintPaddle(Canvas canvas, BricksField field) {
    final Body paddle = game.paddle;
    final double flash = game.paddleFlash;
    final bool wide = game.effectLeft(CapsuleKind.wide) > 0;
    final Color body = Color.lerp(const Color(0xFFEDE9FE), _danger, flash)!;
    final Color aura = Color.lerp(wide ? CapsuleKind.wide.color : _accent, _danger, flash)!;
    final RRect shape = RRect.fromRectAndRadius(
      Rect.fromCenter(center: paddle.position.toOffset(), width: game.paddleWidth, height: BricksField.paddleHeight),
      const Radius.circular(BricksField.paddleHeight / 2),
    );
    canvas.drawRRect(shape.inflate(2), _glow..color = aura.withValues(alpha: 0.55));
    canvas.drawRRect(shape, _fill..color = body);
    canvas.drawRRect(
      shape.deflate(2.5),
      _line
        ..color = aura.withValues(alpha: 0.9)
        ..strokeWidth = 1.5,
    );

    // One notch for every piece of rubble that has taken a bite out of it.
    final int chips = game.chips;
    _fill.color = kStageColor;
    for (int i = 0; i < chips; i++) {
      final double x = paddle.position.x + (i - (chips - 1) / 2) * 9;
      final Path notch =
          Path()
            ..moveTo(x - 2.5, field.paddleTop - 0.5)
            ..lineTo(x + 2.5, field.paddleTop - 0.5)
            ..lineTo(x, field.paddleTop + 4.5)
            ..close();
      canvas.drawPath(notch, _fill);
    }
  }

  void _paintTrail(Canvas canvas, BrickBall ball) {
    final Color color = _ballColor;
    final int length = ball.trail.length;
    for (int i = 0; i < length; i++) {
      final double age = (i + 1) / (length + 1);
      _fill.color = color.withValues(alpha: 0.3 * age);
      canvas.drawCircle(ball.trail[i], BricksField.ballRadius * (0.35 + 0.55 * age), _fill);
    }
  }

  /// A heavy ball glows in the colour of its capsule.
  Color get _ballColor => game.effectLeft(CapsuleKind.heavy) > 0 ? CapsuleKind.heavy.color : _accent;

  /// A ball. One that is out has lost its glow ([lit] false).
  void _paintBall(Canvas canvas, Offset at, {bool lit = true}) {
    final bool heavy = game.effectLeft(CapsuleKind.heavy) > 0;
    final Color color = _ballColor;
    if (!lit) {
      canvas.drawCircle(at, BricksField.ballRadius, _fill..color = shade(color, -0.5));
      return;
    }
    canvas.drawCircle(at, BricksField.ballRadius + (heavy ? 5 : 3), _glow..color = color.withValues(alpha: 0.7));
    canvas.drawCircle(at, BricksField.ballRadius, _fill..color = heavy ? shade(color, 0.35) : Colors.white);
    canvas.drawCircle(
      at,
      BricksField.ballRadius - 0.75,
      _line
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  /// What is written on the field: the name of the level, the prompt to launch, the capsules at work with the time
  /// they have left, and the lives.
  void _paintReadouts(Canvas canvas, BricksField field) {
    final double middle = (field.brickTop + game.currentLevel.rows.length * BricksField.rowPitch + field.paddleTop) / 2;

    final double banner = game.bannerLeft;
    if (banner > 0) {
      final double alpha = (banner / 0.5).clamp(0.0, 1.0);
      drawLabel(
        canvas,
        'LEVEL ${game.level}',
        Offset(field.centre, middle - 8),
        color: Colors.white.withValues(alpha: 0.9 * alpha),
        fontSize: 17,
        fontWeight: FontWeight.w800,
      );
      drawLabel(
        canvas,
        game.currentLevel.name,
        Offset(field.centre, middle + 10),
        color: _accent.withValues(alpha: 0.9 * alpha),
        fontSize: 11,
      );
    }

    if (game.isServing && game.phase == GamePhase.playing && !game.autoplay) {
      final double pulse = 0.5 + 0.5 * math.sin(game.elapsed * 4);
      drawLabel(
        canvas,
        'Tap or press Space to launch',
        Offset(field.centre, field.paddleTop - 34),
        color: Colors.white.withValues(alpha: 0.45 + 0.35 * pulse),
        fontSize: 10.5,
      );
    }

    // Capsules at work, bottom left: a badge, a bar that runs down, and the seconds left.
    final double base = field.height - 10;
    double x = field.left + 9;
    for (final CapsuleKind kind in CapsuleKind.values) {
      final double left = game.effectLeft(kind);
      if (left <= 0) continue;
      canvas.drawCircle(Offset(x, base), 5.5, _fill..color = kind.color);
      drawLabel(canvas, kind.letter, Offset(x, base), color: _ink, fontSize: 7.5, fontWeight: FontWeight.w900);
      final Rect bar = Rect.fromLTWH(x + 9, base - 2, 28, 4);
      canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(2)), _fill..color = const Color(0x26FFFFFF));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bar.left, bar.top, bar.width * left / kind.seconds, bar.height),
          const Radius.circular(2),
        ),
        _fill..color = kind.color,
      );
      drawLabel(
        canvas,
        '${left.ceil()}s',
        Offset(bar.right + 4, base),
        color: Colors.white.withValues(alpha: 0.8),
        fontSize: 8.5,
        anchor: Alignment.centerLeft,
      );
      x += 72;
    }

    // Lives, bottom right: a dot for each ball in hand, a ring for each one lost.
    for (int i = 0; i < BricksGame.startLives; i++) {
      final Offset at = Offset(field.right - 9 - i * 11, base);
      if (i < game.lives) {
        canvas.drawCircle(at, 3.2, _fill..color = const Color(0xFFEDE9FE));
      } else {
        canvas.drawCircle(
          at,
          2.8,
          _line
            ..color = const Color(0x4DFFFFFF)
            ..strokeWidth = 1,
        );
      }
    }
  }

  /// The points of the background grid: one per brick pitch, centred on the field.
  static Float32List _dotGrid(BricksField field) {
    const double pitch = 32;
    final int columns = (field.right - field.left) ~/ pitch;
    final int rows = (field.height - field.left) ~/ pitch;
    final double x0 = field.centre - (columns - 1) * pitch / 2;
    final Float32List points = Float32List(columns * rows * 2);
    for (int row = 0; row < rows; row++) {
      for (int column = 0; column < columns; column++) {
        final int at = (row * columns + column) * 2;
        points[at] = x0 + column * pitch;
        points[at + 1] = field.left + pitch * (row + 0.5);
      }
    }
    return points;
  }

  @override
  bool shouldRepaint(covariant BricksPainter oldDelegate) => true;
}
