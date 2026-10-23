import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

Component _gutter({required bool selected, bool hovered = false}) => AppTheme(
  data: appThemeDefault,
  child: SelectionGutter(
    selected: selected,
    hovered: hovered,
    child: const Text('row'),
  ),
);

void main() {
  group('SelectionGutter', () {
    test('draws the focus bar while selected', () async {
      await testNocterm('selected', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_gutter(selected: true, hovered: true));
        expect(screenText(tester), '┃ row');
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.borderFocus,
        );
      });
    });

    test('draws the subtle bar while only hovered', () async {
      await testNocterm('hovered', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_gutter(selected: false, hovered: true));
        expect(screenText(tester), '┃ row');
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.borderSubtle,
        );
      });
    });

    test('keeps its gutter blank otherwise', () async {
      await testNocterm('plain', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_gutter(selected: false));
        expect(screenText(tester), '  row');
      });
    });
  });
}
