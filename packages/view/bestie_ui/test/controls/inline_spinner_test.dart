import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

void main() {
  group('InlineSpinner', () {
    test('spins in the info color unless told otherwise', () async {
      await testNocterm('spinner colors', size: const Size(4, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(const InlineSpinner()));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.info.text,
        );

        await tester.pumpComponent(
          _themed(
            InlineSpinner(
              color: appThemeDefault.accent.text,
              backgroundColor: appThemeDefault.surfaceChip,
            ),
          ),
        );
        final cell = tester.terminalState.getCellAt(0, 0)!.style;
        expect(cell.color, appThemeDefault.accent.text);
        expect(cell.backgroundColor, appThemeDefault.surfaceChip);
      });
    });

    test('advances a frame on its own clock and stops when gone', () async {
      await testNocterm('spinner frames', size: const Size(4, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(const InlineSpinner()));
        final first = tester.terminalState.getCellAt(0, 0)!.char;

        await Future<void>.delayed(const Duration(milliseconds: 150));
        await tester.pump();
        expect(tester.terminalState.getCellAt(0, 0)!.char, isNot(first));

        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}
