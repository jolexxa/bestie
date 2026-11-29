import 'package:bestie_ui/bestie_ui.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';

/// The run of chips the bar can fit: [start] inclusive, [end] exclusive.
@model
final class ChipWindow {
  const ChipWindow({required this.start, required this.end});

  final int start;
  final int end;
}

/// The run of [chips] that fills [width] cells.
ChipWindow chipWindow({
  required List<OptionChip<Object?>> chips,
  required int selected,
  required int width,
}) {
  if (chips.isEmpty) return const ChipWindow(start: 0, end: 0);
  final index = selected.clamp(0, chips.length - 1);

  // Fit as many chips as the bar holds, from the top of the list.
  var start = 0;
  var end = 1;
  var used = _widthOf(chips, 0);
  while (end < chips.length && used + _costOf(chips, end) <= width) {
    used += _costOf(chips, end);
    end++;
  }
  if (index < end) return ChipWindow(start: start, end: end);

  // The selection sits below the run: end the run on it, spend what room
  // is left on chips above, then on whatever still fits below.
  end = index + 1;
  used = _widthOf(chips, index);
  start = index;
  while (start > 0 && used + _costOf(chips, start - 1) <= width) {
    used += _costOf(chips, start - 1);
    start--;
  }
  while (end < chips.length && used + _costOf(chips, end) <= width) {
    used += _costOf(chips, end);
    end++;
  }
  return ChipWindow(start: start, end: end);
}

/// Cells the chip at [index] takes beside its neighbors, gap included.
int _costOf(List<OptionChip<Object?>> chips, int index) =>
    _widthOf(chips, index) + chipGap;

int _widthOf(List<OptionChip<Object?>> chips, int index) =>
    Chip.widthOf(chips[index].label, closable: false);
