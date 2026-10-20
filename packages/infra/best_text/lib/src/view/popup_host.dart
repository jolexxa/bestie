import 'dart:math' as math;

import 'package:best_text/src/decorations/popup_state.dart';
import 'package:nocterm/nocterm.dart';

/// The suggestion list drawn beside a token under edit.
///
/// Shows at most [rows] items, scrolled so the highlighted one is visible,
/// inside a one-cell border.
final class SuggestionPopup extends StatelessComponent {
  /// Shows [state] in [style], the chosen item in [highlightStyle].
  const SuggestionPopup({
    required this.state,
    this.style,
    this.highlightStyle = const TextStyle(reverse: true),
    this.rows = 6,
    super.key,
  });

  /// The open popup to draw.
  final Open state;

  /// The style of an ordinary item.
  final TextStyle? style;

  /// The style of the highlighted item.
  final TextStyle highlightStyle;

  /// The most items shown at once.
  final int rows;

  /// How many rows the popup takes for [state], border included.
  static int heightFor(Open state, {int rows = 6}) =>
      math.min(state.items.length, rows) + 2;

  /// How many columns the popup takes for [state], border included.
  static int widthFor(Open state) =>
      state.items.fold(
        0,
        (widest, item) => math.max(widest, item.label.length),
      ) +
      4;

  @override
  Component build(BuildContext context) {
    final shown = math.min(state.items.length, rows);
    final first = math.min(
      math.max(0, state.highlighted - shown + 1),
      state.items.length - shown,
    );
    final width = widthFor(state) - 2;
    return Container(
      width: widthFor(state).toDouble(),
      height: heightFor(state, rows: rows).toDouble(),
      decoration: BoxDecoration(border: BoxBorder.all()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = first; index < first + shown; index++)
            Text(
              ' ${state.items[index].label}'.padRight(width),
              style: index == state.highlighted ? highlightStyle : style,
            ),
        ],
      ),
    );
  }
}
