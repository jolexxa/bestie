import 'package:agents_use_case/agents_use_case.dart'
    show ConversationReplacement;
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// Outputs produced by the chat state machine.
@model
sealed class ChatOutput {
  const ChatOutput();
}

/// Blackboard data changed within the same state — re-derive UI state.
@model
final class StateUpdated extends ChatOutput {
  const StateUpdated();
}

/// The user chose a participant to chat with.
@model
final class ComposerFocusRequested extends ChatOutput {
  const ComposerFocusRequested();
}

/// The selection cursor moved (or zone entered). The view subscribes
/// to this signal to ensure the cursor is visible — calls
/// `ensureIndexVisible(position.itemIndex)` on its scroll controller.
@model
final class CursorMoved extends ChatOutput {
  const CursorMoved(this.position);

  final SelectionPosition position;
}

/// The chat scrolls a page [up] or down: the page key found nothing on
/// screen to land on.
@model
final class TimelinePageScrolled extends ChatOutput {
  const TimelinePageScrolled({required this.up});

  final bool up;
}

/// The user clicked a timeline item to read it.
@model
final class ItemClicked extends ChatOutput {
  const ItemClicked();
}

/// The user clicked the selected row again, and the inspector was already
/// showing what that row opens.
@model
final class SelectionRepeated extends ChatOutput {
  const SelectionRepeated();
}

/// A user message was accepted: it started a turn, or joined the one in
/// flight.
@model
final class MessageAccepted extends ChatOutput {
  const MessageAccepted(this.id, this.revision);

  final AgentSessionId id;
  final int revision;
}

/// The queued draft came back for editing — carries its text.
@model
final class DraftRecalled extends ChatOutput {
  const DraftRecalled(this.id, this.text);

  final AgentSessionId id;

  final String text;
}

/// Only live participants can retain editor state.
@model
final class DraftsRetained extends ChatOutput {
  const DraftsRetained(this.ids);

  final Set<AgentSessionId> ids;
}

/// The whole conversation was swapped out, and why.
@model
final class ConversationSwitched extends ChatOutput {
  const ConversationSwitched(this.replacement);

  final ConversationReplacement replacement;
}

/// The turn failed — carries error for display.
@model
final class TurnErrorLog extends ChatOutput {
  const TurnErrorLog(this.error);

  final String error;
}
