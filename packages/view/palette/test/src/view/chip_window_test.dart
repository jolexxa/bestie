import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:test/test.dart';

const _labels = ['All', 'OpenRouter', 'Fireworks AI', 'Custom', 'Local'];

List<OptionChip<Object?>> _chipsOf(List<String> labels) => [
  for (final label in labels) OptionChip<Object?>(label: label),
];

void main() {
  group('chipWindow', () {
    test('an empty chip list fits nothing', () {
      final window = chipWindow(chips: const [], selected: 0, width: 62);
      expect(window.start, 0);
      expect(window.end, 0);
    });

    test('fits from the top of the list when everything fits', () {
      final window = chipWindow(
        chips: _chipsOf(_labels),
        selected: 0,
        width: 62,
      );
      expect(window.start, 0);
      expect(window.end, _labels.length);
    });

    test('a selection inside the top run stays put', () {
      final chips = _chipsOf(_labels);
      for (var selected = 0; selected < 3; selected++) {
        final window = chipWindow(chips: chips, selected: selected, width: 34);
        expect(window.start, 0);
        expect(window.end, 3);
      }
    });

    test('a selection below the run slides the run down to it', () {
      final window = chipWindow(
        chips: _chipsOf(_labels),
        selected: 3,
        width: 34,
      );
      expect(window.start, 2);
      expect(window.end, 5);
    });

    test('a selection at the bottom centers its run', () {
      final window = chipWindow(
        chips: _chipsOf(_labels),
        selected: 4,
        width: 34,
      );
      expect(window.start, 2);
      expect(window.end, 5);
    });

    test('fills every cell it can before sliding', () {
      final window = chipWindow(
        chips: _chipsOf(_labels),
        selected: 4,
        width: 62,
      );
      expect(window.start, 0);
      expect(window.end, 5);
    });

    test('the selected index is clamped into the chips', () {
      final window = chipWindow(
        chips: _chipsOf(['AAAA', 'BBBB']),
        selected: 9,
        width: 20,
      );
      expect(window.start, 0);
      expect(window.end, 2);
    });
  });
}
