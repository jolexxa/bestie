import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';

/// The turn label floated over the top of the chat list, if any.
@model
sealed class FloatingLabel {
  const FloatingLabel();

  /// What floats over a viewport whose top row shows [first], with every
  /// other item placed by [placementOf]. The label shows while its turn fills
  /// the top row but its own label row has scrolled past, and leaves before
  /// it would cover the turn's last row.
  factory FloatingLabel.over(
    TimelineTurns turns, {
    required ItemInView? first,
    required ItemInView? Function(int index) placementOf,
    required int selectedIndex,
  }) {
    if (first == null) return const FloatingLabelHidden();
    final ItemInView(:index, :top) = first;
    final speaker = turns.items[index].speaker;
    final turnFirst = turns.turnFirstAt(index);
    final labelPast =
        turnFirst < index || top + (turns.gapAbove(index) ? 1 : 0) < 0;
    final turnEnd = placementOf(turns.turnLastAt(index))?.bottom;
    final roomy = turnEnd == null || turnEnd > rows;
    if (speaker == null || !labelPast || !roomy) {
      return const FloatingLabelHidden();
    }
    return FloatingLabelShown(
      speaker: speaker,
      turnFirst: turnFirst,
      running: turns.turnRunningAt(index),
      turnSelected: turns.sharesTurn(index, selectedIndex),
    );
  }

  /// Rows the label covers: its own and a blank row under it.
  static const int rows = 2;
}

/// Nothing floats.
@model
final class FloatingLabelHidden extends FloatingLabel {
  const FloatingLabelHidden();
}

/// [speaker]'s label floats for the turn opening at [turnFirst].
@model
final class FloatingLabelShown extends FloatingLabel {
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
