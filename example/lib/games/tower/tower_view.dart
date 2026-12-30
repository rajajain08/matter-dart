import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

import '../core/game_kit.dart';
import 'tower_game.dart';
import 'tower_world.dart';

/// The playfield of [TowerGame]: a backdrop, the physics world seen through a camera that climbs with the crane,
/// and the effects on top. A press anywhere lets the block go.
class TowerStage extends StatelessWidget {
  const TowerStage({super.key, required this.game});

  final TowerGame game;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size size = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          // A raw pointer event rather than a tap gesture: the block goes the moment the finger lands.
          onPointerDown: (_) => game.drop(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(child: CustomPaint(painter: _Backdrop(game))),
              // The camera. PhysicsView shows whatever rectangle of the world it is given, so following the crane
              // is a matter of handing it a new `worldTop` after every step.
              ListenableBuilder(
                listenable: game.frame,
                builder: (context, _) {
                  final Rect view = towerView(game, size);
                  return PhysicsView(
                    engine: game.engine,
                    worldLeft: view.left,
                    worldTop: view.top,
                    worldWidth: view.width,
                    worldHeight: view.height,
                    running: game.isRunning,
                    enableDrag: false,
                    // A sleeping block is drawn like any other: here sleep means "counted", not "faded".
                    showSleeping: false,
                    onBeforeUpdate: game.beforeStep,
                    onTick: game.afterFrame,
                    foregroundPainter: _Overlay(game),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The rectangle of the world that a stage of [size] shows right now.
///
/// It hangs from the crane's rail, so it climbs with the tower. A wide stage shows a fixed height and more sky to
/// the sides; a narrow one shows the whole width of the site and more of the tower below. The rectangle always has
/// the shape of the stage, so nothing is letterboxed.
Rect towerView(TowerGame game, Size size) {
  final double aspect = size.isEmpty ? 1 : size.width / size.height;
  // The home page miniature looks closer, so that the blocks are still blocks at thumbnail size.
  double height = game.preview ? 440 : 600;
  double width = height * aspect;
  if (width < _minWidth) {
    width = _minWidth;
    height = width / aspect;
  }
  final Offset shake = game.fx.shakeOffset;
  final double headroom = game.preview ? 34 : _headroom;
  return Rect.fromLTWH(-width / 2 + shake.dx, game.railY - headroom + shake.dy, width, height);
}

/// The swing of the widest block on the longest rope fits in this width.
const double _minWidth = 400;

/// Sky shown above the rail.
const double _headroom = 46;

/// Puts [canvas] into world coordinates for the view of [game] and returns that view.
Rect _enterWorld(Canvas canvas, Size size, TowerGame game) {
  final Rect view = towerView(game, size);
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
  return view;
}

/// Everything behind the bodies: sky, stars, a skyline that sinks as the tower climbs, the building the tower
/// stands on, height marks and the crane's rail.
class _Backdrop extends CustomPainter {
  _Backdrop(this.game) : super(repaint: game.frame);

  final TowerGame game;

  static const Color _far = Color(0xFF1A1C2B);
  static const Color _near = Color(0xFF20233A);
  static const Color _steel = Color(0xFF3B4058);

  /// A fixed skyline, made once: (left edge, width, roof height) of each building, for the far and the near row.
  static final List<List<double>> _skylineFar = _skyline(11, 46, 96);
  static final List<List<double>> _skylineNear = _skyline(23, 58, 120);

  static List<List<double>> _skyline(int seed, double minWidth, double maxWidth) {
    final math.Random random = math.Random(seed);
    final List<List<double>> buildings = <List<double>>[];
    double x = -1000;
    while (x < 1000) {
      final double width = minWidth + random.nextDouble() * (maxWidth - minWidth);
      buildings.add(<double>[x, width, random.nextDouble()]);
      x += width + random.nextDouble() * 14;
    }
    return buildings;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = kStageColor);
    canvas.save();
    final Rect view = _enterWorld(canvas, size, game);
    final double climb = game.climb;

    _paintStars(canvas, view, climb);
    _paintSkyline(canvas, view, _skylineFar, _far, parallax: 0.22, roofs: 150, climb: climb);
    _paintSkyline(canvas, view, _skylineNear, _near, parallax: 0.45, roofs: 260, climb: climb);
    _paintHeightMarks(canvas, view);
    _paintBuilding(canvas, view);
    _paintRail(canvas, view);
    canvas.restore();
  }

  void _paintStars(Canvas canvas, Rect view, double climb) {
    // The higher the tower, the clearer the night.
    final double clarity = (0.25 + climb / 2400).clamp(0.0, 1.0);
    final Paint paint = Paint();
    const double tile = 560;
    for (int i = 0; i < 44; i++) {
      // A cheap hash scatters the stars; they drift down at a tenth of the camera's speed and wrap around.
      final double fx = (i * 0.6180339887) % 1;
      final double fy = (i * 0.7548776662) % 1;
      final double x = view.left + fx * view.width;
      final double y = view.top + (fy * tile + climb * 0.1) % tile;
      if (y > view.bottom) continue;
      paint.color = Color.fromRGBO(255, 255, 255, clarity * (0.25 + 0.5 * ((i * 7) % 5) / 4));
      canvas.drawCircle(Offset(x, y), i % 3 == 0 ? 1.4 : 0.9, paint);
    }
  }

  void _paintSkyline(
    Canvas canvas,
    Rect view,
    List<List<double>> buildings,
    Color color, {
    required double parallax,
    required double roofs,
    required double climb,
  }) {
    // Distant buildings sink more slowly than the camera climbs: that difference is what sells the height. In
    // world coordinates, where the camera is the thing that moves, it means they follow the camera up a little.
    final double horizon = -60 - climb * (1 - parallax);
    if (horizon > view.bottom) return;
    final Paint paint = Paint()..color = color;
    final Paint window = Paint()..color = kTowerAccent.withValues(alpha: 0.16);
    for (final List<double> building in buildings) {
      final double left = building[0], width = building[1];
      if (left + width < view.left || left > view.right) continue;
      final double roof = horizon + building[2] * roofs;
      if (roof > view.bottom) continue;
      canvas.drawRect(Rect.fromLTRB(left, roof, left + width, view.bottom + 4), paint);
      if (game.preview) continue;
      // A few lit windows, always the same ones.
      for (int floor = 0; floor < 5; floor++) {
        final double y = roof + 12 + floor * 22;
        final double x = left + 8 + ((building[2] * 97 + floor * 31) % (width - 16));
        if (y < view.bottom) canvas.drawRect(Rect.fromLTWH(x, y, 5, 7), window);
      }
    }
  }

  /// A tick for every block of height at the left edge, and a line with its number every five.
  void _paintHeightMarks(Canvas canvas, Rect view) {
    final Paint tick = Paint()..color = const Color(0x33FFFFFF);
    final Paint line = Paint()..color = const Color(0x0DFFFFFF);
    final int first = math.max(1, (-view.bottom / TowerSite.blockHeight).ceil());
    final int last = (-view.top / TowerSite.blockHeight).floor();
    for (int blocks = first; blocks <= last; blocks++) {
      final double y = -blocks * TowerSite.blockHeight;
      final bool major = blocks % 5 == 0;
      canvas.drawRect(Rect.fromLTWH(view.left, y - 0.5, major ? 12 : 6, 1), tick);
      if (!major) continue;
      canvas.drawRect(Rect.fromLTWH(view.left + 12, y - 0.5, view.width, 1), line);
      if (!game.preview) {
        drawLabel(
          canvas,
          '$blocks',
          Offset(view.left + 16, y - 8),
          color: const Color(0x80FFFFFF),
          fontSize: 11,
          anchor: Alignment.centerLeft,
        );
      }
    }
  }

  /// The building under the tower. Its body is invisible (see `buildRoof`); this is what the player sees of it.
  void _paintBuilding(Canvas canvas, Rect view) {
    if (view.bottom < 0) return;
    const double half = TowerSite.roofWidth / 2;
    final double bottom = math.min(view.bottom + 4, TowerSite.buildingDepth);
    canvas.drawRect(Rect.fromLTRB(-half, 0, half, bottom), Paint()..color = kTowerWall);

    final Paint lit = Paint()..color = kTowerAccent.withValues(alpha: 0.5);
    final Paint dark = Paint()..color = const Color(0xFF1B1E33);
    const int columns = 5;
    const double pitch = (TowerSite.roofWidth - 24) / columns;
    for (int row = 0; 30 + row * 30 < bottom; row++) {
      for (int column = 0; column < columns; column++) {
        final bool on = (row * 7 + column * 13 + row * column) % 5 < 2;
        canvas.drawRect(
          Rect.fromLTWH(-half + 12 + column * pitch + 3, 30.0 + row * 30, pitch - 6, 14),
          on ? lit : dark,
        );
      }
    }
    // The roof slab, a little wider than the wall, with the landing pad marked in the accent colour.
    canvas.drawRect(const Rect.fromLTRB(-half - 3, 0, half + 3, 9), Paint()..color = _steel);
    canvas.drawRect(const Rect.fromLTRB(-half + 14, 0, half - 14, 2.5), Paint()..color = kTowerAccent);
  }

  /// The rail the trolley runs on: a lattice girder across the whole view.
  void _paintRail(Canvas canvas, Rect view) {
    final double y = game.railY;
    final Paint steel =
        Paint()
          ..color = _steel
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;
    canvas.drawRect(Rect.fromLTRB(view.left, y - 5, view.right, y - 1), Paint()..color = _steel);
    canvas.drawLine(Offset(view.left, y - 19), Offset(view.right, y - 19), steel);
    const double bay = 24;
    final double start = (view.left / bay).floorToDouble() * bay;
    for (double x = start; x < view.right; x += bay) {
      canvas.drawLine(Offset(x, y - 5), Offset(x + bay / 2, y - 19), steel);
      canvas.drawLine(Offset(x + bay / 2, y - 19), Offset(x + bay, y - 5), steel);
    }
  }

  @override
  bool shouldRepaint(_Backdrop oldDelegate) => oldDelegate.game != game;
}

/// Everything in front of the bodies: the crane's small parts, the plumb line under the hanging block, the wind,
/// and the sparks and texts of [GameFx].
class _Overlay extends CustomPainter {
  _Overlay(this.game);

  final TowerGame game;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final Rect view = _enterWorld(canvas, size, game);
    _paintWindows(canvas);
    _paintCrane(canvas);
    _paintPlumbLine(canvas, view);
    _paintGust(canvas, view);
    _paintHint(canvas, view);
    game.fx.paint(canvas);
    canvas.restore();
  }

  /// Until the first block has been let go, says how.
  void _paintHint(Canvas canvas, Rect view) {
    if (game.preview || game.drops > 0) return;
    final Offset at = Offset(view.center.dx, view.bottom - 30);
    final Rect pill = Rect.fromCenter(center: at, width: 226, height: 26);
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, const Radius.circular(13)),
      Paint()..color = const Color(0xD90B0C14),
    );
    drawLabel(canvas, 'Tap, click or press Space to let go', at, color: const Color(0xE6FFFFFF), fontSize: 11.5);
  }

  /// Wheels on the rail, and the hook on the end of the rope. While a block hangs, the rope itself is the
  /// constraint, drawn by PhysicsView; after a drop the empty hook springs back up on a rope drawn here.
  void _paintCrane(Canvas canvas) {
    final Vector at = game.trolley.position;
    final Paint steel = Paint()..color = kRopeColor;
    final Paint hub = Paint()..color = const Color(0xFF1F2937);
    for (final double dx in const <double>[-13, 13]) {
      canvas.drawCircle(Offset(at.x + dx, at.y - 6), 4.5, steel);
      canvas.drawCircle(Offset(at.x + dx, at.y - 6), 1.6, hub);
    }
    final Offset hook = Offset(game.hook.x, game.hook.y);
    if (game.hanging == null) {
      steel
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(at.x, at.y + TowerSite.trolleyHeight / 2), hook, steel);
    }
    canvas.drawCircle(hook, 3.5, steel);
  }

