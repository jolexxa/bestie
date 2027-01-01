import 'package:agent_repository/agent_repository.dart';
import 'package:agent_repository/src/agent/subagent_roster.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Session extends Mock implements AgentSession {}

class _Transcript extends Mock implements AgentTranscript {}

class _Queue extends Mock implements FollowUpQueue {}

void main() {
  late SubagentRoster roster;
  late TaskWorker worker;
  late _Session session;

  setUp(() {
    roster = SubagentRoster();
    addTearDown(roster.dispose);
    session = _Session();
    final queue = _Queue();
    when(() => session.id).thenReturn('task');
    when(() => session.busy).thenReturn(false);
    when(() => session.requestStop()).thenAnswer((_) async => true);
    when(() => session.headlines).thenAnswer((_) => const Stream.empty());
    when(() => session.followUps).thenReturn(queue);
    when(session.dispose).thenAnswer((_) async {});
    when(() => session.state).thenReturn(
      const ConversationIdle(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.idle,
      ),
    );
    worker = TaskWorker(
      session,
      const AgentName('SCOUT'),
      primaryAgentSessionId,
      task: 'Investigate',
    );
    roster.add(worker);
  });

  test(
    'abandoning hides activity immediately and suppresses late events',
    () async {
      expect(roster.owns('task'), isTrue);
      roster.forgetWhenSettled(['task']);
      expect(roster.owns('task'), isFalse);
      expect(roster.workerView('task'), isA<WorkerUnavailable>());
      expect(roster.hasRunning, isTrue);
      expect(roster.advance(worker, ConversationPhase.idle), isA<RunStopped>());
      expect(roster.workerView('task'), isA<WorkerUnavailable>());
      expect(roster.advance(worker, ConversationPhase.idle), isNull);
      expect(roster.hasRunning, isFalse);
      expect(roster.hasOutstandingWork, isTrue);
      roster.released(worker);
      await pumpEventQueue();
      expect(roster.hasOutstandingWork, isFalse);
      expect(roster['task'], isNull);
      verify(session.dispose).called(1);
    },
  );

  test(
    'a completed worker offers settled history and ignores further idle events',
    () {
      final transcript = _Transcript();
      when(() => transcript.entries).thenReturn(const []);
      when(() => session.transcript).thenReturn(transcript);
      when(() => session.isAtRest).thenReturn(true);
      when(() => session.answerEntries).thenReturn(const []);
      expect(roster.advance(worker, ConversationPhase.turnInFlight), isNull);
      expect(
        roster.advance(worker, ConversationPhase.idle),
        isA<RunFinished>(),
      );
      expect(roster.workerView('task'), isA<WorkerSettled>());
      expect(roster.advance(worker, ConversationPhase.idle), isNull);
    },
  );

  test('stopping before an active event settles once without a turn', () async {
    expect(roster.workerView('task'), isA<WorkerActive>());
    expect(await roster.stop('task'), isA<AgentStopping>());
    expect(await roster.stop('task'), isA<AgentNotRunning>());
    expect(worker.acceptsMessages, isFalse);
    expect(roster.workerView('task'), isA<WorkerActive>());
    expect(roster.advance(worker, ConversationPhase.idle), isA<RunStopped>());
    expect(roster.advance(worker, ConversationPhase.idle), isNull);
    expect(roster.hasRunning, isFalse);
    verify(() => session.requestStop()).called(1);
  });

  test(
    'an initial idle event and an idle event with queued work are provisional',
    () async {
      expect(roster.advance(worker, ConversationPhase.idle), isNull);
      expect(roster.advance(worker, ConversationPhase.turnInFlight), isNull);
      when(() => session.isAtRest).thenReturn(false);
      expect(roster.advance(worker, ConversationPhase.idle), isNull);
      expect(roster.hasRunning, isTrue);
      expect(worker.acceptsMessages, isTrue);
      expect(await roster.stop('task'), isA<AgentStopping>());
      expect(roster.advance(worker, ConversationPhase.turnInFlight), isNull);
      expect(roster.advance(worker, ConversationPhase.idle), isA<RunStopped>());
      expect(roster.hasRunning, isFalse);
    },
  );
}
