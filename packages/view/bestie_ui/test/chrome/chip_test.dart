import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import 'chrome_harness.dart';

void main() {
  group('Chip', () {
    test('is its label inside the pill padding, plus the close glyph', () {
      expect(Chip.widthOf('{ }', closable: false), 5);
      expect(Chip.widthOf('zsh', closable: true), 7);
    });

    test(
      'names the key that closes it while its close button is hovered',
      () async {
        await testNocterm('chip close key', size: referenceXs, (tester) async {
          var closed = 0;
          await tester.pumpComponent(
            chromed(
              Row(
                children: [
                  Chip(
                    label: 'zsh',
                    active: true,
                    onClose: () => closed++,
                    closeKey: 'Ctrl+W',
                  ),
                  const Text('|'),
                ],
              ),
            ),
          );

          expect(screenText(tester), startsWith(' zsh × |'));
          await tester.hover(5, 0);
          expect(screenText(tester), startsWith(' zsh Ctrl+W × |'));
          await tester.tap(6, 0);
          expect(closed, 1);
        });
      },
    );

    test('a spacer keeps the cells of the chip it stands in for', () async {
      await testNocterm('spacer', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(Row(children: [Chip.spacer('{ }'), const Text('|')])),
        );

        expect(screenText(tester), startsWith('     |'));
      });
    });

    test('lights up when active', () async {
      await testNocterm('active chip', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(
            const Row(children: [Chip(label: '{ }', active: true)]),
          ),
        );

        expect(screenText(tester), startsWith(' { }'));
        final cell = tester.terminalState.getCellAt(1, 0)!.style;
        expect(cell.color, appThemeDefault.accent.onSolid);
        expect(cell.backgroundColor, appThemeDefault.accent.solid);
        expect(cell.fontWeight, FontWeight.bold);
      });
    });

    test('lights up in its role', () async {
      await testNocterm('role chip', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(
            const Row(
              children: [
                Chip(label: 'Dbg', active: true, role: ThemeRole.warning),
              ],
            ),
          ),
        );

        final cell = tester.terminalState.getCellAt(1, 0)!.style;
        expect(cell.color, appThemeDefault.warning.onSolid);
        expect(cell.backgroundColor, appThemeDefault.warning.solid);
      });
    });

    test('sits on the chip surface when inactive and lifts on hover', () async {
      await testNocterm('inactive chip', size: referenceXs, (tester) async {
        await tester.pumpComponent(
          chromed(
            const Row(children: [Chip(label: 'Details', active: false)]),
          ),
        );

        Color? background() =>
            tester.terminalState.getCellAt(2, 0)!.style.backgroundColor;
        expect(background(), appThemeDefault.surfaceChip);

        await tester.hover(2, 0);
        expect(background(), appThemeDefault.surfaceChipHover);
      });
    });

    test('selects on click and closes from its glyph', () async {
      await testNocterm('chip clicks', size: referenceXs, (tester) async {
        var selected = 0;
        var closed = 0;
        await tester.pumpComponent(
          chromed(
            Row(
              children: [
                Chip(
                  label: 'zsh',
                  active: false,
                  onTap: () => selected++,
                  onClose: () => closed++,
                ),
              ],
            ),
          ),
        );

        expect(screenText(tester), startsWith(' zsh ×'));
        await tester.tap(2, 0);
        expect(selected, 1);
        expect(closed, 0);

        await tester.hover(5, 0);
        final close = tester.terminalState.getCellAt(5, 0)!.style;
        expect(close.color, appThemeDefault.danger.onSolid);
        expect(close.backgroundColor, appThemeDefault.danger.solid);
        await tester.tap(5, 0);
        expect(closed, 1);
      });
    });

    test('draws inert and ignores taps when disabled', () async {
      await testNocterm('disabled chip', size: referenceXs, (tester) async {
        var taps = 0;
        await tester.pumpComponent(
          chromed(
            Row(
              children: [
                Chip(
                  label: 'Dbg',
                  active: true,
                  role: ThemeRole.warning,
                  enabled: false,
                  onTap: () => taps++,
                ),
              ],
            ),
          ),
        );

        TextStyle cell() => tester.terminalState.getCellAt(1, 0)!.style;
        expect(cell().color, appThemeDefault.textDisabled);
        expect(cell().backgroundColor, appThemeDefault.surfaceChip);
        expect(cell().fontWeight, FontWeight.normal);

        await tester.hover(1, 0);
        expect(cell().backgroundColor, appThemeDefault.surfaceChip);

        await tester.tap(1, 0);
        expect(taps, 0);
      });
    });
  });
}