  /// Every block is a storey: a row of windows, dark while the block can still move and lit once it has been
  /// frozen into the tower.
  void _paintWindows(Canvas canvas) {
    final Paint dark = Paint();
    final Paint lit = Paint()..color = const Color(0xFFFFE08A);
    void storey(TowerBlock block) {
      final Body body = block.body;
      final int count = block.width ~/ 20;
      final double pitch = block.width / count;
      dark.color = shade(block.color, -0.5).withValues(alpha: body.render.opacity);
      canvas
        ..save()
        ..translate(body.position.x, body.position.y)
        ..rotate(body.angle);
      for (int i = 0; i < count; i++) {
        final Rect pane = Rect.fromCenter(center: Offset((i - (count - 1) / 2) * pitch, 1), width: 8, height: 13);
        canvas.drawRect(pane, body.isStatic ? lit : dark);
      }
      canvas.restore();
    }

    game.blocks.forEach(storey);
    final TowerBlock? hanging = game.hanging;
    if (hanging != null) storey(hanging);
  }

  /// A dashed line straight down from the hanging block: where it is now, not where it will land. It appears when
  /// the block can be let go, and its foot lights up while the block is over the top of the tower.
  void _paintPlumbLine(Canvas canvas, Rect view) {
    if (game.preview || !game.isLoaded) return;
    final Body block = game.hanging!.body;
    final double x = block.position.x;
    final Bounds top = game.topBody.bounds;
    final bool over = x > top.min.x && x < top.max.x;
    final double from = block.position.y + TowerSite.blockHeight / 2 + 4;
    final double to = over ? game.towerTop : view.bottom;
    final Paint dash = Paint()..color = const Color(0x38FFFFFF);
    for (double y = from; y < to - 3; y += 9) {
      canvas.drawRect(Rect.fromLTWH(x - 0.75, y, 1.5, math.min(4.5, to - 3 - y)), dash);
    }
    if (!over) return;
    final Path foot =
        Path()
          ..moveTo(x - 5, to - 7)
          ..lineTo(x + 5, to - 7)
          ..lineTo(x, to - 1)
          ..close();
    canvas.drawPath(foot, Paint()..color = kTowerAccent.withValues(alpha: 0.9));
  }

