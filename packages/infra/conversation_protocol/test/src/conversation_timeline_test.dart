import 'dart:collection';

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(
  String id,
  Role role, {
  int? turn,
  bool running = false,
}) => MessageTimelineItem(
  id: id,
  role: role,
  timestamp: _when,
  responseId: turn,
  blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: id)],
  running: running,
);

/// An assistant message that is only a thought.
MessageTimelineItem _thought(String id, {required int turn}) =>
    MessageTimelineItem(
      id: id,
      role: Role.assistant,
      timestamp: _when,
      responseId: turn,
      blocks: [
        TranscriptReasoningBlock(
          id: TranscriptBlockId.v7(),
          text: 'hmm',
          stat: BlockStat(startedAt: _when, endedAt: _when),
        ),
      ],
    );

ReasoningStubTimelineItem _reasoning(
  String id, {
  int? turn,
  bool running = false,
}) => ReasoningStubTimelineItem(
  id: id,
  timestamp: _when,
  text: 'x',
  responseId: turn,
  running: running,
);

ToolActivityTimelineItem _tool(String id, {int? turn, bool running = false}) =>
    ToolActivityTimelineItem(
      id: id,
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
      responseId: turn,
      running: running,
    );

CompactionMarkerTimelineItem _compaction(String id, {bool running = false}) =>
    CompactionMarkerTimelineItem(
      id: id,
      timestamp: _when,
      summary: 'memory',
      tokensBefore: 1000,
      running: running,
    );

ModelCardTimelineItem _card(String id) => ModelCardTimelineItem(
  id: id,
  timestamp: _when,
  card: const ModelSnapshot(
    modelId: 'm',
    displayName: 'M',
    contextSize: 1,
    provider: 'p',
    phase: ModelCardPhase.ready,
  ),
);

NoticeTimelineItem _notice(String id) =>
    NoticeTimelineItem(id: id, timestamp: _when, text: 'hi');

JobReportTimelineItem _report(String id, {int? turn}) => JobReportTimelineItem(
  id: id,
  timestamp: _when,
  responseId: turn,
  report: const DeliveredJobReport(
    identity: ToolCallIdentity(
      conversationId: 'conversation',
      agentId: 'agent',
      responseId: 'r',
      callId: 'c',
    ),
    toolName: 'bash',
    succeeded: true,
    body: 'done',
  ),
);

