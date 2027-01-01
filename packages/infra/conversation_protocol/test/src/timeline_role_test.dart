import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(Role role, {bool running = false}) =>
    MessageTimelineItem(
      id: 'm-${role.name}',
      role: role,
      timestamp: _when,
      blocks: const [],
      running: running,
    );

ReasoningStubTimelineItem _reasoning({bool running = false}) =>
    ReasoningStubTimelineItem(
      id: 'r',
      timestamp: _when,
      text: 'x',
      running: running,
    );

ToolActivityTimelineItem _tool({bool running = false}) =>
    ToolActivityTimelineItem(
      id: 't',
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
      running: running,
    );

BackgroundJobTimelineItem _job({DeliveredJobReport? settled}) =>
    BackgroundJobTimelineItem(
      id: 'j',
      timestamp: _when,
      job: const JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'c',
        ),
        toolName: 'bash',
      ),
      settled: settled,
    );

const _report = DeliveredJobReport(
  identity: ToolCallIdentity(
    conversationId: 'conversation',
    agentId: 'agent',
    responseId: 'r',
    callId: 'c',
  ),
  toolName: 'bash',
  succeeded: true,
  body: 'done',
);

final _compaction = CompactionMarkerTimelineItem(
  id: 'c',
  timestamp: _when,
  summary: 'memory',
  tokensBefore: 1000,
);

final _liveCompaction = CompactionMarkerTimelineItem(
  id: 'c-live',
  timestamp: _when,
  summary: '',
  tokensBefore: 1000,
  running: true,
);

final _card = ModelCardTimelineItem(
  id: 'card',
  timestamp: _when,
  card: const ModelSnapshot(
    modelId: 'm',
    displayName: 'M',
    contextSize: 1,
    provider: 'p',
    phase: ModelCardPhase.ready,
  ),
);

final _notice = NoticeTimelineItem(id: 'n', timestamp: _when, text: 'hi');

final _draft = ToolCallDraftTimelineItem(id: 'd', timestamp: _when);

final _reportRow = JobReportTimelineItem(
  id: 'jr',
  timestamp: _when,
  report: _report,
);

final _messageRow = AgentMessageTimelineItem(
  id: 'am',
  timestamp: _when,
  message: const AgentMessage(
    from: 'a',
    name: AgentName('A'),
    body: TextBody('hi'),
  ),
);

void main() {
  group('timelineRole', () {
    test('reads messages by role and the rest by kind', () {
      expect(_message(Role.user).timelineRole, TimelineRole.user);
      expect(_message(Role.assistant).timelineRole, TimelineRole.agent);
      expect(_message(Role.system).timelineRole, TimelineRole.system);
      expect(_message(Role.tool).timelineRole, TimelineRole.system);
      expect(_reasoning().timelineRole, TimelineRole.agent);
      expect(_tool().timelineRole, TimelineRole.agent);
      expect(_job().timelineRole, TimelineRole.agent);
      expect(_draft.timelineRole, TimelineRole.agent);
      expect(_reportRow.timelineRole, TimelineRole.agent);
      expect(_notice.timelineRole, TimelineRole.system);
    });

    test('a message speaks as the agent that sent it', () {
      expect(_messageRow.timelineRole, const PeerRole(AgentName('A')));
      expect(_messageRow.timelineRole, isNot(const PeerRole(AgentName('B'))));
      expect(
        const PeerRole(AgentName('A')).hashCode,
        const AgentName('A').hashCode,
      );
    });

    test('a marker speaks for no one', () {
      expect(_compaction.timelineRole, isNull);
      expect(_card.timelineRole, isNull);
    });
  });

  group('live', () {
    test('follows a running flag where there is one', () {
      expect(_message(Role.assistant, running: true).live, isTrue);
      expect(_message(Role.assistant).live, isFalse);
      expect(_reasoning(running: true).live, isTrue);
      expect(_tool(running: true).live, isTrue);
      expect(_tool().live, isFalse);
      expect(_liveCompaction.live, isTrue);
      expect(_compaction.live, isFalse);
    });

    test('a job runs until its report settles it', () {
      expect(_job().live, isTrue);
      expect(_job(settled: _report).live, isFalse);
    });

    test('a draft is always under way', () {
      expect(_draft.live, isTrue);
    });

    test('cards, notices, reports and messages never span', () {
      expect(_card.live, isFalse);
      expect(_notice.live, isFalse);
      expect(_reportRow.live, isFalse);
      expect(_messageRow.live, isFalse);
    });
  });
}
