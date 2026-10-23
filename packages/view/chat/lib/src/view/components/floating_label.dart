import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// The turn label floated over the top of the chat list, if any.
@model
sealed class FloatingLabel {
  const FloatingLabel();

  /// What floats over a viewport whose top row shows [first], with every
  /// other item placed by [placementOf]. The label shows while its span fills
  /// the top row but its own label row has scrolled past.
  ///
  /// A [hanging] label floats in the margin, clear of the content. Otherwise
  /// it covers the content, and as the turn runs out it gives up its blank
  /// row, then itself, so it never covers the turn's last row and nothing
  /// that slid under it comes back out.
  factory FloatingLabel.over(
    ConversationTimeline timeline, {
    required ItemInView? first,
    required ItemInView? Function(int index) placementOf,
    required int selectedIndex,
    required bool hanging,
  }) {
    if (first == null) return const FloatingLabelHidden();
    final ItemInView(:index, :top) = first;
    final span = timeline.spanOf(index);
    if (span == null) return const FloatingLabelHidden();
    final labelPast =
        span.firstIndex < index || top + (timeline.gapAbove(index) ? 1 : 0) < 0;
    if (!labelPast) return const FloatingLabelHidden();
    final spanSelected = timeline.sharesSpan(index, selectedIndex);
    if (hanging) {
      return FloatingLabelInMargin(
        role: span.role,
        spanFirst: span.firstIndex,
        running: span.running,
        spanSelected: spanSelected,
      );
    }
    final turnEnd = placementOf(span.lastIndex)?.bottom;
    final rows = turnEnd == null ? fullRows : math.min(fullRows, turnEnd - 1);
    if (rows < 1) return const FloatingLabelHidden();
    return FloatingLabelOverContent(
      rows: rows,
      role: span.role,
      spanFirst: span.firstIndex,
      running: span.running,
      spanSelected: spanSelected,
    );
  }

  /// Rows a label over the content covers with room to spare: its own and a
  /// blank row under it.
  static const int fullRows = 2;
}

/// Nothing floats.
@model
final class FloatingLabelHidden extends FloatingLabel {
  const FloatingLabelHidden();
}

/// [role]'s label floats for the span opening at [spanFirst].
@model
sealed class FloatingLabelShown extends FloatingLabel {
  const FloatingLabelShown({
    required this.role,
    required this.spanFirst,
    required this.running,
    required this.spanSelected,
  });

  final TimelineRole role;
  final int spanFirst;

  /// Whether anything in the span is still going.
  final bool running;

  /// Whether the selection rests in the span.
  final bool spanSelected;
}

/// The label hangs in the margin and covers none of the content.
@model
final class FloatingLabelInMargin extends FloatingLabelShown {
  const FloatingLabelInMargin({
    required super.role,
    required super.spanFirst,
    required super.running,
    required super.spanSelected,
  });
}

/// The label runs in over the content, covering its top [rows].
@model
final class FloatingLabelOverContent extends FloatingLabelShown {
  const FloatingLabelOverContent({
    required this.rows,
    required super.role,
    required super.spanFirst,
    required super.running,
    required super.spanSelected,
  });

  /// The label alone, or the label over a blank row.
  final int rows;
}
