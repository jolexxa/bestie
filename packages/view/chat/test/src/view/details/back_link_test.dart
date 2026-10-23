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
  screenText(tester).split('\n')[0].indexOf(BackLink.glyph),
  0,
)!;

void main() {
  group('BackLink', () {
    test('is a chip around the glyph', () async {
      await testNocterm('back chip', size: _size, (tester) async {
        await tester.pumpComponent(_link());

        expect(
          screenText(tester).split('\n')[0].trimRight(),
          '${' ' * pillPadding}${BackLink.glyph}',
        );
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.surfaceChip,
        );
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
        await tester.hover(pillPadding, 0);
        await tester.pump();
        expect(
          _glyphCell(tester).style.backgroundColor,
          appThemeDefault.surfaceChipHover,
        );

        await tester.tap(pillPadding, 0);
        expect(climbed, 1);
      });
    });
  });
}
