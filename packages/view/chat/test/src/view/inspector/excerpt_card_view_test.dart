import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_chat_view/src/view/inspector/excerpt_card_view.dart';
import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _size = Size(30, 8);
final _when = DateTime.utc(2026);

MessageTimelineItem _message(
  Role role,
  String text, {
  bool running = false,
}) => MessageTimelineItem(
  id: 'm',
  role: role,
  timestamp: _when,
  responseId: 1,
  running: running,
  blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text)],
);

Component _card(
  MessageTimelineItem message, {
  bool cursored = false,
  bool barred = false,
}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: SizeClassProvider(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcerptCardView(message: message, cursored: cursored, barred: barred),
        ],
      ),
    ),
  ),
);

List<String> _rows(NoctermTester tester) => screenText(tester).split('\n');

TextStyle _styleOf(NoctermTester tester, String text) {
  final rows = _rows(tester);
  final row = rows.indexWhere((line) => line.contains(text));
  return tester.terminalState.getCellAt(rows[row].indexOf(text), row)!.style;
}

void main() {
  group('ExcerptCardView', () {
    test('names the speaker in their ink over the text', () async {
      await testNocterm('excerpt', size: _size, (tester) async {
        await tester.pumpComponent(_card(_message(Role.user, 'hi there')));

        final rows = _rows(tester);
        expect(rows[1].trim(), TimelineRole.user.label);
        expect(rows[2].trim(), 'hi there');
        final label = _styleOf(tester, TimelineRole.user.label);
        expect(label.color, TimelineRole.user.ink(appThemeDefault));
        expect(label.fontWeight, FontWeight.bold);
        expect(_styleOf(tester, 'hi').color, appThemeDefault.textSecondary);
        expect(screenText(tester), isNot(contains(ExcerptCardView.caret)));
      });
    });

    test('keeps two lines and cuts the rest', () async {
      await testNocterm('excerpt clipped', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(_message(Role.assistant, 'one\ntwo\nthree')),
        );

        final rows = _rows(tester);
        expect(rows[1].trim(), TimelineRole.agent.label);
        expect(rows[2].trim(), 'one');
        expect(rows[3].trim(), startsWith('two'));
        expect(screenText(tester), isNot(contains('three')));
      });
    });

    test('carets text still being written', () async {
      await testNocterm('excerpt live', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(_message(Role.assistant, 'so far', running: true)),
        );

        expect(_rows(tester)[2].trim(), 'so far${ExcerptCardView.caret}');
        expect(
          _styleOf(tester, ExcerptCardView.caret).color,
          appThemeDefault.textFaint,
        );
      });
    });

    test('bars the cursored card while the pane has the keys', () async {
      await testNocterm('excerpt bar', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(_message(Role.user, 'hi'), cursored: true, barred: true),
        );

        expect(
          tester.terminalState.getCellAt(0, 1)!.char,
          ThreadCardFrame.bar,
        );
      });
    });
  });
}
