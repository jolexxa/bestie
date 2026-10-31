import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import 'agent_test_support.dart';

void main() {
  setUpAll(registerFallbacks);

  late MockConversationStore store;
  late MockAgentRuntime runtime;
  late MockAgent primary;
  late StreamController<AgentRuntimeEvent> events;
  late AgentRepository repository;

  setUp(() {
    store = MockConversationStore();
    when(() => store.save(any())).thenAnswer((_) async {});
    events = StreamController<AgentRuntimeEvent>.broadcast();
    runtime = MockAgentRuntime();
    primary = MockAgent();
    when(() => runtime.pool).thenAnswer((_) => const Stream.empty());
    when(() => runtime.spend).thenAnswer((_) => const Stream.empty());
    when(() => primary.handle).thenReturn(agentHandle);
    when(() => primary.kind).thenReturn(AgentKind.primary);
    when(() => primary.events).thenAnswer((_) => events.stream);
    when(
      () => primary.run(
        any(),
        config: any(named: 'config'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(
      () => primary.cancel(),
    ).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer((_) async => StartPrimaryStarted(primary));
    repository = AgentRepository(
      workingDirectory: '/work',
      configuration: testAgentConfiguration,
      toolDefinitions: offering(),
      subagentToolDefinitions: offering(),
      conversationStore: store,
      layout: testLayout,
      subagentSystemPromptBuilder: const FixedSubagentSystemPromptBuilder(
        'subagent prompt',
      ),
      compactionPromptContentBuilder: const FixedCompactionPromptContentBuilder(
        testCompactionPromptContent,
      ),
    );
  });

  tearDown(() async {
    await repository.dispose();
    await events.close();
  });

  group('starting', () {
    test('is refused until a runtime is bound', () async {
      expect(
        await _spawn(repository),
        isA<SubagentRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          contains('No model is loaded'),
        ),
      );
    });

    test('is refused to a subagent, which cannot start agents', () async {
      await repository.bindRuntime(runtime, contextSize: 1024);

      expect(
        await repository.startSubagent(
          parent: 'call',
          id: 'nested',
          prompt: 'Investigate',
          title: 'Nested',
        ),
        isA<SubagentRejected>(),
      );
      verifyNever(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: any(named: 'label'),
        ),
      );
    });

    test('explains why the runtime turned it down', () async {
      await repository.bindRuntime(runtime, contextSize: 1024);
      const explanations = {
        AgentRuntimeRejectionReason.agentCapacityReached: 'capacity',
        AgentRuntimeRejectionReason.primaryCompactionPending: 'compacting',
        AgentRuntimeRejectionReason.insufficientContextSpace: 'free context',
        AgentRuntimeRejectionReason.busy: 'busy',
      };
      for (final MapEntry(key: reason, value: explanation)
          in explanations.entries) {
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: any(named: 'label'),
          ),
        ).thenAnswer((_) async => StartSubagentRejected(reason: reason));

        expect(
          await _spawn(repository),
          isA<SubagentRejected>().having(
            (rejected) => rejected.reason,
            'reason',
            contains(explanation),
          ),
        );
      }
      expect(repository.subagents, isEmpty);
    });

    test('puts it on the roster, running on its prompt', () async {
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      final subagent = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);

      expect(
        await _spawn(repository, title: 'Investigation'),
        isA<SubagentStarted>().having((started) => started.id, 'id', 'call'),
      );
      await pump();

      final summary = repository.subagents.single;
      expect(summary.id, 'call');
      expect(summary.title, 'Investigation');
      expect(summary.status, SubagentStatus.running);
      expect(repository.titleOf('call'), 'Investigation');
      final handed =
          verify(
                () => subagent.run(
                  captureAny(),
                  config: any(named: 'config'),
                  goal: any(named: 'goal'),
                ),
              ).captured.single
              as Transcript;
      expect(
        handed.entries.last.blocks
            .whereType<TranscriptParagraphBlock>()
            .single
            .text,
        'Investigate',
      );
    });
  });

  group('settling', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late MockAgent subagent;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      subagent = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    test('tells the parent it finished, by how much it wrote', () async {
      Transcript? handedToSubagent;
      when(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((invocation) async {
        handedToSubagent = invocation.positionalArguments.first as Transcript;
        return const RunAccepted();
      });
      await _spawn(repository, title: 'Investigation');
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: ts([
              ...handedToSubagent!.entries,
              asstTE('Confidential findings.'),
            ]),
          ),
        );

      final message = await heard;
      expect(message.from, 'call');
      expect(message.title, 'Investigation');
      expect(
        message.body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunFinished>().having((outcome) => outcome.tokens, 'tokens', 5),
        ),
      );
      expect(message.body.text, isNot(contains('Confidential findings.')));
      expect(repository.subagents.single.status, SubagentStatus.completed);
      verify(() => runtime.disposeAgent(subagent)).called(1);

      final saved = verify(
        () => store.save(captureAny()),
      ).captured.cast<AgentSessionData>();
      final filed = saved
          .where((data) => data.agentId == 'call')
          .map((data) => data.conversationId);
      expect(filed, isNotEmpty);
      expect(filed, everyElement(repository.primary.transcript.conversationId));

      await repository.clearSettledSubagents();
      expect(repository.subagents, isEmpty);
    });

    test('reads a run that wrote nothing as finished with no output', () async {
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());

      expect(
        (await heard).body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunFinished>().having((outcome) => outcome.tokens, 'tokens', 0),
        ),
      );
    });

    test('tells the parent a turn the runtime refused failed', () async {
      when(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer(
        (_) async =>
            const RunRejected(reason: AgentRuntimeRejectionReason.busy),
      );
      final heard = _heard(repository);
      await _spawn(repository);

      expect(
        (await heard).body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunFailed>().having(
            (outcome) => outcome.summary,
            'summary',
            contains('submission rejected: busy'),
          ),
        ),
      );
      expect(repository.subagents.single.status, SubagentStatus.failed);
    });

    test('tells the parent a run the runtime failed failed', () async {
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentFailed(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            reason: AgentRunFailureReason.loopFailed,
            message: 'runtime stopped',
          ),
        );

      expect(
        (await heard).body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunFailed>().having(
            (outcome) => outcome.summary,
            'summary',
            contains('runtime stopped'),
          ),
        ),
      );
    });

    test('reads a settled subagent from the roster, not from disk', () async {
      Transcript? handedToSubagent;
      when(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((invocation) async {
        handedToSubagent = invocation.positionalArguments.first as Transcript;
        return const RunAccepted();
      });
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: ts([
              ...handedToSubagent!.entries,
              asstTE('What it found.'),
            ]),
          ),
        );
      await heard;
      clearInteractions(store);

      final read = await repository.readSubagent(
        id: 'call',
        wholeTranscript: false,
        maxChars: testMaxToolCallCharacters,
      );

      expect(
        read,
        isA<SubagentReadPage>().having(
          (page) => page.text,
          'text',
          contains('What it found.'),
        ),
      );
      verifyNever(() => store.load(any(), agentId: any(named: 'agentId')));
    });

    test('holds a report of its own while its turn runs', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      repository.deliverReport(
        const JobReport(
          conversationId: 'conversation',
          agentId: 'call',
          callId: 'bash-1',
          toolName: 'bash',
          arguments: {},
          outcome: JobSucceeded('done'),
          outstanding: 0,
        ),
      );
      await pump();

      expect(repository.subagents.single.status, SubagentStatus.running);
      verify(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });
  });

  group('ending', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();
    });

    tearDown(() => subagentEvents.close());

    test('stops a running subagent, and its parent hears it stopped', () async {
      final heard = _heard(repository);

      expect(repository.endSubagent('call'), isA<AgentStopping>());

      expect(
        (await heard).body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunStopped>(),
        ),
      );
      expect(repository.subagents.single.status, SubagentStatus.failed);
    });

    test('says when there is nothing running to end', () async {
      expect(repository.endSubagent('nobody'), isA<AgentNotRunning>());
      repository.endSubagent('call');
      expect(repository.endSubagent('call'), isA<AgentNotRunning>());
    });

    test('happens to every subagent when the runtime goes', () async {
      await repository.bindRuntime(null);

      expect(repository.subagents, isEmpty);
    });

    test('happens to every subagent on dispose, telling no one', () async {
      await repository.dispose();

      expect(repository.subagents, isEmpty);
      expect(repository.primary.followUps.isEmpty, isTrue);
    });
  });

  group('a follow-up for a subagent', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late MockAgent subagent;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      subagent = _subagentMock(runtime, subagentEvents);
      when(
        () => subagent.submitToolResults(any(), any()),
      ).thenAnswer((_) async => const SubmitToolResultsAccepted());
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    test('lands at the next breakpoint of a running one', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      expect(repository.sessionFor('call')!.submit('also check tests'), isTrue);
      subagentEvents.add(
        AgentAtBreakpoint(
          timestamp: DateTime.utc(2025),
          agent: subagentHandle,
          entry: null,
          toolCalls: const [],
        ),
      );
      await pump();

      final delivered =
          verify(
                () => subagent.submitToolResults(any(), captureAny()),
              ).captured.single
              as List<TranscriptEntry>;
      expect(delivered, hasLength(1));
      expect(
        delivered.single.blocks
            .whereType<TranscriptParagraphBlock>()
            .single
            .text,
        'also check tests',
      );
    });

    test('is refused once it has settled', () async {
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await heard;

      final session = repository.sessionFor('call')!;
      expect(session.canRunTurns, isFalse);
      expect(session.submit('too late'), isFalse);
      expect(session.followUps.isEmpty, isTrue);
    });
  });

  group('a message', () {
    const message = AgentMessage(
      from: primaryAgentSessionId,
      title: 'Primary',
      body: TextBody('also check the tests'),
    );
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late MockAgent subagent;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      subagent = _subagentMock(runtime, subagentEvents);
      when(
        () => subagent.submitToolResults(any(), any()),
      ).thenAnswer((_) async => const SubmitToolResultsAccepted());
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    Future<void> spawnRunning() async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();
    }

    test('to the primary at rest starts its turn', () async {
      expect(repository.send(message, to: primaryAgentSessionId), isA<Sent>());
      await pump();

      expect(
        repository.primary.transcript.entries.single,
        isA<AgentMessageEntry>(),
      );
      verify(
        () => primary.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });

    test('to an id no agent goes by is refused', () {
      expect(repository.send(message, to: 'nobody'), isA<NoSuchAgent>());
    });

    test('lands at the next breakpoint of a running subagent', () async {
      await spawnRunning();

      expect(repository.send(message, to: 'call'), isA<Sent>());
      subagentEvents.add(
        AgentAtBreakpoint(
          timestamp: DateTime.utc(2025),
          agent: subagentHandle,
          entry: null,
          toolCalls: const [],
        ),
      );
      await pump();

      final delivered =
          verify(
                () => subagent.submitToolResults(any(), captureAny()),
              ).captured.single
              as List<TranscriptEntry>;
      expect(
        delivered.single.blocks
            .whereType<TranscriptParagraphBlock>()
            .single
            .text,
        composeAgentMessageText([message]),
      );
    });

    test('to a settled subagent is refused', () async {
      await spawnRunning();
      subagentEvents.add(_completed());
      await pump();

      expect(repository.send(message, to: 'call'), isA<AgentSettled>());
    });

    test('to a stopped subagent is refused, and stopping drops what it had '
        'waiting', () async {
      await spawnRunning();
      repository
        ..send(message, to: 'call')
        ..endSubagent('call');

      expect(repository.sessionFor('call')!.followUps.isEmpty, isTrue);
      expect(repository.send(message, to: 'call'), isA<AgentSettled>());
    });

    test('arriving as its turn ends keeps the subagent running to answer '
        'it', () async {
      await spawnRunning();

      subagentEvents.add(_completed());
      repository.send(message, to: 'call');
      await pump();

      expect(repository.subagents.single.status, SubagentStatus.running);
      verify(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          goal: any(named: 'goal'),
        ),
      ).called(2);

      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();

      expect(repository.subagents.single.status, SubagentStatus.completed);
    });
  });

  group('a rewind that cuts the spawning call', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late List<List<SubagentSummary>> rosters;
    late String opener;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      opener = _recordSpawn(repository);
      rosters = [];
      final roster = repository.subagentsStream.listen(rosters.add);
      addTearDown(roster.cancel);
    });

    tearDown(() => subagentEvents.close());

    test('drops a settled subagent from the roster at once', () async {
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await heard;
      expect(repository.subagents.single.status, SubagentStatus.completed);

      expect(repository.rewindTo(opener), isA<Rewound>());
      await pump();

      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
    });

    test('stops a running subagent, drops it once its run is over, and '
        'never tells the parent', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      expect(repository.rewindTo(opener), isA<Rewound>());
      await pump();

      expect((await repository.abandonedCalls.first).callIds, ['call']);
      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
      expect(repository.primary.followUps.isEmpty, isTrue);
    });

    test('leaves a subagent started again under the same id alone', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();
      repository.rewindTo(opener);

      final replacementEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(replacementEvents.close);
      _subagentMock(runtime, replacementEvents);
      await _spawn(repository);
      await pump();
      replacementEvents.add(started(agent: subagentHandle));
      subagentEvents.add(_completed());
      await pump();

      expect(repository.subagents.single.status, SubagentStatus.running);
    });
  });
}

