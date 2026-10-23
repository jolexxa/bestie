import 'package:bestie_chat_view/src/view/components/message_item.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

TranscriptParagraphBlock _para(String text) =>
    TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text);

MessageTimelineItem _message({
  Role role = Role.assistant,
  List<TranscriptBlock> blocks = const [],
  bool running = false,
}) => MessageTimelineItem(
  id: 'msg-1',
  role: role,
  timestamp: DateTime.utc(2026),
  responseId: 0,
  blocks: blocks,
  running: running,
);

void main() {
  group('MessageItem', () {
    test('renders the text from the first column', () async {
      await testNocterm('answer text', (tester) async {
        await tester.pumpComponent(
          _themed(MessageItem(item: _message(blocks: [_para('the answer')]))),
        );

        expect(tester.terminalState.getCellAt(0, 0)?.char, 't');
        expect(tester.terminalState, containsText('the answer'));
      });
    });

    test('holds half-written math back while the answer is running', () async {
      await testNocterm('streaming math', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageItem(
              item: _message(blocks: [_para(r'so \(x^2')], running: true),
            ),
          ),
        );

        expect(tester.terminalState, containsText('so …'));
      });
    });

    test('shows half-written math verbatim once the answer settles', () async {
      await testNocterm('settled math', (tester) async {
        await tester.pumpComponent(
          _themed(MessageItem(item: _message(blocks: [_para(r'so \(x^2')]))),
        );

        expect(tester.terminalState, containsText(r'so \(x^2'));
      });
    });

    test('renders a no-content row in the muted color', () async {
      await testNocterm('empty message', (tester) async {
        await tester.pumpComponent(_themed(MessageItem(item: _message())));

        expect(tester.terminalState, containsText(MessageItem.empty));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.textMuted,
        );
      });
    });

    test('a block that is not prose ends the paragraph before it', () async {
      await testNocterm('reasoning between paragraphs', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageItem(
              item: _message(
                blocks: [
                  _para('first'),
                  TranscriptReasoningBlock(
                    id: TranscriptBlockId.v7(),
                    text: 'hmm',
                  ),
                  _para('second'),
                ],
              ),
            ),
          ),
        );

        final rows = screenText(tester).split('\n');
        expect(rows[0], 'first');
        expect(rows.where((row) => row == 'second'), hasLength(1));
        expect(tester.terminalState, isNot(containsText('hmm')));
      });
    });

    test('split paragraph blocks rejoin verbatim across a fence', () async {
      // The lexer may split one passage across paragraph blocks, even inside
      // a code fence; rendering each block separately would break the fence.
      await testNocterm('split paragraph blocks', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageItem(
              item: _message(
                blocks: [_para('```dart\n'), _para('final x = 1;\n```')],
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('final x = 1;'));
        expect(tester.terminalState, isNot(containsText('```')));
      });
    });
  });
}