void main() {
  group('streaming suffix', () {
    test('preserves every grouping at each possible split', () {
      final rows = [
        _card('seed'),
        _message('p1', Role.user, turn: 1),
        _thought('think', turn: 1),
        _message('r1', Role.assistant, turn: 1),
        _compaction('checkpoint'),
        _notice('note'),
        _tool('grep', turn: 1),
        _message('r2', Role.assistant, turn: 1),
        _notice('outside'),
        _report('report', turn: 2),
        _message('answer', Role.assistant, turn: 2),
        _message('joined', Role.user, turn: 2),
        _card('card'),
        _compaction('live', running: true),
        _notice('trailing'),
        _message('p3', Role.user, turn: 3),
        _tool('job', turn: 3, running: true),
        _tool('done', turn: 3),
        _tool('next', turn: 4),
        _message('r4', Role.assistant, turn: 4, running: true),
      ];
      final expected = ConversationTimeline.of(rows);
      for (var split = 0; split <= rows.length; split++) {
        final prefix = ConversationTimeline.of(rows.sublist(0, split));
        final timeline = prefix.withSuffix(rows.sublist(split));
        expect(timeline.items, rows);
        expect(timeline.live, same(timeline.turns.last));
        expect(timeline.turns, hasLength(expected.turns.length));
        expect(timeline.spans, hasLength(expected.spans.length));
        for (var i = 0; i < rows.length; i++) {
          final turn = timeline.turnOf(i);
          final target = expected.turnOf(i);
          expect(turn?.responseId, target?.responseId);
          expect(turn?.firstIndex, target?.firstIndex);
          expect(turn?.lastIndex, target?.lastIndex);
          expect(turn?.running, target?.running);
          expect(turn?.stepIndices, target?.stepIndices);
          expect(turn?.replyIndex, target?.replyIndex);
          expect(timeline.opensTurn(i), expected.opensTurn(i));
          final span = timeline.spanOf(i);
          final role = expected.spanOf(i);
          expect(span?.role, role?.role);
          expect(span?.firstIndex, role?.firstIndex);
          expect(span?.lastIndex, role?.lastIndex);
          expect(span?.running, role?.running);
          expect(timeline.sharesSpan(i, i - 1), expected.sharesSpan(i, i - 1));
        }
      }
    });

    test('shares settled groups and never rereads the earlier answers', () {
      var reads = 0;
      final blocks = UnmodifiableListView(
        Iterable.generate(1, (_) {
          reads++;
          return TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'ok',
          );
        }),
      );
      final history = <TimelineItem>[
        for (var i = 0; i < 100; i++)
          MessageTimelineItem(
            id: 'reply-$i',
            role: Role.assistant,
            timestamp: _when,
            responseId: i,
            blocks: blocks,
          ),
        _message('prompt', Role.user, turn: 100),
        _message('first reply', Role.assistant, turn: 100),
      ];
      final prefix = ConversationTimeline.of(history);
      expect(reads, greaterThan(0));
      reads = 0;
      history.clear();
      expect(prefix.withSuffix(const []), same(prefix));
      final live = [_message('new', Role.assistant, turn: 100, running: true)];
      final timeline = prefix.withSuffix(live);
      live.clear();
      expect(timeline.turns.first, same(prefix.turns.first));
      expect(timeline.spans.first, same(prefix.spans.first));
      expect(timeline.items.first, same(prefix.items.first));
      expect(timeline.items.last.id, 'new');
      expect(timeline.live?.stepIndices, [101]);
      expect(prefix.turns.last.stepIndices, isEmpty);
      expect(prefix.live, isNull);
      expect(reads, 0);
      expect(timeline.items.clear, throwsUnsupportedError);
      expect(timeline.live!.stepIndices.clear, throwsUnsupportedError);
    });
  });

  group('turns', () {
    test('an empty timeline has none', () {
      final timeline = ConversationTimeline.of(const []);

      expect(timeline.isEmpty, isTrue);
      expect(timeline.turns, isEmpty);
      expect(timeline.spans, isEmpty);
      expect(timeline.live, isNull);
      expect(ConversationTimeline.empty.length, 0);
    });

    test('groups the rows of one response id around prompt and reply', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _reasoning('think', turn: 1),
        _tool('grep', turn: 1),
        _message('reply', Role.assistant, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.responseId, 1);
      expect(turn.firstIndex, 0);
      expect(turn.lastIndex, 3);
      expect(turn.promptIndex, 0);
      expect(turn.stepIndices, [1, 2]);
      expect(turn.replyIndex, 3);
      expect(turn.running, isFalse);
      for (var index = 0; index < 4; index++) {
        expect(timeline.turnOf(index), same(turn));
      }
    });

    test('a change of response id opens the next turn', () {
      final timeline = ConversationTimeline.of([
        _message('p1', Role.user, turn: 1),
        _message('r1', Role.assistant, turn: 1),
        _message('p2', Role.user, turn: 2),
        _message('r2', Role.assistant, turn: 2),
      ]);

      expect(timeline.turns.map((turn) => turn.promptIndex), [0, 2]);
      expect(timeline.opensTurn(0), isTrue);
      expect(timeline.opensTurn(1), isFalse);
      expect(timeline.opensTurn(2), isTrue);
    });

    test('a prompt alone is a turn without steps or a reply', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.stepIndices, isEmpty);
      expect(turn.replyIndex, isNull);
      expect(turn.lastIndex, 0);
    });

    test('a thought alone is a step, never the reply', () {
      final timeline = ConversationTimeline.of([
        _message('p', Role.user, turn: 1),
        _thought('t', turn: 1),
        _tool('s', turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.replyIndex, isNull);
      expect(turn.stepIndices, [1, 2]);
    });

    test('the last assistant message is the reply; earlier ones are steps', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('first', Role.assistant, turn: 1),
        _tool('grep', turn: 1),
        _message('second', Role.assistant, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.replyIndex, 3);
      expect(turn.stepIndices, [1, 2]);
    });

    test('a system message is a step, never the reply', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('reply', Role.assistant, turn: 1),
        _message('system', Role.system, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.replyIndex, 1);
      expect(turn.stepIndices, [2]);
    });

    test('a follow-up that joined the turn is a step', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('reply', Role.assistant, turn: 1),
        _message('joined', Role.user, turn: 1),
        _message('again', Role.assistant, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.promptIndex, 0);
      expect(turn.stepIndices, [1, 2]);
      expect(turn.replyIndex, 3);
      expect(timeline.opensTurn(2), isFalse);
    });

    test('job reports delivered ahead of the prompt open the turn with '
        'it', () {
      final timeline = ConversationTimeline.of([
        _report('report', turn: 2),
        _message('prompt', Role.user, turn: 2),
        _message('reply', Role.assistant, turn: 2),
      ]);

      final turn = timeline.turns.single;
      expect(turn.firstIndex, 0);
      expect(turn.promptIndex, 1);
      expect(turn.stepIndices, [0]);
    });

    test('job reports alone make a turn without a prompt', () {
      final timeline = ConversationTimeline.of([
        _report('report', turn: 2),
        _message('reply', Role.assistant, turn: 2),
      ]);

      final turn = timeline.turns.single;
      expect(turn.promptIndex, isNull);
      expect(timeline.opensTurn(0), isFalse);
    });

    test("a marker among a turn's rows is one of its steps", () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _tool('grep', turn: 1),
        _compaction('fold'),
        _message('reply', Role.assistant, turn: 1),
      ]);

      final turn = timeline.turns.single;
      expect(turn.stepIndices, [1, 2]);
      expect(timeline.turnOf(2), same(turn));
    });

    test('a marker after a settled turn is between turns', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('reply', Role.assistant, turn: 1),
        _card('switched'),
        _notice('note'),
        _message('next', Role.user, turn: 2),
      ]);

      expect(timeline.turnOf(2), isNull);
      expect(timeline.turnOf(3), isNull);
      expect(timeline.turns.first.lastIndex, 1);
      expect(timeline.turnOf(4)?.promptIndex, 4);
    });

    test('a marker after a running turn is still its row', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _tool('grep', turn: 1),
        _compaction('live', running: true),
      ]);

      final turn = timeline.turns.single;
      expect(turn.running, isTrue);
      expect(turn.lastIndex, 2);
      expect(timeline.turnOf(2), same(turn));
    });

    test('rows before the first turn belong to none', () {
      final timeline = ConversationTimeline.of([
        _card('seed'),
        _notice('welcome'),
        _message('prompt', Role.user, turn: 1),
      ]);

      expect(timeline.turnOf(0), isNull);
      expect(timeline.turnOf(1), isNull);
      expect(timeline.turns.single.firstIndex, 2);
    });

    test('runs while any of its rows does, and is then the live turn', () {
      final timeline = ConversationTimeline.of([
        _message('p1', Role.user, turn: 1),
        _message('r1', Role.assistant, turn: 1),
        _message('p2', Role.user, turn: 2),
        _tool('grep', turn: 2, running: true),
      ]);

      expect(timeline.turns.first.running, isFalse);
      expect(timeline.turns.last.running, isTrue);
      expect(timeline.live, same(timeline.turns.last));
    });

    test('an earlier turn still going is not the live one', () {
      final timeline = ConversationTimeline.of([
        _message('p1', Role.user, turn: 1),
        _tool('job', turn: 1, running: true),
        _message('p2', Role.user, turn: 2),
        _message('r2', Role.assistant, turn: 2),
      ]);

      expect(timeline.live, isNull);
    });
  });

  group('spans', () {
    test('consecutive rows in one role share a span', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _reasoning('think', turn: 1),
        _tool('grep', turn: 1),
        _message('reply', Role.assistant, turn: 1),
      ]);

      expect(timeline.spans.map((span) => span.role), [
        TimelineRole.user,
        TimelineRole.agent,
      ]);
      expect(timeline.spans.last.firstIndex, 1);
      expect(timeline.spans.last.lastIndex, 3);
      expect(timeline.sharesSpan(1, 3), isTrue);
      expect(timeline.sharesSpan(0, 1), isFalse);
      expect(timeline.spanOf(2), same(timeline.spans.last));
    });

    test('a marker breaks the span and belongs to none', () {
      final timeline = ConversationTimeline.of([
        _tool('before', turn: 1),
        _compaction('fold'),
        _tool('after', turn: 1),
      ]);

      expect(timeline.spans, hasLength(2));
      expect(timeline.spanOf(1), isNull);
      expect(timeline.sharesSpan(0, 2), isFalse);
      expect(timeline.sharesSpan(1, 1), isFalse);
    });

    test('a joined follow-up splits the agent span', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('reply', Role.assistant, turn: 1),
        _message('joined', Role.user, turn: 1),
        _message('again', Role.assistant, turn: 1),
      ]);

      expect(timeline.spans.map((span) => span.role), [
        TimelineRole.user,
        TimelineRole.agent,
        TimelineRole.user,
        TimelineRole.agent,
      ]);
      expect(timeline.turns, hasLength(1));
    });

    test('messages from two agents in a row get a span each', () {
      AgentMessageTimelineItem message(String id, String name) =>
          AgentMessageTimelineItem(
            id: id,
            timestamp: DateTime.utc(2026),
            message: AgentMessage(
              from: id,
              name: AgentName(name),
              body: const TextBody('hi'),
            ),
          );
      final timeline = ConversationTimeline.of([
        message('a1', 'SCOUT'),
        message('a2', 'SCOUT'),
        message('b1', 'TESTS'),
      ]);

      expect(timeline.spans.map((span) => span.role), [
        const PeerRole(AgentName('SCOUT')),
        const PeerRole(AgentName('TESTS')),
      ]);
    });

    test('runs only from its own rows', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _tool('grep', turn: 1, running: true),
      ]);

      expect(timeline.spans.first.running, isFalse);
      expect(timeline.spans.last.running, isTrue);
    });

    test('a row shares no span with one off the end', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
      ]);

      expect(timeline.sharesSpan(0, -1), isFalse);
      expect(timeline.sharesSpan(0, 1), isFalse);
    });
  });
}
