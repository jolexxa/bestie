import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

const _size = Size(24, 6);

/// The columns Guttered keeps for the bar and its gap.
const _gutter = 2;

Component _frame({
  required bool cursored,
  required bool barred,
  VoidCallback? onTap,
  VoidCallback? onActivate,
}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: SizeClassProvider(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ThreadCardFrame(
            cursored: cursored,
            barred: barred,
            onTap: onTap,
            onActivate: onActivate,
            child: const Text('body'),
          ),
          const Text('after'),
        ],
      ),
    ),
  ),
);

Cell _bodyCell(NoctermTester tester) {
  final rows = screenText(tester).split('\n');
  final row = rows.indexWhere((line) => line.contains('body'));
  return tester.terminalState.getCellAt(rows[row].indexOf('body'), row)!;
}

void main() {
  group('ThreadCardFrame', () {
    test('pads the body on the card surface and leaves a row after', () async {
      await testNocterm('frame plain', size: _size, (tester) async {
        await tester.pumpComponent(_frame(cursored: false, barred: false));

        final rows = screenText(tester).split('\n');
        expect(rows[0].trim(), isEmpty);
        expect(rows[1], '${' ' * (_gutter + cardPaddingColumnsNarrow)}body');
        expect(rows[2].trim(), isEmpty);
        expect(rows[3].trim(), isEmpty);
        expect(rows[4], 'after');
        expect(
          _bodyCell(tester).style.backgroundColor,
          appThemeDefault.surfaceCard,
        );
      });
    });

    test('lifts under the mouse and is selected under the cursor', () async {
      await testNocterm('frame fills', size: _size, (tester) async {
        await tester.pumpComponent(_frame(cursored: false, barred: false));
        await tester.hover(4, 1);
        await tester.pump();
        expect(
          _bodyCell(tester).style.backgroundColor,
          appThemeDefault.surfaceHover,
        );

        await tester.pumpComponent(_frame(cursored: true, barred: false));
        expect(
          _bodyCell(tester).style.backgroundColor,
          appThemeDefault.surfaceSelected,
        );
        expect(tester.terminalState.getCellAt(0, 1)!.char, ' ');
      });
    });

    test('bars the cursored card only while the pane has the keys', () async {
      await testNocterm('frame bar', size: _size, (tester) async {
        await tester.pumpComponent(_frame(cursored: true, barred: true));
        final bar = tester.terminalState.getCellAt(0, 1)!;
        expect(bar.char, ThreadCardFrame.bar);
        expect(bar.style.color, appThemeDefault.accent.text);

        await tester.pumpComponent(_frame(cursored: false, barred: true));
        expect(tester.terminalState.getCellAt(0, 1)!.char, ' ');
      });
    });

    test('a click taps and a double click activates', () async {
      var taps = 0;
      var activations = 0;
      await testNocterm('frame clicks', size: _size, (tester) async {
        await tester.pumpComponent(
          _frame(
            cursored: false,
            barred: false,
            onTap: () => taps++,
            onActivate: () => activations++,
          ),
        );
        await tester.tap(4, 1);
        expect(taps, 1);
        expect(activations, 0);
        await tester.tap(4, 1);
        expect(activations, 1);
      });
    });
  });
}
