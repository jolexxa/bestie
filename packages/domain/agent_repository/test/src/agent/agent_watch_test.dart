import 'package:agent_repository/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final class _Watcher extends Mock implements AgentSession {}

final class _Queue extends Mock implements FollowUpQueue {}

final class _Approval extends Mock implements LiveApproval {}

void main() {
  final selected = SessionRevision(
    id: 'retained',
    version: 1,
    primaryId: primaryAgentSessionId,
    operations: const [],
  );
  const idle = ConversationIdle(
    timeline: ConversationTimeline.empty,
    conversationPhase: ConversationPhase.idle,
  );
  const identity = ToolCallIdentity(
    conversationId: 'session',
    agentId: primaryAgentSessionId,
    responseId: 'response',
    callId: 'call',
  );

  test('a restored background job has one watchable reference', () {
    const job = JobRunningInBackground(identity: identity, toolName: 'bash');
    final watches = WatchRegistry()..background(job);
    final before = watches.activity(primaryAgentSessionId, idle);
    expect(before, contains('Job BESTIE bash ['));
    watches.background(job);
    expect(watches.activity(primaryAgentSessionId, idle), before);
  });

  test('a stopped turn resolves its outstanding foreground tools', () {
    final registry = WatchRegistry()
      ..started(primaryAgentSessionId, const [])
      ..invoked(
        primaryAgentSessionId,
        const ToolCallDefault(
          id: 'fg',
          name: 'shell',
          arguments: {},
        ),
      );
    final activity = registry.activity(primaryAgentSessionId, idle);
    final ref = activity.split('Tool BESTIE shell [').last.split(']').first;
    registry.ended(
      primaryAgentSessionId,
      const TurnStopped(),
      originId: 'stop',
    );
    expect(registry.origin(ref), 'stop');
    expect(
      registry.activity(primaryAgentSessionId, idle),
      isNot(contains(ref)),
    );
  });

  test('a job survives a displaced worker only with its own handoff', () {
    final worker = identity.copyWith(agentId: 'worker');
    const response = ToolCallInBackground(
      callId: 'call',
      toolName: 'bash',
      content: 'private',
    );
    final revision = selected.append(
      id: 'job',
      operations: [
        CallEvidence(
          id: 'handoff',
          stepId: 'step',
          agentId: 'worker',
          response: response,
        ),
      ],
    );
    final registry = WatchRegistry()
      ..workerStarted('worker', const AgentName('WORK'), originId: 'start')
      ..background(JobRunningInBackground(identity: worker, toolName: 'bash'))
      ..rewind({'worker'}, revision);
    expect(registry.workerJobs('worker'), contains('Job WORK bash ['));
    registry.rewind({}, selected);
    expect(registry.workerJobs('worker'), isNull);
  });

  test('only a displaced call revokes its pending approval', () {
    final request = _Approval();
    when(() => request.id).thenReturn('ask');
    when(() => request.current).thenReturn(true);
    when(() => request.identity).thenReturn(identity);
    final watches = WatchRegistry();
    final recipient = _Watcher();
    final queue = _Queue();
    when(() => recipient.id).thenReturn('voice');
    when(() => recipient.followUps).thenReturn(queue);
    final primary = watches.activity(primaryAgentSessionId, idle);
    final target = primary.split('Agent BESTIE [').last.split(']').first;
    expect(
      watches.register(
        recipient,
        SessionRole.voice,
        target,
        WatchEvent.approval,
      ),
      isA<WatchRegistered>(),
    );
    watches
      ..approvalChanged(request)
      ..cancelAll('another watcher');
    verifyNever(() => queue.discard(any()));
    watches.rewind({'another call'}, selected);
    expect(
      watches.activity(primaryAgentSessionId, idle),
      contains('Approval: pending'),
    );
    watches.rewind({identity.callId}, selected);
    expect(
      watches.activity(primaryAgentSessionId, idle),
      contains('Approval: none'),
    );
    verify(() => queue.discard(any())).called(1);
  });
}
