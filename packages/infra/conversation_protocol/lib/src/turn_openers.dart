import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/conversation_entry.dart';

/// Which user messages opened a turn, as opposed to joining one under way.
extension TurnOpeners on Iterable<ConversationEntry> {
  /// Ids of the user messages that opened a turn.
  Set<String> get turnOpeningMessageIds {
    final underWay = <int>{};
    final openers = <String>{};
    for (final entry in whereType<MessageEntry>()) {
      if (entry.entry.role != Role.user) {
        underWay.add(entry.responseId);
      } else if (!underWay.contains(entry.responseId)) {
        openers.add(entry.id);
      }
    }
    return openers;
  }
}