  /// Chevrons that announce a gust on the side it comes from, then streaks that fly across while it blows.
  void _paintGust(Canvas canvas, Rect view) {
    final Gust? gust = game.gust;
    if (gust == null) return;
    final double middle = game.railY + 70;
    final Paint paint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5;

    if (gust.strength == 0) {
      // Blink three times during the warning.
      final double blink = 0.35 + 0.65 * math.sin(gust.age / Gust.warning * math.pi * 3).abs();
      paint.color = Color.fromRGBO(147, 197, 253, blink);
      final double edge = gust.direction > 0 ? view.left + 26 : view.right - 26;
      for (int i = 0; i < 3; i++) {
        final double x = edge + gust.direction * i * 11;
        final Path chevron =
            Path()
              ..moveTo(x - gust.direction * 5, middle - 8)
              ..lineTo(x + gust.direction * 3, middle)
              ..lineTo(x - gust.direction * 5, middle + 8);
        canvas.drawPath(chevron, paint);
      }
      if (!game.preview) {
        drawLabel(
          canvas,
          'GUST',
          Offset(edge + gust.direction * 11, middle + 22),
          color: Color.fromRGBO(147, 197, 253, blink),
          fontSize: 11,
          fontWeight: FontWeight.w800,
        );
      }
      return;
    }

    paint
      ..strokeWidth = 1.5
      ..color = Color.fromRGBO(191, 219, 254, 0.5 * gust.strength);
    final double travel = (gust.age - Gust.warning) / Gust.blowing;
    for (int i = 0; i < 7; i++) {
      final double offset = ((i * 0.37 + travel * 1.3) % 1) * (view.width + 120) - 60;
      final double x = gust.direction > 0 ? view.left + offset : view.right - offset;
      final double y = middle - 60 + i * 26;
      canvas.drawLine(Offset(x, y), Offset(x - gust.direction * (28 + (i % 3) * 14), y), paint);
    }
  }

  @override
  bool shouldRepaint(_Overlay oldDelegate) => true;
}
