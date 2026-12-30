import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'siege_game.dart';
import 'siege_levels.dart';
import 'siege_world.dart';

/// The close view never shows the world larger than this many pixels per world unit. A wide screen shows the
/// whole playfield at a larger scale than that anyway, so only narrow ones zoom.
const double _closeScale = 0.8;

/// On a small screen the stone moves less than the finger: one pixel of drag is never more than this much pull.
const double _maxPullPerPixel = 1 / 0.9;

/// Ground shown under the surface when the screen has no height to spare.
const double _groundStrip = 56;

/// The rectangle of the world that a stage of [size] shows for [camera], shifted by [shake].
///
/// The world is a wide strip and the stage can be any shape, so the rectangle is fitted to the stage rather than
/// the other way round. A wide stage shows the whole playfield at once. A tall one (a phone) shows it all only
/// while the player aims; when the stone flies, `camera.focus` rises and the view closes in on it. Height the
/// scene does not need is shared between the sky, where lobbed stones go, and the ground.
Rect siegeViewport(Size size, SiegeCamera camera, {Offset shake = Offset.zero}) {
  final double aspect = size.width / size.height;
  final double needed = SiegeWorld.groundY + _groundStrip - camera.skyY;
  final double overview = math.max(SiegeWorld.width, needed * aspect);
  final double close = math.min(overview, size.width / _closeScale);
  final double width = lerpDouble(overview, close, camera.focus)!;
  final double height = width / aspect;

  double left = lerpDouble(SiegeWorld.width / 2, camera.lookX, camera.focus)! - width / 2;
  left = width < SiegeWorld.width ? left.clamp(0.0, SiegeWorld.width - width) : (SiegeWorld.width - width) / 2;
  final double top = camera.skyY - (height - needed) * 0.7;
  return Rect.fromLTWH(left + shake.dx, top + shake.dy, width, height);
}

/// The playfield of [SiegeGame]: a `PhysicsView` that steps the engine and paints with a [SiegePainter], under a
/// `Listener` that turns a drag into a pull on the sling.
class SiegeStage extends StatefulWidget {
  const SiegeStage({super.key, required this.game});

  /// The game to show and to pass the player's drags to.
  final SiegeGame game;

  @override
  State<SiegeStage> createState() => _SiegeStageState();
}

/// Keeps track of the one pointer that is pulling the sling.
class _SiegeStageState extends State<SiegeStage> {
  Size _size = Size.zero;

  /// The pointer that holds the stone, where it went down, and the pull the stone had at that moment.
  int? _pointer;
  Offset _pressedAt = Offset.zero;
  Vector _grabbedAt = Vector(0, 0);

  /// World units of pull per pixel of drag.
  double _pullPerPixel = 1;

  SiegeGame get _game => widget.game;

  // A Listener, not a GestureDetector: the stone has to follow the finger from the first pixel, and a pan
  // recogniser only reports a drag once it has travelled some way.
  void _onDown(PointerDownEvent event) {
    if (_pointer != null || !_game.canAim) return;
    _pointer = event.pointer;
    _pressedAt = event.localPosition;
    // Wherever the press lands, it takes hold of the stone where the stone is: no jump.
    _grabbedAt = _game.pull;
    // Fixed for the whole drag, because the camera zooms out when the aim goes high.
    final double pixelsPerUnit = _size.width / siegeViewport(_size, _game.camera).width;
    _pullPerPixel = math.min(1 / pixelsPerUnit, _maxPullPerPixel);
    _game.aim(_grabbedAt);
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (_game.state != SiegeState.aiming) {
      // The level ended under the player's finger.
      _pointer = null;
      return;
    }
    final Offset drag = (event.localPosition - _pressedAt) * _pullPerPixel;
    _game.aim(Vector(_grabbedAt.x + drag.dx, _grabbedAt.y + drag.dy));
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _game.fire();
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _game.cancelAim();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: PhysicsView(
            engine: _game.engine,
            // The painter below chooses what is visible; these only describe the playfield.
            worldWidth: SiegeWorld.width,
            worldHeight: SiegeWorld.groundY,
            running: _game.isRunning,
            enableDrag: false,
            onBeforeUpdate: _game.beforeStep,
            onTick: _game.afterFrame,
            painterBuilder: (engine, repaint) => SiegePainter(_game, repaint),
          ),
        );
      },
    );
  }
}

