import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  // Matter.js lays the caller's render options over its defaults `{ type: 'line', anchors: false }`.
  // Matter.js 0.17.1, run with node:
  //   Composites.softBody(0, 0, 2, 2, 0, 0, false, 5, {}, { render: { strokeStyle: '#f00' } }).constraints[0].render
  //   -> { visible: true, lineWidth: 2, strokeStyle: '#f00', type: 'line', anchors: false }
  group('Composites.softBody render options', () {
    test('giving the springs a colour does not give them anchor dots', () {
      final Composite plain = Composites.softBody(0, 0, 3, 3, 0, 0, true, 5);
      expect(plain.constraints.every((constraint) => !constraint.render.anchors), isTrue);

      final Composite coloured = Composites.softBody(
        0,
        0,
        3,
        3,
        0,
        0,
        true,
        5,
        render: ConstraintRenderOptions(strokeStyle: const Color(0xFFFF0000), lineWidth: 3),
      );
      for (final Constraint constraint in coloured.constraints) {
        expect(constraint.render.strokeStyle, const Color(0xFFFF0000));
        expect(constraint.render.lineWidth, 3);
        expect(constraint.render.type, ConstraintRenderType.line);
        expect(constraint.render.anchors, isFalse);
      }
    });

    test('anchors and a type asked for are kept, and the caller\'s options are not changed', () {
      final ConstraintRenderOptions options = ConstraintRenderOptions(anchors: true, type: ConstraintRenderType.spring);
      final Composite soft = Composites.softBody(0, 0, 2, 2, 0, 0, false, 5, render: options);

      expect(soft.constraints.first.render.anchors, isTrue);
      expect(soft.constraints.first.render.type, ConstraintRenderType.spring);

      final ConstraintRenderOptions bare = ConstraintRenderOptions(strokeStyle: const Color(0xFF00FF00));
      Composites.softBody(0, 0, 2, 2, 0, 0, false, 5, render: bare);
      expect(bare.hasExplicitAnchors, isFalse);
      expect(bare.hasExplicitType, isFalse);
    });
  });
}
