import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';

/// The turn label floated over the top of the chat list, if any.
@model
sealed class FloatingLabel {
  const FloatingLabel();

  /// What floats over a viewport whose top row shows [first], with every
  /// other item placed by [placementOf]. The label shows while its turn fills
  /// the top row but its own label row has scrolled past.
  ///
  /// A [hanging] label floats in the margin, clear of the content. Otherwise
  /// it covers the content, and as the turn runs out it gives up its blank
  /// row, then itself, so it never covers the turn's last row and nothing
  /// that slid under it comes back out.
  factory FloatingLabel.over(
    TimelineTurns turns, {
    required ItemInView? first,
    required ItemInView? Function(int index) placementOf,
    required int selectedIndex,
    required bool hanging,
  }) {
    if (first == null) return const FloatingLabelHidden();
    final ItemInView(:index, :top) = first;
    final speaker = turns.items[index].speaker;
    final turnFirst = turns.turnFirstAt(index);
    final labelPast =
        turnFirst < index || top + (turns.gapAbove(index) ? 1 : 0) < 0;
    if (speaker == null || !labelPast) return const FloatingLabelHidden();
    final running = turns.turnRunningAt(index);
    final turnSelected = turns.sharesTurn(index, selectedIndex);
    if (hanging) {
      return FloatingLabelInMargin(
        speaker: speaker,
        turnFirst: turnFirst,
        running: running,
        turnSelected: turnSelected,
      );
    }
    final turnEnd = placementOf(turns.turnLastAt(index))?.bottom;
    final rows = turnEnd == null ? fullRows : math.min(fullRows, turnEnd - 1);
    if (rows < 1) return const FloatingLabelHidden();
    return FloatingLabelOverContent(
      rows: rows,
      speaker: speaker,
      turnFirst: turnFirst,
      running: running,
      turnSelected: turnSelected,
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

/// [speaker]'s label floats for the turn opening at [turnFirst].
@model
sealed class FloatingLabelShown extends FloatingLabel {
  const FloatingLabelShown({
    required this.speaker,
    required this.turnFirst,
    required this.running,
    required this.turnSelected,
  });

  final Speaker speaker;
  final int turnFirst;

  /// Whether anything in the turn is still going.
  final bool running;

  /// Whether the selection rests in the turn.
  final bool turnSelected;
}

/// The label hangs in the margin and covers none of the content.
@model
final class FloatingLabelInMargin extends FloatingLabelShown {
  const FloatingLabelInMargin({
    required super.speaker,
    required super.turnFirst,
    required super.running,
    required super.turnSelected,
  });
}

/// The label runs in over the content, covering its top [rows].
@model
final class FloatingLabelOverContent extends FloatingLabelShown {
  const FloatingLabelOverContent({
    required this.rows,
    required super.speaker,
    required super.turnFirst,
    required super.running,
    required super.turnSelected,
  });

  /// The label alone, or the label over a blank row.
  final int rows;
}
