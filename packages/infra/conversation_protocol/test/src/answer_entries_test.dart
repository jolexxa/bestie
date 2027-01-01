import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

import 'entries.dart';

void main() {
  test('only the final assistant message designates the answer', () {
    final entries = <ConversationEntry>[msgUser('question')];
    expect(entries.answerParagraphs, isEmpty);
    entries
      ..add(msgAsst('previous'))
      ..add(msgAsst('  '));
    expect(entries.answerParagraphs, isEmpty);
    entries.add(msgAsst('abcdefgh'));
    final paragraph = entries.answerParagraphs.single;
    expect(paragraph.text, 'abcdefgh');
    expect(paragraph.tokensIn(paragraph.text), 2);
  });

  test('a recorded count takes precedence over a text estimate', () {
    final block = TranscriptParagraphBlock(
      id: TranscriptBlockId.v7(),
      text: 'words',
      stat: BlockStat(
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
        tokenCount: 7,
      ),
    );
    expect(block.tokensIn(block.text), 7);
  });
}
