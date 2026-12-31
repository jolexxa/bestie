import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  MessageEntry message({
    MessageOrigin origin = MessageOrigin.spoken,
    Role role = Role.user,
    List<TranscriptBlock>? blocks,
  }) {
    final id = TranscriptEntryId.v7();
    return MessageEntry(
      id: id.value.uuid,
      timestamp: DateTime.utc(2026),
      responseId: 1,
      origin: origin,
      entry: TranscriptEntry(
        id: id,
        role: role,
        blocks:
            blocks ??
            [
              TranscriptParagraphBlock(
                id: TranscriptBlockId.v7(),
                text: 'can you, can you check',
              ),
            ],
      ),
    );
  }

  test('only the model sees the spoken hint and it survives a reload', () {
    final original = message();
    final encoded = original.toJson();
    expect(encoded, isNot(contains('[spoken]')));
    final loaded = ConversationEntryMapper.fromJson(encoded) as MessageEntry;
    expect(loaded.origin, MessageOrigin.spoken);
    final visible = loaded.entry.blocks.single as TranscriptParagraphBlock;
    expect(visible.text, 'can you, can you check');
    final model = loaded.transcriptEntry;
    expect(model.id, loaded.entry.id);
    expect(model.blocks.single.id, visible.id);
    expect(
      (model.blocks.single as TranscriptParagraphBlock).text,
      '[spoken] can you, can you check',
    );
    expect(loaded.transcriptEntry, model);
  });

  test('typed and legacy entries keep their original model input', () {
    final typed = message(origin: MessageOrigin.written);
    expect(typed.transcriptEntry, same(typed.entry));
    final legacy = typed.toMap()..remove('origin');
    final loaded = ConversationEntryMapper.fromMap(legacy) as MessageEntry;
    expect(loaded.origin, MessageOrigin.written);
    expect(loaded.transcriptEntry, loaded.entry);
  });

  test('only a user paragraph can carry a speech hint', () {
    final assistant = message(role: Role.assistant);
    final empty = message(blocks: const []);
    expect(assistant.transcriptEntry, same(assistant.entry));
    expect(empty.transcriptEntry, same(empty.entry));
  });
}
