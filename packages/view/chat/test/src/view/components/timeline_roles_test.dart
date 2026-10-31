import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(Role role, {bool running = false}) =>
    MessageTimelineItem(
      id: 'm-${role.name}-$running',
      role: role,
      timestamp: _when,
      responseId: 0,
      blocks: const [],
      running: running,
    );

MessageTimelineItem _thoughtful() => MessageTimelineItem(
  id: 'm-thoughtful',
  role: Role.assistant,
  timestamp: _when,
  blocks: [
    TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'x'),
    TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
  ],
);

ReasoningStubTimelineItem _reasoning({bool running = false}) =>
    ReasoningStubTimelineItem(
      id: 'r-$running',
      timestamp: _when,
      text: 'x',
      running: running,
    );

ToolActivityTimelineItem _tool({bool running = false}) =>
    ToolActivityTimelineItem(
      id: 't-$running',
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
      running: running,
    );

final _compaction = CompactionMarkerTimelineItem(
  id: 'c',
  timestamp: _when,
  summary: 'rolling memory',
  tokensBefore: 48000,
);

final _notice = NoticeTimelineItem(id: 'n', timestamp: _when, text: 'hi');

final _draft = ToolCallDraftTimelineItem(id: 'd', timestamp: _when);

final _agentMessage = AgentMessageTimelineItem(
  id: 'am',
  timestamp: _when,
  message: const AgentMessage(
    from: 'a',
    name: AgentName('A'),
    body: TextBody('hi'),
  ),
);

ConversationTimeline _timeline(List<TimelineItem> items) =>
    ConversationTimeline.of(items);

void main() {
  final user = _message(Role.user);
  final bestie = _message(Role.assistant);

  group('SpanRoleLabel', () {
    test('names each role, the agent itself by its own name and another '
        'agent by its', () {
      const self = AgentName('SCOUT');
      expect(TimelineRole.user.labelAs(self), 'YOU');
      expect(TimelineRole.agent.labelAs(self), 'SCOUT');
      expect(TimelineRole.system.labelAs(self), 'SYSTEM');
      expect(const PeerRole(primaryAgentName).labelAs(self), 'BESTIE');
    });

    test('measures the label column from the widest label', () {
      expect(SpanRoleLabel.width, 6);
    });
  });

  group('labelAt', () {
    test('labels the first row of a span and none of the rest', () {
      final timeline = _timeline([user, _reasoning(), _tool(), bestie]);
      expect(timeline.labelAt(0), TimelineRole.user);
      expect(timeline.labelAt(1), TimelineRole.agent);
      expect(timeline.labelAt(2), isNull);
      expect(timeline.labelAt(3), isNull);
    });

    test('a marker breaks the span and takes no label itself', () {
      final timeline = _timeline([bestie, _compaction, bestie]);
      expect(timeline.labelAt(1), isNull);
      expect(timeline.labelAt(2), TimelineRole.agent);
    });
  });

  group('spinsAt', () {
    test('spins the label row while the span goes on', () {
      final timeline = _timeline([
        user,
        _reasoning(),
        _tool(),
        _tool(running: true),
      ]);
      expect(timeline.spinsAt(0), isFalse);
      expect(timeline.spinsAt(1), isTrue);
    });

    test('spins no row but the label row, live or not', () {
      final timeline = _timeline([
        user,
        _reasoning(),
        _tool(),
        _tool(running: true),
        _message(Role.assistant, running: true),
      ]);
      expect(timeline.spinsAt(2), isFalse);
      expect(timeline.spinsAt(3), isFalse);
      expect(timeline.spinsAt(4), isFalse);
    });

    test('a marker never spins', () {
      expect(
        _timeline([_tool(running: true), _compaction]).spinsAt(1),
        isFalse,
      );
    });
  });

  group('oneLine', () {
    test('stubs, drafts and markers are rows; messages are blocks', () {
      expect(_reasoning().oneLine, isTrue);
      expect(_tool().oneLine, isTrue);
      expect(_draft.oneLine, isTrue);
      expect(_compaction.oneLine, isTrue);
      expect(_agentMessage.oneLine, isTrue);
      expect(bestie.oneLine, isFalse);
      expect(_thoughtful().oneLine, isFalse);
      expect(_notice.oneLine, isFalse);
    });
  });

  group('gapAbove', () {
    test('the first row has none', () {
      expect(_timeline([user]).gapAbove(0), isFalse);
    });

    test('stubs of one span stack', () {
      expect(_timeline([_reasoning(), _tool()]).gapAbove(1), isFalse);
    });

    test('the answer after a stack gets one', () {
      expect(_timeline([_tool(), bestie]).gapAbove(1), isTrue);
    });

    test('spans are set apart', () {
      expect(_timeline([user, bestie]).gapAbove(1), isTrue);
    });

    test('markers get one on both sides', () {
      final timeline = _timeline([_tool(), _compaction, _tool()]);
      expect(timeline.gapAbove(1), isTrue);
      expect(timeline.gapAbove(2), isTrue);
    });
  });
}
