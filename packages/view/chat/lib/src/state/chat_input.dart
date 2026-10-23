import 'package:bestie_chat_use_case/bestie_chat_use_case.dart'
    show ConversationReplacement;
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_repository/provider_repository.dart'
    show ProviderStatus;

/// Inputs to the chat state machine.
@model
sealed class ChatInput {
  const ChatInput();
}

/// Initialize chat and follow the provider up.
@model
final class Start extends ChatInput {
  const Start();
}

/// Submit a user message.
@model
final class Submit extends ChatInput {
  const Submit(this.message);

  final String message;
}

/// Cancel the current turn.
@model
final class Cancel extends ChatInput {
  const Cancel();
}

/// Hand the queued draft back to the composer for editing.
@model
final class RecallDraft extends ChatInput {
  const RecallDraft();
}

/// Clear all messages and start a fresh conversation.
@model
final class Clear extends ChatInput {
  const Clear();
}

/// A bare Escape reached the chat with no turn to stop. Two in quick
/// succession enter rewind.
@model
final class EscapePressed extends ChatInput {
  const EscapePressed();
}

/// Enter rewind: pick an earlier user message to cut the history back to.
@model
final class EnterRewind extends ChatInput {
  const EnterRewind();
}

/// Move the rewind cursor to the previous user message.
@model
final class RewindMoveUp extends ChatInput {
  const RewindMoveUp();
}

/// Move the rewind cursor to the next user message.
@model
final class RewindMoveDown extends ChatInput {
  const RewindMoveDown();
}

/// Cut the history back to the user message under the rewind cursor.
@model
final class ConfirmRewind extends ChatInput {
  const ConfirmRewind();
}

/// Leave rewind with the history untouched.
@model
final class CancelRewind extends ChatInput {
  const CancelRewind();
}

/// Dispose chat and clean up resources.
@model
final class Dispose extends ChatInput {
  const Dispose();
}

/// Jump the selection cursor directly to timeline item [itemIndex].
@model
final class SelectTimelineItem extends ChatInput {
  const SelectTimelineItem(this.itemIndex);

  final int itemIndex;
}

/// Put the cursor on timeline item [itemIndex] and scroll it into view.
@model
final class RevealTimelineItem extends ChatInput {
  const RevealTimelineItem(this.itemIndex);

  final int itemIndex;
}

/// A key paged the cursor onto timeline item [itemIndex]: it scrolls into
/// view, and a step keeps the inspector on its thread.
@model
final class PageToTimelineItem extends ChatInput {
  const PageToTimelineItem(this.itemIndex);

  final int itemIndex;
}

/// The viewport drifted away from the cursor (mouse scrolling, say) and the
/// view reports the item at its edge; the cursor snaps onto it without
/// scrolling or pulling the details pane forward.
@model
final class SelectVisibleItem extends ChatInput {
  const SelectVisibleItem(this.itemIndex);

  final int itemIndex;
}

/// Step the inspector's cursor [delta] cards along its thread.
@model
final class MoveInspectorCursor extends ChatInput {
  const MoveInspectorCursor(this.delta);

  final int delta;
}

/// Put the inspector's cursor on card [card].
@model
final class PlaceInspectorCursor extends ChatInput {
  const PlaceInspectorCursor(this.card);

  final int card;
}

/// Open what the inspector's cursor rests on.
@model
final class ActivateInspectorCard extends ChatInput {
  const ActivateInspectorCard();
}

/// Climb out of a drilled step to its thread.
@model
final class ClimbInspector extends ChatInput {
  const ClimbInspector();
}

/// Put the inspector's cursor back on the thread's end.
@model
final class ResumeInspectorFollowing extends ChatInput {
  const ResumeInspectorFollowing();
}

/// Point the inspector at the turn in flight.
@model
final class FollowLiveTurn extends ChatInput {
  const FollowLiveTurn();
}

/// Bridge input — fires when the embedded `SelectionLogic` emits
/// `PositionChanged`. The base `ChatState` handler re-emits this as
/// a `CursorMoved` chat-level output so the view's `onCursorMoved`
/// callback scrolls the cursor into view. Not intended for external
/// dispatchers; the ChatLogic constructor's binding is the only
/// producer.
@model
final class SelectionPositionChanged extends ChatInput {
  const SelectionPositionChanged(this.position);

  final SelectionPosition position;
}

/// Give pseudo-focus to the subagent zone (↓ off the end of the input).
@model
final class EnterSubagentZone extends ChatInput {
  const EnterSubagentZone();
}

/// Drop pseudo-focus back to the input field.
@model
final class ExitSubagentZone extends ChatInput {
  const ExitSubagentZone();
}

/// Move the zone highlight up one row (live-previews the viewed session).
@model
final class MoveSubagentUp extends ChatInput {
  const MoveSubagentUp();
}

/// Move the zone highlight down one row (live-previews the viewed session).
@model
final class MoveSubagentDown extends ChatInput {
  const MoveSubagentDown();
}

/// Stop the highlighted subagent.
@model
final class StopHighlightedSubagent extends ChatInput {
  const StopHighlightedSubagent();
}

/// Select the subagent at [index] (mouse click).
@model
final class SelectSubagentRow extends ChatInput {
  const SelectSubagentRow(this.index);

  final int index;
}

/// The subagent roster changed — pushed in from the use case stream.
@model
final class SubagentsChanged extends ChatInput {
  const SubagentsChanged(this.subagents);

  final List<SubagentSummary> subagents;
}

/// A value the state reads live from a use case changed; repaint.
@model
final class SourceChanged extends ChatInput {
  const SourceChanged();
}

/// Flip the details pane between the model's own input and the whole record.
@model
final class ToggleDebugView extends ChatInput {
  const ToggleDebugView();
}

/// The hosted provider's status changed.
@model
final class ProviderStatusChanged extends ChatInput {
  const ProviderStatusChanged(this.status);

  final ProviderStatus status;
}

/// The primary's history was swapped out wholesale — pushed in from the use
/// case stream once the new history is in place.
@model
final class ConversationReplaced extends ChatInput {
  const ConversationReplaced(this.replacement);

  final ConversationReplacement replacement;
}

/// Conversation repository state changed.
@model
final class ConversationStateChanged extends ChatInput {
  const ConversationStateChanged(this.conversationState);

  final ConversationState conversationState;
}

/// The user answered the sandbox gate.
@model
final class InitializeSandbox extends ChatInput {
  const InitializeSandbox();
}

/// The ask for write access in front of the user changed, so keyboard focus
/// starts over on deny.
@model
final class WriteAccessRequestChanged extends ChatInput {
  const WriteAccessRequestChanged();
}

/// The user answered the ask for write access in front of them.
@model
final class AnswerWriteAccess extends ChatInput {
  const AnswerWriteAccess({required this.allow});

  final bool allow;
}

/// The user moved keyboard focus to the other answer to the ask for write
/// access.
@model
final class ToggleWriteAccessChoice extends ChatInput {
  const ToggleWriteAccessChoice();
}

/// The user confirmed the answer keyboard focus rests on.
@model
final class ConfirmWriteAccess extends ChatInput {
  const ConfirmWriteAccess();
}
