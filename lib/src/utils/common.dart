import 'dart:math';

/// Base class of everything that can be added to a `Composite`: bodies,
/// constraints and other composites.
class MatterObject {
  /// The kind of object: `'body'`, `'constraint'` or `'composite'`.
  final String type;

  /// Creates an object of the given [type].
  MatterObject({required this.type});
}

/// Small numeric helpers shared across the engine. Mirrors `Matter.Common`.
abstract final class Common {
  /// The step duration, in milliseconds, that the engine's units are tuned
  /// for (60 steps per second).
  static const double baseDelta = 1000 / 60;

  static final Random _random = Random();

  /// Returns [value] limited to the range [min]..[max].
  static double clamp(double value, num min, num max) {
    if (value < min) return min.toDouble();
    if (value > max) return max.toDouble();
    return value;
  }

  /// Returns -1 if [value] is negative, 1 if positive and 0 if zero.
  static int sign(num value) {
    if (value < 0) return -1;
    if (value > 0) return 1;
    return 0;
  }

  /// Returns a random element of [array].
  static T chooseRandom<T>(List<T> array, [Random? random]) {
    return array[(random ?? _random).nextInt(array.length)];
  }

  /// Returns a random number between [min] and [max].
  static double random([double min = 0, double max = 1, Random? random]) {
    return min + (random ?? _random).nextDouble() * (max - min);
  }
}

/// Generator of the unique ids given to bodies, constraints and composites.
class ID {
  /// Returns the shared generator.
  factory ID() => instance;
  ID._internal();

  /// The shared generator.
  static final ID instance = ID._internal();

  int _id = 0;

  /// Returns a new id, unique for the lifetime of the program.
  int get nextID => _id++;

  /// Gives [id] back if it is the most recently issued one, so that
  /// short-lived helper objects do not use up the id space.
  void reclaim(int id) {
    if (id == _id - 1) _id--;
  }
}
