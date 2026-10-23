import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/components/timeline_voices.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// The turn label floated over the top of the chat list, if any.
@model
sealed class FloatingLabel {
  const FloatingLabel();

  /// What floats over a viewport whose top row shows [first], with every
  /// other item placed by [placementOf]. The label shows while its run fills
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
    final run = timeline.runOf(index);
    if (run == null) return const FloatingLabelHidden();
    final labelPast =
        run.firstIndex < index || top + (timeline.gapAbove(index) ? 1 : 0) < 0;
    if (!labelPast) return const FloatingLabelHidden();
    final runSelected = timeline.sharesRun(index, selectedIndex);
    if (hanging) {
      return FloatingLabelInMargin(
        voice: run.voice,
        runFirst: run.firstIndex,
        running: run.running,
        runSelected: runSelected,
      );
    }
    final turnEnd = placementOf(run.lastIndex)?.bottom;
    final rows = turnEnd == null ? fullRows : math.min(fullRows, turnEnd - 1);
    if (rows < 1) return const FloatingLabelHidden();
    return FloatingLabelOverContent(
      rows: rows,
      voice: run.voice,
      runFirst: run.firstIndex,
      running: run.running,
      runSelected: runSelected,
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

/// [voice]'s label floats for the run opening at [runFirst].
@model
sealed class FloatingLabelShown extends FloatingLabel {
  const FloatingLabelShown({
    required this.voice,
    required this.runFirst,
    required this.running,
    required this.runSelected,
  });

  final Voice voice;
  final int runFirst;

  /// Whether anything in the run is still going.
  final bool running;

  /// Whether the selection rests in the run.
  final bool runSelected;
}

/// The label hangs in the margin and covers none of the content.
@model
final class FloatingLabelInMargin extends FloatingLabelShown {
  const FloatingLabelInMargin({
    required super.voice,
    required super.runFirst,
    required super.running,
    required super.runSelected,
  });
}

/// The label runs in over the content, covering its top [rows].
@model
final class FloatingLabelOverContent extends FloatingLabelShown {
  const FloatingLabelOverContent({
    required this.rows,
    required super.voice,
    required super.runFirst,
    required super.running,
    required super.runSelected,
  });

  /// The label alone, or the label over a blank row.
  final int rows;
}
