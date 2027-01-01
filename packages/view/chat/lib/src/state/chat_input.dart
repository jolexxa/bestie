import 'package:agent_repository/agent_repository.dart'
    show ComposerDraft, RewindResult, RewindTarget;
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_repository/provider_repository.dart'
    show ProviderStatus;
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';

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
  const Submit(this.message, {this.revision = 0, this.draftId});
  final String? draftId;

  final String message;
  final int revision;
}

@model
final class SubmissionResolved extends ChatInput {
  const SubmissionResolved(
    this.id,
    this.revision, {
    required this.accepted,
    this.draftId,
  });
  final String? draftId;

  final AgentSessionId id;
  final int revision;
  final bool accepted;
}

@model
final class ViewedSessionChanged extends ChatInput {
  const ViewedSessionChanged(this.id);
  final AgentSessionId id;
}

@model
final class ViewedConversationChanged extends ChatInput {
  const ViewedConversationChanged(this.id);
  final AgentSessionId id;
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

/// PgUp ([up]) or PgDn through the timeline. [landing] is the row the
/// view offers the cursor, or null when there is nothing on screen to land
/// on and the page should scroll instead.
@model
final class PageTimeline extends ChatInput {
  const PageTimeline({required this.up, this.landing});

  final bool up;
  final int? landing;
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

/// Give the agents zone focus (↓ off the end of the input).
@model
final class EnterAgentsZone extends ChatInput {
  const EnterAgentsZone();
}

/// Move the zone highlight up a row.
@model
final class ZoneUp extends ChatInput {
  const ZoneUp();
}

/// Move the zone highlight down a row.
@model
final class ZoneDown extends ChatInput {
  const ZoneDown();
}

/// Move zone focus into the highlighted agent's jobs.
@model
final class ZoneIntoJobs extends ChatInput {
  const ZoneIntoJobs();
}

/// Move zone focus back to the agents.
@model
final class ZoneBackToAgents extends ChatInput {
  const ZoneBackToAgents();
}

/// Stop what the zone highlights: a running subagent or a job.
@model
final class ZoneStop extends ChatInput {
  const ZoneStop();
}

/// Remove an ended call from the roster by its stable identity.
@model
final class DismissVoice extends ChatInput {
  const DismissVoice(this.id);

  final AgentSessionId id;
}

/// Focus the zone's agent at [index] (a click).
@model
final class SelectZoneAgent extends ChatInput {
  const SelectZoneAgent(this.index);

  final int index;
}

/// Focus the zone's job at [index] (a click).
@model
final class SelectZoneJob extends ChatInput {
  const SelectZoneJob(this.index);

  final int index;
}

/// The subagent roster changed — pushed in from the use case stream.
@model
final class SubagentsChanged extends ChatInput {
  const SubagentsChanged(this.subagents);

  final List<SubagentSummary> subagents;
}

/// The background jobs changed — pushed in from the use case stream.
@model
final class ZoneJobsUpdated extends ChatInput {
  const ZoneJobsUpdated(this.jobs);

  final Map<AgentSessionId, List<JobRunningInBackground>> jobs;
}

/// The zone moved its highlight to agent [id]. Not intended for external
/// dispatchers; the zone's binding is the only producer.
@model
final class ZoneAgentHighlighted extends ChatInput {
  const ZoneAgentHighlighted(this.id);

  final AgentSessionId id;
}

/// The zone moved its highlight to [job]. Not intended for external
/// dispatchers; the zone's binding is the only producer.
@model
final class ZoneJobHighlighted extends ChatInput {
  const ZoneJobHighlighted(this.job);

  final JobRunningInBackground job;
}

/// Zone focus left the jobs. Not intended for external dispatchers; the
/// zone's binding is the only producer.
@model
final class ZoneJobReleased extends ChatInput {
  const ZoneJobReleased();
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

@model
final class RewindResolved extends ChatInput {
  const RewindResolved(this.target, this.result);
  final RewindTarget target;
  final RewindResult result;
}

@model
final class DraftChanged extends ChatInput {
  const DraftChanged(this.draft);
  final ComposerDraft? draft;
}

/// Conversation repository state changed.
@model
final class ConversationStateChanged extends ChatInput {
  const ConversationStateChanged(this.conversationState);

  final ConversationState conversationState;
}

/// The permission request in front of the user changed, so keyboard focus
/// starts over on deny.
@model
final class ApprovalRequestChanged extends ChatInput {
  const ApprovalRequestChanged(this.request);
  final ApprovalRequest? request;
}

/// The user answered the permission request in front of them.
@model
final class AnswerApproval extends ChatInput {
  const AnswerApproval(this.id, {required this.allow});
  final String id;

  final bool allow;
}

/// The user moved keyboard focus to the other answer to the ask for write
/// access.
@model
final class ToggleApprovalChoice extends ChatInput {
  const ToggleApprovalChoice();
}

/// The user confirmed the answer keyboard focus rests on.
@model
final class ConfirmApproval extends ChatInput {
  const ConfirmApproval(this.id);
  final String id;
}
