import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';

class _History extends Mock implements AgentTranscript {}

AgentAvailable observed({
  String id = primaryAgentSessionId,
  String openId = 'open',
  ConversationState conversation = const ConversationIdle(
    timeline: ConversationTimeline.empty,
    conversationPhase: ConversationPhase.idle,
  ),
  FollowUpQueueState queue = FollowUpQueueState.empty,
}) => AgentAvailable(
  openId: openId,
  agentId: id,
  conversation: conversation,
  followUps: queue,
  committed: _History(),
  positionId: null,
);
