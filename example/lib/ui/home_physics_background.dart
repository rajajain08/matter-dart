import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

/// The slow rain of translucent shapes behind the home page.
///
/// A `PhysicsView` whose world is exactly as large as the widget, with a
/// floor and two walls just outside the visible area. A new shape drops in
/// every second or so; once there are [maxBodies] the oldest one is removed,
/// so the scene never fills up and never stops moving. It does not react to
/// the pointer and pauses by itself when another page covers it.
class HomePhysicsBackground extends StatefulWidget {
  const HomePhysicsBackground({super.key, this.controller, this.maxBodies = 22});

  final HomePhysicsController? controller;
  final int maxBodies;

  @override
  State<HomePhysicsBackground> createState() => _HomePhysicsBackgroundState();
}

/// Lets widgets elsewhere on the page drop extra shapes into the background.
class HomePhysicsController {
  _HomePhysicsBackgroundState? _state;

  /// Drops [count] shapes from the top at once.
  void spawnBurst({int count = 6}) => _state?._spawnBurst(count);
}

class _HomePhysicsBackgroundState extends State<HomePhysicsBackground> {
  static const List<Color> _palette = <Color>[
    Color(0xFF60A5FA),
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
    Color(0xFFEF4444),
    Color(0xFF06B6D4),
  ];

  /// Seconds of simulated time between automatic drops and between nudges.
  static const double _spawnEvery = 1.3;
  static const double _nudgeEvery = 2.8;

  final math.Random _rng = math.Random(11);
  final List<Body> _shapes = <Body>[];
  static const double _wallThickness = 200;
  static const double _wallLength = 6000;

  Engine? _engine;
  late Body _floor;
  late Body _leftWall;
  late Body _rightWall;
  Size _size = Size.zero;
  double _nextSpawn = 0;
  double _nextNudge = _nudgeEvery;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(covariant HomePhysicsBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      if (identical(oldWidget.controller?._state, this)) oldWidget.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void dispose() {
    if (identical(widget.controller?._state, this)) widget.controller?._state = null;
    super.dispose();
  }

  /// Returns the engine, creating its world for a widget of [size] on first
  /// use and moving the walls when the size changes later.
  Engine _engineFor(Size size) {
    final Engine? current = _engine;
    if (current != null) {
      if (size != _size) _resize(size);
      return current;
    }

    _size = size;
    final engine = Engine(gravity: EngineGravityOptions(scale: 0.0005));
    final wall = BodyOptions(isStatic: true, render: BodyRenderOptions(visible: false));
    _floor = Bodies.rectangle(0, 0, _wallLength, _wallThickness, wall);
    _leftWall = Bodies.rectangle(0, 0, _wallThickness, _wallLength, wall);
    _rightWall = Bodies.rectangle(0, 0, _wallThickness, _wallLength, wall);
    _placeWalls();
    engine.world.add(<Body>[_floor, _leftWall, _rightWall]);

    for (int i = 0; i < math.min(8, widget.maxBodies); i++) {
      _add(engine, _makeShape(dropFromTop: false));
    }
    return _engine = engine;
  }

  /// Puts the floor and side walls just outside the visible area.
  void _placeWalls() {
    _floor.setPosition(Vector(_size.width / 2, _size.height + _wallThickness / 2));
    _leftWall.setPosition(Vector(-_wallThickness / 2, _size.height / 2));
    _rightWall.setPosition(Vector(_size.width + _wallThickness / 2, _size.height / 2));
  }

  /// Follows a window resize (or a phone browser's collapsing toolbar)
  /// without restarting the scene: the walls move and any shape left outside
  /// is pulled back in.
  void _resize(Size size) {
    _size = size;
    _placeWalls();
    for (final shape in _shapes) {
      final double x = shape.position.x.clamp(30.0, math.max(30.0, size.width - 30));
      final double y = math.min(shape.position.y, size.height - 30);
      if (x != shape.position.x || y != shape.position.y) {
        shape.setPosition(Vector(x, y));
        shape.setVelocity(Vector(0, 0));
      }
    }
  }

  Body _makeShape({bool dropFromTop = true}) {
    final double s = 22.0 + _rng.nextDouble() * 34;
    final double x = 40 + _rng.nextDouble() * math.max(1.0, _size.width - 80);
    final double y =
        dropFromTop ? -40 - _rng.nextDouble() * 40 : 80 + _rng.nextDouble() * math.max(1.0, _size.height * 0.5);
    final Color color = _palette[_rng.nextInt(_palette.length)];

    final options = BodyOptions(
      restitution: 0.55 + _rng.nextDouble() * 0.2,
      frictionAir: 0.01,
      friction: 0.1,
      velocity: Vector((_rng.nextDouble() - 0.5) * 3, _rng.nextDouble() * 2),
      angularVelocity: (_rng.nextDouble() - 0.5) * 0.25,
      render: BodyRenderOptions(
        fillStyle: color.withValues(alpha: 0.12),
        strokeStyle: color.withValues(alpha: 0.4),
        lineWidth: 1.2,
      ),
    );
    return switch (_rng.nextInt(3)) {
      0 => Bodies.trapezoid(x, y, s, s, 0.3, options),
      1 => Bodies.polygon(x, y, 5 + _rng.nextInt(2), s * 0.6, options),
      _ => Bodies.rectangle(x, y, s, s * (0.7 + _rng.nextDouble() * 0.6), options),
    };
  }

  void _add(Engine engine, Body shape) {
    _shapes.add(shape);
    engine.world.add(shape);
    // Make room: the oldest shape leaves when the cap is exceeded.
    while (_shapes.length > widget.maxBodies) {
      engine.world.remove(_shapes.removeAt(0));
    }
  }

  void _beforeUpdate(double delta) {
    final Engine? engine = _engine;
    if (engine == null) return;
    final double now = engine.timing.timestamp / 1000;

    if (now >= _nextSpawn) {
      _nextSpawn = now + _spawnEvery;
      _add(engine, _makeShape());
    }

    // A gentle kick now and then keeps the pile from going completely still.
    if (now >= _nextNudge && _shapes.isNotEmpty) {
      _nextNudge = now + _nudgeEvery;
      final Body shape = _shapes[_rng.nextInt(_shapes.length)];
      shape.applyForce(
        shape.position,
        Vector((_rng.nextDouble() - 0.5) * 0.02 * shape.mass, -(0.012 + _rng.nextDouble() * 0.012) * shape.mass),
      );
    }
  }

  void _spawnBurst(int count) {
    final Engine? engine = _engine;
    if (engine == null) return;
    for (int i = 0; i < count; i++) {
      _add(engine, _makeShape());
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Size size = constraints.biggest;
          if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
          return PhysicsView(
            engine: _engineFor(size),
            worldWidth: size.width,
            worldHeight: size.height,
            fit: BoxFit.fill,
            enableDrag: false,
            showSleeping: false,
            onBeforeUpdate: _beforeUpdate,
          );
        },
      ),
    );
  }
}
