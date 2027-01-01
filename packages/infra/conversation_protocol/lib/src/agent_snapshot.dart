import 'package:conversation_protocol/src/agent_session_id.dart';
import 'package:conversation_protocol/src/agent_transcript.dart';
import 'package:conversation_protocol/src/conversation_state.dart';
import 'package:conversation_protocol/src/follow_up_queue.dart';
import 'package:intentions/intentions.dart';

@model
final class ComposerDraft {
  const ComposerDraft(this.id, this.text);
  final String id;
  final String text;
}

/// One observation of an agent within a particular open conversation.
@model
sealed class AgentSnapshot {
  const AgentSnapshot({required this.openId, required this.agentId});
  final String openId;
  final AgentSessionId agentId;

  String? get headline;
  ConversationState? get conversation;
  FollowUpQueueState? get followUps;
  ComposerDraft? get draft;
}

/// The timeline includes the live suffix of this committed position.
@model
final class AgentAvailable extends AgentSnapshot {
  const AgentAvailable({
    required super.openId,
    required super.agentId,
    required this.committed,
    required this.positionId,
    required this.conversation,
    required this.followUps,
    this.draft,
    this.headline,
  });
  final AgentTranscript committed;
  @override
  final String? headline;
  final String? positionId;
  @override
  final ConversationState conversation;
  @override
  final FollowUpQueueState followUps;
  @override
  final ComposerDraft? draft;
}

@model
final class AgentUnavailable extends AgentSnapshot {
  const AgentUnavailable({required super.openId, required super.agentId});
  @override
  String? get headline => null;
  @override
  ConversationState? get conversation => null;
  @override
  FollowUpQueueState? get followUps => null;
  @override
  ComposerDraft? get draft => null;
}
