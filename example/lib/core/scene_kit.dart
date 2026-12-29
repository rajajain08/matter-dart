import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:matter_dart/matter_dart.dart';

/// Small helpers shared by the gallery scenes: colours, body styles, text
/// drawing and random bodies. Nothing here is needed to use matter_dart; it
/// only keeps the scene files short and the gallery visually consistent.

/// Background of the stage every scene is drawn on.
const Color kStageColor = Color(0xFF14151F);

/// Font of text drawn inside scenes: the app's web font, and Roboto elsewhere (platforms without it fall back to
/// their own default).
const String kSceneFont = kIsWeb ? 'DM Sans' : 'Roboto';

/// Neutral colour for ropes, strings and other "hardware".
const Color kRopeColor = Color(0xFF9CA3AF);

/// Lightens ([amount] > 0, towards white) or darkens ([amount] < 0, towards
/// the stage) [color]. [amount] runs from -1 to 1.
Color shade(Color color, double amount) {
  return amount >= 0
      ? Color.lerp(color, Colors.white, amount.clamp(0.0, 1.0))!
      : Color.lerp(color, kStageColor, (-amount).clamp(0.0, 1.0))!;
}

/// [count] colours evenly spaced from [from] to [to].
List<Color> ramp(Color from, Color to, int count) {
  if (count <= 1) return <Color>[from];
  return <Color>[for (int i = 0; i < count; i++) Color.lerp(from, to, i / (count - 1))!];
}

/// A solid body in [color] with a thin lighter rim. On circles the rim also
/// draws the radius tick that makes rolling visible; pass `rim: 0` for a
/// flat fill.
BodyRenderOptions solid(Color color, {double rim = 1}) {
  return BodyRenderOptions(fillStyle: color, strokeStyle: shade(color, 0.4), lineWidth: rim);
}

/// A translucent body with a bright outline: sensors, zones, ghosts.
BodyRenderOptions glass(Color color, {double opacity = 0.16, double lineWidth = 1.5}) {
  return BodyRenderOptions(fillStyle: color.withValues(alpha: opacity), strokeStyle: color, lineWidth: lineWidth);
}

/// A rope, string or rod in [color].
ConstraintRenderOptions rope(Color color, {double lineWidth = 2, bool anchors = false}) {
  return ConstraintRenderOptions(strokeStyle: color, lineWidth: lineWidth, anchors: anchors);
}

/// Draws [text] at [position] (its centre by default) in world coordinates.
/// For labels and read-outs in a scene's overlay painter.
void drawLabel(
  Canvas canvas,
  String text,
  Offset position, {
  Color color = const Color(0xB3FFFFFF),
  double fontSize = 11,
  FontWeight fontWeight = FontWeight.w600,
  Alignment anchor = Alignment.center,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontFamily: kSceneFont,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final Offset topLeft = position - Offset(painter.width * (anchor.x + 1) / 2, painter.height * (anchor.y + 1) / 2);
  painter.paint(canvas, topLeft);
  painter.dispose();
}

/// A small random body (ball, box or polygon) centred on ([x], [y]), in a
/// tint of [color]. Used for tap-to-spawn.
Body randomBody(math.Random rng, double x, double y, {required Color color, double minSize = 9, double maxSize = 17}) {
  final double size = minSize + rng.nextDouble() * (maxSize - minSize);
  final options = BodyOptions(
    restitution: 0.45,
    friction: 0.2,
    angle: rng.nextDouble() * math.pi,
    render: solid(shade(color, rng.nextDouble() * 0.5 - 0.15)),
  );
  switch (rng.nextInt(3)) {
    case 0:
      return Bodies.circle(x, y, size, options);
    case 1:
      return Bodies.rectangle(x, y, size * 1.8, size * 1.8, options);
    default:
      return Bodies.polygon(x, y, 3 + rng.nextInt(4), size * 1.15, options);
  }
}
