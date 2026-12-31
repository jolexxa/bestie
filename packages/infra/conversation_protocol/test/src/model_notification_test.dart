import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

import 'entries.dart';

void main() {
  test('accepted notifications round-trip as model context only', () {
    final notification = ModelNotificationEntry(
      id: TranscriptEntryId.v7().value.uuid,
      timestamp: DateTime.utc(2026),
      text: 'Sandbox ready.',
    );
    final saved = data([notification]);
    final restored = AgentSessionDataMapper.fromJson(saved.toJson());
    final update = restored.entries.single as ModelNotificationEntry;
    expect(update, notification);
    final entry = update.transcriptEntry;
    expect(entry.id.value.uuid, notification.id);
    expect(entry.role, Role.user);
    expect(entry.includeInSummary, isFalse);
    expect(
      (entry.blocks.single as TranscriptParagraphBlock).text,
      '<bestie_notification>\nSandbox ready.\n</bestie_notification>',
    );
    expect(foldTimeline(restored.entries).items, isEmpty);
    final summary = ConversationSummary.fromSessionData(restored);
    expect(summary.hasUserMessage, isFalse);
    expect(summary.searchText, isEmpty);
  });
}
