import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';

/// Spans the cursor may not enter: motion steps over them and a selection
/// edge inside one snaps outward.
final class AtomicRanges {
  /// Treats each of [spans] as one unit.
  const AtomicRanges(this.spans);

  /// No atomic spans at all.
  static const none = AtomicRanges([]);

  /// The spans that act as units, in text order.
  final List<Span> spans;

  /// The atom strictly enclosing [offset], if any.
  Span? enclosing(int offset) {
    for (final span in spans) {
      if (span.encloses(offset)) return span;
    }
    return null;
  }

  /// The atom whose far edge in [direction] is [offset], if any.
  Span? endingAt(int offset, Direction direction) {
    for (final span in spans) {
      final edge = direction == Direction.backward ? span.end : span.start;
      if (!span.isEmpty && edge == offset) return span;
    }
    return null;
  }

  /// [offset] pushed out of any atom it is inside, toward [direction].
  int snap(int offset, Direction direction) {
    final atom = enclosing(offset);
    if (atom == null) return offset;
    return direction == Direction.backward ? atom.start : atom.end;
  }

  /// [offset] pushed to the nearer edge of any atom it is inside.
  int snapToNearest(int offset) {
    final atom = enclosing(offset);
    if (atom == null) return offset;
    return offset - atom.start < atom.end - offset ? atom.start : atom.end;
  }

  /// [range] with both edges pushed outward around any atom they are
  /// inside, so a selection covers atoms whole.
  SelectionRange snapOutward(SelectionRange range) {
    if (range.isCollapsed) {
      return SelectionRange.cursor(snapToNearest(range.head));
    }
    final start = snap(range.start, Direction.backward);
    final end = snap(range.end, Direction.forward);
    return range.anchor <= range.head
        ? SelectionRange(anchor: start, head: end)
        : SelectionRange(anchor: end, head: start);
  }
}
