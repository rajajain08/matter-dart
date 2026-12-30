import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

/// How many engine steps a fixed 60 Hz runner takes in [seconds] of perfectly regular frames [frameMicros] apart.
int _stepsIn(int seconds, double frameMicros) {
  final engine = Engine.create();
  int steps = 0;
  engine.on('beforeUpdate', (_) => steps++);
  final runner = Runner()..attach(engine);

  final int frames = (seconds * 1e6 / frameMicros).round();
  for (int i = 0; i <= frames; i++) {
    runner.tick(Duration(microseconds: (i * frameMicros).round()));
  }
  return steps;
}

void main() {
  group('a fixed 60 Hz runner keeps real time on every display', () {
    // Frames are only rounded to an exact interval on displays whose interval is a quarter, a half or a whole
    // number of steps. A 50 Hz display used to be counted as 48 Hz, which gave 621 steps in ten seconds.
    const Map<String, double> displays = {
      '50 Hz': 20000,
      '60 Hz': 16666.67,
      '72 Hz': 13888.89,
      '75 Hz': 13333.33,
      '90 Hz': 11111.11,
      '100 Hz': 10000,
      '120 Hz': 8333.33,
      '144 Hz': 6944.44,
      '165 Hz': 6060.61,
      '240 Hz': 4166.67,
      '30 Hz': 33333.33,
      '25 frames a second': 40000,
    };

    for (final MapEntry<String, double> display in displays.entries) {
      test('${display.key}: ten seconds of frames is 600 steps', () {
        expect(_stepsIn(10, display.value), inInclusiveRange(599, 601));
      });
    }

    test('the 16 ms frames that widget tests pump still count as one step each', () {
      expect(_stepsIn(10, 16000), inInclusiveRange(624, 626));
    });
  });
}
