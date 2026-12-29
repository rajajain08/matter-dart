import 'dart:ui' as ui;

import 'vector.dart';
import 'vertices.dart';

/// Reads SVG path data (the `d` attribute of a `<path>` element), so that shapes drawn in a vector editor can
/// become bodies. Takes the place of `Matter.Svg`.
///
/// ```dart
/// // A heart, 100 units wide, with its centre of mass at (200, 120).
/// final heart = Bodies.fromSvgPath(
///   200,
///   120,
///   'M50 90 C10 60 0 35 0 25 A25 25 0 0 1 50 25 A25 25 0 0 1 100 25 C100 35 90 60 50 90 Z',
/// );
/// engine.world.add(heart);
/// ```
///
/// Use `Bodies.fromSvgPath` for the usual case. The methods here are the steps it is made of: [parsePath] gives
/// a Flutter `Path` (which can also be drawn), [pathToVertexSets] the outlines as points.
///
/// Every path command is understood (`M L H V C S Q T A Z`, absolute and relative). This is path data only: it
/// does not read SVG files, transforms, or other elements such as `<rect>` and `<circle>`.
abstract final class Svg {
  /// Parses SVG path [data] into a Flutter [ui.Path].
  ///
  /// ```dart
  /// final path = Svg.parsePath('M0 0 H80 V40 H0 Z'); // an 80 x 40 rectangle
  /// canvas.drawPath(path, paint);
  /// ```
  ///
  /// Throws a [FormatException] if [data] is not valid path data.
  static ui.Path parsePath(String data) {
    final _Scanner scanner = _Scanner(data);
    final ui.Path path = ui.Path();

    // The current point and the start of the current sub-path.
    double x = 0, y = 0, startX = 0, startY = 0;
    // The last control point of the previous curve, which the shorthand commands S and T mirror.
    double? cubicX, cubicY, quadX, quadY;
    String? command;

    scanner.skipSeparators();
    while (!scanner.atEnd) {
      if (scanner.atCommand) {
        command = scanner.readCommand();
      } else if (command == null) {
        throw FormatException('SVG path data must start with a command (M or m)', data, scanner.offset);
      } else if (command == 'Z' || command == 'z') {
        throw FormatException('Unexpected number after Z', data, scanner.offset);
      }

      final bool relative = command == command.toLowerCase();
      final double baseX = relative ? x : 0, baseY = relative ? y : 0;
      double? nextCubicX, nextCubicY, nextQuadX, nextQuadY;

      switch (command.toUpperCase()) {
        case 'M':
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.moveTo(x, y);
          startX = x;
          startY = y;
          // Further coordinate pairs after a move are lines.
          command = relative ? 'l' : 'L';
        case 'L':
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.lineTo(x, y);
        case 'H':
          x = baseX + scanner.number();
          path.lineTo(x, y);
        case 'V':
          y = baseY + scanner.number();
          path.lineTo(x, y);
        case 'C':
          final double x1 = baseX + scanner.number(), y1 = baseY + scanner.number();
          final double x2 = baseX + scanner.number(), y2 = baseY + scanner.number();
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.cubicTo(x1, y1, x2, y2, x, y);
          nextCubicX = x2;
          nextCubicY = y2;
        case 'S':
          // The first control point is the previous one mirrored in the current point.
          final double x1 = cubicX == null ? x : 2 * x - cubicX, y1 = cubicY == null ? y : 2 * y - cubicY;
          final double x2 = baseX + scanner.number(), y2 = baseY + scanner.number();
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.cubicTo(x1, y1, x2, y2, x, y);
          nextCubicX = x2;
          nextCubicY = y2;
        case 'Q':
          final double x1 = baseX + scanner.number(), y1 = baseY + scanner.number();
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.quadraticBezierTo(x1, y1, x, y);
          nextQuadX = x1;
          nextQuadY = y1;
        case 'T':
          final double x1 = quadX == null ? x : 2 * x - quadX, y1 = quadY == null ? y : 2 * y - quadY;
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          path.quadraticBezierTo(x1, y1, x, y);
          nextQuadX = x1;
          nextQuadY = y1;
        case 'A':
          final double rx = scanner.number().abs(), ry = scanner.number().abs();
          final double rotation = scanner.number();
          final bool largeArc = scanner.flag(), sweep = scanner.flag();
          x = baseX + scanner.number();
          y = baseY + scanner.number();
          if (rx == 0 || ry == 0) {
            path.lineTo(x, y);
          } else {
            path.arcToPoint(
              ui.Offset(x, y),
              radius: ui.Radius.elliptical(rx, ry),
              rotation: rotation,
              largeArc: largeArc,
              clockwise: sweep,
            );
          }
        case 'Z':
          path.close();
          x = startX;
          y = startY;
        default:
          throw FormatException('Unknown SVG path command "$command"', data, scanner.offset);
      }

      cubicX = nextCubicX;
      cubicY = nextCubicY;
      quadX = nextQuadX;
      quadY = nextQuadY;
      scanner.skipSeparators();
    }
    return path;
  }

