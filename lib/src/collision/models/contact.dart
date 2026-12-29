import 'package:matter_dart/src/collision/models/pair.dart';
import 'package:matter_dart/src/geometry/vertices.dart';

/// A single contact point of a collision `Pair`.
///
/// Contacts persist while two bodies keep touching so the solver can reuse
/// ("warm start") the impulses it found on the previous step.
class Contact {
  /// The contact point in world space.
  Vertex vertex;

  /// Accumulated impulse along the collision normal.
  double normalImpulse = 0;

  /// Accumulated impulse along the collision tangent (friction).
  double tangentImpulse = 0;

  /// Solver state: the total normal impulse applied at this contact during
  /// the current step. It bounds the friction a circle contact may apply.
  double normalLoad = 0;

  /// Creates a contact at [vertex].
  Contact(this.vertex);

  /// Identifies the contact within its pair across steps.
  int get key => keyOf(vertex);

  /// A string form of the contact identity, e.g. `"12_3"`.
  String get id => '${vertex.body?.id ?? ''}_${vertex.index}';

  /// Returns the [key] a contact created from [vertex] would have.
  static int keyOf(Vertex vertex) => ((vertex.body?.id ?? -1) + 1) * Pair.idSpan + vertex.index;
}
