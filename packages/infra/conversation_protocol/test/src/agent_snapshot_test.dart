import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Transcript extends Mock implements AgentTranscript {}

void main() {
  test('a snapshot owns its waiting messages and draft order', () {
    final ids = ['check'];
    final events = ['updated'];
    final notice = WatchFollowUp(
      ids: ids,
      agent: 'Alice',
      events: events,
      target: 'job',
      outcome: 'success',
      summary: 'Finished checking',
      originId: 'origin',
    );
    const report = DeliveredJobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'Alice',
        responseId: 'response',
        callId: 'job',
      ),
      toolName: 'bash',
      body: 'done',
      succeeded: true,
    );
    final waiting = <FollowUp>[notice, const JobReportFollowUp(report)];
    final drafts = [const UserDraft('one'), const UserDraft('two')];
    final transcript = _Transcript();
    final snapshot = AgentAvailable(
      openId: 'open',
      agentId: 'Alice',
      committed: transcript,
      positionId: 'selected',
      conversation: const ConversationIdle(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.idle,
      ),
      followUps: FollowUpQueueState(waiting: waiting, drafts: drafts),
      draft: const ComposerDraft('draft', 'edited'),
    );
    ids.clear();
    events.clear();
    drafts.clear();
    waiting.clear();
    expect(snapshot.committed, same(transcript));
    expect(snapshot.draft!.text, 'edited');
    expect(snapshot.followUps.isEmpty, isFalse);
    expect(snapshot.followUps.waiting.map((item) => item.source), [
      'watch-check',
      'job',
    ]);
    expect(snapshot.followUps.notices, [notice.message]);
    expect(snapshot.followUps.noticeOrigins, {'origin'});
    expect(snapshot.followUps.senders, ['watch-check']);
    expect(snapshot.followUps.draft, 'one\ntwo');
    expect(notice.ids, ['check']);
    expect(notice.events, ['updated']);
    expect(snapshot.followUps.drafts.clear, throwsUnsupportedError);
    expect(snapshot.followUps.waiting.clear, throwsUnsupportedError);
  });

  test('losing a selection clears the displayed agent', () {
    const unavailable = AgentUnavailable(openId: 'open', agentId: 'Alice');
    expect(unavailable.headline, isNull);
    expect(unavailable.conversation, isNull);
    expect(unavailable.followUps, isNull);
    expect(unavailable.draft, isNull);
    expect(FollowUpQueueState.empty.isEmpty, isTrue);
    expect(FollowUpQueueState.empty.draft, isNull);
  });
}
