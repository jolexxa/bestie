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
  blocks: const [],
  running: running,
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
    callId: 'c',
    toolName: 'bash',
    succeeded: true,
    body: 'done',
    outstanding: 0,
  ),
);

void main() {
  group('turns', () {
    test('an empty timeline has none', () {
      final timeline = ConversationTimeline.of(const []);

      expect(timeline.isEmpty, isTrue);
      expect(timeline.turns, isEmpty);
      expect(timeline.runs, isEmpty);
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

  group('runs', () {
    test('consecutive rows in one voice share a run', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _reasoning('think', turn: 1),
        _tool('grep', turn: 1),
        _message('reply', Role.assistant, turn: 1),
      ]);

      expect(timeline.runs.map((run) => run.voice), [
        Voice.user,
        Voice.agent,
      ]);
      expect(timeline.runs.last.firstIndex, 1);
      expect(timeline.runs.last.lastIndex, 3);
      expect(timeline.sharesRun(1, 3), isTrue);
      expect(timeline.sharesRun(0, 1), isFalse);
      expect(timeline.runOf(2), same(timeline.runs.last));
    });

    test('a marker breaks the run and belongs to none', () {
      final timeline = ConversationTimeline.of([
        _tool('before', turn: 1),
        _compaction('fold'),
        _tool('after', turn: 1),
      ]);

      expect(timeline.runs, hasLength(2));
      expect(timeline.runOf(1), isNull);
      expect(timeline.sharesRun(0, 2), isFalse);
      expect(timeline.sharesRun(1, 1), isFalse);
    });

    test('a joined follow-up splits the agent run', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _message('reply', Role.assistant, turn: 1),
        _message('joined', Role.user, turn: 1),
        _message('again', Role.assistant, turn: 1),
      ]);

      expect(timeline.runs.map((run) => run.voice), [
        Voice.user,
        Voice.agent,
        Voice.user,
        Voice.agent,
      ]);
      expect(timeline.turns, hasLength(1));
    });

    test('runs only from its own rows', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
        _tool('grep', turn: 1, running: true),
      ]);

      expect(timeline.runs.first.running, isFalse);
      expect(timeline.runs.last.running, isTrue);
    });

    test('a row shares no run with one off the end', () {
      final timeline = ConversationTimeline.of([
        _message('prompt', Role.user, turn: 1),
      ]);

      expect(timeline.sharesRun(0, -1), isFalse);
      expect(timeline.sharesRun(0, 1), isFalse);
    });
  });
}
