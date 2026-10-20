import 'dart:math' as math;

import 'package:best_text/src/core/change_set.dart';
import 'package:meta/meta.dart';

/// A half-open range of offsets: [start] inclusive, [end] exclusive.
@immutable
final class Span {
  /// The offsets from [start] up to [end].
  const Span(this.start, this.end)
    : assert(start <= end, 'a span cannot end before it starts');

  /// An empty span at [offset].
  const Span.empty(int offset) : this(offset, offset);

  /// The first offset inside.
  final int start;

  /// The first offset past the end.
  final int end;

  /// How many code units the span covers.
  int get length => end - start;

  /// Whether the span covers nothing.
  bool get isEmpty => start == end;

  /// Whether [offset] is inside, counting [start] but not [end].
  bool contains(int offset) => start <= offset && offset < end;

  /// Whether [offset] is strictly between the edges.
  bool encloses(int offset) => start < offset && offset < end;

  /// Whether [offset] is an edge or between them.
  bool touches(int offset) => start <= offset && offset <= end;

  /// Whether some offset is inside both spans.
  bool overlaps(Span other) => start < other.end && other.start < end;

  /// The offsets inside both spans, or null when there are none and the
  /// spans do not meet.
  Span? intersect(Span other) {
    final from = math.max(start, other.start);
    final to = math.min(end, other.end);
    return from <= to ? Span(from, to) : null;
  }

  /// Where the span sits after [changes]: text inserted at either edge
  /// stays outside, and a span deleted whole collapses.
  Span map(ChangeSet changes) {
    final from = changes.mapPos(start, Bias.after);
    final to = changes.mapPos(end);
    return Span(from, math.max(from, to));
  }

  @override
  bool operator ==(Object other) =>
      other is Span && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'Span($start, $end)';
}