/// Paints the Siege world: backdrop and sling, the bodies (with the library's own `WorldPainter`), then the
/// glow, the aiming guides and the effects on top.
class SiegePainter extends CustomPainter {
  /// [repaint] is the view's own frame signal. The game's is added to it, so that the picture also follows a game
  /// that is stepped without the view (`PhysicsGame.advance`).
  SiegePainter(this.game, Listenable repaint) : super(repaint: Listenable.merge(<Listenable>[repaint, game.frame]));

  /// The game to paint. Everything is read from it at paint time.
  final SiegeGame game;

  static const Color _groundColor = Color(0xFF1A1C29);
  static const Color _ridgeColor = Color(0xFF181A27);
  static const Color _hardware = Color(0xFF5C627D);

  /// A fixed scatter of stars: x across the world, y as a height above the ground, and a size.
  static final List<(double, double, double)> _stars = () {
    final math.Random random = math.Random(3);
    return <(double, double, double)>[
      for (int i = 0; i < 70; i++)
        (
          -300 + random.nextDouble() * (SiegeWorld.width + 600),
          120 + random.nextDouble() * 1500,
          0.6 + random.nextDouble() * 1.1,
        ),
    ];
  }();

  final Paint _fill = Paint();
  final Paint _line =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Rect view = siegeViewport(size, game.camera, shake: game.fx.shakeOffset);
    final double scale = size.width / view.width;

    canvas.drawRect(Offset.zero & size, _fill..color = kStageColor);
    _inWorld(canvas, view, scale, () {
      _paintBackdrop(canvas, view);
      _paintSling(canvas, front: false);
      _paintGuides(canvas, scale);
      _paintGlow(canvas);
    });

    WorldPainter(
      bodies: game.engine.world.allBodies(),
      worldLeft: view.left,
      worldTop: view.top,
      worldWidth: view.width,
      worldHeight: view.height,
      // Sleeping bodies are drawn like any other: a stronghold at rest should not look faded.
      showSleeping: false,
    ).paint(canvas, size);

