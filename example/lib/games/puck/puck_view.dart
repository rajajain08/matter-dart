import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'puck_game.dart';
import 'puck_table.dart';

/// The playfield of [PuckGame]: the table, drawn to fill the stage, with the player's mallet following the pointer.
class PuckStage extends StatelessWidget {
  const PuckStage({super.key, required this.game});

  final PuckGame game;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final TableView view = TableView(constraints.biggest);
        // The game needs it for one thing only: which way the arrow keys point.
        game.landscape = view.landscape;
        void aim(PointerEvent event) => game.aimAt(view.toWorld(event.localPosition));

        // A finger on the glass and a mouse that merely moves both steer the mallet.
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: aim,
          onPointerMove: aim,
          onPointerHover: aim,
          child: PhysicsView(
            engine: game.engine,
            running: game.isRunning,
            enableDrag: false,
            onBeforeUpdate: game.beforeStep,
            onTick: game.afterFrame,
            // The table is drawn by hand, so that it can be turned to suit the stage. (The view's own world
            // rectangle then goes unused: [TableView] does the fitting.)
            painterBuilder: (engine, repaint) => TablePainter(game),
            worldWidth: PuckTable.width,
            worldHeight: PuckTable.length,
          ),
        );
      },
    );
  }
}

/// How the table is laid on a stage of [size]: upright with the player at the bottom when the stage is taller
/// than it is wide, and turned a quarter, with the player on the left, when it is wider. The world itself never
/// changes; only this mapping does.
///
/// The surface is made as large as the stage allows with a rail of [rail] units all round it. Whatever room that
/// leaves along the table or across it goes to thicker rails ([endRail], [sideRail]), so that the table fills a
/// stage that is not of its own shape.
///
/// ```dart
/// final view = TableView(size);
/// final Vector point = view.toWorld(event.localPosition);
/// view.apply(canvas); // from here on, draw in world coordinates
/// ```
class TableView {
  factory TableView(Size size) {
    final bool landscape = size.width > size.height;
    // The stage as the table sees it: on its side when the table is turned.
    final Size upright = landscape ? size.flipped : size;
    final double scale = math.min(
      upright.width / (PuckTable.width + 2 * rail),
      upright.height / (PuckTable.length + 2 * rail),
    );
    final double sideRail = ((upright.width / scale - PuckTable.width) / 2).clamp(rail, 2 * rail);
    // An end rail is at most as deep as the goal behind it.
    final double endRail = ((upright.height / scale - PuckTable.length) / 2).clamp(rail, PuckTable.goalDepth);
    return TableView._(
      size,
      landscape,
      sideRail,
      endRail,
      WorldTransform.fit(
        size: upright,
        worldWidth: PuckTable.width + 2 * sideRail,
        worldHeight: PuckTable.length + 2 * endRail,
        worldLeft: -sideRail,
        worldTop: -endRail,
        fit: BoxFit.contain,
      ),
    );
  }

  TableView._(this.size, this.landscape, this.sideRail, this.endRail, this._upright);

  /// The least width of the strip that is on show around the surface: the rails, and the mouths of the goals.
  static const double rail = 20;

  final Size size;
  final bool landscape;

  /// How much is on show beside the surface and beyond its ends, in world units.
  final double sideRail;
  final double endRail;

  final WorldTransform _upright;

  /// The world position under the widget position [local].
  Vector toWorld(Offset local) {
    return _upright.toWorld(landscape ? Offset(local.dy, size.width - local.dx) : local);
  }

  /// Makes [canvas] draw in world coordinates.
  void apply(Canvas canvas) {
    if (landscape) {
      // A quarter turn clockwise puts the near end of the table, the player's, on the left.
      canvas.translate(size.width, 0);
      canvas.rotate(math.pi / 2);
    }
    canvas.translate(_upright.offsetX, _upright.offsetY);
    canvas.scale(_upright.scaleX, _upright.scaleY);
  }
}

/// The last few positions of the puck, oldest first, each with the speed it had there. Drawn as the streak
/// behind it.
class PuckTrail {
  static const int capacity = 16;

  final List<TrailPoint> points = <TrailPoint>[];

  /// Adds where the puck is now, dropping the oldest point once the trail is full.
  void add(Vector position, double speed) {
    points.add(TrailPoint(position.x, position.y, speed));
    if (points.length > capacity) points.removeAt(0);
  }

  /// Shortens the trail by its oldest point: called while there is no puck, so that the streak runs out.
  void fade() {
    if (points.isNotEmpty) points.removeAt(0);
  }

  void clear() => points.clear();
}

/// One point of a [PuckTrail].
class TrailPoint {
  const TrailPoint(this.x, this.y, this.speed);

  final double x;
  final double y;
  final double speed;
}

