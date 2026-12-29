import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:matter_dart/matter_dart.dart';

import '../../core/scene_kit.dart';

/// The eye candy the games share: sparks, floating score texts and screen shake.
///
/// None of it touches the simulation. Feed it from collision events, call [update] once per step and [paint] from
/// a painter whose canvas is in world coordinates:
///
/// ```dart
/// engine.onCollisionStart((pairs) {
///   for (final pair in pairs) {
///     fx.burst(pair.collision.supports.first, accent);
///   }
/// });
/// ```
class GameFx {
  GameFx({int seed = 1, this.gravity = 0.05}) : _rng = math.Random(seed);

  /// How fast sparks are pulled down the screen, in world units per step squared. Pass 0 for a game seen from
  /// above, where "down" means nothing.
  final double gravity;

  // Its own generator: effects must not disturb the game's random numbers.
  final math.Random _rng;
  final List<_Spark> _sparks = <_Spark>[];
  final List<_Popup> _popups = <_Popup>[];
  double _shake = 0;
  Offset _shakeOffset = Offset.zero;

  /// How far to shift the camera this frame, in world units. Zero when nothing is shaking.
  Offset get shakeOffset => _shakeOffset;

  /// Whether anything is still animating.
  bool get isBusy => _sparks.isNotEmpty || _popups.isNotEmpty || _shake > 0;

  /// The mean height of the live sparks, for tests of [gravity]. 0 when there are none.
  @visibleForTesting
  double get debugMeanSparkY {
    if (_sparks.isEmpty) return 0;
    double sum = 0;
    for (final _Spark spark in _sparks) {
      sum += spark.y;
    }
    return sum / _sparks.length;
  }

  /// Throws [count] sparks of [color] out of [at]. [speed] is in world units per step, [life] in seconds.
  void burst(Vector at, Color color, {int count = 10, double speed = 3, double life = 0.5, double size = 2.5}) {
    for (int i = 0; i < count; i++) {
      final double angle = _rng.nextDouble() * math.pi * 2;
      final double velocity = speed * (0.35 + _rng.nextDouble() * 0.65);
      _sparks.add(
        _Spark(
          x: at.x,
          y: at.y,
          vx: math.cos(angle) * velocity,
          vy: math.sin(angle) * velocity,
          life: life * (0.6 + _rng.nextDouble() * 0.4),
          size: size * (0.6 + _rng.nextDouble() * 0.8),
          color: color,
        ),
      );
    }
    // Never let a busy scene pile up thousands of sparks.
    if (_sparks.length > 400) _sparks.removeRange(0, _sparks.length - 400);
  }

  /// Shows [text] at [at] and lets it float up and fade: "+100", "Perfect!".
  void popup(Vector at, String text, {Color color = const Color(0xFFFFFFFF), double fontSize = 16}) {
    _popups.add(_Popup(x: at.x, y: at.y, text: text, color: color, fontSize: fontSize));
    if (_popups.length > 24) _popups.removeAt(0);
  }

  /// Shakes the camera; [amount] is the largest offset in world units. A stronger shake replaces a weaker one.
  void shake(double amount) => _shake = math.max(_shake, amount);

  /// Removes everything at once (on restart).
  void clear() {
    _sparks.clear();
    _popups.clear();
    _shake = 0;
    _shakeOffset = Offset.zero;
  }

  /// Advances the effects by [delta] milliseconds.
  void update(double delta) {
    final double seconds = delta / 1000;
    final double steps = delta / (1000 / 60);

    for (int i = _sparks.length - 1; i >= 0; i--) {
      final _Spark spark = _sparks[i];
      spark.age += seconds;
      if (spark.age >= spark.life) {
        _sparks.removeAt(i);
        continue;
      }
      spark.x += spark.vx * steps;
      spark.y += spark.vy * steps;
      spark.vx *= 0.94;
      spark.vy = spark.vy * 0.94 + gravity * steps;
    }

    for (int i = _popups.length - 1; i >= 0; i--) {
      final _Popup popup = _popups[i];
      popup.age += seconds;
      if (popup.age >= _Popup.life) {
        _popups.removeAt(i);
        continue;
      }
      popup.y -= 0.6 * steps;
    }

    if (_shake > 0) {
      _shakeOffset = Offset((_rng.nextDouble() * 2 - 1) * _shake, (_rng.nextDouble() * 2 - 1) * _shake);
      _shake *= math.pow(0.86, steps).toDouble();
      if (_shake < 0.15) {
        _shake = 0;
        _shakeOffset = Offset.zero;
      }
    }
  }

  /// Draws the sparks and texts. [canvas] must be in world coordinates.
  ///
  /// On a canvas that has been turned (a table drawn sideways on a wide screen), pass the angle the canvas was
  /// turned by as [canvasRotation], in radians, and the texts are turned back so that they stay upright.
  void paint(Canvas canvas, {double canvasRotation = 0}) {
    final Paint paint = Paint();
    for (final _Spark spark in _sparks) {
      final double left = 1 - spark.age / spark.life;
      paint.color = spark.color.withValues(alpha: left.clamp(0.0, 1.0));
      canvas.drawCircle(Offset(spark.x, spark.y), spark.size * (0.4 + 0.6 * left), paint);
    }
    for (final _Popup popup in _popups) {
      final double t = popup.age / _Popup.life;
      // Pop in quickly, hold, fade out over the last third.
      final double alpha = t < 0.66 ? 1 : 1 - (t - 0.66) / 0.34;
      // Drawn at the origin of a canvas moved to the popup, so that it can be turned about its own centre.
      canvas.save();
      canvas.translate(popup.x, popup.y);
      if (canvasRotation != 0) canvas.rotate(-canvasRotation);
      drawLabel(
        canvas,
        popup.text,
        Offset.zero,
        color: popup.color.withValues(alpha: alpha.clamp(0.0, 1.0)),
        fontSize: popup.fontSize * (t < 0.12 ? 0.6 + t / 0.12 * 0.4 : 1),
        fontWeight: FontWeight.w800,
      );
      canvas.restore();
    }
  }
}

class _Spark {
  _Spark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.size,
    required this.color,
  });

  double x, y, vx, vy;
  final double life, size;
  final Color color;
  double age = 0;
}

class _Popup {
  _Popup({required this.x, required this.y, required this.text, required this.color, required this.fontSize});

  static const double life = 0.9;

  double x, y;
  final String text;
  final Color color;
  final double fontSize;
  double age = 0;
}
