import 'package:bestie_chat_view/src/view/details/back_link.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _size = Size(20, 3);

Component _link({required bool cursored, VoidCallback? onTap}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [BackLink(cursored: cursored, onTap: onTap ?? () {})],
    ),
  ),
);

Cell _glyphCell(NoctermTester tester) =>
    tester.terminalState.getCellAt(insetPadding, 0)!;

void main() {
  group('BackLink', () {
    test('rests muted on the inspector ground, inset from the edge', () async {
      await testNocterm('back muted', size: _size, (tester) async {
        await tester.pumpComponent(_link(cursored: false));

        final rows = screenText(tester).split('\n');
        expect(rows[0], '${' ' * insetPadding}${BackLink.glyph}');
        expect(_glyphCell(tester).style.color, appThemeDefault.textMuted);
        expect(_glyphCell(tester).style.fontWeight, FontWeight.bold);
        expect(
          _glyphCell(tester).style.backgroundColor,
          appThemeDefault.surfaceInspector,
        );
      });
    });

    test('lights under the cursor and names its key', () async {
      await testNocterm('back cursored', size: _size, (tester) async {
        await tester.pumpComponent(_link(cursored: true));

        final rows = screenText(tester).split('\n');
        expect(rows[0].trim(), '${BackLink.glyph} ${BackLink.hint}');
        expect(_glyphCell(tester).style.color, appThemeDefault.accent.text);
        final hint = tester.terminalState
            .getCellAt(rows[0].indexOf(BackLink.hint), 0)!
            .style;
        expect(hint.color, appThemeDefault.textMuted);
        expect(hint.fontWeight, FontWeight.bold);
      });
    });

    test('lights under the mouse and climbs on a click', () async {
      var climbed = 0;
      await testNocterm('back hover', size: _size, (tester) async {
        await tester.pumpComponent(
          _link(cursored: false, onTap: () => climbed++),
        );
        await tester.hover(insetPadding, 0);
        await tester.pump();
        expect(_glyphCell(tester).style.color, appThemeDefault.accent.text);
        expect(screenText(tester), isNot(contains(BackLink.hint)));

        await tester.tap(insetPadding, 0);
        expect(climbed, 1);
      });
    });
  });
}