    _inWorld(canvas, view, scale, () {
      _paintFacets(canvas);
      _paintSling(canvas, front: true);
      game.fx.paint(canvas);
    });
    if (!game.preview) _paintHud(canvas, size, view, scale);
  }

  /// Runs [draw] with the canvas in world coordinates.
  void _inWorld(Canvas canvas, Rect view, double scale, VoidCallback draw) {
    canvas.save();
    canvas.scale(scale);
    canvas.translate(-view.left, -view.top);
    draw();
    canvas.restore();
  }

  void _paintBackdrop(Canvas canvas, Rect view) {
    const double ground = SiegeWorld.groundY;

    // Stars, fading towards the horizon.
    for (final (double x, double up, double radius) in _stars) {
      final double y = ground - up;
      if (y < view.top || x < view.left || x > view.right) continue;
      _fill.color = Colors.white.withValues(alpha: (0.10 + up / 4000).clamp(0.0, 0.4));
      canvas.drawCircle(Offset(x, y), radius, _fill);
    }

    // A far ridge, so that the horizon is not a ruler line.
    final Path ridge = Path()..moveTo(view.left, ground);
    for (double x = (view.left / 90).floorToDouble() * 90; x <= view.right + 90; x += 90) {
      ridge.lineTo(x, ground - 34 - 26 * math.sin(x * 0.011) - 14 * math.sin(x * 0.037 + 1));
    }
    ridge
      ..lineTo(view.right, ground)
      ..close();
    canvas.drawPath(ridge, _fill..color = _ridgeColor);

    // The ground, down to the bottom of the view, with a lit edge.
    canvas.drawRect(Rect.fromLTRB(view.left, ground, view.right, view.bottom + 1), _fill..color = _groundColor);
    _line
      ..color = const Color(0xFF3A3E57)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(view.left, ground), Offset(view.right, ground), _line);
    _line
      ..color = const Color(0x0DFFFFFF)
      ..strokeWidth = 1;
    for (double depth = 40; ground + depth < view.bottom; depth += 40 + depth * 0.5) {
      canvas.drawLine(Offset(view.left, ground + depth), Offset(view.right, ground + depth), _line);
    }
  }

  /// The post and the two bands of the sling. The far band is painted behind the stone, the near one over it.
  void _paintSling(Canvas canvas, {required bool front}) {
    const double x = Sling.anchorX, y = Sling.anchorY;
    const Offset farProng = Offset(x - 15, y - 12), nearProng = Offset(x + 15, y - 12);

    if (!front) {
      // A forked post, with the waiting stones lined up behind it.
      final Path post =
          Path()
            ..moveTo(x, SiegeWorld.groundY)
            ..lineTo(x, y + 36)
            ..moveTo(farProng.dx, farProng.dy)
            ..quadraticBezierTo(x - 15, y + 26, x, y + 36)
            ..quadraticBezierTo(x + 15, y + 26, nearProng.dx, nearProng.dy);
      _line
        ..color = _hardware
        ..strokeWidth = 7;
      canvas.drawPath(post, _line);

      final int waiting = game.stones - (game.state == SiegeState.loaded || game.state == SiegeState.aiming ? 1 : 0);
      for (int i = 0; i < waiting; i++) {
        final Offset at = Offset(x - 36 - i * 24, SiegeWorld.groundY - 10);
        canvas.drawCircle(at, 10, _fill..color = shade(SiegeWorld.stoneColor, -0.45));
        _line
          ..color = shade(SiegeWorld.stoneColor, -0.1)
          ..strokeWidth = 1;
        canvas.drawCircle(at, 10, _line);
      }
    }

    final Body? stone = game.stone;
    _line
      ..color = shade(SiegeWorld.stoneColor, front ? 0.3 : -0.3)
      ..strokeWidth = 3;
    if (stone != null && game.isStoneAttached) {
      canvas.drawLine(front ? nearProng : farProng, stone.position.toOffset(), _line);
    } else if (!front) {
      // Nothing in the sling: the band hangs slack between the prongs.
      final Path slack =
          Path()
            ..moveTo(farProng.dx, farProng.dy)
            ..quadraticBezierTo(x, y + 12, nearProng.dx, nearProng.dy);
      canvas.drawPath(slack, _line);
    }
  }

  /// The path of the last stone and, while aiming, the pull as an arrow and the dotted start of the flight it
  /// would give.
  void _paintGuides(Canvas canvas, double scale) {
    // Dots keep a readable size on a small screen.
    final double dot = math.max(2.4, 1.6 / scale);

    final List<Vector> trail = game.trail;
    _fill.color = Colors.white.withValues(alpha: 0.14);
    for (int i = 0; i < trail.length; i += 2) {
      canvas.drawCircle(trail[i].toOffset(), dot * 0.6, _fill);
    }

    final List<Vector> arc = game.predictedArc;
    if (arc.isEmpty) return;
    for (int i = 1; i < arc.length; i += 2) {
      final double fade = 1 - i / arc.length;
      _fill.color = Colors.white.withValues(alpha: 0.2 + 0.7 * fade);
      canvas.drawCircle(arc[i].toOffset(), dot * (0.6 + 0.4 * fade), _fill);
    }

    // The pull, turned round: an arrow from the anchor in the direction of the shot, as long as the draw is hard.
    final Vector pull = game.pull;
    final double length = pull.magnitude();
    final Offset direction = Offset(-pull.x / length, -pull.y / length);
    const Offset anchor = Offset(Sling.anchorX, Sling.anchorY);
    final Offset tip = anchor + direction * (14 + length * 0.45);
    final Offset side = Offset(-direction.dy, direction.dx);
    _line
      ..color = SiegeWorld.stoneColor.withValues(alpha: 0.9)
      ..strokeWidth = math.max(2, 1.4 / scale);
    canvas.drawLine(anchor, tip, _line);
    canvas.drawLine(tip, tip - direction * 8 + side * 5, _line);
    canvas.drawLine(tip, tip - direction * 8 - side * 5, _line);
  }

  void _paintGlow(Canvas canvas) {
    final double pulse = 0.5 + 0.5 * math.sin(game.levelAge * 0.07);
    for (final Crystal crystal in game.crystals) {
      final Offset at = crystal.body.position.toOffset();
      final double opacity = crystal.body.render.opacity;
      _fill.color = SiegeWorld.crystalColor.withValues(alpha: (0.05 + 0.03 * pulse) * opacity);
      canvas.drawCircle(at, 34 + 4 * pulse, _fill);
      _fill.color = SiegeWorld.crystalColor.withValues(alpha: 0.10 * opacity);
      canvas.drawCircle(at, 22, _fill);
    }
  }

  /// A ridge line and a glint on every crystal, turning with it.
  void _paintFacets(Canvas canvas) {
    for (final Crystal crystal in game.crystals) {
      final Body body = crystal.body;
      canvas.save();
      canvas.translate(body.position.x, body.position.y);
      canvas.rotate(body.angle);
      // In the crystal's own frame: from the tip down to the base, and a short one across the left face.
      _line
        ..color = Colors.white.withValues(alpha: 0.55 * body.render.opacity)
        ..strokeWidth = 1;
      canvas.drawLine(const Offset(0, -15), const Offset(-3, 14), _line);
      canvas.drawLine(const Offset(-9.5, -4), const Offset(-3, 2), _line);
      canvas.restore();
    }
  }

  /// Text in screen pixels, so that it is the same size on every screen.
  void _paintHud(Canvas canvas, Size size, Rect view, double scale) {
    final Offset banner = Offset(size.width / 2, math.max(34, size.height * 0.11));
    final int age = game.levelAge;
    if (game.isCleared) {
      final int spare = game.stones;
      _paintBanner(
        canvas,
        banner,
        game.level + 1 == siegeLevels.length ? 'THE LAST STRONGHOLD HAS FALLEN' : 'STRONGHOLD CLEARED',
        spare == 0 ? 'With the last stone' : '+${spare * SiegeGame.stoneBonus} for $spare unused',
        1,
      );
    } else if (age < 190) {
      // The level's name, for its first three seconds.
      _paintBanner(
        canvas,
        banner,
        'STRONGHOLD ${game.level + 1} OF ${siegeLevels.length}',
        siegeLevels[game.level].name,
        (age < 20 ? age / 20 : (190 - age) / 40).clamp(0.0, 1.0),
      );
    }

    final double groundLine = (SiegeWorld.groundY - view.top) * scale;
    if (game.state == SiegeState.aiming && game.predictedArc.isNotEmpty) {
      // Angle and power under the sling: what the arrow keys change.
      drawLabel(
        canvas,
        '${game.aimAngle.round()}°  ·  ${(game.aimPower * 100).round()}%',
        Offset((Sling.anchorX - view.left) * scale, groundLine + 22),
        color: Colors.white.withValues(alpha: 0.85),
        fontSize: 13,
        fontWeight: FontWeight.w700,
      );
    } else if (game.state == SiegeState.loaded && game.level == 0 && game.stones == siegeLevels[0].stones) {
      // Before the very first shot.
      drawLabel(
        canvas,
        'Drag anywhere to pull the stone back, let go to fire',
        Offset(size.width / 2, math.min(groundLine + 24, size.height - 14)),
        color: Colors.white.withValues(alpha: 0.55),
        fontSize: size.width < 500 ? 11.5 : 13,
      );
    }
  }

  void _paintBanner(Canvas canvas, Offset at, String small, String large, double alpha) {
    drawLabel(
      canvas,
      small,
      at,
      color: SiegeWorld.stoneColor.withValues(alpha: alpha),
      fontSize: 11,
      fontWeight: FontWeight.w800,
    );
    drawLabel(
      canvas,
      large,
      at + const Offset(0, 23),
      color: Colors.white.withValues(alpha: alpha),
      fontSize: 22,
      fontWeight: FontWeight.w800,
    );
  }

  @override
  bool shouldRepaint(SiegePainter oldDelegate) => true;
}