/// Draws the table, the markings, the scores, the puck with its trail, the mallets and the sparks.
class TablePainter extends CustomPainter {
  /// Repaints on every step of [game], whether a `PhysicsView` or `PhysicsGame.advance` made it.
  TablePainter(this.game) : super(repaint: game.frame);

  final PuckGame game;

  static const double _w = PuckTable.width;
  static const double _l = PuckTable.length;
  static const Color _rail = Color(0xFF282A3C);
  static const Color _surface = Color(0xFF191B28);
  static const Color _marking = Color(0x26FFFFFF);
  static const Color _puckColor = Color(0xFFF1F5F9);

  final Paint _fill = Paint();

  // Each half is lit faintly from its own goal, in its owner's colour.
  final Map<Side, Paint> _halves = <Side, Paint>{
    for (final Side side in Side.values)
      side:
          Paint()
            ..shader = ui.Gradient.linear(Offset(0, side.goalY), Offset(0, side.yAt(_l * 0.42)), <Color>[
              _colorOf(side).withValues(alpha: 0.11),
              _colorOf(side).withValues(alpha: 0),
            ]),
  };
  final Paint _line = Paint()..style = PaintingStyle.stroke;
  final Paint _glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);

  static Color _colorOf(Side side) => side == Side.player ? PuckGame.playerColor : PuckGame.machineColor;

  /// The colour of a puck moving at [speed]: cool when slow, amber at half speed, red-hot flat out.
  static Color _heat(double speed) {
    final double t = (speed / PuckTable.fastest).clamp(0.0, 1.0);
    return t < 0.5
        ? Color.lerp(const Color(0xFF7DD3FC), const Color(0xFFFBBF24), t * 2)!
        : Color.lerp(const Color(0xFFFBBF24), const Color(0xFFFF5D5D), t * 2 - 1)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final TableView view = TableView(size);
    canvas.drawColor(kStageColor, BlendMode.srcOver);
    canvas.save();
    view.apply(canvas);
    canvas.translate(game.fx.shakeOffset.dx, game.fx.shakeOffset.dy);

    _paintTable(canvas, view);
    if (!game.preview) _paintScores(canvas, view.landscape);
    _paintTrail(canvas);
    for (final Side side in Side.values) {
      _paintMallet(canvas, side);
    }
    _paintPuck(canvas);
    game.fx.paint(canvas);
    canvas.restore();
  }

  void _paintTable(Canvas canvas, TableView view) {
    // The rails stop a little short of what is on show, so that the table has an edge of its own.
    final double beside = view.sideRail - 4, beyond = view.endRail - 4;
    final RRect surface = RRect.fromLTRBR(0, 0, _w, _l, const Radius.circular(PuckTable.corner));
    canvas.drawRRect(
      RRect.fromLTRBR(
        -beside,
        -beyond,
        _w + beside,
        _l + beyond,
        Radius.circular(PuckTable.corner + math.min(beside, beyond)),
      ),
      _fill..color = _rail,
    );
    canvas.drawRRect(surface, _fill..color = _surface);
    canvas.save();
    canvas.clipRRect(surface);
    for (final Side side in Side.values) {
      canvas.drawRect(Rect.fromLTRB(0, side.yAt(0), _w, side.yAt(_l / 2)), _halves[side]!);
    }
    canvas.restore();
    canvas.drawRRect(
      surface,
      _line
        ..color = const Color(0x40FFFFFF)
        ..strokeWidth = 1.5,
    );

    _line
      ..color = _marking
      ..strokeWidth = 2;
    canvas.drawLine(const Offset(0, _l / 2), const Offset(_w, _l / 2), _line);
    canvas.drawCircle(const Offset(_w / 2, _l / 2), 46, _line);
    canvas.drawCircle(const Offset(_w / 2, _l / 2), 4, _fill..color = _marking);

    for (final Side side in Side.values) {
      final Color color = _colorOf(side);
      final double y = side.goalY;
      // A goal lights up when the puck goes in, and fades with the celebration.
      final double lit = game.lastScorer == side.other ? game.celebration : 0;

      // The crease: a half circle in front of the goal, in its owner's colour.
      canvas.drawArc(
        Rect.fromCircle(center: Offset(_w / 2, y), radius: 80),
        side == Side.machine ? 0 : math.pi,
        math.pi,
        false,
        _line..color = color.withValues(alpha: 0.3),
      );

      // The mouth: a gap in the rail, with the goal line glowing across it.
      final double back = side.yAt(-beyond);
      canvas.drawRect(
        Rect.fromLTRB(PuckTable.postLeft, math.min(y, back), PuckTable.postRight, math.max(y, back)),
        _fill..color = Color.lerp(const Color(0xFF0C0D14), color, lit * 0.85)!,
      );
      const Offset left = Offset(PuckTable.postLeft, 0), right = Offset(PuckTable.postRight, 0);
      canvas.drawLine(
        left.translate(0, y),
        right.translate(0, y),
        _glow
          ..color = color.withValues(alpha: 0.55 + 0.45 * lit)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 + 10 * lit,
      );
      canvas.drawLine(
        left.translate(0, y),
        right.translate(0, y),
        _line
          ..color = Color.lerp(color, Colors.white, lit * 0.7)!
          ..strokeWidth = 3,
      );
    }
  }

  /// Each side's goals, large and faint on its own half. The scorer's number jumps when a goal goes in.
  void _paintScores(Canvas canvas, bool landscape) {
    for (final Side side in Side.values) {
      final int value = side == Side.player ? game.score : game.machineScore;
      final double pop = game.lastScorer == side ? Curves.easeIn.transform(game.celebration) : 0;
      final Color color = Color.lerp(const Color(0x1CFFFFFF), _colorOf(side), pop * 0.9)!;

      canvas.save();
      canvas.translate(_w / 2, side.yAt(_l * 0.29));
      // Text stays the right way up on a table that is on its side.
      if (landscape) canvas.rotate(-math.pi / 2);
      canvas.scale(1 + 0.45 * pop);
      drawLabel(canvas, '$value', Offset.zero, color: color, fontSize: 84, fontWeight: FontWeight.w900);
      canvas.restore();
    }
  }

  /// The streak: one ribbon from the oldest point of the trail to the puck, wider, brighter and hotter towards
  /// the puck. A triangle strip with a colour at every vertex, so that it fades smoothly along its length.
  void _paintTrail(Canvas canvas) {
    final List<TrailPoint> points = game.trail.points;
    final int count = points.length;
    if (count < 2) return;

    final Float32List positions = Float32List(count * 4);
    final Int32List colors = Int32List(count * 2);
    for (int i = 0; i < count; i++) {
      final TrailPoint here = points[i];
      // Across the direction of travel at this point: from the point before it to the one after.
      final TrailPoint before = points[math.max(i - 1, 0)], after = points[math.min(i + 1, count - 1)];
      final double dx = after.x - before.x, dy = after.y - before.y;
      final double length = math.max(math.sqrt(dx * dx + dy * dy), 1e-6);
      final double fresh = (i + 1) / count;
      // Where the puck bounced the ribbon is pinched to a point: its two sides would cross over there.
      final bool bounced = (here.x - before.x) * (after.x - here.x) + (here.y - before.y) * (after.y - here.y) < 0;
      final double half = bounced ? 0 : PuckTable.puckRadius * 0.9 * fresh / length;
      positions[i * 4] = here.x - dy * half;
      positions[i * 4 + 1] = here.y + dx * half;
      positions[i * 4 + 2] = here.x + dy * half;
      positions[i * 4 + 3] = here.y - dx * half;
      colors[i * 2] = colors[i * 2 + 1] = _heat(here.speed).withValues(alpha: 0.55 * fresh * fresh).toARGB32();
    }
    final ui.Vertices ribbon = ui.Vertices.raw(ui.VertexMode.triangleStrip, positions, colors: colors);
    // BlendMode.dst: the colours of the vertices, not the paint's.
    canvas.drawVertices(ribbon, BlendMode.dst, _fill);
    ribbon.dispose();
  }

  void _paintMallet(Canvas canvas, Side side) {
    const double r = PuckTable.malletRadius;
    final Vector at = game.mallet(side).position;
    final Offset centre = Offset(at.x, at.y);
    final Color color = _colorOf(side);
    _glow.style = PaintingStyle.fill;
    canvas.drawCircle(centre, r + 4, _glow..color = color.withValues(alpha: 0.4));
    canvas.drawCircle(centre, r, _fill..color = shade(color, -0.45));
    canvas.drawCircle(
      centre,
      r - 2,
      _line
        ..color = color
        ..strokeWidth = 4,
    );
    canvas.drawCircle(centre, r * 0.42, _fill..color = color);
    canvas.drawCircle(
      centre,
      r * 0.42,
      _line
        ..color = shade(color, 0.5)
        ..strokeWidth = 1.5,
    );
  }

  void _paintPuck(Canvas canvas) {
    final Body? puck = game.puck;
    if (puck == null) return;
    const double r = PuckTable.puckRadius;
    final Offset centre = Offset(puck.position.x, puck.position.y);
    _glow.style = PaintingStyle.fill;
    canvas.drawCircle(centre, r + 4, _glow..color = _heat(puck.speed).withValues(alpha: 0.5));
    canvas.drawCircle(centre, r, _fill..color = _puckColor);
    canvas.drawCircle(
      centre,
      r * 0.55,
      _line
        ..color = const Color(0xFF94A3B8)
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant TablePainter oldDelegate) => true;
}
