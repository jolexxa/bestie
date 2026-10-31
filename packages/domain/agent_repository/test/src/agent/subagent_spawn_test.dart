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

  test('rejects a subagent request until a runtime is bound', () async {
    final job = await _spawn(repository);

    switch (await job.settled) {
      case final JobFailed failure:
        expect(failure.message, contains('No model is loaded'));
      case JobSucceeded():
        fail('Expected a failed job.');
    }
  });

  test('maps a runtime reservation rejection into a failed job', () async {
    await repository.bindRuntime(runtime, contextSize: 1024);
    when(
      () => runtime.startSubagent(
        config: any(named: 'config'),
        label: any(named: 'label'),
      ),
    ).thenAnswer(
      (_) async => const StartSubagentRejected(
        reason: AgentRuntimeRejectionReason.agentCapacityReached,
      ),
    );

    final job = await _spawn(repository);

    switch (await job.settled) {
      case final JobFailed failure:
        expect(failure.message, contains('capacity'));
      case JobSucceeded():
        fail('Expected a failed job.');
    }
  });

  test(
    'explains compaction, context, and generic reservation rejections',
    () async {
      await repository.bindRuntime(runtime, contextSize: 1024);
      final cases = [
        (AgentRuntimeRejectionReason.primaryCompactionPending, 'compacting'),
        (AgentRuntimeRejectionReason.insufficientContextSpace, 'free context'),
        (AgentRuntimeRejectionReason.busy, 'busy'),
      ];
      for (final entry in cases) {
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: any(named: 'label'),
          ),
        ).thenAnswer((_) async => StartSubagentRejected(reason: entry.$1));
        final outcome = await (await _spawn(repository)).settled;
        expect(
          outcome,
          isA<JobFailed>().having(
            (failure) => failure.message,
            'message',
            contains(entry.$2),
          ),
        );
      }
    },
  );

  test('holds a settled report for a subagent mid-turn', () async {
    final subagent = MockAgent();
    final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
    addTearDown(subagentEvents.close);
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

    await repository.bindRuntime(runtime, contextSize: 1024);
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

  test(
    'runs a detached subagent and settles its job with a pointer',
    () async {
      final subagent = MockAgent();
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      Transcript? handedToSubagent;
      when(() => subagent.handle).thenReturn(subagentHandle);
      when(() => subagent.kind).thenReturn(AgentKind.subagent);
      when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

      await repository.bindRuntime(runtime, contextSize: 1024);
      final job = await _spawn(repository, label: 'Investigation');
      await pump();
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

      final handoff = await job.inBackground;
      expect(handoff, contains('Dispatched subagent'));
      expect(repository.subagents.single.id, 'call');
      expect(
        await job.settled,
        isA<JobSucceeded>().having(
          (outcome) => outcome.content,
          'content',
          allOf(
            'Subagent call "Investigation" finished: 5 tokens.',
            isNot(contains('Confidential findings.')),
          ),
        ),
      );
      expect(job.outcome, isA<JobSucceeded>());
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
      await subagentEvents.close();
    },
  );

  test('stops a detached subagent through its job handle', () async {
    final subagent = MockAgent();
    final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

    await repository.bindRuntime(runtime, contextSize: 1024);
    final job = await _spawn(repository);
    await pump();
    subagentEvents.add(started(agent: subagentHandle));
    job.stop();
    subagentEvents.add(
      AgentCompleted(
        timestamp: DateTime.utc(2025),
        agent: subagentHandle,
        transcript: emptyTranscript(),
      ),
    );

    expect(await job.settled, isA<JobCanceled>());
    expect(repository.subagents.single.status, SubagentStatus.failed);
    await repository.bindRuntime(null);
    expect(repository.subagents, isEmpty);
    await subagentEvents.close();
  });

  test('reads a settled subagent from the roster, not from disk', () async {
    final subagent = MockAgent();
    final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
    Transcript? handedToSubagent;
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

    await repository.bindRuntime(runtime, contextSize: 1024);
    final job = await _spawn(repository);
    await pump();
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
    await job.settled;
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

    await repository.clearSettledSubagents();
    await subagentEvents.close();
  });

  test(
    'settles a reportless detached subagent with an explicit outcome',
    () async {
      final subagent = MockAgent();
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      when(() => subagent.handle).thenReturn(subagentHandle);
      when(() => subagent.kind).thenReturn(AgentKind.subagent);
      when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

      await repository.bindRuntime(runtime, contextSize: 1024);
      final job = await _spawn(repository);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: emptyTranscript(),
          ),
        );

      expect(
        await job.settled,
        isA<JobSucceeded>().having(
          (outcome) => outcome.content,
          'content',
          'Subagent call "Subagent" finished: no output.',
        ),
      );
      await subagentEvents.close();
    },
  );

  test('reports a detached subagent turn rejection to its caller', () async {
    final subagent = MockAgent();
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => const Stream.empty());
    when(
      () => subagent.run(
        any(),
        config: any(named: 'config'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer(
      (_) async => const RunRejected(reason: AgentRuntimeRejectionReason.busy),
    );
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

    await repository.bindRuntime(runtime, contextSize: 1024);
    final job = await _spawn(repository);

    expect(
      await job.settled,
      isA<JobFailed>().having(
        (outcome) => outcome.message,
        'message',
        contains('failed: loopFailed: submission rejected: busy'),
      ),
    );
  });

  test('reports a detached subagent runtime failure to its caller', () async {
    final subagent = MockAgent();
    final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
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

    await repository.bindRuntime(runtime, contextSize: 1024);
    final job = await _spawn(repository);
    await pump();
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
      await job.settled,
      isA<JobFailed>().having(
        (outcome) => outcome.message,
        'message',
        contains('runtime stopped'),
      ),
    );
    await subagentEvents.close();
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
      final job = await _spawn(repository);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: emptyTranscript(),
          ),
        );
      await job.settled;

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

    AgentCompleted completed() => AgentCompleted(
      timestamp: DateTime.utc(2025),
      agent: subagentHandle,
      transcript: emptyTranscript(),
    );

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
      subagentEvents.add(completed());
      await pump();

      expect(repository.send(message, to: 'call'), isA<AgentSettled>());
    });

    test('to a stopped subagent is refused, and stopping drops what it had '
        'waiting', () async {
      await spawnRunning();
      repository
        ..send(message, to: 'call')
        ..stopSubagent('call');

      expect(repository.sessionFor('call')!.followUps.isEmpty, isTrue);
      expect(repository.send(message, to: 'call'), isA<AgentSettled>());
    });

    test('arriving as its turn ends keeps the subagent running to answer '
        'it', () async {
      await spawnRunning();

      subagentEvents.add(completed());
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
        ..add(completed());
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
      final job = await _spawn(repository);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: emptyTranscript(),
          ),
        );
      await job.settled;
      expect(repository.subagents.single.status, SubagentStatus.completed);

      expect(repository.rewindTo(opener), isA<Rewound>());
      await pump();

      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
    });

    test('keeps a running subagent until its run is over, then drops it and '
        'its report', () async {
      final job = await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      expect(repository.rewindTo(opener), isA<Rewound>());
      await pump();

      expect((await repository.abandonedCalls.first).callIds, ['call']);
      expect(repository.subagents.single.status, SubagentStatus.running);

      // What the tool system does with an abandoned call.
      job.stop();
      subagentEvents.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: subagentHandle,
          transcript: emptyTranscript(),
        ),
      );
      await job.settled;
      await pump();
      repository.deliverReport(jobReport('call'));

      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
      expect(repository.primary.followUps.isEmpty, isTrue);
    });

    test('leaves a subagent spawned again under the same id alone', () async {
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
      subagentEvents.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: subagentHandle,
          transcript: emptyTranscript(),
        ),
      );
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

Future<Job> _spawn(
  AgentRepository repository, {
  String prompt = 'Investigate',
  String label = 'Subagent',
}) => repository.startSubagent(
  callId: 'call',
  prompt: prompt,
  label: label,
);
