import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

MessageEntry _message(String id, Role role, {required int responseId}) =>
    MessageEntry(
      id: id,
      timestamp: DateTime.utc(2025),
      responseId: responseId,
      entry: TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: role,
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: id),
        ],
      ),
    );

void main() {
  test('a user message opens a turn unless the model already spoke in it', () {
    final entries = [
      _message('opener', Role.user, responseId: 1),
      _message('reply', Role.assistant, responseId: 1),
      _message('joined', Role.user, responseId: 1),
      _message('next', Role.user, responseId: 2),
      _message('tool', Role.tool, responseId: 2),
      _message('joined-after-tool', Role.user, responseId: 2),
    ];

    expect(entries.turnOpeningMessageIds, {'opener', 'next'});
  });

  test('a second user message before any reply still opens the turn', () {
    final entries = [
      _message('first', Role.user, responseId: 1),
      _message('second', Role.user, responseId: 1),
    ];

    expect(entries.turnOpeningMessageIds, {'first', 'second'});
  });
}
