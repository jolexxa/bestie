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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [BackLink(onTap: onTap ?? () {})],
    ),
  ),
);

Cell _glyphCell(NoctermTester tester) => tester.terminalState.getCellAt(0, 0)!;

void main() {
  group('BackLink', () {
    test('rests muted and bold, one cell wide', () async {
      await testNocterm('back muted', size: _size, (tester) async {
        await tester.pumpComponent(_link());

        expect(screenText(tester).split('\n')[0].trimRight(), BackLink.glyph);
        expect(_glyphCell(tester).style.color, appThemeDefault.textMuted);
        expect(_glyphCell(tester).style.fontWeight, FontWeight.bold);
      });
    });

    test('lights under the mouse and climbs on a click', () async {
      var climbed = 0;
      await testNocterm('back hover', size: _size, (tester) async {
        await tester.pumpComponent(_link(onTap: () => climbed++));
        await tester.hover(0, 0);
        await tester.pump();
        expect(_glyphCell(tester).style.color, appThemeDefault.accent.text);

        await tester.tap(0, 0);
        expect(climbed, 1);
      });
    });
  });
}
