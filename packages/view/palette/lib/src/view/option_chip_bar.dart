import 'package:bestie_palette_view/src/view/chip_window.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The rolodex of scope chips over a choice param's options: as many as
/// fit from the top of the list, centered in the bar and slid down only
/// as far as it takes to keep the selected chip inside.
@view
class OptionChipBar extends StatelessComponent {
  const OptionChipBar({
    required this.chips,
    required this.selected,
    required this.width,
    required this.onSelect,
    super.key,
  });

  /// The scopes on offer, in listing order.
  final List<OptionChip<Object?>> chips;

  /// The index of [chips] the listing is under.
  final int selected;

  /// The cells the bar has to fit within.
  final int width;

  /// What picking the chip at an index does.
  final ValueChanged<int> onSelect;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final window = chipWindow(chips: chips, selected: selected, width: width);
    return SizedBox(
      height: 1,
      child: Row(
        children: [
          _clipped(theme, window.start > 0),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var index = window.start; index < window.end; index++) ...[
                  if (index > window.start) Text(' ' * chipGap),
                  Chip(
                    label: chips[index].label,
                    active: index == selected,
                    onTap: () => onSelect(index),
                  ),
                ],
              ],
            ),
          ),
          _clipped(theme, window.end < chips.length),
        ],
      ),
    );
  }

  /// One cell saying more chips sit beyond that side.
  Component _clipped(AppThemeData theme, bool clipped) => clipped
      ? Text('…', style: TextStyle(color: theme.muted))
      : const SizedBox(width: 1);
}
