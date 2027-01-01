import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('a draft is listed even when the selected history has no prose', () {
    ConversationSummary summary(String title) => ConversationSummary(
      id: 'saved',
      workingDirectory: '/work',
      createdAt: DateTime.utc(2025),
      updatedAt: DateTime.utc(2026),
      firstUserMessage: title,
      searchText: '',
    );
    expect(summary('').hasUserMessage, isFalse);
    expect(summary('Draft').hasUserMessage, isTrue);
  });
}
