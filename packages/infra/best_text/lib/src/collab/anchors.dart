import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:meta/meta.dart';

/// A position that follows the text through every change.
///
/// Text inserted exactly at the anchor lands after it with [Bias.before]
/// and before it with [Bias.after].
@immutable
final class Anchor {
  /// A position at [offset] leaning [bias].
  const Anchor(this.offset, {this.bias = Bias.before});

  /// Where the anchor is now.
  final int offset;

  /// Which side of an insertion at the anchor it stays on.
  final Bias bias;

  /// The anchor after [changes].
  Anchor map(ChangeSet changes) =>
      Anchor(changes.mapPos(offset, bias), bias: bias);

  @override
  bool operator ==(Object other) =>
      other is Anchor && other.offset == offset && other.bias == bias;

  @override
  int get hashCode => Object.hash(offset, bias);

  @override
  String toString() => 'Anchor($offset, ${bias.name})';
}

/// A selection whose ends are anchors.
@immutable
final class AnchoredRange {
  /// A range from [anchor] to [head].
  const AnchoredRange({required this.anchor, required this.head});

  /// A collapsed range at [offset].
  factory AnchoredRange.cursor(int offset) =>
      AnchoredRange(anchor: Anchor(offset), head: Anchor(offset));

  /// Where the range started.
  final Anchor anchor;

  /// Where it ends.
  final Anchor head;

  /// The range as offsets.
  SelectionRange get range =>
      SelectionRange(anchor: anchor.offset, head: head.offset);

  /// The range after [changes].
  AnchoredRange map(ChangeSet changes) =>
      AnchoredRange(anchor: anchor.map(changes), head: head.map(changes));

  @override
  bool operator ==(Object other) =>
      other is AnchoredRange && other.anchor == anchor && other.head == head;

  @override
  int get hashCode => Object.hash(anchor, head);

  @override
  String toString() => 'AnchoredRange($anchor → $head)';
}
