import 'dart:math' as math;

import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:meta/meta.dart';

/// One selected span, in UTF-16 code units, from the fixed [anchor] to the
/// moving [head]. Collapsed when both are the same offset.
@immutable
final class SelectionRange {
  /// A range from [anchor] to [head].
  const SelectionRange({required this.anchor, required this.head});

  /// A collapsed range: a cursor at [offset].
  const SelectionRange.cursor(int offset) : anchor = offset, head = offset;

  /// The end that stays put while the selection grows.
  final int anchor;

  /// The end that moves with the cursor.
  final int head;

  /// The lower of the two ends.
  int get start => math.min(anchor, head);

  /// The higher of the two ends.
  int get end => math.max(anchor, head);

  /// True when nothing is selected.
  bool get isCollapsed => anchor == head;

  /// The same range with [head] moved to [offset].
  SelectionRange withHead(int offset) =>
      SelectionRange(anchor: anchor, head: offset);

  /// The same range with both ends inside `0..length`.
  SelectionRange clampTo(int length) => SelectionRange(
    anchor: anchor.clamp(0, length),
    head: head.clamp(0, length),
  );

  /// The same range with both ends on grapheme boundaries of [text]: a
  /// cursor moves past the cluster it sits in, an expanded range grows to
  /// cover the clusters at its edges.
  SelectionRange snapToGraphemes(String text) {
    if (isCollapsed) {
      return SelectionRange.cursor(text.snapToGrapheme(head, Bias.after));
    }
    final startBias = anchor < head ? Bias.before : Bias.after;
    final endBias = anchor < head ? Bias.after : Bias.before;
    return SelectionRange(
      anchor: text.snapToGrapheme(anchor, startBias),
      head: text.snapToGrapheme(head, endBias),
    );
  }

  /// This range after [changes]. Both ends keep their bias toward the text
  /// they sit beside: the head of a collapsed range follows an insertion at
  /// its position, the anchor of an expanded one does not.
  SelectionRange map(ChangeSet changes) {
    if (isCollapsed) {
      final mapped = changes.mapPos(head, Bias.after);
      return SelectionRange.cursor(mapped);
    }
    final anchorBias = anchor < head ? Bias.after : Bias.before;
    final headBias = anchor < head ? Bias.before : Bias.after;
    return SelectionRange(
      anchor: changes.mapPos(anchor, anchorBias),
      head: changes.mapPos(head, headBias),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SelectionRange && other.anchor == anchor && other.head == head;

  @override
  int get hashCode => Object.hash(anchor, head);

  @override
  String toString() => 'SelectionRange($anchor → $head)';
}

/// The editor's selection: one or more ranges, one of which is the main one
/// that keyboard motion and the popup follow.
@immutable
final class Selection {
  /// A selection of [ranges] whose main one is at [mainIndex].
  Selection({required this.ranges, this.mainIndex = 0})
    : assert(ranges.isNotEmpty, 'A selection has at least one range'),
      assert(
        mainIndex >= 0 && mainIndex < ranges.length,
        'mainIndex must address one of the ranges',
      );

  /// A selection of exactly one range.
  Selection.single(SelectionRange range) : this(ranges: [range]);

  /// A collapsed selection at [offset].
  Selection.cursor(int offset) : this.single(SelectionRange.cursor(offset));

  /// Every range, ordered as they were given.
  final List<SelectionRange> ranges;

  /// Which of [ranges] is the main one.
  final int mainIndex;

  /// The range keyboard motion acts on.
  SelectionRange get main => ranges[mainIndex];

  /// True when every range is a cursor.
  bool get isCollapsed => ranges.every((range) => range.isCollapsed);

  /// The same selection with [main] replaced by [range].
  Selection withMain(SelectionRange range) {
    final updated = List.of(ranges);
    updated[mainIndex] = range;
    return Selection(ranges: updated, mainIndex: mainIndex);
  }

  /// Every range after [changes].
  Selection map(ChangeSet changes) => Selection(
    ranges: [for (final range in ranges) range.map(changes)],
    mainIndex: mainIndex,
  );

  /// Every range with its ends inside `0..length`.
  Selection clampTo(int length) => Selection(
    ranges: [for (final range in ranges) range.clampTo(length)],
    mainIndex: mainIndex,
  );

  /// Every range with its ends on grapheme boundaries of [text].
  Selection snapToGraphemes(String text) => Selection(
    ranges: [for (final range in ranges) range.snapToGraphemes(text)],
    mainIndex: mainIndex,
  );

  @override
  bool operator ==(Object other) {
    if (other is! Selection || other.mainIndex != mainIndex) return false;
    if (other.ranges.length != ranges.length) return false;
    for (var index = 0; index < ranges.length; index++) {
      if (other.ranges[index] != ranges[index]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(mainIndex, Object.hashAll(ranges));

  @override
  String toString() => 'Selection($ranges, main: $mainIndex)';
}
