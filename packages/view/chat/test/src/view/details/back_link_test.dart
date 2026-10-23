import 'package:bestie_chat_view/src/view/details/back_link.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _size = Size(20, 3);

Component _link({VoidCallback? onTap}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [BackLink(onTap: onTap ?? () {})],
    ),
  ),
);

Cell _glyphCell(NoctermTester tester) => tester.terminalState.getCellAt(
  screenText(tester).split('\n')[0].indexOf(BackLink.hint.label),
  0,
)!;

void main() {
  group('BackLink', () {
    test('is Esc and a chip around the glyph', () async {
      await testNocterm('back chip', size: _size, (tester) async {
        await tester.pumpComponent(_link());

        expect(
          screenText(tester).split('\n')[0].trimRight(),
          '${BackLink.hint.key} ${' ' * pillPadding}${BackLink.hint.label}',
        );
        final key = tester.terminalState.getCellAt(0, 0)!.style;
        expect(key.color, appThemeDefault.textFaint);
        expect(key.fontWeight, isNot(FontWeight.bold));
        expect(
          _glyphCell(tester).style.backgroundColor,
          appThemeDefault.surfaceChip,
        );
      });
    });

    test('lifts under the mouse and climbs on a click', () async {
      var climbed = 0;
      await testNocterm('back hover', size: _size, (tester) async {
        await tester.pumpComponent(_link(onTap: () => climbed++));
        await tester.hover(0, 0);
        await tester.pump();
        expect(
          _glyphCell(tester).style.backgroundColor,
          appThemeDefault.surfaceChipHover,
        );
        expect(_glyphCell(tester).style.color, appThemeDefault.accent.text);

        await tester.tap(0, 0);
        expect(climbed, 1);
      });
    });
  });
}
