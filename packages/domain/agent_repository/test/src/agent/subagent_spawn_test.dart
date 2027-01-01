import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import 'agent_test_support.dart';

class _LiveContext extends Mock implements LiveContext {}

class _Approval extends Mock implements LiveApproval {}

void main() {
  setUpAll(registerFallbacks);

  late MockConversationStore store;
  late AgenticSession state;
  late MockAgentRuntime runtime;
  late MockAgent primary;
  late StreamController<AgentRuntimeEvent> events;
  late AgentRepository repository;
  late MockCompactionPromptContentBuilder compactionPromptContentBuilder;

  LiveApproval approval(String agentId, String request) {
    final active = _Approval();
    when(() => active.id).thenReturn(request);
    when(() => active.current).thenReturn(true);
    when(() => active.identity).thenReturn(
      ToolCallIdentity(
        conversationId: repository.conversationId,
        agentId: agentId,
        responseId: 'response',
        callId: request,
      ),
    );
    return active;
  }

  AgentRepository build({SessionRestored? initial}) {
    state = openTestSession(
      store,
      initial: initial ?? restoredSession(id: nextEid()),
    );
    return AgentRepository(
      workingDirectory: '/work',
      configuration: testAgentConfiguration,
      toolDefinitions: offering(const [bashDefinition]),
      subagentToolDefinitions: offering(const [
        checksDefinition,
        bashDefinition,
        ToolDefinition(
          name: 'agent_message',
          description: 'message a teammate',
          parameters: {},
          onProgress: 'sending',
          onSuccess: 'sent',
          onError: 'failed',
        ),
      ]),
      session: state,
      images: MockConversationImages(),
      catalog: MockConversationCatalog(),
      layout: testLayout,
      subagentSystemPromptBuilder: const FixedSubagentSystemPromptBuilder(
        'subagent prompt',
      ),
      compactionPromptContentBuilder: compactionPromptContentBuilder,
    )..updateContext(const ModelContextUpdate('sandbox', 1, 'preparing'));
  }

  setUp(() {
    compactionPromptContentBuilder = MockCompactionPromptContentBuilder();
    when(
      () => compactionPromptContentBuilder.build(
        runningJobs: any(named: 'runningJobs'),
        runningSubagents: any(named: 'runningSubagents'),
      ),
    ).thenReturn(testCompactionPromptContent);
    store = MockConversationStore();
    events = StreamController<AgentRuntimeEvent>.broadcast();
    runtime = MockAgentRuntime();
    primary = MockAgent();
    when(
      () => runtime.disposeAgent(primary),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    when(() => runtime.pool).thenAnswer((_) => const Stream.empty());
    when(() => runtime.spend).thenAnswer((_) => const Stream.empty());
    when(() => primary.handle).thenReturn(agentHandle);
    when(() => primary.kind).thenReturn(AgentKind.primary);
    when(() => primary.events).thenAnswer((_) => events.stream);
    when(
      () => primary.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(
      () => primary.cancel(),
    ).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer((_) async => StartPrimaryStarted(primary));
    repository = build();
  });

  tearDown(() async {
    await repository.dispose();
    await events.close();
  });

  SubmissionContext contextOf(MockAgent agent) =>
      verify(
            () => agent.run(
              any(),
              config: any(named: 'config'),
              snapshots: any(named: 'snapshots'),
              context: captureAny(named: 'context'),
              goal: any(named: 'goal'),
            ),
          ).captured.single
          as SubmissionContext;

  TranscriptEntry result(String call, String tool) => TranscriptEntry(
    id: TranscriptEntryId.v7(),
    role: Role.tool,
    blocks: [
      TranscriptToolCallResponseBlock(
        id: TranscriptBlockId.v7(),
        response: ToolCallSucceeded(
          callId: call,
          toolName: tool,
          content: 'done',
        ),
      ),
    ],
  );

  Future<List<TranscriptEntry>> admit(MockAgent agent) async {
    final context = contextOf(agent);
    final decision = await context.admit(TranscriptEntryId.v7());
    return (decision as StepAdmitted).entries;
  }

  group('pending worker ownership', () {
    late Completer<StartSubagentResult> opening;
    late MockAgent worker;

    setUp(() async {
      await repository.bindRuntime(runtime);
      final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(workerEvents.close);
      worker = _subagentMock(runtime, workerEvents);
      opening = Completer();
      when(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: const AgentName('SUB'),
        ),
      ).thenAnswer((_) => opening.future);
      addTearDown(() {
        if (!opening.isCompleted) {
          opening.complete(StartSubagentStarted(worker));
        }
      });
    });

    test(
      'a pending worker blocks model switching before any roster row exists',
      () async {
        final changes = <bool>[];
        final sub = repository.modelSwitchAvailability.listen(changes.add);
        addTearDown(sub.cancel);
        final starting = _spawn(repository);
        expect(repository.subagents, isEmpty);
        expect(repository.canSwitchModels, isFalse);
        opening.complete(
          const StartSubagentRejected(reason: AgentRuntimeRejectionReason.busy),
        );
        expect(await starting, isA<SubagentRejected>());
        await pump();
        expect(repository.canSwitchModels, isTrue);
        expect(changes, [true, false, true]);
      },
    );

    test('a cut waits for consent before cancelling a pending start', () async {
      final opener = await _recordSpawn(state);
      final starting = _spawn(repository);
      final prompt = await repository.rewindTo(opener) as RewindConfirmation;
      expect(prompt.work, hasLength(1));
      expect(
        await repository.rewindTo(opener, confirmed: prompt),
        isA<Rewound>(),
      );
      opening.complete(StartSubagentStarted(worker));
      expect(await starting, isA<SubagentRejected>());
      verifyNever(() => worker.events);
    });

    test(
      'stopping by ID rejects a pending start without opening a turn',
      () async {
        final starting = _spawn(repository);
        expect(await repository.endSubagent('other'), isA<AgentNotRunning>());
        expect(await repository.endSubagent('call'), isA<AgentStopping>());
        expect(await repository.endSubagent('call'), isA<AgentNotRunning>());
        expect(repository.hasOutstandingWork, isTrue);
        opening.complete(StartSubagentStarted(worker));
        expect(await starting, isA<SubagentRejected>());
        expect(repository.hasOutstandingWork, isFalse);
        verifyNever(() => worker.events);
        verify(() => runtime.disposeAgent(worker)).called(1);
      },
    );

    test(
      'bulk stop includes starts owned by this parent and leaves VOICE',
      () async {
        final voiceEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(voiceEvents.close);
        final voice = MockAgent();
        when(() => voice.events).thenAnswer((_) => voiceEvents.stream);
        when(
          () => runtime.disposeAgent(voice),
        ).thenAnswer((_) async => const DisposeAgentDisposed());
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: voiceAgentName,
          ),
        ).thenAnswer((_) async => StartSubagentStarted(voice));
        final connected =
            await repository.openVoice(
                  systemPrompt: 'Voice.',
                  tools: offering(),
                )
                as SubagentStarted;
        final starting = _spawn(repository);
        expect(repository.hasRunningSubagents(primaryAgentSessionId), isTrue);
        expect(
          await repository.endSubagentsOf(connected.id),
          isA<AgentNotRunning>(),
        );
        expect(
          await repository.endSubagentsOf(primaryAgentSessionId),
          isA<AgentStopping>(),
        );
        expect(
          await repository.endSubagentsOf(primaryAgentSessionId),
          isA<AgentNotRunning>(),
        );
        expect(repository.hasRunningSubagents(primaryAgentSessionId), isFalse);
        opening.complete(StartSubagentStarted(worker));
        expect(await starting, isA<SubagentRejected>());
        expect(repository.subagents.single.id, connected.id);
        expect(repository.primary.followUps.isEmpty, isTrue);
        verifyNever(() => runtime.disposeAgent(voice));
        verify(() => runtime.disposeAgent(worker)).called(1);
      },
    );

    test('disposal waits for a cancelled reservation', () async {
      final starting = _spawn(repository);
      final closing = repository.dispose();
      await pump();
      verifyNever(() => runtime.disposeAgent(primary));
      opening.complete(StartSubagentStarted(worker));
      await closing;
      expect(await starting, isA<SubagentRejected>());
      verifyInOrder([
        () => runtime.disposeAgent(worker),
        () => runtime.disposeAgent(primary),
      ]);
      verifyNever(() => worker.events);
    });
  });

  group('worker retirement', () {
    late StreamController<AgentRuntimeEvent> workerEvents;
    late MockAgent worker;
    late Completer<DisposeAgentResult> gate;
    late Completer<void> disposing;

    setUp(() async {
      await repository.bindRuntime(runtime);
      workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(workerEvents.close);
      worker = _subagentMock(runtime, workerEvents);
      disposing = Completer();
      gate = Completer();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete(const DisposeAgentDisposed());
      });
      when(() => runtime.disposeAgent(worker)).thenAnswer((_) {
        disposing.complete();
        return gate.future;
      });
      await _spawn(repository);
      await pump();
      workerEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await disposing.future;
    });

    test(
      'retiring a worker keeps its identity and blocks model replacement',
      () async {
        final clearing = repository.clearSettledSubagents();
        expect(repository.hasOutstandingWork, isTrue);
        expect(repository.canSwitchModels, isFalse);
        expect(repository.hasRunningSubagents(primaryAgentSessionId), isFalse);
        expect(repository.agentNamed(const AgentName('SUB')), 'call');
        expect(await _spawn(repository), isA<SubagentRejected>());
        expect(
          await repository.startSubagent(
            parent: primaryAgentSessionId,
            id: 'different',
            name: const AgentName('SUB'),
            prompt: 'do something else',
          ),
          isA<SubagentRejected>(),
        );
        expect(
          await repository.send(
            from: primaryAgentSessionId,
            to: 'call',
            body: const TextBody('too late'),
          ),
          isA<AgentSettled>(),
        );
        final heard = _heard(repository);
        gate.complete(const DisposeAgentDisposed());
        await clearing;
        expect((await heard).body, isA<SettledBody>());
        expect(repository.hasOutstandingWork, isFalse);
        expect(repository.subagents, isEmpty);
      },
    );

    test(
      'release joins settled cleanup without sending a stale report',
      () async {
        final clearing = repository.clearSettledSubagents();
        final releasing = repository.bindRuntime(null);
        await pump();
        verifyNever(() => runtime.disposeAgent(primary));
        gate.complete(const DisposeAgentDisposed());
        await clearing;
        expect(await releasing, isA<RuntimeDetached>());
        expect(repository.primary.followUps.isEmpty, isTrue);
        expect(repository.subagents, isEmpty);
        verify(() => runtime.disposeAgent(worker)).called(1);
        verify(() => runtime.disposeAgent(primary)).called(1);
      },
    );

    test(
      'an old worker cannot delay release of a new open with the same ID',
      () async {
        final retiring = repository.dispose();
        await pump();
        repository = build();
        await repository.bindRuntime(runtime);
        final replacementEvents =
            StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(replacementEvents.close);
        final replacement = _subagentMock(runtime, replacementEvents);
        expect(await _spawn(repository), isA<SubagentStarted>());
        await pump();
        expect(await repository.bindRuntime(null), isA<RuntimeDetached>());
        verify(() => runtime.disposeAgent(primary)).called(1);
        gate.complete(const DisposeAgentDisposed());
        expect(repository.primary.followUps.isEmpty, isTrue);
        expect(repository.subagents, isEmpty);
        verify(() => runtime.disposeAgent(worker)).called(1);
        await retiring;
        verify(() => runtime.disposeAgent(replacement)).called(1);
      },
    );
  });

  group('persistent participant', () {
    late StreamController<AgentRuntimeEvent> speech;
    late MockAgent voice;
    late ToolDefinitions voiceTools;

    Future<SubagentStartResult> open() => repository.openVoice(
      systemPrompt: 'Voice.',
      tools: voiceTools,
    );

    Future<String> connect() async => (await open() as SubagentStarted).id;

    Future<SubagentRead> read(
      String from, {
      String? after,
      int budget = 2000,
    }) => repository.readSubagent(
      from: from,
      id: primaryAgentSessionId,
      wholeTranscript: true,
      maxChars: budget,
      after: after,
    );

    Future<SubagentReadPage> page(String from, {String? after}) async =>
        await read(from, after: after) as SubagentReadPage;

    String ref(String activity, String event) {
      final row = activity
          .split('\n')
          .firstWhere((line) => line.contains(event));
      return row.split('[').last.split(']').first;
    }

    ToolCallInvocation invocation(String id, String tool) => ToolCallInvocation(
      identity: ToolCallIdentity(
        conversationId: repository.primary.transcript.conversationId,
        agentId: id,
        responseId: 'response',
        callId: 'call',
      ),
      toolName: tool,
      outputPath: '',
      arguments: const {},
      maxOutputChars: 2000,
    );

    setUp(() async {
      speech = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(speech.close);
      voice = _subagentMock(runtime, speech);
      voiceTools = offering(const [
        ToolDefinition(
          name: 'agent_read',
          description: 'read visible work',
          parameters: {},
          onProgress: 'reading',
          onSuccess: 'read',
          onError: 'failed',
        ),
      ]);
      await repository.bindRuntime(runtime, modelIdentity: ' identity');
    });

    test(
      'an already satisfied watch expires when approval is withdrawn',
      () async {
        final id = await connect();
        repository.submitTo(id, 'check permissions');
        await pump();
        final context = contextOf(voice);
        final target = ref((await page(id)).activity!, 'Agent BESTIE');
        repository.approvalChanged(
          approval(primaryAgentSessionId, 'permission'),
        );
        final caller = invocation(id, 'agent_watch').identity;
        expect(
          repository.watch(
            from: id,
            caller: caller,
            target: target,
            event: WatchEvent.approval,
          ),
          isA<WatchSatisfied>(),
        );
        final window = [result(caller.callId, 'agent_watch')];
        final pending = context.requirements(window);
        expect(pending.messages.single, contains('approval pending'));
        repository.approvalChanged();
        expect(pending.current, isFalse);
        expect(context.requirements(window).messages, isEmpty);
      },
    );

    test('live read and watch references expire independently', () async {
      final id = await connect();
      repository.primary.submit('work');
      repository.submitTo(id, 'check progress');
      await pump();
      final context = contextOf(voice);
      final reader = invocation(id, 'agent_read').identity;
      final read =
          await repository.readSubagent(
                reader: reader,
                from: id,
                id: primaryAgentSessionId,
                wholeTranscript: true,
                maxChars: 2000,
              )
              as SubagentReadPage;
      final turn = ref(read.activity!, 'BESTIE turn');
      final watch =
          repository.watch(
                from: id,
                target: turn,
                event: WatchEvent.turn,
                caller: ToolCallIdentity(
                  conversationId: reader.conversationId,
                  agentId: id,
                  responseId: 'response',
                  callId: 'watch',
                ),
              )
              as WatchRegistered;
      final window = [
        result(reader.callId, 'agent_read'),
        result('watch', 'agent_watch'),
      ];
      final before = context.requirements(window);
      expect(before.messages, hasLength(2));
      expect(before.messages.join(), contains(watch.id));
      expect(read.next, isNotNull);
      expect(before.messages.join(), contains(read.next));
      repository.cancelWatch(from: id, id: watch.id);
      expect(before.current, isFalse);
      final after = context.requirements(window);
      expect(after.messages.single, contains(turn));
      expect(after.messages.single, isNot(contains(watch.id)));
      expect(after.messages.single, contains('include: "transcript"'));
      events.add(_completed());
      await pump();
      expect(after.current, isFalse);
      final changed = context.requirements(window);
      expect(changed.messages.single, contains(read.next));
      expect(changed.messages.single, isNot(contains('Activity:')));
      expect(context.requirements(const []).messages, isEmpty);
      expect(changed.current, isFalse);
    });

    test(
      'voice startup, speech and resource release each gate model changes',
      () async {
        final changes = <bool>[];
        final sub = repository.modelSwitchAvailability.listen(changes.add);
        addTearDown(sub.cancel);
        final starting = connect();
        expect(repository.canSwitchModels, isFalse);
        final id = await starting;
        expect(repository.canSwitchModels, isTrue);
        expect(
          repository.submitTo(id, 'hello', origin: MessageOrigin.spoken),
          isTrue,
        );
        expect(repository.canSwitchModels, isFalse);
        repository.cancelTurn(id);
        await pump();
        expect(repository.canSwitchModels, isTrue);
        final releasing = Completer<void>();
        final closing = repository.closeVoice(releasing: releasing.future);
        await pump();
        expect(repository.canSwitchModels, isFalse);
        releasing.complete();
        await closing;
        await pump();
        expect(changes, [true, false, true, false, true, false, true]);
      },
    );

    test(
      'rewinding the primary keeps a voice call in the conversation',
      () async {
        final id = await connect();
        final opener = await _recordSpawn(state);
        expect(
          await repository.rewindTo(opener),
          isA<Rewound>(),
        );
        expect(repository.voiceSessionId, id);
        expect(repository.subagents.single.status, VoiceStatus.active);
      },
    );

    test(
      'an opening call waits for selection and drains after displacement',
      () async {
        final opener = await _recordSpawn(state);
        final pending = Completer<StartSubagentResult>();
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: voiceAgentName,
          ),
        ).thenAnswer((_) => pending.future);
        final opening = open();
        final id = repository.voiceReservationId!;
        final lost = <String>[];
        final subscription = repository.revokedVoice.listen(lost.add);
        addTearDown(subscription.cancel);
        final preview = await repository.rewindTo(opener) as RewindConfirmation;
        expect(preview.work, {id});
        expect(preview.agents, 1);
        expect(lost, isEmpty);
        final saved = Completer<CommitResult>();
        when(() => store.commit(any())).thenAnswer((_) => saved.future);
        final changing = repository.rewindTo(opener, confirmed: preview);
        pending.complete(StartSubagentStarted(voice));
        await pump();
        expect(repository.voiceSessionId, isNull);
        expect(lost, isEmpty);
        saved.complete(const Committed());
        expect(await changing, isA<Rewound>());
        expect(await opening, isA<SubagentRejected>());
        await repository.closeVoice();
        expect(lost, [id]);
        expect(repository.subagents, isEmpty);
        verify(() => runtime.disposeAgent(voice)).called(1);
      },
    );

    test('a saved call remains authorized when a rewind fails', () async {
      final opener = await _recordSpawn(state);
      final id = await connect();
      final preview = await repository.rewindTo(opener) as RewindConfirmation;
      final saved = Completer<CommitResult>();
      when(() => store.commit(any())).thenAnswer((_) => saved.future);
      final changing = repository.rewindTo(opener, confirmed: preview);
      final ready = repository.voiceReady(id);
      expect(repository.voiceFeed(id), isNull);
      saved.complete(const RolledBack('disk full'));
      expect(await changing, isA<RewindSaveFailed>());
      expect(await ready, isTrue);
      expect(repository.voiceFeed(id)!.inTurn, isFalse);
      repository.addVoiceNotice(id, 'Still connected.');
      expect(repository.sessionFor(id)!.state.timelineItems, isNotEmpty);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(
        await repository.rewindTo(opener, confirmed: preview),
        isA<Rewound>(),
      );
      await repository.closeVoice();
      expect(await repository.voiceReady(id), isFalse);
      expect(repository.voiceFeed(id), isNull);
    });

    test('a voice call cannot start partway through a rewind', () async {
      final opener = await _recordSpawn(state);
      final saved = Completer<CommitResult>();
      when(() => store.commit(any())).thenAnswer((_) => saved.future);
      final changing = repository.rewindTo(opener);
      final rejected = await open();
      saved.complete(const Committed());
      expect(await changing, isA<Rewound>());
      expect(rejected, isA<SubagentRejected>());
      expect(repository.voiceReservationId, isNull);
      verifyNever(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: voiceAgentName,
        ),
      );
    });

    test(
      'shares startup, stays idle between turns and releases once',
      () async {
        final first = open();
        expect(open(), same(first));
        final id = (await first as SubagentStarted).id;
        expect(await connect(), id);
        expect(repository.voiceSessionId, id);
        expect(repository.subagents.single.status, VoiceStatus.active);
        expect(
          repository.subagents.whereType<VoiceSummary>().single.callNumber,
          1,
        );
        expect(repository.hasOutstandingWork, isFalse);
        expect(repository.canSwitchModels, isTrue);
        expect(repository.hasRunningSubagents(primaryAgentSessionId), isFalse);
        expect(await repository.endSubagent(id), isA<AgentNotRunning>());
        expect(
          await repository.endSubagentsOf(primaryAgentSessionId),
          isA<AgentNotRunning>(),
        );
        await repository.clearSettledSubagents();
        final session = repository.sessionFor(id)!;
        expect(session.options?.systemPrompt, 'Voice. identity');
        expect(session.options?.reasoningMode, 'off');
        expect(repository.capabilitiesOf(id).canSubmit, isTrue);
        expect(repository.capabilitiesOf(id).canRewind, isFalse);
        expect(repository.capabilitiesOf(id).showsSandbox, isFalse);
        expect(
          repository.capabilitiesOf(primaryAgentSessionId).canRewind,
          isTrue,
        );
        expect(repository.capabilitiesOf('unknown').canInterrupt, isFalse);
        expect(repository.submitTo(id, '  '), isFalse);
        repository.primary.submit('keep working');
        await pump();
        for (final question in ['hello', 'another question']) {
          expect(repository.submitTo(id, question), isTrue);
          await pump();
          expect(session.isAtRest, isFalse);
          speech.add(_completed());
          await pump();
          expect(session.isAtRest, isTrue);
          expect(repository.sessionFor(id), same(session));
        }
        verifyNever(() => runtime.disposeAgent(voice));
        expect(repository.submitTo(id, 'still typing'), isTrue);
        await pump();
        final closing = repository.closeVoice();
        expect(repository.closeVoice(), same(closing));
        expect(await open(), isA<SubagentRejected>());
        expect(repository.submitTo(id, 'late'), isFalse);
        await closing;
        verify(voice.cancel).called(1);
        verify(() => runtime.disposeAgent(voice)).called(1);
        verifyNever(primary.cancel);
        expect(repository.primary.followUps.isEmpty, isTrue);
        expect(repository.primary.isAtRest, isFalse);
        expect(repository.sessionFor(id), same(session));
        expect(session.canRunTurns, isFalse);
        expect(repository.subagents.single.status, VoiceStatus.ended);
        expect(repository.voiceSessionId, isNull);
        final next = await connect();
        expect(next, isNot(id));
        expect(
          repository.subagents.whereType<VoiceSummary>().map(
            (row) => row.callNumber,
          ),
          [1, 2],
        );
        expect(repository.sessionFor(next)!.transcript.isEmpty, isTrue);
      },
    );

    test(
      'only a finished call can be dismissed, even with another live',
      () async {
        final id = await connect();
        final session = repository.sessionFor(id)!;
        expect(await repository.dismissVoice(id), VoiceDismissal.unavailable);
        expect(
          await repository.dismissVoice('missing'),
          VoiceDismissal.unavailable,
        );
        repository.submitTo(id, 'repeat after me');
        await pump();
        final saved = Completer<CommitResult>();
        when(() => store.commit(any())).thenAnswer((_) => saved.future);
        speech.add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
            transcript: ts([
              session.transcript.entries.whereType<MessageEntry>().single.entry,
              asstTE('a final answer'),
            ]),
          ),
        );
        await pump();
        final closing = repository.closeVoice();
        try {
          await pump();
          expect(
            repository.subagents.single.status,
            VoiceStatus.ending,
          );
          expect(await repository.dismissVoice(id), VoiceDismissal.unavailable);
        } finally {
          saved.complete(const Committed());
        }
        await closing;
        await repository.clearSettledSubagents();
        expect(repository.sessionFor(id), same(session));
        expect(
          session.transcript.entries
              .whereType<MessageEntry>()
              .last
              .entry
              .blocks,
          contains(
            isA<TranscriptParagraphBlock>().having(
              (b) => b.text,
              'text',
              'a final answer',
            ),
          ),
        );
        expect(repository.capabilitiesOf(id), SessionCapabilities.observer);
        expect(repository.submitTo(id, 'too late'), isFalse);
        expect(
          await repository.send(
            from: primaryAgentSessionId,
            to: id,
            body: const TextBody('too late'),
          ),
          isA<AgentSettled>(),
        );
        final next = await connect();
        expect(repository.agentNamed(voiceAgentName), next);
        expect(await repository.dismissVoice(id), VoiceDismissal.dismissed);
        expect(await repository.dismissVoice(id), VoiceDismissal.unavailable);
        expect(repository.sessionFor(id), isNull);
        expect(repository.voiceSessionId, next);
        expect(
          repository.subagents.whereType<VoiceSummary>().single.callNumber,
          2,
        );
        expect(repository.submitTo(next, 'new call'), isTrue);
      },
    );

    test(
      'the row waits for all call resources before offering dismissal',
      () async {
        final id = await connect();
        final released = Completer<void>();
        final closing = repository.closeVoice(releasing: released.future);
        try {
          await pump();
          verify(() => runtime.disposeAgent(voice)).called(1);
          expect(repository.subagents.single.status, VoiceStatus.ending);
          expect(await repository.dismissVoice(id), VoiceDismissal.unavailable);
          expect(repository.submitTo(id, 'late'), isFalse);
        } finally {
          released.complete();
        }
        await closing;
        expect(repository.subagents.single.status, VoiceStatus.ended);
        expect(await repository.dismissVoice(id), VoiceDismissal.dismissed);
      },
    );

    test(
      'call notices are timeline-only and hangup closes the transcript once',
      () async {
        final id = await connect();
        final session = repository.sessionFor(id)!
          ..addNotice('Call started with a private microphone name.');
        expect(session.transcript.transcript.entries, isEmpty);
        expect(session.state.timeline.items.single, isA<NoticeTimelineItem>());
        repository.submitTo(id, 'question');
        await pump();
        speech.add(text('partial reply'));
        await pump();
        final closed = repository.closeVoice();
        await Future.wait([closed, repository.closeVoice()]);
        final history = session.transcript.entries;
        expect(history.whereType<NoticeEntry>(), isEmpty);
        expect(
          session.state.timeline.items.whereType<NoticeTimelineItem>(),
          hasLength(2),
        );
        expect(session.state.timeline.items.last, isA<NoticeTimelineItem>());
        expect(session.transcript.transcript.entries.map((e) => e.role), [
          Role.user,
          Role.assistant,
        ]);
        expect(
          repository.primary.transcript.entries.whereType<NoticeEntry>(),
          isEmpty,
        );
      },
    );

    test('a late background event cannot change a saved call', () async {
      final id = await connect();
      final session = repository.sessionFor(id)!;
      await repository.closeVoice();
      final before = session.transcript.entries.toList();
      final conversationId = repository.primary.transcript.conversationId;
      repository.noteRunningInBackground(
        JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: conversationId,
            agentId: id,
            responseId: 'attempt',
            callId: 'old',
          ),
          toolName: 'test',
        ),
      );
      await repository.deliverReport(
        JobReport(
          identity: ToolCallIdentity(
            conversationId: conversationId,
            agentId: id,
            responseId: 'attempt',
            callId: 'old',
          ),
          toolName: 'test',
          arguments: const {},
          outcome: const JobSucceeded('outdated'),
        ),
      );
      expect(session.followUps.isEmpty, isTrue);
      expect(session.transcript.entries, before);
    });

    test(
      'new history forgets calls even during hangup and restarts numbering',
      () async {
        final first = await connect();
        await repository.closeVoice();
        final second = await connect();
        final closing = repository.closeVoice();
        final retiring = repository.dispose();
        repository = build();
        await closing;
        await retiring;
        await repository.bindRuntime(runtime);
        expect(repository.sessionFor(first), isNull);
        expect(repository.sessionFor(second), isNull);
        await closing;
        expect(repository.subagents, isEmpty);
        await connect();
        expect(
          repository.subagents.whereType<VoiceSummary>().single.callNumber,
          1,
        );
      },
    );

    test('speech is delivered only to its live call', () async {
      final id = await connect();
      bool speak(String to) =>
          repository.submitTo(to, 'hey', origin: MessageOrigin.spoken);
      expect(speak(primaryAgentSessionId), isFalse);
      expect(speak(id), isTrue);
      await pump();
      final session = repository.sessionFor(id)!;
      expect(
        session.transcript.entries.whereType<MessageEntry>().single.origin,
        MessageOrigin.spoken,
      );
      await repository.closeVoice();
      await connect();
      expect(speak(id), isFalse);
      expect(repository.primary.transcript.isEmpty, isTrue);
    });

    test('only authenticated live roles can interact with a call', () async {
      final id = await connect();
      final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(workerEvents.close);
      _subagentMock(runtime, workerEvents);
      await _spawn(repository);
      await pump();
      expect(await repository.dismissVoice('call'), VoiceDismissal.unavailable);
      expect(repository.visibleActivity(id), isNull);
      expect(repository.visibleActivity(primaryAgentSessionId), isNull);
      expect(repository.capabilitiesOf('call'), SessionCapabilities.observer);
      expect(repository.submitTo('call', 'user draft'), isFalse);
      expect(repository.submitTo('missing', 'user draft'), isFalse);
      expect(
        await repository.send(from: id, to: 'call', body: const TextBody('x')),
        isA<NoSuchAgent>(),
      );
      expect(
        await repository.send(from: id, to: id, body: const TextBody('x')),
        isA<NoSuchAgent>(),
      );
      expect(
        repository.watch(
          from: 'call',
          target: ref((await page(id)).activity!, 'Agent SUB'),
          event: WatchEvent.agent,
        ),
        isA<WatchDenied>(),
      );
      expect(
        await repository.readSubagent(
          from: id,
          id: 'call',
          wholeTranscript: true,
          maxChars: 2000,
        ),
        isA<SubagentReadUnknown>(),
      );
      expect(
        await repository.readSubagent(
          id: id,
          wholeTranscript: true,
          maxChars: 2000,
        ),
        isA<SubagentReadUnknown>(),
      );
      final closing = repository.closeVoice();
      expect(repository.allowsTool(invocation(id, 'agent_read')), isFalse);
      expect(repository.capabilitiesOf(id), SessionCapabilities.observer);
      expect(repository.visibleActivity(id), isNull);
      await closing;
      final replacement = await connect();
      expect(replacement, isNot(id));
      expect(await read(id), isA<SubagentReadUnknown>());
      verifyNever(store.read);
      workerEvents.add(_completed());
      await pump();
    });

    test(
      'workers lose tool and message access while VOICE is stopping',
      () async {
        final id = await connect();
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        final worker = _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        final tool = invocation('call', 'agent_message');
        expect(repository.allowsTool(tool), isTrue);
        expect(repository.submitTo(id, 'talk'), isTrue);
        await pump();

        final stopping = Completer<void>();
        final stopped = Completer<CancelResult>();
        when(voice.cancel).thenAnswer((_) {
          stopping.complete();
          return stopped.future;
        });
        when(worker.cancel).thenAnswer((_) => stopped.future);
        final releasing = repository.bindRuntime(null);
        await stopping.future;
        try {
          expect(repository.sessionFor('call'), isNotNull);
          expect(repository.allowsTool(tool), isFalse);
          expect(
            await repository.send(
              from: 'call',
              to: primaryAgentSessionId,
              body: const TextBody('late'),
            ),
            isA<NoSuchAgent>(),
          );
          expect(
            await repository.send(
              from: primaryAgentSessionId,
              to: 'call',
              body: const TextBody('late'),
            ),
            isA<NoSuchAgent>(),
          );
          verifyNever(() => runtime.disposeAgent(primary));
        } finally {
          stopped.complete(const CancelAccepted());
        }
        expect(await releasing, isA<RuntimeDetached>());
        expect(repository.primary.followUps.isEmpty, isTrue);
        verify(() => runtime.disposeAgent(worker)).called(1);
        verify(() => runtime.disposeAgent(voice)).called(1);
      },
    );

    test(
      'pending worker reservations are exclusive and expire with history',
      () async {
        final gate = Completer<StartSubagentResult>();
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: const AgentName('SUB'),
          ),
        ).thenAnswer((_) => gate.future);
        final starting = _spawn(repository);
        expect(repository.hasOutstandingWork, isTrue);
        expect(repository.canSwitchModels, isFalse);
        expect(await _spawn(repository), isA<SubagentRejected>());
        expect(
          await repository.startSubagent(
            parent: primaryAgentSessionId,
            id: 'other',
            name: const AgentName('SUB'),
            prompt: 'conflicting worker',
          ),
          isA<SubagentRejected>(),
        );
        final retiring = repository.dispose();
        await pump();
        gate.complete(StartSubagentStarted(voice));
        await retiring;
        expect(await starting, isA<SubagentRejected>());
        expect(repository.subagents, isEmpty);
        expect(repository.hasOutstandingWork, isFalse);
        verify(() => runtime.disposeAgent(voice)).called(1);
      },
    );

    test('cleans a late start and surfaces insufficient capacity', () async {
      await repository.bindRuntime(null);
      expect(await open(), isA<SubagentRejected>());
      await repository.bindRuntime(runtime);
      final gate = Completer<StartSubagentResult>();
      when(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: voiceAgentName,
        ),
      ).thenAnswer((_) => gate.future);
      final opening = open();
      final closing = repository.closeVoice();
      gate.complete(StartSubagentStarted(voice));
      expect(await opening, isA<SubagentRejected>());
      await closing;
      verify(() => runtime.disposeAgent(voice)).called(1);
      expect(repository.subagents, isEmpty);
      when(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: voiceAgentName,
        ),
      ).thenAnswer(
        (_) async => const StartSubagentRejected(
          reason: AgentRuntimeRejectionReason.noSequenceCapacity,
        ),
      );
      expect((await open() as SubagentRejected).reason, contains('capacity'));
      expect(repository.primary.canRunTurns, isTrue);
    });

    test(
      'keeps pending updates during interruption and isolates permissions',
      () async {
        final id = await connect();
        final session = repository.sessionFor(id)!;
        expect(repository.allowsTool(invocation(id, 'agent_read')), isTrue);
        expect(repository.allowsTool(invocation(id, 'shell')), isFalse);
        expect(repository.submitTo(id, 'hi'), isTrue);
        repository.holdVoiceUpdates(id, hold: true);
        expect(
          await repository.send(
            from: primaryAgentSessionId,
            to: id,
            body: const TextBody('update'),
          ),
          isA<Sent>(),
        );
        repository.cancelTurn(id);
        await pump();
        expect(session.followUps.state.waiting, hasLength(1));
        repository
          ..submitTo(id, 'interrupt')
          ..holdVoiceUpdates(id, hold: false);
        await pump();
        expect(session.followUps.isEmpty, isTrue);
        expect(
          await repository.send(
            from: id,
            to: primaryAgentSessionId,
            body: const TextBody('one decision'),
          ),
          isA<Sent>(),
        );
        expect(
          await repository.send(
            from: id,
            to: 'worker',
            body: const TextBody('no'),
          ),
          isA<NoSuchAgent>(),
        );
        expect(repository.agentNamed(voiceAgentName), id);
        await repository.closeVoice();
        expect(repository.agentNamed(voiceAgentName), isNull);
        expect(
          await repository.send(
            from: id,
            to: primaryAgentSessionId,
            body: const TextBody('late'),
          ),
          isA<NoSuchAgent>(),
        );
        expect(
          await repository.readSubagent(
            id: id,
            wholeTranscript: true,
            maxChars: 2000,
          ),
          isA<SubagentReadUnknown>(),
        );
        verifyNever(store.read);
        expect(await read(id), isA<SubagentReadUnknown>());
      },
    );

    test(
      'pages committed messages with an incremental cursor and safe activity',
      () async {
        final id = await connect();
        final empty = await page(id);
        expect(empty.next, isNotNull);
        repository.primary.submit('check tests');
        await pump();
        events
          ..add(reasoning('private reasoning'))
          ..add(text('unfinished'));
        await pump();
        final view = await page(id, after: empty.next);
        expect(view.text, '[YOU] check tests');
        expect(view.activity, contains('BESTIE turn'));
        expect(view.activity, isNot(contains('private reasoning')));
        expect(view.next, isNotNull);
        expect((await page(id, after: view.next)).text, isEmpty);
        repository.primary.cancel();
        await pump();
        final updated = await page(id, after: view.next);
        expect(updated.text, contains('unfinished'));
        expect(updated.text, isNot(contains('private reasoning')));
        expect(updated.text, isNot(contains('check tests')));
        expect(await read(id, budget: 3), isA<SubagentReadBlockTooWide>());
        await repository.closeVoice();
        final nextCall = await connect();
        expect(
          await read(nextCall, after: empty.next),
          isA<SubagentReadCursorLost>(),
        );
        expect(
          await read(nextCall, after: updated.next),
          isA<SubagentReadCursorLost>(),
        );
        await repository.closeVoice();
        await repository.dispose();
        repository = build();
        await repository.bindRuntime(runtime);
        final replacement = await connect();
        expect(
          await read(replacement, after: updated.next),
          isA<SubagentReadCursorLost>(),
        );
      },
    );

    Future<Sent> askBestie(String from, String text) async =>
        await repository.send(
              from: from,
              to: primaryAgentSessionId,
              body: TextBody(text),
            )
            as Sent;

    test(
      'a held reply follows the retry that consumes the voice message',
      () async {
        final id = await connect();
        repository.holdVoiceUpdates(id, hold: true);
        final session = repository.sessionFor(id)!;
        repository.primary.holdUpdates(hold: true);
        await askBestie(id, 'run the tests');
        repository.primary
          ..submit('do it')
          ..holdUpdates(hold: false);
        await pump();
        events.add(_completed());
        await pump();
        final first = session.followUps.state.waiting.single as WatchFollowUp;
        expect(first.originId, isNotNull);
        final target = repository.rewindTargets.single;
        final reset = await repository.rewindTo(target) as Rewound;
        expect(session.followUps.isEmpty, isTrue);
        expect(repository.voiceSessionId, id);
        expect(
          await repository.primary.submitInput(
            'do it',
            const TurnOptions.baseline('primary'),
            draftId: reset.draft.id,
          ),
          isTrue,
        );
        await pump();
        events.add(_completed());
        await pump();
        final retry = session.followUps.state.waiting.single as WatchFollowUp;
        expect(retry.originId, isNot(first.originId));
        expect(retry.summary, 'BESTIE finished its turn.');
      },
    );

    test(
      'a request from VOICE follows the receiving turn without polling',
      () async {
        final id = await connect();
        final participant = repository.sessionFor(id)!;
        expect(
          (await askBestie(id, 'check the tests')).notice,
          ReplyNotice.turnEnded,
        );
        await pump();
        expect(participant.isAtRest, isTrue);
        events.add(
          AgentCompleted(
            agent: agentHandle,
            timestamp: DateTime.utc(2026),
            transcript: ts([
              ...repository.primary.transcript.transcript.entries,
              asstTE('The tests passed.'),
            ]),
          ),
        );
        await pump();
        final notice = participant.transcript.entries
            .whereType<AgentMessageEntry>()
            .single
            .messages
            .single;
        expect(notice.name, WatchFollowUp.sender);
        expect(notice.body.text.split('\n').first, 'BESTIE finished its turn.');
        expect(notice.body.text, contains('turn_completed'));
        expect(notice.body.text, contains('No authorization is implied.'));
        expect(notice.body.text, isNot(contains('The tests passed.')));
        expect((await page(id)).text, contains('The tests passed.'));
        expect(participant.turnSequence, 1);
      },
    );

    test(
      'a failed turn leaves a readable notice without private errors',
      () async {
        final id = await connect();
        repository.holdVoiceUpdates(id, hold: true);
        await askBestie(id, 'please try that');
        await pump();
        final turn = ref((await page(id)).activity!, 'BESTIE turn');
        events.add(
          AgentFailed(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            reason: AgentRunFailureReason.loopFailed,
            message: 'private failure details',
          ),
        );
        await pump();
        final queued =
            repository.sessionFor(id)!.followUps.state.waiting.single
                as WatchFollowUp;
        expect(queued.summary, 'BESTIE’s turn failed.');
        expect(
          queued.message.body.text,
          isNot(contains('private failure details')),
        );
        final late =
            repository.watch(from: id, target: turn, event: WatchEvent.turn)
                as WatchSatisfied;
        expect(late.summary, queued.summary);
      },
    );

    test(
      'a busy primary finishing unrelated work cannot fire the notice',
      () async {
        final id = await connect();
        final voice = repository.sessionFor(id)!;
        repository.primary.submit('unrelated work');
        await pump();
        repository.submitTo(id, 'mid-response');
        await pump();
        final first = ref((await page(id)).activity!, 'BESTIE turn');
        await askBestie(id, 'do this next');
        await pump();
        expect(repository.primary.followUps.isEmpty, isFalse);
        events.add(_completed());
        await pump();
        expect(voice.followUps.isEmpty, isTrue);
        expect(voice.turnSequence, 1);
        final receiving = ref((await page(id)).activity!, 'BESTIE turn');
        expect(receiving, isNot(first));
        events.add(_completed());
        await pump();
        final notice = voice.followUps.state.waiting.single as WatchFollowUp;
        expect(notice.target, receiving);
        expect(notice.events, [WatchEvent.turn.key]);
        expect(voice.turnSequence, 1);
        speech.add(_completed());
        await pump();
        expect(voice.followUps.isEmpty, isTrue);
        expect(voice.turnSequence, 2);
      },
    );

    test(
      'multiple deliveries at a tool step share an explicit watch',
      () async {
        final id = await connect();
        final voice = repository.sessionFor(id)!;
        repository.primary.submit('already coding');
        await pump();
        final target = ref((await page(id)).activity!, 'BESTIE turn');
        repository.holdVoiceUpdates(id, hold: true);
        await askBestie(id, 'also run tests');
        await pump();
        await askBestie(id, 'include the integration tests');
        await pump();
        await admit(primary);
        expect(repository.primary.followUps.isEmpty, isTrue);
        final manual =
            repository.watch(from: id, target: target, event: WatchEvent.turn)
                as WatchRegistered;
        repository.primary.cancel();
        await pump();
        final notice = voice.followUps.state.waiting.single as WatchFollowUp;
        expect(notice.target, target);
        expect(notice.ids, [manual.id]);
        expect(notice.outcome, 'cancelled');
        expect(voice.turnSequence, 0);
        repository.holdVoiceUpdates(id, hold: false);
        await pump();
        expect(voice.turnSequence, 1);
      },
    );

    test('a message accepted at a tool step tracks that very turn', () async {
      final id = await connect();
      final voice = repository.sessionFor(id)!;
      repository.primary.submit('already working');
      await pump();
      final target = ref((await page(id)).activity!, 'BESTIE turn');
      repository.holdVoiceUpdates(id, hold: true);
      await askBestie(id, 'status?');
      await pump();
      await admit(primary);
      events.add(_completed());
      await pump();
      final notice = voice.followUps.state.waiting.single as WatchFollowUp;
      expect(notice.target, target);
      expect(notice.outcome, 'succeeded');
    });

    test(
      'neither an armed nor a queued request can follow a later call',
      () async {
        final first = await connect();
        await askBestie(first, 'first task');
        await pump();
        await askBestie(first, 'also check one thing');
        await pump();
        await repository.closeVoice();
        final second = await connect();
        events.add(_completed());
        await pump();
        events.add(_completed());
        await pump();
        for (final id in [first, second]) {
          final session = repository.sessionFor(id)!;
          expect(session.turnSequence, 0);
          expect(session.followUps.isEmpty, isTrue);
          expect(
            session.transcript.entries.whereType<AgentMessageEntry>(),
            isEmpty,
          );
        }
      },
    );

    test(
      'deduplicates and cancels a turn watch, then consumes it exactly once',
      () async {
        final id = await connect();
        repository.primary.submit('work');
        await pump();
        final target = ref((await page(id)).activity!, 'BESTIE turn');
        WatchResult watch(String watcher) => repository.watch(
          from: watcher,
          target: target,
          event: WatchEvent.turn,
        );
        expect(watch(primaryAgentSessionId), isA<WatchDenied>());
        expect(watch('worker'), isA<WatchDenied>());
        final first = watch(id) as WatchRegistered;
        expect((watch(id) as WatchRegistered).id, first.id);
        expect(
          repository.cancelWatch(from: primaryAgentSessionId, id: first.id),
          isA<WatchDenied>(),
        );
        expect(
          repository.cancelWatch(from: id, id: first.id),
          isA<WatchCancelled>(),
        );
        expect(
          repository.cancelWatch(from: id, id: first.id),
          isA<WatchUnknown>(),
        );
        final second = watch(id) as WatchRegistered;
        repository.submitTo(id, 'ahead of reminder');
        await pump();
        repository.primary.cancel();
        await pump();
        final queued =
            repository.sessionFor(id)!.followUps.state.waiting.single
                as WatchFollowUp;
        expect(queued.ids, [second.id]);
        expect(queued.outcome, 'cancelled');
        expect(queued.summary, 'BESTIE’s turn was cancelled.');
        expect(watch(id), isA<WatchSatisfied>());
        expect(
          repository.sessionFor(id)!.followUps.state.waiting,
          hasLength(1),
        );
        await repository.bindRuntime(null);
        await repository.bindRuntime(runtime);
        expect(watch(await connect()), isA<WatchStale>());
      },
    );

    test(
      'follows a tool into the background without revealing its output',
      () async {
        final id = await connect();
        repository.primary.submit('run tests');
        await pump();
        final emitted = TranscriptEntryId.v7();
        events.add(
          AgentToolCallEmitted(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            entryId: emitted,
            blockId: TranscriptBlockId.v7(),
            toolCall: const ToolCallDefault(
              id: 'tool',
              name: 'bash',
              arguments: {'command': 'private command'},
            ),
          ),
        );
        await pump();
        final activity = (await page(id)).activity!;
        expect(activity, isNot(contains('private command')));
        final target = ref(activity, 'Tool ');
        WatchResult watch(WatchEvent event) => repository.watch(
          from: id,
          target: target,
          event: event,
        );
        expect(watch(WatchEvent.job), isA<WatchDenied>());
        expect(watch(WatchEvent.tool), isA<WatchRegistered>());
        final identity = await backgroundCall(
          repository,
          events,
          agent: agentHandle,
          emitted: emitted,
          call: const ToolCallDefault(
            id: 'tool',
            name: 'bash',
            arguments: {'command': 'private command'},
          ),
        );
        events.add(
          resultApplied(
            const ToolCallInBackground(
              callId: 'tool',
              toolName: 'bash',
              content: 'private handle',
            ),
          ),
        );
        await pump();
        expect(watch(WatchEvent.job), isA<WatchRegistered>());
        repository.primary.cancel();
        await pump();
        expect(repository.sessionFor(id)!.isAtRest, isTrue);
        await repository.deliverReport(
          JobReport(
            identity: identity,
            toolName: 'bash',
            arguments: const {},
            outcome: const JobFailed('private failure detail'),
          ),
        );
        await pump();
        expect(watch(WatchEvent.job), isA<WatchSatisfied>());
        final notice = repository
            .sessionFor(id)!
            .transcript
            .entries
            .whereType<AgentMessageEntry>()
            .single
            .messages
            .single
            .body
            .text;
        expect(notice, contains('failed'));
        expect(notice, isNot(contains('private')));
        expect((await page(id)).text, isNot(contains('private')));
        expect(
          repository.primary.transcript.entries.whereType<JobReportEntry>(),
          hasLength(1),
        );
      },
    );

    test(
      'visible history keeps attribution but strips private output',
      () async {
        final id = await connect();
        final time = DateTime.utc(2026);
        await state.annotate(
          primaryAgentSessionId,
          AgentMessageEntry(
            id: nextEid(),
            timestamp: time,
            responseId: 1,
            messages: [
              AgentMessage(
                from: id,
                name: voiceAgentName,
                body: const TextBody('decision'),
              ),
              const AgentMessage(
                from: 'worker',
                name: AgentName('WORK'),
                body: SettledBody(RunStopped()),
              ),
              const AgentMessage(
                from: 'watch-old',
                name: WatchFollowUp.sender,
                body: TextBody('Completed.\nWatch hidden handle'),
              ),
            ],
          ),
        );
        await state.annotate(
          primaryAgentSessionId,
          JobReportEntry(
            id: nextEid(),
            timestamp: time,
            responseId: 2,
            reports: [
              deliveredReport('job'),
              const DeliveredJobReport(
                identity: ToolCallIdentity(
                  conversationId: 'test',
                  agentId: 'test',
                  responseId: 'attempt',
                  callId: 'stopped',
                ),
                toolName: 'test',
                succeeded: false,
                cancelled: true,
                body: 'hidden output',
              ),
            ],
          ),
        );
        await state.annotate(
          primaryAgentSessionId,
          MessageEntry(
            id: nextEid(),
            timestamp: time,
            responseId: 3,
            entry: TranscriptEntry(
              id: TranscriptEntryId.v7(),
              role: Role.assistant,
              blocks: [
                TranscriptReasoningBlock(
                  id: TranscriptBlockId.v7(),
                  text: 'hidden reasoning',
                ),
                for (final reply in const <ToolCallResponse>[
                  ToolCallSucceeded(
                    callId: '1',
                    toolName: 'run',
                    content: 'hidden output',
                  ),
                  ToolCallFailed(
                    callId: '2',
                    toolName: 'read',
                    message: 'hidden failure',
                  ),
                  ToolCallCanceled(
                    callId: '3',
                    toolName: 'edit',
                    message: 'hidden cancellation',
                  ),
                ])
                  TranscriptToolCallResponseBlock(
                    id: TranscriptBlockId.v7(),
                    response: reply,
                  ),
              ],
            ),
          ),
        );
        final view = await page(id);
        expect(
          view.text,
          allOf(
            contains('[VOICE] decision'),
            contains('[WORK] stopped'),
            contains('[bash] succeeded'),
            contains('[test] cancelled'),
            contains('[run] succeeded'),
            contains('[read] failed'),
            contains('[edit] cancelled'),
          ),
        );
        expect(view.text, isNot(contains('hidden')));
        expect(view.text, contains('[SYSTEM] Completed.'));
        expect(
          await read(id, budget: view.activity!.length + 1),
          isA<SubagentReadBlockTooWide>(),
        );
        final transcript = SubagentReadView.transcript(
          repository.primary.transcript.entries,
        );
        expect(
          (transcript.page(maxChars: 2000) as SubagentReadPage).text,
          isNot(contains('hidden reasoning')),
        );
      },
    );

    test(
      'a completed foreground tool settles without waiting for the turn',
      () async {
        final id = await connect();
        repository.primary.submit('check files');
        await pump();
        events.add(
          AgentToolCallEmitted(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            entryId: TranscriptEntryId.v7(),
            blockId: TranscriptBlockId.v7(),
            toolCall: const ToolCallDefault(
              id: 'read',
              name: 'read',
              arguments: {},
            ),
          ),
        );
        await pump();
        final target = ref((await page(id)).activity!, 'Tool ');
        events.add(
          resultApplied(
            const ToolCallSucceeded(
              callId: 'read',
              toolName: 'read',
              content: 'hidden',
            ),
          ),
        );
        await pump();
        expect(
          repository.watch(from: id, target: target, event: WatchEvent.tool),
          isA<WatchSatisfied>().having(
            (r) => r.summary,
            'outcome',
            'BESTIE read succeeded.',
          ),
        );
        expect(repository.primary.isAtRest, isFalse);
        expect(repository.sessionFor(id)!.isAtRest, isTrue);
      },
    );

    test('call compaction omits the primary’s running workers', () async {
      final id = await connect();
      when(
        () => voice.submitCompactionPrompt(any()),
      ).thenAnswer((_) async => const SubmitCompactionPromptAccepted());
      repository.submitTo(id, 'next question');
      await pump();
      speech
        ..add(started(agent: subagentHandle))
        ..add(
          AgentNeedsCompactionPrompt(
            timestamp: DateTime.utc(2026),
            agent: subagentHandle,
          ),
        );
      await pump();
      verify(
        () => compactionPromptContentBuilder.build(
          runningJobs: any(named: 'runningJobs'),
          runningSubagents: const [],
        ),
      ).called(1);
    });

    late ToolCallIdentity checks;
    Future<String> startWorkerChecks(
      StreamController<AgentRuntimeEvent> workerEvents,
    ) async {
      checks = await backgroundCall(
        repository,
        workerEvents,
        agent: subagentHandle,
        call: const ToolCallDefault(id: 'checks', name: 'test', arguments: {}),
      );
      return ref(repository.visibleActivity('call')!, 'Job ');
    }

    Future<JobAcknowledgement> finishWorkerChecks(JobOutcome outcome) =>
        repository.deliverReport(
          JobReport(
            identity: checks,
            toolName: 'test',
            arguments: const {},
            outcome: outcome,
          ),
        );
    for (final retained in [true, false]) {
      test(
        'a job watch follows its registration (retained: $retained)',
        () async {
          await _recordSpawn(state);
          final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
          addTearDown(workerEvents.close);
          _subagentMock(runtime, workerEvents);
          await _spawn(repository);
          await pump();
          final target = await startWorkerChecks(workerEvents);
          WatchRegistered listen() =>
              repository.watch(
                    from: primaryAgentSessionId,
                    target: target,
                    event: WatchEvent.job,
                  )
                  as WatchRegistered;
          final first = listen();
          final later = msgUser('later', responseId: 2);
          final next =
              await state.beginTurn(
                    agentId: primaryAgentSessionId,
                    messages: [later],
                  )
                  as TurnAdmitted;
          await next.turn.finish(HistoryOutcome.completed);
          if (!retained) {
            expect(
              repository.cancelWatch(from: primaryAgentSessionId, id: first.id),
              isA<WatchCancelled>(),
            );
            expect(listen().id, isNot(first.id));
          }
          final input = repository.rewindTargets.singleWhere(
            (entry) => entry.entryId == later.id,
          );
          expect(await repository.rewindTo(input), isA<Rewound>());
          expect(repository.visibleActivity('call'), contains(target));
          if (retained) expect(listen().id, first.id);
          expect(
            await finishWorkerChecks(const JobSucceeded('private')),
            isA<JobRecorded>(),
          );
          await pump();
          final queue = repository.primary.followUps.state.waiting
              .whereType<WatchFollowUp>();
          if (retained) {
            expect(queue.single.ids, [first.id]);
            expect(
              queue.single.origins,
              contains(
                state.selected.value.revision.operations
                    .whereType<ReportDelivery>()
                    .single
                    .id,
              ),
            );
          } else {
            expect(queue, isEmpty);
          }
          expect(
            repository.watch(
              from: primaryAgentSessionId,
              target: target,
              event: WatchEvent.job,
            ),
            isA<WatchSatisfied>(),
          );
        },
      );
    }

    test(
      'a fired worker notice disappears with the settlement it reports',
      () async {
        final id = await connect();
        final voiceSession = repository.sessionFor(id)!
          ..submit('still speaking');
        await pump();
        final opener = await _recordSpawn(state);
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        final target = ref((await page(id)).activity!, 'Agent SUB');
        WatchResult watch() => repository.watch(
          from: id,
          caller: invocation(id, 'agent_watch').identity,
          target: target,
          event: WatchEvent.agent,
        );
        expect(watch(), isA<WatchRegistered>());
        workerEvents.add(_completed());
        await pump();
        final queue = voiceSession.followUps;
        final notice = queue.state.waiting.single as WatchFollowUp;
        expect(
          notice.originId,
          state.selected.value.revision.operations
              .whereType<MessageDelivery>()
              .last
              .id,
        );
        expect(watch(), isA<WatchSatisfied>());
        events.add(_completed());
        await pump();
        expect(await repository.rewindTo(opener), isA<Rewound>());
        expect(queue.isEmpty, isTrue);
        expect(watch(), isA<WatchStale>());
      },
    );

    test(
      'worker job watches survive hangup without giving away job output',
      () async {
        final id = await connect();
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        final target = await startWorkerChecks(workerEvents);
        expect(
          repository.watch(from: id, target: target, event: WatchEvent.job),
          isA<WatchDenied>(),
        );
        expect(
          repository.watch(
            from: primaryAgentSessionId,
            target: target,
            event: WatchEvent.job,
          ),
          isA<WatchRegistered>(),
        );
        await repository.closeVoice();
        await finishWorkerChecks(const JobSucceeded('private worker output'));
        await pump();
        final messages = repository.primary.transcript.entries
            .whereType<AgentMessageEntry>();
        final alert = messages.single.messages.single.body.text;
        expect(alert, contains('test succeeded'));
        expect(alert, isNot(contains('private')));
        expect(
          repository.sessionFor('call')!.followUps.state.waiting.single,
          isA<JobReportFollowUp>(),
        );
        workerEvents.add(_completed());
        await pump();
      },
    );

    test(
      'BESTIE can discover a job after its worker has left the roster',
      () async {
        final id = await connect();
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        final target = await startWorkerChecks(workerEvents);
        repository.primary.submit('busy');
        await pump();
        workerEvents.add(_completed());
        await pump();

        final activity = repository.visibleActivity('call')!;
        expect(ref(activity, 'Job '), target);
        expect(activity, isNot(contains('Agent SUB')));
        expect((await page(id)).activity, isNot(contains(target)));
        await repository.clearSettledSubagents();
        expect(repository.sessionFor('call'), isNull);
        expect(repository.visibleActivity('call'), activity);
        expect(
          await _spawn(repository, name: const AgentName('OTHER')),
          isA<SubagentRejected>(),
        );
        Future<SubagentRead> readJob(int budget) => repository.readSubagent(
          id: 'call',
          wholeTranscript: false,
          maxChars: budget,
        );
        expect(
          await readJob(activity.length - 1),
          isA<SubagentReadBlockTooWide>(),
        );
        final result = await readJob(activity.length) as SubagentReadPage;
        expect(result.text, isEmpty);
        expect(result.activity, activity);
        expect(result.next, isNull);
        expect(
          repository.watch(
            from: primaryAgentSessionId,
            target: ref(result.activity!, 'Job '),
            event: WatchEvent.job,
          ),
          isA<WatchRegistered>(),
        );
        await finishWorkerChecks(const JobCanceled('private reason'));
        await pump();
        expect(repository.visibleActivity('call'), isNull);
        final notice = repository.primary.followUps.state.waiting
            .whereType<WatchFollowUp>()
            .single;
        expect(notice.outcome, 'cancelled');
        expect(notice.summary, isNot(contains('private')));
      },
    );

    test(
      'runtime release drops pending watch notices but keeps the draft',
      () async {
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        repository.primary.submit('busy');
        await pump();
        final target = await startWorkerChecks(workerEvents);
        expect(
          repository.watch(
            from: primaryAgentSessionId,
            target: target,
            event: WatchEvent.job,
          ),
          isA<WatchRegistered>(),
        );
        await finishWorkerChecks(const JobSucceeded('private'));
        await pump();
        repository.primary.submit('keep this draft');
        await pump();
        final queue = repository.primary.followUps;
        expect(queue.state.waiting.single, isA<WatchFollowUp>());
        await repository.bindRuntime(null);
        expect(queue.state.waiting, isEmpty);
        expect(queue.state.draft, 'keep this draft');
      },
    );

    test(
      'a background watch survives worker settlement and preserves the report',
      () async {
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        final worker = _subagentMock(runtime, workerEvents);
        final disposing = Completer<void>();
        final gate = Completer<DisposeAgentResult>();
        when(() => runtime.disposeAgent(worker)).thenAnswer((_) {
          disposing.complete();
          return gate.future;
        });
        await _spawn(repository);
        await pump();
        final target = await startWorkerChecks(workerEvents);
        final registration =
            repository.watch(
                  from: primaryAgentSessionId,
                  target: target,
                  event: WatchEvent.job,
                )
                as WatchRegistered;
        repository.primary.submit('busy');
        await pump();
        workerEvents.add(_completed());
        await disposing.future;
        try {
          await finishWorkerChecks(const JobFailed('sensitive error'));
          await pump();
          final notice =
              repository.primary.followUps.state.waiting.single
                  as WatchFollowUp;
          expect(notice.ids, [registration.id]);
          expect(notice.summary, contains('test failed'));
          expect(notice.summary, isNot(contains('sensitive')));
          final report =
              repository.sessionFor('call')!.followUps.state.waiting.single
                  as JobReportFollowUp;
          expect(report.report.body, 'sensitive error');
          expect(
            repository.watch(
              from: primaryAgentSessionId,
              target: target,
              event: WatchEvent.job,
            ),
            isA<WatchSatisfied>(),
          );
          verify(
            () => worker.run(
              any(),
              config: any(named: 'config'),
              snapshots: any(named: 'snapshots'),
              context: any(named: 'context'),
              goal: any(named: 'goal'),
            ),
          ).called(1);
        } finally {
          gate.complete(const DisposeAgentDisposed());
        }
        await pump();
        expect(
          repository.primary.followUps.state.waiting.whereType<WatchFollowUp>(),
          hasLength(1),
        );
      },
    );

    test(
      'visible work is separate from actual requests for approval',
      () async {
        final id = await connect();
        repository.primary.submit('just thinking');
        await pump();
        final thinking = (await page(id)).activity!;
        expect(thinking, contains('Approval: none'));
        expect(thinking, contains('Watch targets (future events only)'));
        expect(thinking, contains('Agent BESTIE ['));
        expect(thinking, contains('BESTIE turn ['));
        expect(thinking, isNot(contains('approval_requested')));
        expect(thinking, isNot(contains('turn_completed')));
        repository.approvalChanged(approval(primaryAgentSessionId, 'a'));
        final pending = (await page(id)).activity!;
        expect(pending, contains('Approval: pending in Bestie'));
        expect(pending, isNot(contains('approval_requested')));
        repository.approvalChanged();
        expect((await page(id)).activity, thinking);
        events.add(_completed());
        await pump();
        final idle = (await page(id)).activity!;
        expect(idle, contains('Activity: idle'));
        expect(idle, contains('Approval: none'));
        expect(idle, isNot(contains('BESTIE turn')));
        expect(idle, isNot(contains('approval_requested')));
      },
    );

    test(
      'withdrawal revokes a sampled watch before observer delivery',
      () async {
        final id = await connect();
        final target = ref((await page(id)).activity!, 'Agent BESTIE');
        expect(
          repository.watch(
            from: id,
            target: target,
            event: WatchEvent.approval,
          ),
          isA<WatchRegistered>(),
        );
        final active = approval(primaryAgentSessionId, 'a');
        repository.approvalChanged(active);
        await pump();
        final context = contextOf(voice);
        final sample = context.requirements(const []);
        expect(sample.messages.single, contains('approval pending'));
        expect(sample.current, isTrue);
        expect(repository.sessionFor(id)!.transcript.entries, isEmpty);
        when(() => active.current).thenReturn(false);
        expect(sample.current, isFalse);
        expect(context.requirements(const []).messages, isEmpty);
        expect((await page(id)).activity, contains('Approval: none'));
        repository.approvalChanged();
        expect(context.requirements(const []).messages, isEmpty);
      },
    );

    test('drops queued notices about resolved approvals', () async {
      final id = await connect();
      final target = ref((await page(id)).activity!, 'Agent BESTIE');
      WatchResult watch() => repository.watch(
        from: id,
        target: target,
        event: WatchEvent.approval,
      );
      expect(watch(), isA<WatchRegistered>());
      repository
        ..submitTo(id, 'reply in progress')
        ..approvalChanged(approval(primaryAgentSessionId, 'a'));
      await pump();
      expect(watch(), isA<WatchSatisfied>());
      final queue = repository.sessionFor(id)!.followUps;
      expect(queue.state.waiting, hasLength(1));
      repository.approvalChanged();
      expect(queue.isEmpty, isTrue);
    });

    test('a settled worker can no longer have a pending approval', () async {
      final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(workerEvents.close);
      _subagentMock(runtime, workerEvents);
      await _spawn(repository);
      await pump();
      final target = ref(
        repository.visibleActivity('call')!,
        'Agent SUB',
      );
      expect(
        repository.watch(
          from: primaryAgentSessionId,
          target: target,
          event: WatchEvent.approval,
        ),
        isA<WatchRegistered>(),
      );
      repository.primary.submit('busy');
      await pump();
      repository.approvalChanged(approval('call', 'a'));
      await pump();
      final queue = repository.primary.followUps;
      expect(queue.state.waiting.single, isA<WatchFollowUp>());
      workerEvents.add(_completed());
      await pump();
      expect(queue.state.waiting.whereType<WatchFollowUp>(), isEmpty);
      expect(queue.state.waiting.single, isA<AgentMessageFollowUp>());
    });

    test(
      'watchers share public worker settlement but not private activity',
      () async {
        final id = await connect();
        final workerEvents = StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(workerEvents.close);
        _subagentMock(runtime, workerEvents);
        await _spawn(repository);
        await pump();
        expect(repository.hasOutstandingWork, isTrue);
        final view =
            await repository.readSubagent(
                  id: 'call',
                  wholeTranscript: false,
                  maxChars: 2000,
                )
                as SubagentReadBusy;
        final target = ref(view.activity!, 'Agent SUB');
        expect(ref((await page(id)).activity!, 'Agent SUB'), target);
        expect(
          repository.watch(from: id, target: target, event: WatchEvent.agent),
          isA<WatchRegistered>(),
        );
        expect(
          repository.watch(
            from: id,
            target: target,
            event: WatchEvent.approval,
          ),
          isA<WatchDenied>(),
        );
        expect(
          repository.watch(
            from: primaryAgentSessionId,
            target: target,
            event: WatchEvent.agent,
          ),
          isA<WatchRegistered>(),
        );
        expect(
          await repository.send(
            from: 'call',
            to: id,
            body: const TextBody('x'),
          ),
          isA<NoSuchAgent>(),
        );
        expect(repository.submitTo('call', 'x'), isFalse);
        workerEvents.add(_completed());
        await pump();
        expect(
          repository
              .sessionFor(id)!
              .transcript
              .entries
              .whereType<AgentMessageEntry>(),
          hasLength(1),
        );
        final reports = repository.primary.transcript.entries
            .whereType<AgentMessageEntry>();
        expect(reports.single.messages.single.body, isA<SettledBody>());
        expect(repository.primary.followUps.isEmpty, isTrue);
        expect(
          repository.watch(
            from: primaryAgentSessionId,
            target: target,
            event: WatchEvent.agent,
          ),
          isA<WatchSatisfied>(),
        );
      },
    );
  });

  group('starting', () {
    test('each agent receives live status independently', () async {
      final policy = _LiveContext();
      when(() => policy.text).thenReturn('current policy');
      repository.bindContext(policy);
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      final subagent = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);

      repository.primary.submit('go');
      await pump();
      final parent = contextOf(primary);
      final first = parent.pending(const []);
      expect(parent.launch(first), isTrue);
      expect(await parent.accept(first), isTrue);
      await _spawn(repository);
      await pump();
      final child = contextOf(subagent);
      expect(
        child.requirements(const []).messages.single,
        contains('current policy'),
      );
      expect(
        parent.requirements(const []).messages,
        child.requirements(const []).messages,
      );
      final initialChild = child.pending(const []);
      expect(child.launch(initialChild), isTrue);
      expect(await child.accept(initialChild), isTrue);
      expect(initialChild.single.id, isNot(first.single.id));
      expect(parent.pending([first.single.id]), isEmpty);
      repository
        ..updateContext(const ModelContextUpdate('sandbox', 2, 'ready'))
        ..updateContext(const ModelContextUpdate('sandbox', 1, 'stale'));
      final histories = {
        parent: first.single.id,
        child: initialChild.single.id,
      };
      for (final MapEntry(key: context, value: id) in histories.entries) {
        final entry = context.pending([id]).single;
        expect(
          (entry.blocks.single as TranscriptParagraphBlock).text,
          contains('ready'),
        );
        expect(context.launch([entry]), isTrue);
        expect(await context.accept([entry]), isTrue);
        expect(context.pending([entry.id]), isEmpty);
      }
    });

    test(
      'shares the active identity but keeps the worker prompt separate',
      () async {
        await repository.bindRuntime(
          runtime,
          contextSize: 1024,
          systemPrompt: 'private',
          modelIdentity: ' model',
        );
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
        await _spawn(repository);
        await pump();
        final config =
            verify(
                  () => runtime.startSubagent(
                    config: captureAny(named: 'config'),
                    label: any(named: 'label'),
                  ),
                ).captured.single
                as AgentConfig;
        expect(config.systemPrompt, 'subagent prompt model');
      },
    );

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
          name: const AgentName('NESTED'),
          prompt: 'Investigate',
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

    test('is refused a name another agent goes by', () async {
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      await _spawn(repository, name: const AgentName('SCOUT'));

      expect(
        await repository.startSubagent(
          parent: primaryAgentSessionId,
          id: 'other',
          name: const AgentName('SCOUT'),
          prompt: 'Investigate',
        ),
        isA<SubagentRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          'SCOUT is taken; pick another name.',
        ),
      );
    });

    test('is refused a name the chat already speaks as', () async {
      await repository.bindRuntime(runtime, contextSize: 1024);

      for (final name in reservedAgentNames) {
        expect(
          await _spawn(repository, name: name),
          isA<SubagentRejected>().having(
            (rejected) => rejected.reason,
            'reason',
            '$name is reserved; pick another name.',
          ),
        );
      }
    });

    test('puts it on the roster, opening with its prompt as a message from '
        'its parent', () async {
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      final subagent = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);

      expect(
        await _spawn(repository, name: const AgentName('SCOUT')),
        isA<SubagentStarted>().having((started) => started.id, 'id', 'call'),
      );
      await pump();

      final summary = repository.subagents.single;
      expect(summary.id, 'call');
      expect(summary.name, 'SCOUT');
      expect(summary.status, WorkerStatus.running);
      final handed =
          verify(
                () => subagent.run(
                  captureAny(),
                  config: any(named: 'config'),
                  snapshots: any(named: 'snapshots'),
                  context: any(named: 'context'),
                  goal: any(named: 'goal'),
                ),
              ).captured.single
              as Transcript;
      expect(
        handed.entries.last.blocks
            .whereType<TranscriptParagraphBlock>()
            .single
            .text,
        composeAgentMessageText([
          const AgentMessage(
            from: primaryAgentSessionId,
            name: primaryAgentName,
            body: TextBody('Investigate'),
          ),
        ]),
      );
      expect(
        repository.sessionFor('call')!.transcript.entries.single,
        isA<AgentMessageEntry>(),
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

    test('the runtime lease is returned if delegation cannot commit', () async {
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const WriteConflict());
      expect(await _spawn(repository), isA<SubagentRejected>());
      expect(repository.subagents, isEmpty);
      verify(() => runtime.disposeAgent(subagent)).called(1);
    });

    test('closing waits for the final reservation to return', () async {
      expect(
        state.register(LiveReservation(id: 'busy', dependencies: {})),
        isTrue,
      );
      expect(await repository.dispose(), isA<RuntimeBindingFailed>());
      state.release('busy');
      expect(await repository.dispose(), isNot(isA<RuntimeBindingFailed>()));
    });

    test(
      'a live read follows settlement and a new lookup permits wake',
      () async {
        const name = AgentName('SCOUT');
        await _spawn(repository, name: name);
        await pump();
        repository.primary.submit('check progress');
        await pump();
        final context = contextOf(primary);
        ToolCallIdentity caller(String id) => ToolCallIdentity(
          conversationId: state.id,
          agentId: primaryAgentSessionId,
          responseId: 'response',
          callId: id,
        );
        await repository.readSubagent(
          reader: caller('read'),
          id: 'call',
          wholeTranscript: false,
          maxChars: 1000,
        );
        final window = [result('read', 'agent_read')];
        final running = context.requirements(window);
        expect(running.messages.single, contains('Activity:'));
        subagentEvents
          ..add(started(agent: subagentHandle))
          ..add(_completed());
        await pump();
        expect(running.current, isFalse);
        expect(context.requirements(window).messages, isEmpty);
        final idle = repository.lookupAgent(caller('lookup'), name)!;
        expect(idle.wake, isNotNull);
        window.add(result('lookup', 'agent_message'));
        final lookup = context.requirements(window);
        expect(lookup.messages.single, contains('Wake target ${idle.wake}'));
      },
    );

    test('rewinding a later assignment restores the original worker', () async {
      repository.primary.holdUpdates(hold: true);
      const name = AgentName('SCOUT');
      await _spawn(repository, name: name);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();
      final target = await _recordSpawn(state, callId: 'second');
      final caller = ToolCallIdentity(
        conversationId: state.id,
        agentId: primaryAgentSessionId,
        responseId: 'response',
        callId: 'second',
      );
      final wake = repository.lookupAgent(caller, name)!.wake!;
      expect(
        await repository.wakeSubagent(
          caller: caller,
          target: wake,
          prompt: 'Explain',
        ),
        isA<SubagentStarted>(),
      );
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();
      expect(repository.resolveAgent(caller, 'second')?.name, name);
      expect(await repository.rewindTo(target), isA<Rewound>());
      await pump();
      expect(repository.subagents, isEmpty);
      expect(repository.resolveAgent(caller, 'second'), isNull);
      final selected = repository.lookupAgent(caller, name)!;
      expect(selected.target, 'call');
      expect(selected.wake, isNotNull);
      expect(selected.wake, isNot(wake));
    });

    test(
      'reopen preserves a worker but only an explicit wake starts it',
      () async {
        repository.primary.holdUpdates(hold: true);
        const name = AgentName('SCOUT');
        final runs = <Transcript>[];
        when(
          () => subagent.run(
            any(),
            config: any(named: 'config'),
            snapshots: any(named: 'snapshots'),
            context: any(named: 'context'),
            goal: any(named: 'goal'),
          ),
        ).thenAnswer((invocation) async {
          runs.add(invocation.positionalArguments.first as Transcript);
          return const RunAccepted();
        });
        await _spawn(repository, name: name);
        await pump();
        subagentEvents
          ..add(started(agent: subagentHandle))
          ..add(
            AgentCompleted(
              timestamp: DateTime.utc(2025),
              agent: subagentHandle,
              transcript: ts([...runs.single.entries, asstTE('First answer.')]),
            ),
          );
        await pump();
        final before = state.selected.value;
        final caller = ToolCallIdentity(
          conversationId: state.id,
          agentId: primaryAgentSessionId,
          responseId: 'response',
          callId: 'second',
        );
        expect(
          repository.lookupAgent(caller, const AgentName('GHOST')),
          isNull,
        );
        expect(repository.resolveAgent(caller, repository.openId), isNull);
        final old = repository.lookupAgent(caller, name)!;
        expect(old.target, 'call');
        expect(old.wake, isNotNull);
        await repository.dispose();
        repository = build(initial: before);
        await repository.bindRuntime(runtime, contextSize: 1024);
        await pump();
        expect(repository.primary.busy, isFalse);
        expect(repository.primary.followUps.state.waiting, hasLength(1));
        expect(repository.agentNamed(name), 'call');
        expect(runs, hasLength(1));
        Future<SubagentStartResult> wake(String token) => repository
            .wakeSubagent(caller: caller, target: token, prompt: 'Explain');
        expect(await wake(old.wake!), isA<SubagentRejected>());
        final fresh = repository.lookupAgent(caller, name)!;
        final opening = wake(fresh.wake!);
        expect(await wake(fresh.wake!), isA<SubagentRejected>());
        final opened = await opening as SubagentStarted;
        expect(opened.id, 'call');
        expect(repository.resolveAgent(caller, 'call')?.name, name);
        expect(repository.resolveAgent(caller, 'second')?.target, 'second');
        final peer = ToolCallIdentity(
          conversationId: state.id,
          agentId: 'call',
          responseId: 'work',
          callId: 'ask',
        );
        expect(
          repository.resolveAgent(peer, repository.openId)?.target,
          primaryAgentSessionId,
        );
        expect(opened.assignmentId, 'second');
        await pump();
        expect(runs, hasLength(2));
        expect(runs.last.entries, hasLength(3));
        expect(await repository.endSubagent('call'), isA<AgentNotRunning>());
        expect(
          await repository.send(
            from: primaryAgentSessionId,
            to: 'call',
            body: const TextBody('stale'),
          ),
          isA<AgentSettled>(),
        );
        Future<SubagentRead> read(String id) => repository.readSubagent(
          id: id,
          wholeTranscript: false,
          maxChars: 1000,
        );
        expect((await read('call') as SubagentReadPage).text, 'First answer.');
        expect(await read('second'), isA<SubagentReadBusy>());
        subagentEvents
          ..add(started(agent: subagentHandle))
          ..add(_completed());
        await pump();
        expect(await read('second'), isA<SubagentReadEnd>());
        expect((await read('call') as SubagentReadPage).text, 'First answer.');
      },
    );

    test('tells the parent it finished, by how much it wrote', () async {
      Transcript? handedToSubagent;
      when(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((invocation) async {
        handedToSubagent = invocation.positionalArguments.first as Transcript;
        return const RunAccepted();
      });
      await _spawn(repository, name: const AgentName('SCOUT'));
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
      expect(message.name, 'SCOUT');
      expect(
        message.body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunFinished>().having((outcome) => outcome.tokens, 'tokens', 5),
        ),
      );
      expect(message.body.text, isNot(contains('Confidential findings.')));
      expect(repository.subagents.single.status, WorkerStatus.completed);
      verify(() => runtime.disposeAgent(subagent)).called(1);

      final saved = verify(
        () => store.commit(captureAny()),
      ).captured.cast<SessionChange>();
      final filed = saved
          .where(
            (change) =>
                change.revision.changes.any((op) => op.agentId == 'call'),
          )
          .map((change) => change.session.id);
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
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer(
        (_) async =>
            const RunRejected(reason: AgentRuntimeRejectionReason.busy),
      );
      final heard = _heard(repository);
      await _spawn(repository);
      await pump();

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
      expect(repository.subagents.single.status, WorkerStatus.failed);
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
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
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
      verifyNever(store.read);
    });

    test('holds a report of its own while its turn runs', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      final identity = await backgroundCall(
        repository,
        subagentEvents,
        agent: subagentHandle,
        call: const ToolCallDefault(id: 'bash-1', name: 'bash', arguments: {}),
      );
      expect(
        await repository.deliverReport(
          JobReport(
            identity: identity,
            toolName: 'bash',
            arguments: const {},
            outcome: const JobSucceeded('done'),
          ),
        ),
        isA<JobRecorded>(),
      );
      await pump();

      expect(repository.subagents.single.status, WorkerStatus.running);
      verify(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });
  });

  group('ending', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;

    late MockAgent worker;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      worker = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();
    });

    tearDown(() => subagentEvents.close());

    test('failed stop save reserves cancellation until retry', () async {
      when(() => store.commit(any())).thenAnswer(
        (_) async => const RolledBack('disk full'),
      );
      final stop = repository.endSubagent('call');
      await pump();
      verifyNever(worker.cancel);
      expect(await repository.endSubagent('call'), isA<AgentNotRunning>());
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await state.retryPending(), isTrue);
      expect(await stop, isA<AgentStopping>());
      await pump();
      verify(worker.cancel).called(1);
      expect(
        state.selected.value.revision.operations.whereType<AssignmentStop>(),
        hasLength(1),
      );
    });

    test('an expired caller cannot cancel a live worker', () async {
      final result = await repository.endSubagent(
        'call',
        caller: ToolCallIdentity(
          conversationId: state.id,
          agentId: primaryAgentSessionId,
          responseId: 'expired',
          callId: 'expired',
        ),
      );
      expect(result, isA<AgentNotRunning>());
      verifyNever(worker.cancel);
      expect(repository.hasRunningSubagents(primaryAgentSessionId), isTrue);
    });

    test('a direct user stop survives an unrelated prompt rewind', () async {
      repository.primary.holdUpdates(hold: true);
      final input =
          await state.beginTurn(
                agentId: primaryAgentSessionId,
                messages: [msgUser('independent')],
              )
              as TurnAdmitted;
      await input.turn.finish(HistoryOutcome.completed);
      expect(await repository.endSubagent('call'), isA<AgentStopping>());
      await pump();
      expect(
        await repository.rewindTo(state.targets.single),
        isA<Rewound>(),
      );
      final revision = state.selected.value.revision;
      expect(revision.positions['call']!.outcome, HistoryOutcome.stopped);
      expect(
        revision.waiting(primaryAgentSessionId).single,
        isA<MessageDelivery>(),
      );
    });

    for (final draining in [true, false]) {
      test(
        'rewinding agent_end interrupts its retained worker '
        '(draining: $draining)',
        () async {
          repository.primary.holdUpdates(hold: true);
          final cancelled = Completer<CancelResult>();
          when(worker.cancel).thenAnswer((_) => cancelled.future);
          final admission =
              await state.beginTurn(
                    agentId: primaryAgentSessionId,
                    messages: [msgUser('end the assignment')],
                  )
                  as TurnAdmitted;
          final turn = admission.turn;
          final entry = toolCallTE('end', name: 'agent_end');
          await turn.seal([
            MessageEntry(
              id: nextEid(),
              timestamp: DateTime.utc(2026),
              responseId: 1,
              entry: entry,
            ),
          ]);
          expect(turn.dispatch(entry.toolCallBlocks.single.toolCall), isTrue);
          final caller = ToolCallIdentity(
            conversationId: state.id,
            agentId: primaryAgentSessionId,
            responseId: turn.responseId,
            callId: 'end',
          );
          final target = repository.resolveAgent(caller, 'call')!;
          try {
            expect(
              await repository.endSubagent(target.target, caller: caller),
              isA<AgentStopping>(),
            );
            final saved = state.selected.value.revision;
            final stop = saved.operations.whereType<AssignmentStop>().single;
            expect(stop.caller, caller);
            expect(
              stop.dependencies,
              containsAll([turn.stepId, saved.assignments['call']!.id]),
            );
            verify(worker.cancel).called(1);
            await turn.acknowledge(
              const ToolCallSucceeded(
                callId: 'end',
                toolName: 'agent_end',
                content: 'stopping',
              ),
            );
            await turn.join();
            await turn.finish(HistoryOutcome.completed);
            final input = state.targets.single;
            if (draining) {
              final approval =
                  await repository.rewindTo(input) as RewindConfirmation;
              expect(
                await repository.rewindTo(input, confirmed: approval),
                isA<Rewound>(),
              );
            } else {
              cancelled.complete(const CancelAccepted());
              await pump();
              final revision = state.selected.value.revision;
              expect(
                revision.positions['call']!.outcome,
                HistoryOutcome.stopped,
              );
              expect(revision.waiting(primaryAgentSessionId), hasLength(1));
              expect(await repository.rewindTo(input), isA<Rewound>());
            }
          } finally {
            if (!cancelled.isCompleted) {
              cancelled.complete(const CancelAccepted());
            }
          }
          await pump();
          final selected = state.selected.value.revision;
          expect(selected.operations.whereType<AssignmentStop>(), isEmpty);
          expect(
            selected.positions['call']!.outcome,
            HistoryOutcome.interrupted,
          );
          expect(selected.waiting(primaryAgentSessionId), isEmpty);
          verify(() => runtime.disposeAgent(worker)).called(1);
        },
      );
    }

    test('stops a running subagent, and its parent hears it stopped', () async {
      final heard = _heard(repository);

      expect(await repository.endSubagent('call'), isA<AgentStopping>());

      expect(
        (await heard).body,
        isA<SettledBody>().having(
          (body) => body.outcome,
          'outcome',
          isA<RunStopped>(),
        ),
      );
      expect(repository.subagents.single.status, WorkerStatus.failed);
    });

    test('says when there is nothing running to end', () async {
      expect(await repository.endSubagent('nobody'), isA<AgentNotRunning>());
      await repository.endSubagent('call');
      expect(await repository.endSubagent('call'), isA<AgentNotRunning>());
    });

    test('stops every running subagent a parent started, and only '
        'theirs', () async {
      expect(repository.hasRunningSubagents(primaryAgentSessionId), isTrue);
      expect(await repository.endSubagentsOf('call'), isA<AgentNotRunning>());

      expect(
        await repository.endSubagentsOf(primaryAgentSessionId),
        isA<AgentStopping>(),
      );
      expect(
        await repository.endSubagentsOf(primaryAgentSessionId),
        isA<AgentNotRunning>(),
      );
      await _heard(repository);
      expect(repository.hasRunningSubagents(primaryAgentSessionId), isFalse);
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
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    test('lands at the next breakpoint of a running one', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      expect(repository.sessionFor('call')!.submit('also check tests'), isTrue);
      await pump();
      final delivered = await admit(subagent);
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
    const body = TextBody('also check the tests');
    const message = AgentMessage(
      from: primaryAgentSessionId,
      name: primaryAgentName,
      body: body,
    );
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late MockAgent subagent;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      subagent = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    Future<void> spawnRunning() async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();
    }

    Future<SendResult> send({AgentSessionId to = 'call'}) =>
        repository.send(from: primaryAgentSessionId, to: to, body: body);

    test('to the primary at rest starts its turn, signed by its '
        'sender', () async {
      await spawnRunning();

      expect(
        await repository.send(
          from: 'call',
          to: primaryAgentSessionId,
          body: body,
        ),
        isA<Sent>(),
      );
      await pump();

      expect(
        repository.primary.transcript.entries.single,
        isA<AgentMessageEntry>().having(
          (entry) => entry.messages.single.name,
          'name',
          'SUB',
        ),
      );
      verify(
        () => primary.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });

    test('to an id no agent goes by is refused', () async {
      expect(await send(to: 'nobody'), isA<NoSuchAgent>());
    });

    test('from an id no agent goes by is refused', () async {
      expect(
        await repository.send(
          from: 'nobody',
          to: primaryAgentSessionId,
          body: body,
        ),
        isA<NoSuchAgent>(),
      );
    });

    test('lands at the next breakpoint of a running subagent', () async {
      await spawnRunning();

      expect(await send(), isA<Sent>());
      await pump();
      final delivered = await admit(subagent);
      expect(
        delivered.single.blocks
            .whereType<TranscriptParagraphBlock>()
            .single
            .text,
        composeAgentMessageText([message]),
      );
    });

    test('a refused send cannot change a pending settlement', () async {
      await spawnRunning();
      when(() => store.commit(any())).thenAnswer(
        (_) async => const RolledBack('disk full'),
      );
      subagentEvents.add(_completed());
      await state.needsSave.firstWhere((pending) => pending);
      expect(await send(), isNot(isA<Sent>()));
      expect(state.failedWriteIds, hasLength(1));
      final heard = _heard(repository);
      when(() => store.commit(any())).thenAnswer(
        (_) async => const Committed(),
      );
      expect(await state.retryPending(), isTrue);
      expect(((await heard).body as SettledBody).outcome, isA<RunFinished>());
      expect(repository.subagents.single.status, WorkerStatus.completed);
      expect(
        state.selected.value.revision.positions['call']!.outcome,
        HistoryOutcome.completed,
      );
    });

    test('an idle observer cannot restart a task after settlement', () async {
      await spawnRunning();
      final lateMessage = Completer<SendResult>();
      final subscription = repository.sessionFor('call')!.stream.listen((
        state,
      ) {
        if (state.conversationPhase == ConversationPhase.idle &&
            !lateMessage.isCompleted) {
          lateMessage.complete(send());
        }
      });
      addTearDown(subscription.cancel);
      subagentEvents.add(_completed());
      expect(await lateMessage.future, isA<AgentSettled>());
      expect(
        await repository.send(
          from: 'call',
          to: primaryAgentSessionId,
          body: body,
        ),
        isA<NoSuchAgent>(),
      );
    });

    test('replacing history cuts off a previous worker immediately', () async {
      await spawnRunning();
      final cancelled = Completer<CancelResult>();
      when(subagent.cancel).thenAnswer((_) => cancelled.future);
      final previous = repository.primary.transcript.conversationId;
      try {
        final retiring = repository.dispose();
        addTearDown(() => retiring);
        await pump();
        repository = build();
        await repository.bindRuntime(runtime);
        expect(repository.agentNamed(const AgentName('SUB')), isNull);
        expect(repository.visibleActivity('call'), isNull);
        expect(await send(), isA<NoSuchAgent>());
        expect(
          await repository.send(
            from: 'call',
            to: primaryAgentSessionId,
            body: body,
          ),
          isA<NoSuchAgent>(),
        );
        expect(
          await repository.readSubagent(
            id: 'call',
            wholeTranscript: true,
            maxChars: 2000,
          ),
          isA<SubagentReadUnknown>(),
        );
        await repository.deliverReport(
          JobReport(
            identity: ToolCallIdentity(
              conversationId: previous,
              agentId: 'call',
              responseId: 'attempt',
              callId: 'stale',
            ),
            toolName: 'test',
            arguments: const {},
            outcome: const JobSucceeded('from previous conversation'),
          ),
        );
        expect(repository.sessionFor('call'), isNull);
      } finally {
        cancelled.complete(const CancelAccepted());
      }
      await pump();
      expect(repository.subagents, isEmpty);
      expect(repository.primary.followUps.isEmpty, isTrue);
    });

    test('a job report cannot wake a task during cancellation', () async {
      await spawnRunning();
      final identity = await backgroundCall(
        repository,
        subagentEvents,
        agent: subagentHandle,
        call: const ToolCallDefault(
          id: 'late-job',
          name: 'test',
          arguments: {},
        ),
      );
      final cancelled = Completer<CancelResult>();
      when(subagent.cancel).thenAnswer((_) => cancelled.future);
      try {
        await repository.endSubagent('call');
        await repository.deliverReport(
          JobReport(
            identity: identity,
            toolName: 'test',
            arguments: const {},
            outcome: const JobSucceeded('done'),
          ),
        );
        await pump();
        verifyNever(() => runtime.disposeAgent(subagent));
      } finally {
        cancelled.complete(const CancelAccepted());
      }
      await pump();
      verify(() => runtime.disposeAgent(subagent)).called(1);
      verify(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
      expect(
        repository.sessionFor('call')!.followUps.state.waiting.single,
        isA<JobReportFollowUp>(),
      );
    });

    test('to a settled subagent is refused', () async {
      await spawnRunning();
      subagentEvents.add(_completed());
      await pump();

      expect(await send(), isA<AgentSettled>());
    });

    test('to a stopped subagent is refused, and stopping drops what it had '
        'waiting', () async {
      await spawnRunning();
      await send();
      await repository.endSubagent('call');

      expect(repository.sessionFor('call')!.followUps.isEmpty, isTrue);
      expect(await send(), isA<AgentSettled>());
    });

    test('arriving as its turn ends keeps the subagent running to answer '
        'it', () async {
      await spawnRunning();

      subagentEvents.add(_completed());
      await send();
      await pump();

      expect(repository.subagents.single.status, WorkerStatus.running);
      verify(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(2);

      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();

      expect(repository.subagents.single.status, WorkerStatus.completed);
    });
  });

  group('names', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
    });

    tearDown(() => subagentEvents.close());

    test('the primary goes by BESTIE', () {
      expect(repository.nameOf(primaryAgentSessionId), primaryAgentName);
      expect(repository.agentNamed(primaryAgentName), primaryAgentSessionId);
    });

    test('a subagent goes by the name it started with', () async {
      await _spawn(repository, name: const AgentName('SCOUT'));

      expect(repository.nameOf('call'), 'SCOUT');
      expect(repository.agentNamed(const AgentName('SCOUT')), 'call');
    });

    test('a subagent from an earlier run is found by the message it sent the '
        'primary', () async {
      await _spawn(repository, name: const AgentName('SCOUT'));
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();
      await repository.clearSettledSubagents();

      expect(repository.subagents, isEmpty);
      expect(repository.nameOf('call'), isNull);
      expect(repository.agentNamed(const AgentName('SCOUT')), 'call');
    });

    test('no agent goes by a name nobody took', () {
      expect(repository.nameOf('nobody'), isNull);
      expect(repository.agentNamed(const AgentName('GHOST')), isNull);
    });
  });

  group('a headline', () {
    test('follows what the subagent is up to, and the roster moves only when '
        'it does', () async {
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      final subagent = _subagentMock(runtime, subagentEvents);
      Transcript? handed;
      when(
        () => subagent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((invocation) async {
        handed = invocation.positionalArguments.first as Transcript;
        return const RunAccepted();
      });
      await repository.bindRuntime(runtime, contextSize: 1024);
      final rosters = <List<SubagentSummary>>[];
      final roster = repository.subagentsStream.listen(rosters.add);
      addTearDown(roster.cancel);

      await _spawn(repository);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle, transcript: handed))
        ..add(text('Looking', agent: subagentHandle))
        ..add(text(' ', agent: subagentHandle))
        ..add(text(' around', agent: subagentHandle));
      await pump();

      expect(rosters.map((summaries) => summaries.single.headline), [
        null,
        'Investigate',
        'Looking',
        'Looking around',
      ]);
    });
  });

  group('compacting', () {
    List<RunningSubagent> runningAsked() =>
        verify(
              () => compactionPromptContentBuilder.build(
                runningJobs: any(named: 'runningJobs'),
                runningSubagents: captureAny(named: 'runningSubagents'),
              ),
            ).captured.single
            as List<RunningSubagent>;

    test('the primary carries the subagents it started that are still '
        'running', () async {
      when(
        () => primary.submitCompactionPrompt(any()),
      ).thenAnswer((_) async => const SubmitCompactionPromptAccepted());
      final scoutEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(scoutEvents.close);
      _subagentMock(runtime, scoutEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      await _spawn(repository, name: const AgentName('SCOUT'));
      await pump();
      scoutEvents
        ..add(started(agent: subagentHandle))
        ..add(text('private draft', agent: subagentHandle));
      final doneEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(doneEvents.close);
      _subagentMock(runtime, doneEvents);
      await repository.startSubagent(
        parent: primaryAgentSessionId,
        id: 'done',
        name: const AgentName('DONE'),
        prompt: 'Finish',
      );
      await pump();
      doneEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await pump();

      events
        ..add(started())
        ..add(
          AgentNeedsCompactionPrompt(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
          ),
        );
      await pump();

      final running = runningAsked();
      expect(running.map((subagent) => subagent.name), ['SCOUT']);
      expect(running.single.task, 'Investigate');
    });

    test('a subagent has none of its own to carry', () async {
      final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(subagentEvents.close);
      final subagent = _subagentMock(runtime, subagentEvents);
      when(
        () => subagent.submitCompactionPrompt(any()),
      ).thenAnswer((_) async => const SubmitCompactionPromptAccepted());
      await repository.bindRuntime(runtime, contextSize: 1024);
      await _spawn(repository);
      await pump();
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(
          AgentNeedsCompactionPrompt(
            timestamp: DateTime.utc(2025),
            agent: subagentHandle,
          ),
        );
      await pump();

      expect(runningAsked(), isEmpty);
    });
  });

  group('a rewind that cuts the spawning call', () {
    late StreamController<AgentRuntimeEvent> subagentEvents;
    late List<List<SubagentSummary>> rosters;
    late RewindTarget opener;
    late MockAgent worker;

    setUp(() async {
      subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
      worker = _subagentMock(runtime, subagentEvents);
      await repository.bindRuntime(runtime, contextSize: 1024);
      opener = await _recordSpawn(state);
      rosters = [];
      final roster = repository.subagentsStream.listen(rosters.add);
      addTearDown(roster.cancel);
    });

    tearDown(() => subagentEvents.close());

    test(
      'removing the primary job announces only its abandoned call',
      () async {
        repository.primary.submit('run');
        await pump();
        await backgroundCall(
          repository,
          events,
          agent: agentHandle,
          call: const ToolCallDefault(id: 'job', name: 'bash', arguments: {}),
        );
        events.add(
          AgentCompleted(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            transcript: emptyTranscript(),
          ),
        );
        await pump();
        final target = opener;
        final warning = await repository.rewindTo(target) as RewindConfirmation;
        expect(warning.agents, 0);
        expect(warning.jobs, 1);
        final stopped = repository.abandonedCalls.first;
        expect(
          await repository.rewindTo(target, confirmed: warning),
          isA<Rewound>(),
        );
        final event = await stopped;
        expect(event.calls.single.agentId, primaryAgentSessionId);
        expect(event.calls.map((call) => call.callId), ['job']);
      },
    );

    test('drops a settled subagent from the roster at once', () async {
      await _spawn(repository);
      await pump();
      final heard = _heard(repository);
      subagentEvents
        ..add(started(agent: subagentHandle))
        ..add(_completed());
      await heard;
      await pump();
      expect(repository.subagents.single.status, WorkerStatus.completed);
      events.add(_completed());
      await pump();

      expect(
        await repository.rewindTo(repository.rewindTargets.single),
        isA<Rewound>(),
      );
      await pump();

      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
    });

    test(
      'a retained worker still delivers its settlement after rewind',
      () async {
        await _spawn(repository);
        await pump();
        subagentEvents.add(started(agent: subagentHandle));
        await pump();
        final later = msgUser('later', responseId: 2);
        final next =
            await state.beginTurn(
                  agentId: primaryAgentSessionId,
                  messages: [later],
                )
                as TurnAdmitted;
        await next.turn.finish(HistoryOutcome.completed);
        repository.approvalChanged(approval('call', 'permission'));
        expect(
          await repository.rewindTo(
            repository.rewindTargets.singleWhere(
              (target) => target.entryId == later.id,
            ),
          ),
          isA<Rewound>(),
        );
        expect(
          repository.visibleActivity('call'),
          contains('Approval: pending'),
        );
        expect(repository.subagents.single.status, WorkerStatus.running);
        final heard = _heard(repository);
        subagentEvents.add(_completed());
        expect((await heard).from, 'call');
      },
    );

    test(
      'a warning is refreshed when a worker adds a background job',
      () async {
        await _spawn(repository);
        await pump();
        final first = await repository.rewindTo(opener) as RewindConfirmation;
        await backgroundCall(
          repository,
          subagentEvents,
          agent: subagentHandle,
          call: const ToolCallDefault(
            id: 'child-job',
            name: 'bash',
            arguments: {},
          ),
        );
        final updated =
            await repository.rewindTo(opener, confirmed: first)
                as RewindConfirmation;
        expect(updated.work, containsAll(first.work));
        expect(updated.work, hasLength(2));
        final stopped = repository.abandonedCalls.first;
        expect(
          await repository.rewindTo(opener, confirmed: updated),
          isA<Rewound>(),
        );
        final abandoned = await stopped;
        expect(abandoned.calls.single.agentId, 'call');
        expect(abandoned.calls.map((call) => call.callId), ['child-job']);
      },
    );

    test('stops a running subagent, drops it once its run is over, and '
        'never tells the parent', () async {
      await _spawn(repository);
      await pump();
      subagentEvents.add(started(agent: subagentHandle));
      await pump();

      final prompt = await repository.rewindTo(opener) as RewindConfirmation;
      expect(prompt.work, hasLength(1));
      expect(repository.subagents.single.status, WorkerStatus.running);
      expect(repository.primary.transcript.entries, hasLength(3));
      expect(
        await repository.rewindTo(opener, confirmed: prompt),
        isA<Rewound>(),
      );
      await pump();

      verify(worker.cancel).called(1);
      verify(() => runtime.disposeAgent(worker)).called(1);
      expect(repository.subagents, isEmpty);
      expect(rosters.last, isEmpty);
      expect(repository.primary.followUps.isEmpty, isTrue);
    });

    test(
      'a late completion cannot settle a new worker with the same name',
      () async {
        await _spawn(repository);
        await pump();
        subagentEvents.add(started(agent: subagentHandle));
        await pump();
        final prompt = await repository.rewindTo(opener) as RewindConfirmation;
        final rewound =
            await repository.rewindTo(opener, confirmed: prompt) as Rewound;
        await pump();
        await _recordSpawn(
          state,
          callId: 'replacement',
          draftId: rewound.draft.id,
        );
        final replacementEvents =
            StreamController<AgentRuntimeEvent>.broadcast();
        addTearDown(replacementEvents.close);
        _subagentMock(runtime, replacementEvents);
        expect(
          await repository.startSubagent(
            parent: primaryAgentSessionId,
            id: 'replacement',
            name: const AgentName('SUB'),
            prompt: 'Investigate',
          ),
          isA<SubagentStarted>(),
        );
        await pump();
        replacementEvents.add(started(agent: subagentHandle));
        subagentEvents.add(_completed());
        await pump();

        expect(repository.subagents.single.status, WorkerStatus.running);
        final heard = _heard(repository);
        replacementEvents.add(_completed());
        expect((await heard).from, 'replacement');
      },
    );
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
      snapshots: any(named: 'snapshots'),
      context: any(named: 'context'),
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

Future<RewindTarget> _recordSpawn(
  AgenticSession session, {
  String callId = 'call',
  String? draftId,
}) async {
  final opened =
      await session.beginTurn(
            agentId: primaryAgentSessionId,
            messages: [msgUser('go')],
            draftId: draftId,
          )
          as TurnAdmitted;
  final turn = opened.turn;
  await turn.seal([
    MessageEntry(
      id: nextEid(),
      timestamp: DateTime.utc(2025),
      responseId: 1,
      entry: toolCallTE(callId, name: 'subagent'),
    ),
  ]);
  await turn.acknowledge(
    ToolCallSucceeded(
      callId: callId,
      toolName: 'subagent',
      content: 'started',
    ),
  );
  await turn.join();
  await turn.finish(HistoryOutcome.completed);
  return session.targets.single;
}

Future<SubagentStartResult> _spawn(
  AgentRepository repository, {
  AgentName name = const AgentName('SUB'),
}) => repository.startSubagent(
  parent: primaryAgentSessionId,
  id: 'call',
  name: name,
  prompt: 'Investigate',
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