  /// The outlines of SVG path [data] as lists of points: one per sub-path, curves turned into short straight
  /// edges that stay within [tolerance] of the true shape. Feed the result to `Bodies.fromVertexSets`.
  ///
  /// ```dart
  /// final sets = Svg.pathToVertexSets('M0 0 H40 V40 H0 Z M60 0 H100 V40 H60 Z'); // two squares
  /// final body = Bodies.fromVertexSets(200, 100, sets);
  /// ```
  ///
  /// See [Vertices.outlines] for how the path is sampled. Throws a [FormatException] if [data] is not valid.
  static List<List<Vector>> pathToVertexSets(String data, {double tolerance = 0.5}) {
    return Vertices.outlines(parsePath(data), tolerance: tolerance);
  }

  /// The outline of the first sub-path of SVG path [data], for `Bodies.fromVertices`. Like
  /// `Matter.Svg.pathToVertices`, except that [tolerance] (how far the result may stray from a curve) replaces
  /// the sample length.
  ///
  /// Returns an empty list if the path has no outline. Use [pathToVertexSets] for paths with several sub-paths.
  static List<Vector> pathToVertices(String data, {double tolerance = 0.5}) {
    final List<List<Vector>> sets = pathToVertexSets(data, tolerance: tolerance);
    return sets.isEmpty ? <Vector>[] : sets.first;
  }
}

/// Reads commands, numbers and flags out of SVG path data.
class _Scanner {
  _Scanner(this.data);

  final String data;
  int offset = 0;

  bool get atEnd => offset >= data.length;

  /// Whether the next character is a command letter (and not the start of a number).
  bool get atCommand {
    final int c = data.codeUnitAt(offset);
    final bool letter = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
    return letter && c != 0x65 && c != 0x45; // "e" and "E" only occur inside numbers
  }

  String readCommand() {
    final String command = data[offset++];
    skipSeparators();
    return command;
  }

  /// Skips white space and commas.
  void skipSeparators() {
    while (offset < data.length) {
      final int c = data.codeUnitAt(offset);
      if (c == 0x20 || c == 0x2C || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C) {
        offset++;
      } else {
        break;
      }
    }
  }

  /// Reads one number: sign, digits, fraction and exponent. Numbers may follow each other without a separator
  /// ("1.5.5" is 1.5 then 0.5; "1-2" is 1 then -2).
  double number() {
    skipSeparators();
    final int start = offset;
    if (offset < data.length && (data[offset] == '-' || data[offset] == '+')) offset++;
    int digits = 0;
    while (offset < data.length && _isDigit(data.codeUnitAt(offset))) {
      offset++;
      digits++;
    }
    if (offset < data.length && data[offset] == '.') {
      offset++;
      while (offset < data.length && _isDigit(data.codeUnitAt(offset))) {
        offset++;
        digits++;
      }
    }
    if (digits == 0) throw FormatException('Expected a number in SVG path data', data, start);

    // An exponent, but only if digits follow: otherwise the "e" is not part of this number.
    if (offset < data.length && (data[offset] == 'e' || data[offset] == 'E')) {
      int ahead = offset + 1;
      if (ahead < data.length && (data[ahead] == '-' || data[ahead] == '+')) ahead++;
      if (ahead < data.length && _isDigit(data.codeUnitAt(ahead))) {
        offset = ahead;
        while (offset < data.length && _isDigit(data.codeUnitAt(offset))) {
          offset++;
        }
      }
    }
    final double value = double.parse(data.substring(start, offset));
    skipSeparators();
    return value;
  }

  /// Reads an arc flag: a single 0 or 1, which may be glued to what follows ("0110" is 0, 1, then 10).
  bool flag() {
    skipSeparators();
    if (offset >= data.length || (data[offset] != '0' && data[offset] != '1')) {
      throw FormatException('Expected an arc flag (0 or 1) in SVG path data', data, offset);
    }
    final bool value = data[offset++] == '1';
    skipSeparators();
    return value;
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
}
