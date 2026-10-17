import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import 'chrome_harness.dart';

void main() {
  group('KeyHint', () {
    test('is as wide as its key, a space and its word', () {
      expect(const KeyHint('Esc', 'Stop').width, 8);
      expect(const KeyHint('Ctrl+P', 'Palette').width, 14);
    });

    test('compares by value', () {
      expect(const KeyHint('Esc', 'Stop'), const KeyHint('Esc', 'Stop'));
      expect(
        const KeyHint('Esc', 'Stop').hashCode,
        const KeyHint('Esc', 'Stop').hashCode,
      );
      expect(const KeyHint('Esc', 'Stop'), isNot(const KeyHint('Esc', 'Back')));
    });

    test('a line of hints keeps the reading gap between them', () {
      const hints = [KeyHint('Esc', 'Close'), KeyHint('Tab', 'Pages')];
      expect(keyHintsWidth(hints), 9 + readingGap + 9);
      expect(keyHintsWidth(const []), 0);
    });

    test('draws each key bold and muted, its word fainter', () async {
      await testNocterm('key hint line', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(
            const KeyHintLine([
              KeyHint('Esc', 'Close'),
              KeyHint('Tab', 'Pages'),
            ]),
          ),
        );

        expect(screenText(tester), startsWith('Esc Close   Tab Pages'));
        final key = tester.terminalState.getCellAt(0, 0)!.style;
        expect(key.color, appThemeDefault.textMuted);
        expect(key.fontWeight, FontWeight.bold);
        expect(
          tester.terminalState.getCellAt(4, 0)!.style.color,
          appThemeDefault.textFaint,
        );
      });
    });
  });
}