/// A subagent the runtime will start next, settling through [events].
MockAgent _subagentMock(
  MockAgentRuntime runtime,
  StreamController<AgentRuntimeEvent> events,
) {
  final subagent = MockAgent();
  when(() => subagent.handle).thenReturn(subagentHandle);
  when(() => subagent.kind).thenReturn(AgentKind.subagent);
  when(() => subagent.events).thenAnswer((_) => events.stream);
  when(
    () => subagent.run(
      any(),
      config: any(named: 'config'),
      goal: any(named: 'goal'),
    ),
  ).thenAnswer((_) async => const RunAccepted());
  when(subagent.cancel).thenAnswer((_) async => const CancelAccepted());
  when(
    () => runtime.startSubagent(
      config: any(named: 'config'),
      label: any(named: 'label'),
    ),
  ).thenAnswer((_) async => StartSubagentStarted(subagent));
  when(
    () => runtime.disposeAgent(subagent),
  ).thenAnswer((_) async => const DisposeAgentDisposed());
  return subagent;
}

/// Writes a user message and the spawning call into the primary's history,
/// handing back the message's id.
String _recordSpawn(AgentRepository repository) {
  final opener = msgUser('go');
  repository.primary.journal
    ..append(opener)
    ..append(
      MessageEntry(
        id: nextEid(),
        timestamp: DateTime.utc(2025),
        responseId: 1,
        entry: toolCallTE('call', name: 'subagent'),
      ),
    );
  return opener.id;
}

Future<SubagentStartResult> _spawn(
  AgentRepository repository, {
  String title = 'Subagent',
}) => repository.startSubagent(
  parent: primaryAgentSessionId,
  id: 'call',
  prompt: 'Investigate',
  title: title,
);

AgentCompleted _completed() => AgentCompleted(
  timestamp: DateTime.utc(2025),
  agent: subagentHandle,
  transcript: emptyTranscript(),
);

/// The next message the primary hears; listen before it is sent.
Future<AgentMessage> _heard(AgentRepository repository) async {
  final state = await repository.primary.followUps.stream.firstWhere(
    (state) => state.waiting.whereType<AgentMessageFollowUp>().isNotEmpty,
  );
  return state.waiting.whereType<AgentMessageFollowUp>().single.message;
}
