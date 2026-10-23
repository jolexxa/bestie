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

    test('draws each key faint, its word bold and muted', () async {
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
        expect(key.color, appThemeDefault.textFaint);
        expect(key.fontWeight, isNot(FontWeight.bold));
        final word = tester.terminalState.getCellAt(4, 0)!.style;
        expect(word.color, appThemeDefault.textMuted);
        expect(word.fontWeight, FontWeight.bold);
      });
    });
  });

  group('KeyHintLine', () {
    test('reads disabled while its keys do nothing', () async {
      await testNocterm('key hint disabled', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(const KeyHintLine([KeyHint('Esc', 'Stop')], enabled: false)),
        );

        for (final column in [0, 4]) {
          expect(
            tester.terminalState.getCellAt(column, 0)!.style.color,
            appThemeDefault.textDisabled,
          );
        }
      });
    });
  });

  group('KeyHintButton', () {
    const hint = KeyHint('Esc', '‹', icon: true);

    test('is as wide as its key, a space and its glyph, chip padding too', () {
      expect(KeyHintButton.widthOf(hint), 5);
      expect(KeyHintButton.widthOf(hint, keyShown: KeyShown.never), 1);
      expect(KeyHintButton.widthOf(hint, keyShown: KeyShown.onHover), 1);
      expect(KeyHintButton.widthOf(hint, chip: true), 5 + 2 * pillPadding);
    });

    test('draws the key faint, then the glyph, and taps', () async {
      var taps = 0;
      await testNocterm('key hint button', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(KeyHintButton(hint: hint, onTap: () => taps++)),
        );

        expect(screenText(tester), startsWith('Esc ‹'));
        final key = tester.terminalState.getCellAt(0, 0)!.style;
        expect(key.color, appThemeDefault.textFaint);
        expect(key.fontWeight, isNot(FontWeight.bold));
        final glyph = tester.terminalState.getCellAt(4, 0)!.style;
        expect(glyph.color, appThemeDefault.textMuted);
        expect(glyph.fontWeight, isNot(FontWeight.bold));

        await tester.tap(4, 0);
        expect(taps, 1);
      });
    });

    test('draws a word bold', () async {
      await testNocterm('key hint word', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(
            KeyHintButton(hint: const KeyHint('Esc', 'Stop'), onTap: () {}),
          ),
        );

        final word = tester.terminalState.getCellAt(4, 0)!.style;
        expect(word.color, appThemeDefault.textMuted);
        expect(word.fontWeight, FontWeight.bold);
      });
    });

    test('lifts under the mouse and lights the glyph', () async {
      await testNocterm('key hint button hover', size: referenceXs, (
        tester,
      ) async {
        await tester.pumpComponent(
          chromed(KeyHintButton(hint: hint, onTap: () {})),
        );
        await tester.hover(4, 0);
        await tester.pump();

        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.surfaceHover,
        );
        expect(
          tester.terminalState.getCellAt(4, 0)!.style.color,
          appThemeDefault.accent.text,
        );
      });
    });

    test('draws the glyph alone in its own ink when unkeyed', () async {
      await testNocterm('key hint button bare', size: referenceXs, (
        tester,
      ) async {
        await tester.pumpComponent(
          chromed(
            KeyHintButton(
              hint: hint,
              onTap: () {},
              keyShown: KeyShown.never,
              ink: appThemeDefault.accent.text,
            ),
          ),
        );

        expect(screenText(tester), startsWith('‹'));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.accent.text,
        );
      });
    });

    test('sets the glyph on a chip that lifts under the mouse', () async {
      await testNocterm('key hint button chip', size: referenceXs, (
        tester,
      ) async {
        await tester.pumpComponent(
          chromed(KeyHintButton(hint: hint, onTap: () {}, chip: true)),
        );
        const glyph = 4 + pillPadding;

        expect(screenText(tester), startsWith('Esc ${' ' * pillPadding}‹'));
        expect(
          tester.terminalState.getCellAt(glyph, 0)!.style.backgroundColor,
          appThemeDefault.surfaceChip,
        );
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          isNot(appThemeDefault.surfaceHover),
        );

        await tester.hover(glyph, 0);
        await tester.pump();
        expect(
          tester.terminalState.getCellAt(glyph, 0)!.style.backgroundColor,
          appThemeDefault.surfaceChipHover,
        );
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          isNot(appThemeDefault.surfaceHover),
        );
      });
    });

    test('names its key inside the chip only while hovered', () async {
      await testNocterm('key hint button reveal', size: referenceXs, (
        tester,
      ) async {
        await tester.pumpComponent(
          chromed(
            KeyHintButton(
              hint: hint,
              onTap: () {},
              keyShown: KeyShown.onHover,
              chip: true,
            ),
          ),
        );
        expect(screenText(tester), startsWith('${' ' * pillPadding}‹'));

        await tester.hover(pillPadding, 0);
        await tester.pump();
        expect(
          screenText(tester),
          startsWith('${' ' * pillPadding}Esc ‹'),
        );
        for (var column = 0; column < 4 + 2 * pillPadding; column++) {
          expect(
            tester.terminalState.getCellAt(column, 0)!.style.backgroundColor,
            appThemeDefault.surfaceChipHover,
          );
        }
        expect(
          tester.terminalState.getCellAt(pillPadding, 0)!.style.color,
          appThemeDefault.textFaint,
        );
      });
    });
  });
}
