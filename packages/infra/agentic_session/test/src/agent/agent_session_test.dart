import 'dart:async';
import 'dart:collection';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import 'agent_test_support.dart';

class _LiveContext extends Mock implements LiveContext {}

class _Observer extends Mock implements TurnObserver {}

class _Request extends Mock implements ToolCallRequest {}

void main() {
  setUpAll(registerFallbacks);

  late StreamController<AgentRuntimeEvent> events;

  /// The history the agent was last told to run over. The runtime mirrors it
  /// back when it announces the turn.
  Transcript? handedToRun;
  SubmissionContext? context;
  late List<TranscriptEntry> followUpMessages;
  late MockAgent agent;
  late MockPendingToolCalls toolOrchestrator;
  late StreamController<TurnToolProgress> progress;
  late ToolDefinitions toolDefinitions;
  late MockConversationStore store;
  late MockSnapshotReader snapshots;

  void wireAgent() {
    when(() => agent.handle).thenReturn(agentHandle);
    when(() => agent.kind).thenReturn(AgentKind.primary);
    when(() => agent.events).thenAnswer((_) => events.stream);
    when(
      () => agent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((invocation) async {
      handedToRun = invocation.positionalArguments.first as Transcript;
      context = invocation.namedArguments[#context] as SubmissionContext?;
      return const RunAccepted();
    });
    when(
      () => agent.submitToolResults(any(), stepId: any(named: 'stepId')),
    ).thenAnswer((_) async {
      final decision = await context!.admit(TranscriptEntryId.v7());
      followUpMessages = (decision as StepAdmitted).entries;
      return const SubmitToolResultsAccepted();
    });
    when(
      () => agent.submitCompactionPrompt(any()),
    ).thenAnswer((_) async => const SubmitCompactionPromptAccepted());
    when(() => agent.cancel()).thenAnswer((_) async => const CancelAccepted());
    when(
      () => agent.interrupt(),
    ).thenAnswer((_) async => const InterruptionAccepted());
  }

  setUp(() {
    events = StreamController<AgentRuntimeEvent>.broadcast();
    handedToRun = null;
    context = null;
    agent = MockAgent();
    wireAgent();

    toolOrchestrator = MockPendingToolCalls();
    progress = StreamController<TurnToolProgress>.broadcast(sync: true);
    addTearDown(progress.close);
    when(() => toolOrchestrator.progress).thenAnswer((_) => progress.stream);
    when(() => toolOrchestrator.answer(any())).thenAnswer(
      (invocation) async => ToolCallSucceeded(
        callId: invocation.positionalArguments.single as String,
        toolName: 'bash',
        content: 'ok',
      ),
    );
    toolDefinitions = offering();
    when(
      () => toolOrchestrator.join(any(), aborted: any(named: 'aborted')),
    ).thenAnswer((_) async => const <ToolCallResponse>[]);

    store = MockConversationStore();
    snapshots = MockSnapshotReader();
  });

  tearDown(() async {
    if (!events.isClosed) await events.close();
  });

  AgenticSession journal({
    List<ConversationEntry> entries = const [],
    List<String> handoffs = const [],
  }) => openTestSession(
    store,
    initial: restoredSession(
      id: 'conversation',
      entries: entries,
      handoffs: handoffs,
    ),
  );

  AgenticSession withJobs([List<String> ids = const ['call']]) =>
      journal(handoffs: ids);

  AgentSession detached({
    AgenticSession? history,
    TurnObserver? observer,
  }) => AgentSession(
    id: primaryAgentSessionId,
    compactionRatio: testCompactionRatio,
    maxOutputChars: testMaxToolCallCharacters,
    session: history ?? journal(),
    observer: observer,
    snapshots: snapshots,
    tools: toolOrchestrator,
  );

  void attach(AgentSession session) => session.attach(
    agent,
    options: const TurnOptions.baseline('baseline prompt'),
    toolDefinitions: toolDefinitions,
    compactionPromptContentBuilder: const FixedCompactionPromptContentBuilder(
      testCompactionPromptContent,
    ),
    runningSubagents: const [],
  );

  AgentSession live({AgenticSession? history}) {
    final session = detached(history: history);
    attach(session);
    return session;
  }

  const options = TurnOptions(
    systemPrompt: 'system prompt',
    sampling: SamplingOptions(seed: 7, temperature: 0.5),
    reasoningMode: 'auto',
    compactionReasoningMode: 'low',
  );

  /// Submits [message] under [options] and lets the turn it starts get
  /// under way.
  Future<bool> begin(AgentSession session, {String message = 'hello'}) async {
    session.options = options;
    final accepted = session.submit(message);
    await pump();
    return accepted;
  }

  test('worker stop refuses stale causes and seals the selected one', () async {
    final history = journal();
    await history.deliver(
      'alice',
      message: const AgentMessage(
        from: primaryAgentSessionId,
        name: primaryAgentName,
        body: TextBody('investigate'),
      ),
      opens: const WorkerAssignment(id: 'task', name: 'ALICE'),
      targetAssignmentId: 'task',
    );
    final worker = AgentSession(
      id: 'alice',
      assignmentId: 'task',
      compactionRatio: testCompactionRatio,
      maxOutputChars: testMaxToolCallCharacters,
      session: history,
      snapshots: snapshots,
      tools: toolOrchestrator,
    );
    addTearDown(worker.dispose);
    expect(await worker.requestStop(), isFalse);
    attach(worker);
    worker.selectionChanged(wake: true);
    await pump();
    expect(
      await worker.requestStop(
        caller: const ToolCallIdentity(
          conversationId: 'conversation',
          agentId: primaryAgentSessionId,
          responseId: 'old',
          callId: 'stop',
        ),
      ),
      isFalse,
    );
    verifyNever(agent.cancel);
    expect(await worker.requestStop(), isTrue);
    await pump();
    verify(agent.cancel).called(1);
    final revision = history.selected.value.revision;
    final stop = revision.operations.whereType<AssignmentStop>().single;
    final terminal = revision.operations.whereType<PositionChanged>().last;
    expect(terminal.dependencies, contains(stop.id));
    expect(terminal.outcome, HistoryOutcome.stopped);
    expect(await worker.requestStop(), isFalse);
  });

  test(
    'joining a turn replays live output and pending input together',
    () async {
      final session = live();
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half an answer'));
      await pump();
      final active = session.snapshot.value as AgentAvailable;
      expect(active.conversation, isA<TurnInProgress>());
      session.followUps.appendDraft('next question');
      await pump();
      final latest = await session.snapshot.first as AgentAvailable;
      expect(latest.committed, same(active.committed));
      expect(latest.conversation, same(active.conversation));
      expect(latest.followUps.draft, 'next question');
      expect(active.followUps.draft, isNull);

      final stopped = session.snapshot.last;
      await session.dispose();
      final unavailable = await stopped;
      expect(unavailable, isA<AgentUnavailable>());
      expect(unavailable.openId, active.openId);
      expect(unavailable.agentId, active.agentId);
    },
  );

  test('queued turn output keeps its identity across cancellation', () async {
    final session = live();
    addTearDown(session.dispose);
    final output = <SessionTurnEvent>[];
    final sub = session.sequencedEvents.listen(output.add);
    addTearDown(sub.cancel);
    await begin(session);
    final first = session.turnSequence;
    events
      ..add(started(transcript: handedToRun))
      ..add(text('before'));
    await pump();
    sub.pause();
    session.cancel();
    await pump();
    await begin(session, message: 'after');
    final second = session.turnSequence;
    expect(second, greaterThan(first));
    events
      ..add(started(transcript: handedToRun))
      ..add(text('after'));
    await pump();
    sub.resume();
    await pump();
    expect(output.map((item) => item.sequence), [first, first, second]);
    expect(output[1].event, isA<TurnStopped>());
    expect((output.last.event as TurnText).text, 'after');
  });

  test('scopes reads and publishes one notice per unavailable image', () async {
    final history = journal();
    final session = live(history: history);
    addTearDown(session.dispose);
    const ref = ImageRef(digest: 'a', mediaType: 'image/jpeg', byteCount: 3);
    when(
      () => snapshots.read(ref),
    ).thenAnswer((_) async => const ImageUnavailable());
    expect(await snapshots.read(ref), isA<ImageUnavailable>());
    final output = <TurnEvent>[];
    final sub = session.turnEvents.listen(output.add);
    addTearDown(sub.cancel);
    await begin(session);
    final notice = AgentImageNotice(
      timestamp: DateTime.utc(2026),
      agent: agentHandle,
      message: 'missing',
    );
    events
      ..add(notice)
      ..add(notice);
    await pump();
    expect((output.single as TurnText).text, contains('missing'));
  });

  test(
    'public events preserve text order and omit private reasoning',
    () async {
      final session = live();
      addTearDown(session.dispose);
      final output = <TurnEvent>[];
      final subscription = session.turnEvents.listen(output.add);
      addTearDown(subscription.cancel);
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('hidden'))
        ..add(text('a'))
        ..add(text('b'));
      await pump();
      session
        ..cancel()
        ..cancel();
      await pump();
      expect(output.whereType<TurnText>().map((e) => e.text), ['a', 'b']);
      expect(output, [isA<TurnText>(), isA<TurnText>(), isA<TurnStopped>()]);
    },
  );

  Future<void> admitStep() async {
    await pump();
    final decision = await context!.admit(TranscriptEntryId.v7());
    followUpMessages = (decision as StepAdmitted).entries;
  }

  Future<void> runTool() async {
    final entry = toolCallTE('tc1');
    final block = entry.toolCallBlocks.single;
    events
      ..add(
        AgentToolCallEmitted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          entryId: entry.id,
          blockId: block.id,
          toolCall: block.toolCall,
        ),
      )
      ..add(
        AgentToolsRequested(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          entry: entry,
          toolCalls: [block.toolCall],
        ),
      );
    await pump();
  }

  String textOf(TranscriptEntry entry) => entry.blocks
      .whereType<TranscriptParagraphBlock>()
      .map((block) => block.text)
      .join();

  test(
    'a spoken message is tagged for inference while the journal stays readable',
    () async {
      final session = live();
      addTearDown(session.dispose);
      session.submit('uh check, check the tests', origin: MessageOrigin.spoken);
      await pump();
      expect(
        textOf(handedToRun!.entries.single),
        '[spoken] uh check, check the tests',
      );
      final row = session.transcript.entries.whereType<MessageEntry>().single;
      expect(textOf(row.entry), 'uh check, check the tests');
      expect(row.origin, MessageOrigin.spoken);
    },
  );

  test('an authorized step consumes one batch and expires on cancel', () async {
    final session = live();
    addTearDown(session.dispose);
    await begin(session);
    final turn = context!;
    final step = TranscriptEntryId.v7();
    session.submit('first');
    final admitted = await turn.admit(step) as StepAdmitted;
    expect(admitted.entries.map(textOf), ['first']);
    session.submit('second');
    expect(await turn.admit(step), same(admitted));
    expect(session.followUps.isEmpty, isFalse);
    final stopping = Completer<CancelResult>();
    when(() => agent.cancel()).thenAnswer((_) => stopping.future);
    session.cancel();
    expect(await turn.admit(step), isA<StepRefused>());
    expect(await turn.admit(TranscriptEntryId.v7()), isA<StepRefused>());
    expect(session.followUps.isEmpty, isFalse);
    stopping.complete(const CancelAccepted());
    await pump();
  });

  test(
    'typed and spoken follow-ups stay distinct at a tool breakpoint',
    () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session, message: 'first');
      events.add(started(transcript: handedToRun));
      await pump();
      session
        ..submit('run it', origin: MessageOrigin.spoken)
        ..submit('only on macOS')
        ..submit('thanks', origin: MessageOrigin.spoken);
      await admitStep();
      await pump();
      final inputs = followUpMessages;
      expect(inputs.map(textOf), [
        '[spoken] run it',
        'only on macOS',
        '[spoken] thanks',
      ]);
      events.add(
        AgentCompleted(
          agent: agentHandle,
          timestamp: DateTime.utc(2026),
          transcript: ts([...handedToRun!.entries, ...inputs, asstTE('sure')]),
        ),
      );
      await pump();
      final rows = session.transcript.entries.whereType<MessageEntry>();
      expect(rows.map((row) => textOf(row.entry)), [
        'first',
        'run it',
        'only on macOS',
        'thanks',
        'sure',
      ]);
      expect(session.transcript.transcript.entries.map(textOf), [
        'first',
        '[spoken] run it',
        'only on macOS',
        '[spoken] thanks',
        'sure',
      ]);
    },
  );

  test(
    'an assignment consumes only messages addressed to its own lifetime',
    () async {
      final history = journal();
      addTearDown(history.close);
      const worker = 'worker';
      const opening = AgentMessage(
        from: primaryAgentSessionId,
        name: primaryAgentName,
        body: TextBody('begin'),
      );
      for (final assignment in ['old', 'new']) {
        final saved = await history.deliver(
          worker,
          message: opening,
          opens: WorkerAssignment(id: assignment, name: 'ALICE'),
          targetAssignmentId: assignment,
        );
        expect(saved, isA<Committed>());
      }
      final session = AgentSession(
        id: worker,
        assignmentId: 'new',
        session: history,
        compactionRatio: testCompactionRatio,
        maxOutputChars: testMaxToolCallCharacters,
        snapshots: snapshots,
        tools: toolOrchestrator,
      );
      addTearDown(session.dispose);
      expect(session.followUps.state.waiting, hasLength(1));
      attach(session);
      await pump();
      expect(handedToRun, isNull);
      session.selectionChanged(wake: true);
      await pump();
      expect(handedToRun!.entries, hasLength(1));
      expect(history.selected.value.revision.waiting(worker), isEmpty);
      expect(session.answerEntries, isEmpty);
      expect(await session.acceptMessage(opening), isA<Committed>());
      await admitStep();
      expect(followUpMessages, hasLength(1));
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([
            ...handedToRun!.entries,
            ...followUpMessages,
            asstTE('ready'),
          ]),
        ),
      );
      await pump();
      expect(session.answerEntries.whereType<MessageEntry>(), hasLength(1));
      expect(history.journal(worker).assignmentEntries('old'), isEmpty);
    },
  );

  test('an uncommitted tool event has no selected evidence', () async {
    final observer = _Observer();
    final session = detached(observer: observer);
    attach(session);
    addTearDown(session.dispose);
    await begin(session);
    const reply = ToolCallSucceeded(
      callId: 'tc1',
      toolName: 'search',
      content: 'found',
    );
    events
      ..add(started(transcript: handedToRun))
      ..add(resultApplied(reply));
    await pump();
    verify(
      () => observer.replied(primaryAgentSessionId, reply, originId: null),
    ).called(1);
  });

  test(
    'selection drops watches whose observation is no longer visible',
    () async {
      final session = detached();
      addTearDown(session.dispose);
      session.deliver(
        WatchFollowUp(
          ids: const ['watch'],
          agent: 'worker',
          events: const ['agent'],
          target: 'target',
          outcome: 'finished',
          summary: 'done',
          originId: 'displaced',
        ),
      );
      expect(session.followUps.isEmpty, isFalse);
      session.refreshWaiting();
      expect(session.followUps.isEmpty, isTrue);
    },
  );

  test('an approval wake is required only while its prompt is live', () async {
    final source = _LiveContext();
    when(() => source.text).thenReturn('awaiting consent');
    final session = live()..bindContext(source);
    addTearDown(session.dispose);
    final notice = WatchFollowUp(
      ids: const ['watch-1'],
      agent: 'worker',
      events: const ['approval'],
      target: 'ref',
      outcome: 'pending',
      summary: 'awaiting consent',
      transient: true,
    );
    session.deliver(notice);
    await pump();
    expect(handedToRun!.entries, isEmpty);
    expect(session.transcript.entries, isEmpty);
    final required = context!.requirements(const []);
    expect(required.messages.single, contains('awaiting consent'));
    expect(required.current, isTrue);
    expect(context!.pending(const []), isEmpty);
    session.deliver(notice);
    final admitted =
        await context!.admit(TranscriptEntryId.v7()) as StepAdmitted;
    expect(admitted.entries, isEmpty);
    expect(session.transcript.entries, isEmpty);
    when(() => source.text).thenReturn(null);
    expect(required.current, isFalse);
    expect(context!.requirements(const []).messages, isEmpty);
    session.unbindContext(source);
    expect(required.current, isFalse);
  });

  group('passive model notifications', () {
    test('the pending count expires on settlement before submission', () async {
      const job = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: primaryAgentSessionId,
          responseId: 'r',
          callId: 'live',
        ),
        toolName: 'bash',
      );
      final session = live()..updateJobs(const [job]);
      addTearDown(session.dispose);
      await begin(session);
      final offer = context!.pending(const []);
      expect(textOf(offer.single), contains('<pending>1 job still pending'));
      session.updateJobs(const []);
      expect(context!.launch(offer), isFalse);
      expect(context!.pending(const []), isEmpty);
      expect(
        session.transcript.entries.whereType<ModelNotificationEntry>(),
        isEmpty,
      );
    });

    test('updates that changed before launch must be sampled again', () async {
      final session = live()
        ..updateContext(const ModelContextUpdate('sandbox', 1, 'preparing'));
      addTearDown(session.dispose);
      await begin(session);
      final offer = context!.pending(const []);
      session.updateContext(const ModelContextUpdate('sandbox', 2, 'ready'));
      expect(context!.launch(offer), isFalse);
      final fresh = context!.pending(const []);
      expect(textOf(fresh.single), contains('ready'));
      expect(context!.launch(fresh), isTrue);
      session.updateContext(const ModelContextUpdate('sandbox', 3, 'stopping'));
      expect(await context!.accept(fresh), isTrue);
      expect(
        textOf(context!.pending([fresh.single.id]).single),
        contains('stopping'),
      );
    });

    test('a new open starts a fresh live status history', () async {
      final session = detached()
        ..updateContext(const ModelContextUpdate('sandbox', 1, 'ready'));
      addTearDown(session.dispose);
      attach(session);
      await begin(session);
      final old = context!.pending(const []);
      expect(context!.launch(old), isTrue);
      expect(await context!.accept(old), isTrue);
      expect(context!.pending([old.single.id]), isEmpty);
      await session.dispose();
      final replacement = live()
        ..updateContext(const ModelContextUpdate('sandbox', 1, 'ready'));
      addTearDown(replacement.dispose);
      await begin(replacement, message: 'new conversation');
      final current = context!.pending([old.single.id]).single;
      expect(textOf(current), contains('ready'));
      expect(current.id, isNot(old.single.id));
    });

    test(
      'stay silent while detached or idle and leave the draft alone',
      () async {
        final session = detached()
          ..notifyModel(key: 'sandbox', text: 'preparing');
        attach(session);
        session.notifyModel(key: 'sandbox', text: 'ready');
        await pump();
        expect(session.isAtRest, isTrue);
        expect(handedToRun, isNull);
        expect(session.followUps.isEmpty, isTrue);
        expect(session.timeline.items, isEmpty);
        expect(session.transcript.entries, isEmpty);

        await begin(session);
        expect(textOf(handedToRun!.entries.single), 'hello');
        expect(textOf(context!.pending(const []).single), contains('ready'));
        expect(session.transcript.entries.single, isA<MessageEntry>());
        verifyNever(agent.interrupt);
        await session.dispose();
        session.notifyModel(key: 'sandbox', text: 'late');
        expect(context!.pending(const []), isEmpty);
      },
    );

    test(
      'accepted updates stay out of restored history',
      () async {
        final session = live()..notifyModel(key: 'sandbox', text: 'ready');
        addTearDown(session.dispose);
        await begin(session);
        final offered = context!.pending(const []);
        expect(context!.launch(offered), isTrue);
        expect(await context!.accept(offered), isTrue);
        final mirrored = handedToRun!;
        events.add(
          AgentUpdated(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            transcript: mirrored,
          ),
        );
        await pump();
        expect(rowsOf(session.timeline.items).single.text, 'hello');
        expect(context!.pending(const []), isEmpty);
        events.add(
          AgentCompleted(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            transcript: ts([...mirrored.entries, asstTE('done')]),
          ),
        );
        await pump();
        expect(session.isAtRest, isTrue);
        expect(session.transcript.entries.map((e) => e.runtimeType), [
          MessageEntry,
          MessageEntry,
        ]);
        expect(rowsOf(session.timeline.items).map((row) => row.text), [
          'hello',
          'done',
        ]);
        final restored = journal(entries: session.transcript.entries);
        expect(
          restored.history(primaryAgentSessionId)!.transcript.entries,
          isNot(contains(offered.single)),
        );
        expect(
          restored.selected.value.revision.waiting(primaryAgentSessionId),
          isEmpty,
        );
        await begin(session, message: 'again');
        expect(context!.pending(const []), isEmpty);
        expect(handedToRun!.entries, isNot(contains(offered.single)));
      },
    );

    test('a tool continuation sees new updates without a follow-up', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      expect(context!.pending(const []), isEmpty);
      session.notifyModel(key: 'status', text: 'ready now');
      await admitStep();
      await pump();
      expect(followUpMessages, isEmpty);
      expect(textOf(context!.pending(const []).single), contains('ready now'));
      expect(session.followUps.isEmpty, isTrue);
    });

    for (final trigger in [
      const AgentMessage(
        from: 'sub',
        name: AgentName('SUB'),
        body: TextBody('done'),
      ),
      deliveredReport('call'),
    ]) {
      test('can accompany a ${trigger.runtimeType} turn', () async {
        final session = live(history: withJobs())
          ..notifyModel(key: 'status', text: 'ready');
        addTearDown(session.dispose);
        if (trigger is AgentMessage) {
          await session.acceptMessage(trigger);
        } else {
          await session.acceptReport(trigger as DeliveredJobReport, wake: true);
        }
        await pump();
        expect(handedToRun!.entries, hasLength(1));
        expect(textOf(context!.pending(const []).single), contains('ready'));
      });
    }

    test('deferred updates survive cancellation and a driver change', () async {
      final session = live()..notifyModel(key: 'status', text: 'ready');
      addTearDown(session.dispose);
      await begin(session);
      final stale = context!;
      final offered = stale.pending(const []);
      await session.detach();
      attach(session);
      await begin(session);
      expect(stale.launch(offered), isFalse);
      expect(await stale.accept(offered), isFalse);
      expect(await stale.admit(TranscriptEntryId.v7()), isA<StepRefused>());
      expect(stale.pending(const []), isEmpty);
      expect(context!.pending(const []), offered);
      expect(
        session.transcript.entries.whereType<ModelNotificationEntry>(),
        isEmpty,
      );
    });

    test(
      'an immediate cancel keeps admitted updates out of history',
      () async {
        final session = live()..notifyModel(key: 'status', text: 'ready');
        addTearDown(session.dispose);
        await begin(session);
        final offered = context!.pending(const []);
        expect(context!.launch(offered), isTrue);
        expect(await context!.accept(offered), isTrue);
        session.cancel();
        await pump();
        expect(
          session.transcript.transcript.entries,
          isNot(contains(offered.single)),
        );
        await begin(session);
        expect(context!.pending(const []), isEmpty);
      },
    );

    test(
      'changing journals retires pending and in-flight deliveries',
      () async {
        final session = live()..notifyModel(key: 'status', text: 'old');
        addTearDown(session.dispose);
        await begin(session);
        final stale = context!;
        final old = stale.pending(const []);
        await session.dispose();
        final replacement = live()..notifyModel(key: 'status', text: 'new');
        addTearDown(replacement.dispose);
        expect(stale.launch(old), isFalse);
        expect(await stale.accept(old), isFalse);
        expect(await stale.admit(TranscriptEntryId.v7()), isA<StepRefused>());
        expect(stale.pending(const []), isEmpty);
        await begin(replacement, message: 'next');
        expect(textOf(context!.pending(const []).single), contains('new'));
        expect(textOf(handedToRun!.entries.single), 'next');
        expect(replacement.transcript.entries.single, isA<MessageEntry>());
      },
    );

    test('manual compaction cannot consume a pending update', () async {
      final session = live(
        history: journal(entries: [msgUser('u'), msgAsst('a')]),
      )..notifyModel(key: 'status', text: 'ready');
      addTearDown(session.dispose);
      expect(await session.beginCompactionTurn(options), isTrue);
      expect(context!.launch(const []), isTrue);
      expect(await context!.accept(const []), isTrue);
      session.cancel();
      await begin(session);
      expect(textOf(context!.pending(const []).single), contains('ready'));
    });
  });

  AgentConfig capturedConfig() =>
      verify(
            () => agent.run(
              any(),
              config: captureAny(named: 'config'),
              snapshots: any(named: 'snapshots'),
              context: any(named: 'context'),
              goal: any(named: 'goal'),
            ),
          ).captured.single
          as AgentConfig;

  List<MessageTimelineItem> rows(AgentSession session) =>
      rowsOf(session.timeline.items);

  group('detached', () {
    late AgentSession session;

    setUp(() {
      session = detached(history: withJobs());
    });

    tearDown(() => session.dispose());

    test('cannot run turns', () {
      expect(session.canRunTurns, isFalse);
      expect(session.conversationPhase, ConversationPhase.idle);
      expect(session.state, isA<ConversationIdle>());
    });

    test('submit rejects without a live agent', () {
      expect(session.submit('hi'), isFalse);
      expect(session.followUps.isEmpty, isTrue);
    });

    test('options set without an agent are forgotten', () async {
      session.options = options;
      expect(session.options, isNull);

      attach(session);
      await session.acceptReport(deliveredReport('call'), wake: true);
      await pump();

      expect(capturedConfig().systemPrompt, 'baseline prompt');
    });

    test('interrupt rejects without a live agent', () async {
      expect(
        await session.interrupt(),
        isA<InterruptionRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          AgentRuntimeRejectionReason.agentNotRunning,
        ),
      );
    });

    test('beginCompactionTurn rejects without a live agent', () async {
      expect(await session.beginCompactionTurn(options), isFalse);
    });

    test('a report waits for an agent, then starts its turn', () async {
      await session.acceptReport(deliveredReport('call'), wake: true);
      await pump();
      expect(session.followUps.state.waiting, hasLength(1));
      expect(session.transcript.entries, isEmpty);

      attach(session);
      await pump();

      expect(session.followUps.isEmpty, isTrue);
      expect(session.transcript.entries.single, isA<JobReportEntry>());
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });

    test('accepts notices and model cards', () {
      session
        ..addNotice('welcome')
        ..setLiveModelStatus(modelSnapshot());

      expect(
        session.timeline.items.whereType<NoticeTimelineItem>(),
        hasLength(1),
      );
      expect(
        session.timeline.items.whereType<ModelCardTimelineItem>(),
        hasLength(1),
      );
    });

    test('a new session reads only its own history', () async {
      session.addNotice('old');
      await session.dispose();
      session = detached(
        history: journal(entries: [msgUser('u'), msgAsst('a')]),
      );
      expect(rows(session), hasLength(2));
      expect(session.timeline.items.whereType<NoticeTimelineItem>(), isEmpty);
    });

    test('turn getters are inert and cancel is a no-op', () {
      expect(session.currentTurnReasoning, isEmpty);
      expect(session.agentHandle, isNull);
      expect(session.cancel, returnsNormally);
    });

    test('detaching again is a no-op', () async {
      await session.detach();

      expect(session.canRunTurns, isFalse);
    });

    test('attaching an agent lets turns run and events flow', () async {
      final states = <ConversationState>[];
      final sub = session.stream.listen(states.add);
      addTearDown(sub.cancel);

      attach(session);
      await pump();

      expect(session.canRunTurns, isTrue);
      expect(session.agentHandle, agentHandle);
      expect(states, hasLength(1));
      expect(await begin(session), isTrue);
      events.add(started(transcript: handedToRun));
      await pump();
      expect(session.conversationPhase, ConversationPhase.turnInFlight);
    });

    test('detaching keeps the conversation and refuses turns again', () async {
      attach(session);
      session.addNotice('welcome');

      await session.detach();

      expect(session.canRunTurns, isFalse);
      expect(session.agentHandle, isNull);
      expect(session.state, isA<ConversationIdle>());
      expect(
        session.timeline.items.whereType<NoticeTimelineItem>(),
        hasLength(1),
      );
      expect(session.submit('hi'), isFalse);
    });

    test('detaching mid-turn commits the turn and stops the agent', () async {
      attach(session);
      await begin(session, message: 'asked');
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half an ans'));
      await pump();

      await session.detach();

      verify(agent.cancel).called(1);
      verify(toolOrchestrator.abortTurn).called(1);
      expect(session.conversationPhase, ConversationPhase.idle);
      expect(session.failure, isNull);
      expect(rows(session).map((row) => row.text), ['asked', 'half an ans']);
    });

    test('an agent that runs after detaching is ignored', () async {
      attach(session);
      final run = Completer<RunResult>();
      when(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((_) => run.future);
      final started = begin(session);
      await pump();

      await session.detach();
      run.complete(
        const RunRejected(reason: AgentRuntimeRejectionReason.busy),
      );

      expect(await started, isTrue);
      expect(session.failure, isNull);
    });

    test('a second agent takes over after the first detaches', () async {
      attach(session);
      await session.detach();
      final next = MockAgent();
      final nextEvents = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(nextEvents.close);
      when(() => next.events).thenAnswer((_) => nextEvents.stream);
      when(() => next.handle).thenReturn(subagentHandle);
      when(next.cancel).thenAnswer((_) async => const CancelAccepted());
      when(
        () => next.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer((_) async => const RunAccepted());

      session.attach(
        next,
        options: options,
        toolDefinitions: toolDefinitions,
        compactionPromptContentBuilder:
            const FixedCompactionPromptContentBuilder(
              testCompactionPromptContent,
            ),
        runningSubagents: const [],
      );

      expect(session.agentHandle, subagentHandle);
      expect(await begin(session), isTrue);
      verifyNever(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      );
    });
  });

  group('submit', () {
    test('queues a message while a turn is running', () async {
      final session = live();
      addTearDown(session.dispose);
      expect(await begin(session), isTrue);
      expect(await begin(session, message: 'again'), isTrue);

      expect(session.followUps.state.draft, 'again');
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });

    test('an accepted run moves to turnInFlight', () async {
      final session = live();
      addTearDown(session.dispose);
      expect(await begin(session), isTrue);
      expect(session.conversationPhase, ConversationPhase.turnInFlight);
      expect(session.state, isA<TurnInProgress>());
    });

    test(
      'publishes the seeded user message immediately, before the agent runs',
      () async {
        // Hold the run open so the turn cannot complete.
        final gate = Completer<RunResult>();
        when(
          () => agent.run(
            any(),
            config: any(named: 'config'),
            snapshots: any(named: 'snapshots'),
            context: any(named: 'context'),
            goal: any(named: 'goal'),
          ),
        ).thenAnswer((_) => gate.future);

        final session = live();
        addTearDown(session.dispose);

        final emissions = <ConversationState>[];
        final sub = session.stream.listen(emissions.add);

        // Keep run pending while the turn is projected.
        final pending = begin(session, message: 'hello there');
        await pump();

        final state = emissions.last;
        expect(state, isA<TurnInProgress>());
        final user = rowsOf(
          state.timelineItems,
        ).singleWhere((m) => m.role == Role.user);
        expect(user.text, 'hello there');
        expect(
          state.timelineItems.whereType<ReasoningStubTimelineItem>().any(
            (r) => r.running,
          ),
          isTrue,
          reason: 'a pending "thinking" stub should show while prefilling',
        );

        gate.complete(const RunAccepted());
        await pending;
        await sub.cancel();
      },
    );

    test(
      'passes sampling, reasoning, and registry tools to Agent.run',
      () async {
        const tool = ToolDefinition(
          onProgress: 'Running',
          onSuccess: 'Ran',
          onError: 'Failed',
          name: 'search',
          description: 'search the web',
          parameters: {},
        );
        toolDefinitions = offering(const [tool]);

        final session = live();
        addTearDown(session.dispose);
        await begin(session);

        final config = capturedConfig();
        expect(config.systemPrompt, 'system prompt');
        expect(config.sampling.seed, 7);
        expect(config.sampling.temperature, 0.5);
        expect(config.reasoningMode, 'auto');
        expect(config.compactionReasoningMode, 'low');
        expect(config.tools, [tool]);
      },
    );

    test(
      'seeds the transcript with history plus the new user message',
      () async {
        final session = live(
          history: journal(entries: [msgUser('earlier'), msgAsst('a')]),
        );
        addTearDown(session.dispose);

        await begin(session, message: 'new question');

        final transcript =
            verify(
                  () => agent.run(
                    captureAny(),
                    config: any(named: 'config'),
                    snapshots: any(named: 'snapshots'),
                    context: any(named: 'context'),
                    goal: any(named: 'goal'),
                  ),
                ).captured.single
                as Transcript;
        final lastEntry = transcript.entries.last;
        expect(lastEntry.role, Role.user);
        expect(
          lastEntry.blocks.whereType<TranscriptParagraphBlock>().first.text,
          'new question',
        );
        expect(transcript.entries, hasLength(3));
      },
    );

    test('a rejected run surfaces a failure and idles', () async {
      when(
        () => agent.run(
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

      final session = live();
      addTearDown(session.dispose);

      await begin(session);
      final state = session.state as ConversationIdle;
      expect(state.failure?.reason, AgentRunFailureReason.loopFailed);
      expect(events.hasListener, isFalse);
    });
  });

  group('turn admission', () {
    test(
      'a prompt cancelled during its write never starts the model',
      () async {
        final gate = Completer<CommitResult>();
        when(() => store.commit(any())).thenAnswer((_) => gate.future);
        final session = live();
        addTearDown(session.dispose);
        addTearDown(() {
          if (!gate.isCompleted) gate.complete(const Committed());
        });
        final prompt = session.prompt('question', options) as PromptReserved;
        expect(session.prompt('second', options), isA<PromptRejected>());
        await pump();
        expect(session.transcript.entries, isEmpty);
        expect(handedToRun, isNull);
        session.cancelPrompt(prompt.sequence);
        gate.complete(const Committed());
        expect(await prompt.accepted, isFalse);
        expect(handedToRun, isNull);
        expect(
          (session.transcript as AgentJournal).position!.outcome,
          HistoryOutcome.stopped,
        );
        expect(session.isAtRest, isTrue);

        final next = session.prompt('new question', options) as PromptReserved;
        expect(next.sequence, greaterThan(prompt.sequence));
        expect(await next.accepted, isTrue);
        session.cancelPrompt(prompt.sequence);
        expect(textOf(handedToRun!.entries.last), 'new question');
        verifyNever(agent.cancel);
      },
    );

    test(
      'only an exact draft can start a retry and reuse its original input',
      () async {
        final state = journal();
        final session = live(history: state);
        addTearDown(session.dispose);
        expect(await session.submitInput('hello', options), isTrue);
        final first = handedToRun!.entries.single;
        events.add(
          AgentCompleted(
            agent: agentHandle,
            timestamp: DateTime.utc(2026),
            transcript: ts([first, asstTE('done')]),
          ),
        );
        await pump();
        final result = await state.rewindTo(state.targets.single) as Rewound;
        session.selectionChanged();
        expect(session.submit('wrong'), isFalse);
        expect(session.prompt('wrong', options), isA<PromptRejected>());
        expect(
          await session.submitInput('wrong', options, draftId: 'stale'),
          isFalse,
        );
        session.holdUpdates(hold: true);
        expect(
          await session.submitInput('hello', options, draftId: result.draft.id),
          isFalse,
        );
        session.holdUpdates(hold: false);
        expect(session.transcript.entries, isEmpty);
        expect(
          await session.submitInput('hello', options, draftId: result.draft.id),
          isTrue,
        );
        expect(handedToRun!.entries.single.id, first.id);
        expect(state.selected.value.draft, isNull);
        expect(await session.submitInput('next', options), isTrue);
        expect(session.followUps.state.draft, 'next');
      },
    );

    test(
      'live arrivals wait through retry breakpoints and wake after settlement',
      () async {
        final state = withJobs();
        final session = live(history: state);
        addTearDown(session.dispose);
        void finish() => events.add(
          AgentCompleted(
            agent: agentHandle,
            timestamp: DateTime.utc(2026),
            transcript: ts([...handedToRun!.entries, asstTE('done')]),
          ),
        );
        await begin(session);
        finish();
        await pump();
        final result = await state.rewindTo(state.targets.single) as Rewound;
        session.selectionChanged();
        final saved = await session.acceptReport(
          deliveredReport('call'),
          wake: true,
        );
        expect(saved, isA<Committed>());
        expect(session.followUps.state.waiting, hasLength(1));
        expect(session.busy, isFalse);
        expect(
          await session.submitInput('hello', options, draftId: result.draft.id),
          isTrue,
        );
        expect(
          state.selected.value.revision.waiting(primaryAgentSessionId),
          hasLength(1),
        );
        await admitStep();
        expect(followUpMessages, isEmpty);
        expect(session.followUps.state.waiting, hasLength(1));
        finish();
        await pump();
        expect(textOf(handedToRun!.entries.last), contains('<job id="call"'));
        expect(session.followUps.isEmpty, isTrue);
      },
    );

    test(
      'a prompt rejected by storage cannot start a turn or queue a retry',
      () async {
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const RolledBack('disk full'));
        final session = live();
        addTearDown(session.dispose);
        expect(await session.submitInput('ask', options), isFalse);
        expect(session.followUps.isEmpty, isTrue);
        expect(session.transcript.entries, isEmpty);
        expect(handedToRun, isNull);
        expect(session.isAtRest, isTrue);
      },
    );

    test('an admission owns only the offered draft until commit', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      final gate = Completer<CommitResult>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete(const Committed());
      });
      when(() => store.commit(any())).thenAnswer((_) => gate.future);
      session.submit('first');
      final step = TranscriptEntryId.v7();
      final admission = context!.admit(step);
      expect(context!.admit(step), same(admission));
      await pump();
      session.submit('later');
      expect(session.followUps.state.draft, 'first\nlater');
      expect(await context!.admit(TranscriptEntryId.v7()), isA<StepRefused>());
      gate.complete(const Committed());
      final accepted = await admission as StepAdmitted;
      expect(accepted.entries.map(textOf), ['first']);
      expect(session.followUps.state.draft, 'later');
      await admitStep();
      expect(followUpMessages.map(textOf), ['later']);
      expect(session.followUps.isEmpty, isTrue);
    });

    test('stop waits for an uncertain admission before sealing', () async {
      final state = journal();
      final session = live(history: state);
      addTearDown(session.dispose);
      await begin(session);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const CommitUnknown('interrupted'));
      session.submit('first');
      final admission = context!.admit(TranscriptEntryId.v7());
      await state.needsSave.firstWhere((pending) => pending);
      session.cancel();
      await pump();
      expect(session.busy, isTrue);
      when(
        () => store.reconcile(any()),
      ).thenAnswer((_) async => const Committed());
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await state.retryPending(), isTrue);
      expect(await admission, isA<StepRefused>());
      await pump();
      expect(session.followUps.isEmpty, isTrue);
      expect(session.isAtRest, isTrue);
      final committed = session.transcript as AgentJournal;
      expect(committed.position!.outcome, HistoryOutcome.stopped);
      expect(textOf(committed.transcript.entries.last), 'first');
    });

    test(
      'failed steering preserves the draft and a pending watch exactly once',
      () async {
        final observer = _Observer();
        final session = detached(observer: observer);
        attach(session);
        addTearDown(session.dispose);
        await begin(session);
        final notice = WatchFollowUp(
          ids: const ['watch-1'],
          agent: 'worker',
          events: const ['turn_completed'],
          target: 'ref',
          outcome: 'done',
          summary: 'Worker finished.',
        );
        session
          ..deliver(notice)
          ..submit('next');
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const WriteConflict());
        final step = TranscriptEntryId.v7();
        expect(await context!.admit(step), isA<StepRefused>());
        expect(session.followUps.state.draft, 'next');
        expect(session.followUps.state.waiting, [notice]);
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const Committed());
        expect(await context!.admit(step), isA<StepRefused>());
        await admitStep();
        expect(followUpMessages.map(textOf), [
          contains('Worker finished.'),
          'next',
        ]);
        expect(session.followUps.isEmpty, isTrue);
        final received =
            verify(
                  () => observer.received(primaryAgentSessionId, captureAny()),
                ).captured.single
                as Iterable<String>;
        expect(received, isEmpty, reason: 'No incoming message was consumed.');
      },
    );

    test(
      'freezing keeps incoming reports durable without admitting a turn',
      () async {
        final history = withJobs();
        final session = live(history: history);
        addTearDown(session.dispose);
        session
          ..freeze()
          ..freeze()
          ..holdUpdates(hold: false);
        expect(
          await session.acceptReport(deliveredReport('call'), wake: true),
          isA<Committed>(),
        );
        expect(session.submit('late'), isFalse);
        await pump();
        expect(handedToRun, isNull);
        expect(session.followUps.state.waiting, hasLength(1));
        expect(
          history.selected.value.revision.operations
              .whereType<ReportDelivery>()
              .single
              .report,
          deliveredReport('call'),
        );
      },
    );

    for (final report in [true, false]) {
      test(
        'a rolled back arrival leaves the primary ready, job=$report',
        () async {
          final state = withJobs();
          final session = live(history: state);
          addTearDown(session.dispose);
          when(() => store.commit(any())).thenAnswer(
            (_) async => const RolledBack('disk full'),
          );
          final arrival = report
              ? session.acceptReport(deliveredReport('call'), wake: true)
              : session.acceptMessage(
                  const AgentMessage(
                    from: 'worker',
                    name: AgentName('WORKER'),
                    body: TextBody('later'),
                  ),
                );
          await state.needsSave.firstWhere((pending) => pending);
          when(
            () => store.commit(any()),
          ).thenAnswer((_) async => const Committed());
          expect(await session.promptReady, isTrue);
          final prompt =
              session.prompt('independent', options) as PromptReserved;
          expect(await prompt.accepted, isTrue);
          await pump();
          expect(textOf(handedToRun!.entries.last), 'independent');
          expect(await state.retryPending(), isTrue);
          expect(await arrival, isA<Committed>());
          expect(session.followUps.state.waiting, hasLength(1));
        },
      );
    }

    test('a failed delivery never becomes visible input', () async {
      final session = live(history: withJobs());
      addTearDown(session.dispose);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const WriteConflict());
      final result = await session.acceptReport(
        deliveredReport('call'),
        wake: true,
      );
      expect(result, isA<WriteConflict>());
      await pump();
      expect(session.followUps.isEmpty, isTrue);
      expect(handedToRun, isNull);
      expect((session.state as ConversationIdle).failure, isNull);
    });

    test('a blocked terminal write publishes only after its retry', () async {
      final state = journal();
      final session = live(history: state);
      addTearDown(session.dispose);
      final output = <TurnEvent>[];
      final sub = session.turnEvents.listen(output.add);
      addTearDown(sub.cancel);
      await begin(session);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('full'));
      events.add(
        AgentCompleted(
          agent: agentHandle,
          timestamp: DateTime.utc(2026),
          transcript: ts([...handedToRun!.entries, asstTE('answer')]),
        ),
      );
      await pump();
      expect(state.needsSave.value, isTrue);
      expect(await state.retryPending(), isFalse);
      expect(output, isEmpty);
      expect(rowsOf(session.transcript.timeline.items).map((row) => row.text), [
        'hello',
      ]);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await state.retryPending(), isTrue);
      await pump();
      expect(output.single, isA<TurnFinished>());
      expect(rowsOf(session.transcript.timeline.items).map((row) => row.text), [
        'hello',
        'answer',
      ]);
    });

    test(
      'an uncertain write must reconcile before any other operation',
      () async {
        final state = journal();
        addTearDown(state.close);
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const CommitUnknown('interrupted'));
        final first = state.beginTurn(
          agentId: primaryAgentSessionId,
          messages: [msgUser('question')],
        );
        await state.needsSave.firstWhere((pending) => pending);
        expect(state.needsSave.value, isTrue);
        expect(
          await state.annotate(primaryAgentSessionId, msgUser('stale')),
          isA<WriteConflict>(),
        );
        expect(
          await state.deliver(
            primaryAgentSessionId,
            message: const AgentMessage(
              from: 'sub',
              name: AgentName('SUB'),
              body: TextBody('stale'),
            ),
          ),
          isA<WriteConflict>(),
        );
        when(
          () => store.reconcile(any()),
        ).thenAnswer((_) async => const CommitUnknown('offline'));
        expect(await state.retryPending(), isFalse);
        when(
          () => store.reconcile(any()),
        ).thenAnswer((_) async => const RolledBack('absent'));
        expect(await state.retryPending(), isTrue);
        expect(await first, isA<AdmissionFailed>());
        expect(state.needsSave.value, isFalse);
      },
    );

    test('a refused delivery cannot fail the receiving turn', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      when(() => store.commit(any())).thenAnswer(
        (_) async => const WriteConflict(),
      );
      final receipt = await session.acceptMessage(
        const AgentMessage(
          from: 'worker',
          name: AgentName('WORKER'),
          body: TextBody('late'),
        ),
      );
      expect(receipt, isA<WriteConflict>());
      expect(session.failure, isNull);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      final outcome = session.turnEvents.first;
      events.add(
        AgentCompleted(
          agent: agentHandle,
          timestamp: DateTime.utc(2026),
          transcript: ts([...handedToRun!.entries, asstTE('done')]),
        ),
      );
      expect(await outcome, isA<TurnFinished>());
      expect(session.failure, isNull);
    });

    test(
      'a conflicting answer produces a failure instead of a finished turn',
      () async {
        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const WriteConflict());
        final output = session.turnEvents.first;
        events.add(
          AgentCompleted(
            agent: agentHandle,
            timestamp: DateTime.utc(2026),
            transcript: ts([...handedToRun!.entries, asstTE('conflict')]),
          ),
        );
        expect(await output, isA<TurnErrored>());
        expect(session.transcript.entries, hasLength(1));
      },
    );

    test(
      'buffered events from a cancelled turn cannot end its successor',
      () async {
        final session = live();
        addTearDown(session.dispose);
        final output = <TurnEvent>[];
        final subscription = session.turnEvents.listen(output.add);
        addTearDown(subscription.cancel);
        await begin(session, message: 'old question');
        final previous = handedToRun!;
        session.submit('new question');
        when(agent.cancel).thenAnswer((_) async {
          events.add(
            AgentCancelled(
              timestamp: DateTime.utc(2025),
              agent: agentHandle,
              transcript: previous,
            ),
          );
          return const CancelAccepted();
        });
        events
          ..add(started(transcript: previous))
          ..add(text('old answer'))
          ..add(text(' still queued'));
        session.cancel();
        await pump();

        expect(textOf(handedToRun!.entries.last), 'new question');
        expect(session.conversationPhase, ConversationPhase.turnInFlight);
        expect(output, [isA<TurnStopped>()]);
        events
          ..add(started(transcript: handedToRun))
          ..add(text('new answer'));
        await pump();
        expect(output.whereType<TurnText>().single.text, 'new answer');
        await session.detach();
        expect(events.hasListener, isFalse);
      },
    );

    test('a follow-up receives only the events of its own run', () async {
      final session = live();
      addTearDown(session.dispose);
      final output = <SessionTurnEvent>[];
      final subscription = session.sequencedEvents.listen(output.add);
      addTearDown(subscription.cancel);
      await begin(session);
      final first = session.turnSequence;
      session.submit('follow-up');
      AgentCompleted completed() => AgentCompleted(
        timestamp: DateTime.utc(2025),
        agent: agentHandle,
        transcript: handedToRun!,
      );
      events
        ..add(completed())
        ..add(text('left over'));
      await pump();
      final second = session.turnSequence;
      expect(second, greaterThan(first));
      events
        ..add(text('new reply'))
        ..add(completed());
      await pump();
      expect(output.map((item) => item.sequence), [first, second, second]);
      expect((output[1].event as TurnText).text, 'new reply');
      expect(events.hasListener, isFalse);
    });

    test('holding defers the whole batch until one release', () async {
      final session = live(history: withJobs(['first']));
      addTearDown(session.dispose);
      session.holdUpdates(hold: true);
      unawaited(session.acceptReport(deliveredReport('first'), wake: true));
      session
        ..holdUpdates(hold: true)
        ..submit('question');

      expect(session.conversationPhase, ConversationPhase.idle);
      expect(session.isAtRest, isFalse);
      expect(session.transcript.entries, isEmpty);
      expect(handedToRun, isNull);

      session
        ..holdUpdates(hold: false)
        ..holdUpdates(hold: false);
      await pump();
      final messages = handedToRun!.entries.map(textOf);
      expect(messages, [contains('id="first"'), 'question']);
      expect(session.followUps.isEmpty, isTrue);
      expect(session.conversationPhase, ConversationPhase.turnInFlight);
    });

    test(
      'a hold while tools finish keeps their turn and defers input',
      () async {
        final joining = Completer<List<ToolCallResponse>>();
        when(
          () => toolOrchestrator.join(any(), aborted: any(named: 'aborted')),
        ).thenAnswer((_) => joining.future);
        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        events.add(started(transcript: handedToRun));
        await runTool();
        session
          ..submit('next')
          ..holdUpdates(hold: true);
        joining.complete(const []);
        await pump();
        expect(followUpMessages, isEmpty);
        expect(session.followUps.state.draft, 'next');

        session.holdUpdates(hold: false);
        await admitStep();
        await pump();
        expect(followUpMessages.map(textOf), ['next']);
        expect(handedToRun!.entries.map(textOf), ['hello']);
        expect(session.followUps.isEmpty, isTrue);
      },
    );

    test('a completed turn returns to holding until released', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      session
        ..holdUpdates(hold: true)
        ..submit('next');
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: handedToRun!,
          ),
        );
      await pump();
      expect(session.conversationPhase, ConversationPhase.idle);
      expect(session.followUps.state.draft, 'next');
      expect(handedToRun!.entries.map(textOf), ['hello']);

      session.holdUpdates(hold: false);
      await pump();
      expect(textOf(handedToRun!.entries.last), 'next');
    });

    test('a hold can change while cancellation is settling', () async {
      final cancelled = Completer<CancelResult>();
      when(agent.cancel).thenAnswer((_) => cancelled.future);
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      session
        ..holdUpdates(hold: true)
        ..cancel()
        ..submit('one')
        ..holdUpdates(hold: false)
        ..submit('two')
        ..holdUpdates(hold: true);
      expect(session.followUps.state.draft, 'one\ntwo');

      cancelled.complete(const CancelAccepted());
      await pump();
      expect(session.followUps.state.draft, 'one\ntwo');
      expect(session.conversationPhase, ConversationPhase.idle);

      session.holdUpdates(hold: false);
      await pump();
      expect(textOf(handedToRun!.entries.last), 'one\ntwo');
      expect(session.followUps.isEmpty, isTrue);
    });

    test('a detached driver cannot hold its replacement', () async {
      final session = live(history: withJobs(['late']));
      addTearDown(session.dispose);
      session.holdUpdates(hold: true);
      await session.detach();
      session.holdUpdates(hold: true);
      unawaited(session.acceptReport(deliveredReport('late'), wake: true));
      expect(handedToRun, isNull);

      attach(session);
      await pump();
      expect(textOf(handedToRun!.entries.single), contains('id="late"'));
    });
  });

  group('follow-ups', () {
    test('a report while idle starts a turn after prior replies', () async {
      final transcript = journal(
        handoffs: ['call'],
        entries: [
          msgAsst('earlier', responseId: 4),
          NoticeEntry(
            id: 'notice',
            timestamp: DateTime.utc(2025),
            text: 'context',
          ),
          JobReportEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            responseId: 7,
            reports: const [],
          ),
        ],
      );
      final session = live(history: transcript);
      addTearDown(session.dispose);

      await session.acceptReport(deliveredReport('call'), wake: true);
      await pump();

      final submitted =
          verify(
                () => agent.run(
                  captureAny(),
                  config: any(named: 'config'),
                  snapshots: any(named: 'snapshots'),
                  context: any(named: 'context'),
                  goal: any(named: 'goal'),
                ),
              ).captured.single
              as Transcript;
      expect(submitted.entries, hasLength(3));
      final report = session.transcript.entries.last as JobReportEntry;
      expect(report.responseId, 3);
      expect(submitted.entries.last.id.value.uuid, report.id);
    });

    test(
      "runs under the session's initial options before any user turn",
      () async {
        final session = live(history: withJobs());
        addTearDown(session.dispose);

        await session.acceptReport(deliveredReport('call'), wake: true);
        await pump();

        final config = capturedConfig();
        expect(config.systemPrompt, 'baseline prompt');
        expect(config.sampling.seed, 0);
        expect(config.reasoningMode, 'auto');
        expect(config.compactionReasoningMode, 'auto');
      },
    );

    test('runs under the options last set', () async {
      final session = live(history: withJobs());
      addTearDown(session.dispose);
      await begin(session);
      session.options = const TurnOptions(
        systemPrompt: 'set later',
        sampling: SamplingOptions(seed: 7, temperature: 0.5),
        reasoningMode: 'auto',
        compactionReasoningMode: 'low',
      );
      expect(session.options?.systemPrompt, 'set later');
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: emptyTranscript(),
          ),
        );
      await pump();
      clearInteractions(agent);

      await session.acceptReport(deliveredReport('call'), wake: true);
      await pump();

      final config = capturedConfig();
      expect(config.systemPrompt, 'set later');
      expect(config.sampling.seed, 7);
      expect(config.compactionReasoningMode, 'low');
    });

    test('queued mid-turn, reports then the draft go in at the next '
        'breakpoint', () async {
      final session = live(history: withJobs());
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      session.submit('one more thing');
      unawaited(session.acceptReport(deliveredReport('call'), wake: true));
      session.submit('and another');
      await pump();
      expect(session.transcript.entries, hasLength(1));
      expect(session.followUps.state.waiting, hasLength(1));
      expect(session.followUps.state.draft, 'one more thing\nand another');

      await admitStep();
      await pump();

      final delivered = followUpMessages;
      expect(delivered.map((entry) => entry.role), [Role.user, Role.user]);
      expect(textOf(delivered.first), contains('<job id="call"'));
      expect(textOf(delivered.last), 'one more thing\nand another');
      expect(session.followUps.isEmpty, isTrue);
    });

    test('consecutive deliveries of one kind are grouped in order', () async {
      AgentMessage message(String text) => AgentMessage(
        from: 'sub',
        name: const AgentName('SUB'),
        body: TextBody(text),
      );
      final session = live(history: withJobs(['a', 'b', 'c']));
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      unawaited(session.acceptReport(deliveredReport('a'), wake: true));
      unawaited(session.acceptReport(deliveredReport('b'), wake: true));
      unawaited(session.acceptMessage(message('first')));
      unawaited(session.acceptMessage(message('second')));
      unawaited(session.acceptReport(deliveredReport('c'), wake: true));
      await admitStep();
      await pump();

      final delivered = followUpMessages.map(textOf).toList();
      expect(delivered, [
        allOf(contains('id="a"'), contains('id="b"')),
        allOf(
          startsWith(agentMessagePreamble),
          contains('first'),
          contains('second'),
        ),
        contains('id="c"'),
      ]);
    });

    test('a message at rest starts a turn to answer it', () async {
      final session = live();
      addTearDown(session.dispose);

      await session.acceptMessage(
        const AgentMessage(
          from: 'sub',
          name: AgentName('SUB'),
          body: SettledBody(RunStopped()),
        ),
      );
      await pump();

      final entry = session.transcript.entries.single as AgentMessageEntry;
      expect(entry.messages.single.from, 'sub');
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });

    test('is at rest only with no turn running and nothing waiting', () async {
      final session = detached(history: withJobs());
      addTearDown(session.dispose);
      expect(session.isAtRest, isTrue);

      unawaited(session.acceptReport(deliveredReport('call'), wake: true));
      expect(session.isAtRest, isFalse);

      attach(session);
      await pump();
      expect(session.followUps.isEmpty, isTrue);
      expect(session.isAtRest, isFalse);
    });

    test('a delivered follow-up shows at once and commits where it '
        'landed', () async {
      final session = live(history: withJobs());
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      unawaited(session.acceptReport(deliveredReport('call'), wake: true));
      session.submit('go on');
      await admitStep();
      await pump();
      final delivered = followUpMessages;

      expect(
        session.timeline.items.whereType<JobReportTimelineItem>(),
        hasLength(1),
      );
      expect(rowsOf(session.timeline.items).last.text, 'go on');

      final mirrored = ts([...handedToRun!.entries, ...delivered]);
      events
        ..add(
          AgentUpdated(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: mirrored,
          ),
        )
        ..add(text('on it'))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: ts([...mirrored.entries, asstTE('on it')]),
          ),
        );
      await pump();

      final committed = session.transcript.entries;
      expect(committed.map((entry) => entry.runtimeType), [
        MessageEntry,
        JobReportEntry,
        MessageEntry,
        MessageEntry,
      ]);
      final report = committed[1] as JobReportEntry;
      expect(report.id, delivered.first.id.value.uuid);
      expect(report.reports.single.callId, 'call');
      expect((committed[2] as MessageEntry).entry, delivered.last);
      expect(session.transcript.transcript.entries[1], report.transcriptEntry);
    });

    test('a follow-up the runtime never mirrored back is still '
        'committed', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      session.submit('after the fold');
      await admitStep();
      await pump();

      session.cancel();

      final committed = session.transcript.entries.whereType<MessageEntry>();
      expect(textOf(committed.last.entry), 'after the fold');
    });

    test('what is left queued when a turn ends starts the next one', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      session.submit('and then');

      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: handedToRun!,
        ),
      );
      await pump();

      final runs = verify(
        () => agent.run(
          captureAny(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).captured.cast<Transcript>();
      expect(runs, hasLength(2));
      expect(textOf(runs.last.entries.last), 'and then');
      expect(session.followUps.isEmpty, isTrue);
    });

    test('a report arriving after a cancel waits for it to settle', () async {
      final cancelled = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => cancelled.future);
      final session = live(history: withJobs());
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      session.cancel();
      unawaited(session.acceptReport(deliveredReport('call'), wake: true));
      await pump();

      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);

      cancelled.complete(const CancelAccepted());
      await pump();

      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
      expect(session.transcript.entries.last, isA<JobReportEntry>());
    });

    test('interrupt reaches the agent only during a turn', () async {
      final session = live();
      addTearDown(session.dispose);

      expect(await session.interrupt(), isA<InterruptionRejected>());
      verifyNever(() => agent.interrupt());

      await begin(session);
      expect(await session.interrupt(), isA<InterruptionAccepted>());
      verify(() => agent.interrupt()).called(1);
    });

    test('switching conversations drops what was queued', () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      session.submit('for the old one');
      await session.dispose();
      final replacement = live();
      addTearDown(replacement.dispose);
      expect(replacement.followUps.isEmpty, isTrue);
    });
  });

  group('beginCompactionTurn', () {
    AgenticSession foldable() =>
        journal(entries: [msgUser('earlier'), msgAsst('a')]);

    test('only one turn starts after cancellation settles', () async {
      final cancelled = Completer<CancelResult>();
      when(agent.cancel).thenAnswer((_) => cancelled.future);
      final session = live(history: foldable());
      addTearDown(session.dispose);
      await begin(session);
      session.cancel();
      final compacting = session.beginCompactionTurn(options);
      session.submit('user input');
      cancelled.complete(const CancelAccepted());

      expect(await compacting, isFalse);
      await pump();
      expect(textOf(handedToRun!.entries.last), 'user input');
      expect(session.conversationPhase, ConversationPhase.turnInFlight);
    });

    test('returns false while a turn is active', () async {
      final session = live(history: foldable());
      addTearDown(session.dispose);
      await begin(session);

      expect(await session.beginCompactionTurn(options), isFalse);
    });

    test('returns false when nothing could be folded', () async {
      final session = live();
      addTearDown(session.dispose);

      expect(await session.beginCompactionTurn(options), isFalse);
      verifyNever(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      );
    });

    test('runs the agent toward a compact goal under the options', () async {
      final session = live(history: foldable());
      addTearDown(session.dispose);

      expect(await session.beginCompactionTurn(options), isTrue);
      expect(session.conversationPhase, ConversationPhase.turnInFlight);

      final submitted =
          verify(
                () => agent.run(
                  captureAny(),
                  config: captureAny(named: 'config'),
                  snapshots: any(named: 'snapshots'),
                  context: any(named: 'context'),
                  goal: TurnGoal.compact,
                ),
              ).captured
              as List<Object?>;
      final transcript = submitted[0]! as Transcript;
      final config = submitted[1]! as AgentConfig;
      expect(transcript.entries, hasLength(2));
      expect(config.systemPrompt, 'system prompt');
      expect(config.compactionReasoningMode, 'low');
    });

    test('waits for a cancelled turn to settle first', () async {
      final cancelled = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => cancelled.future);
      final session = live(history: foldable());
      addTearDown(session.dispose);
      await begin(session);
      session.cancel();
      clearInteractions(agent);

      final compacting = session.beginCompactionTurn(options);
      await pump();
      verifyNever(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      );

      cancelled.complete(const CancelAccepted());
      expect(await compacting, isTrue);
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: TurnGoal.compact,
        ),
      ).called(1);
    });

    test('a detach while a cancel settles refuses the compaction', () async {
      final cancelled = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => cancelled.future);
      final session = live(history: foldable());
      addTearDown(session.dispose);
      await begin(session);
      session.cancel();

      final compacting = session.beginCompactionTurn(options);
      final detaching = session.detach();
      cancelled.complete(const CancelAccepted());
      await detaching;

      expect(await compacting, isFalse);
    });

    test('commits the fold as a compaction entry and idles', () async {
      final session = live(history: foldable());
      addTearDown(session.dispose);
      await session.beginCompactionTurn(options);

      final base = [userTE('earlier'), asstTE('a')];
      final folded = ts([
        ...base,
        summaryTE('Summary of earlier.', tokensBefore: 640),
      ]);
      events
        ..add(
          AgentStarted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: ts(base),
          ),
        )
        ..add(compactionStarted(tokensBefore: 640))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('Summary of earlier.'),
          ),
        )
        ..add(
          AgentUpdated(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: folded,
          ),
        )
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: folded,
          ),
        );
      await pump();

      expect(session.conversationPhase, ConversationPhase.idle);
      expect(session.failure, isNull);
      final entry = session.transcript.entries.last as CompactionEntry;
      expect(entry.summary, 'Summary of earlier.');
      expect(entry.tokensBefore, 640);
      expect(session.transcript.hasFoldableHistory, isFalse);
    });

    test('a rejected run surfaces a failure and idles', () async {
      when(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).thenAnswer(
        (_) async => const RunRejected(
          reason: AgentRuntimeRejectionReason.nothingToCompact,
        ),
      );
      final session = live(history: foldable());
      addTearDown(session.dispose);

      expect(await session.beginCompactionTurn(options), isFalse);
      await pump();
      final state = session.state as ConversationIdle;
      expect(state.failure?.message, contains('nothingToCompact'));
    });
  });

  test('a replacement routes tool work to a new orchestrator', () async {
    final previous = live();
    await previous.dispose();
    verify(toolOrchestrator.dispose).called(1);
    verifyNever(toolOrchestrator.reset);
    toolOrchestrator = MockPendingToolCalls();
    progress = StreamController<TurnToolProgress>.broadcast(sync: true);
    addTearDown(progress.close);
    when(() => toolOrchestrator.progress).thenAnswer((_) => progress.stream);
    final replacement = live();
    addTearDown(replacement.dispose);
    await begin(replacement);
    verify(toolOrchestrator.reset).called(1);
  });

  group('turn projection', () {
    late AgentSession session;

    setUp(() => session = live());
    tearDown(() => session.dispose());

    bool hasRunningThinking(ConversationState state) => state.timelineItems
        .whereType<ReasoningStubTimelineItem>()
        .any((r) => r.running);

    test(
      'streaming shares settled rows without reading or saving history',
      () async {
        var reads = 0;
        final block = TranscriptParagraphBlock(
          id: TranscriptBlockId.v7(),
          text: 'earlier',
        );
        await session.dispose();
        toolOrchestrator = MockPendingToolCalls();
        progress = StreamController<TurnToolProgress>.broadcast(sync: true);
        addTearDown(progress.close);
        when(
          () => toolOrchestrator.progress,
        ).thenAnswer((_) => progress.stream);
        session = live(
          history: journal(
            entries: [
              for (var i = 0; i < 100; i++)
                MessageEntry(
                  id: nextEid(),
                  timestamp: DateTime.utc(2025),
                  responseId: i,
                  entry: TranscriptEntry(
                    id: TranscriptEntryId.v7(),
                    role: Role.assistant,
                    blocks: UnmodifiableListView(
                      Iterable.generate(1, (_) {
                        reads++;
                        return block;
                      }),
                    ),
                  ),
                ),
            ],
          ),
        );
        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();
        final initial = session.state.timeline;
        expect(reads, greaterThan(0));
        reads = 0;
        clearInteractions(store);
        expect(session.headline, 'earlier');
        events.add(text('one'));
        await pump();
        final first = session.state.timeline;
        events.add(text(' two'));
        await pump();
        final second = session.state.timeline;
        expect(first.turns.first, same(initial.turns.first));
        expect(second.spans.first, same(initial.spans.first));
        expect(second.items.first, same(initial.items.first));
        expect((first.items.last as MessageTimelineItem).text, 'one');
        expect((second.items.last as MessageTimelineItem).text, 'one two');
        expect(second.live?.promptIndex, initial.live?.promptIndex);
        expect(session.headline, 'one two');
        expect(reads, 0);
        verifyNever(() => store.commit(any()));
      },
    );

    test(
      'text and reasoning deltas accumulate into the assistant message',
      () async {
        await begin(session);
        events
          ..add(started(transcript: handedToRun))
          ..add(reasoning('hmm'))
          ..add(reasoning('mm'))
          ..add(text('the '))
          ..add(text('answer'));
        await pump();

        final state = session.state as TurnInProgress;
        expect(
          state.timelineItems.whereType<ReasoningStubTimelineItem>(),
          isEmpty,
        );
        final answer = rowsOf(state.timelineItems).last;
        expect(answer.role, Role.assistant);
        expect(answer.reasoning?.text, 'hmmmm');
        expect(answer.text, 'the answer');
      },
    );

    test(
      'shows a thinking stub eagerly while prefilling at turn start',
      () async {
        await begin(session);
        expect(hasRunningThinking(session.state), isTrue);
      },
    );

    test(
      'shows a thinking stub while prefilling after a tool result',
      () async {
        await begin(session);
        events
          ..add(started(transcript: handedToRun))
          ..add(
            resultApplied(
              const ToolCallSucceeded(
                callId: 'tc1',
                toolName: 'search',
                content: 'found',
              ),
            ),
          );
        await pump();

        expect(hasRunningThinking(session.state), isTrue);
      },
    );

    test('drops the thinking stub once output streams', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('hello'));
      await pump();

      expect(hasRunningThinking(session.state), isFalse);
    });

    test('a drafted tool call takes the tail from the thinking stub', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('which file?'))
        ..add(text('let me look'))
        ..add(
          AgentToolCallStarted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            name: 'search',
          ),
        );
      await pump();

      final state = session.state as TurnInProgress;
      expect(state.activity, TurnActivity.draftingToolCall);
      expect(hasRunningThinking(state), isFalse);
      expect(rowsOf(state.timelineItems).last.running, isFalse);
      expect(state.timelineItems.last, isA<ToolCallDraftTimelineItem>());
    });

    test('the drafted call gives way to its own row once whole', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentToolCallStarted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            name: 'search',
          ),
        )
        ..add(
          AgentToolCallEmitted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            entryId: asstEntryId,
            blockId: TranscriptBlockId.v7(),
            toolCall: const ToolCallDefault(
              id: 'tc1',
              name: 'search',
              arguments: {},
            ),
          ),
        );
      await pump();

      final state = session.state as TurnInProgress;
      expect(state.activity, TurnActivity.executingTools);
      expect(
        state.timelineItems.whereType<ToolCallDraftTimelineItem>(),
        isEmpty,
      );
      final tool = state.timelineItems.whereType<ToolActivityTimelineItem>();
      expect(tool.single.running, isTrue);
      expect(hasRunningThinking(state), isFalse);
    });

    test('exposes the current turn reasoning as blocks', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('hmm'))
        ..add(reasoning('mm'));
      await pump();

      expect(session.currentTurnReasoning, ['hmmmm']);
    });

    test('a failed compaction leaves the turn untouched', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: const AgentCompactionFailed(
              reason: 'workspaceExhausted',
            ),
          ),
        );
      await pump();

      expect(
        session.state.timelineItems.whereType<CompactionMarkerTimelineItem>(),
        isEmpty,
      );
      expect(session.state, isA<TurnInProgress>());
    });

    test('answers a compaction prompt request with fresh content', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentNeedsCompactionPrompt(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
          ),
        );
      await pump();

      final submitted = verify(
        () => agent.submitCompactionPrompt(captureAny()),
      ).captured.single;
      expect(submitted, same(testCompactionPromptContent));
    });

    test('tells the compaction prompt which jobs are still out', () async {
      const filed = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: primaryAgentSessionId,
          responseId: 'r',
          callId: 'filed',
        ),
        toolName: 'bash',
      );
      const reported = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: primaryAgentSessionId,
          responseId: 'r',
          callId: 'reported',
        ),
        toolName: 'bash',
      );
      const fresh = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: primaryAgentSessionId,
          responseId: 'r',
          callId: 'fresh',
        ),
        toolName: 'bash',
      );
      final history = journal(
        entries: [
          JobRunningInBackgroundEntry(
            id: 'bg-filed',
            timestamp: DateTime.utc(2025),
            job: filed,
          ),
          JobRunningInBackgroundEntry(
            id: 'bg-reported',
            timestamp: DateTime.utc(2025),
            job: reported,
          ),
          JobReportEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            responseId: 2,
            reports: [deliveredReport('reported')],
          ),
        ],
      );
      final promptBuilder = MockCompactionPromptContentBuilder();
      when(
        () => promptBuilder.build(
          runningJobs: any(named: 'runningJobs'),
          runningSubagents: any(named: 'runningSubagents'),
        ),
      ).thenReturn(testCompactionPromptContent);
      const scout = RunningSubagent(name: 'SCOUT', task: 'Reading docs');
      final session = detached(history: history)
        ..attach(
          agent,
          options: const TurnOptions.baseline('baseline prompt'),
          toolDefinitions: toolDefinitions,
          compactionPromptContentBuilder: promptBuilder,
          runningSubagents: const [],
        );
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      session
        ..updateWorkers(const [scout])
        ..noteRunningInBackground(fresh)
        ..updateJobs(const [fresh]);
      events.add(
        AgentNeedsCompactionPrompt(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
        ),
      );
      await pump();

      final asked = verify(
        () => promptBuilder.build(
          runningJobs: captureAny(named: 'runningJobs'),
          runningSubagents: captureAny(named: 'runningSubagents'),
        ),
      ).captured;
      expect(asked, [
        [fresh],
        [scout],
      ]);
      verify(
        () => agent.submitCompactionPrompt(testCompactionPromptContent),
      ).called(1);
    });

    test('a refused compaction releases the waiting runtime', () async {
      when(() => agent.submitCompactionPrompt(any())).thenAnswer(
        (_) async => const SubmitCompactionPromptRejected(
          reason: AgentRuntimeRejectionReason.busy,
        ),
      );
      await begin(session);
      events.add(
        AgentNeedsCompactionPrompt(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
        ),
      );
      await pump();
      expect(session.failure, isNotNull);
      expect(session.busy, isFalse);
      verify(agent.cancel).called(1);
    });

    test(
      'a refused tool reply ends the turn and preserves its result',
      () async {
        when(
          () => agent.submitToolResults(any(), stepId: any(named: 'stepId')),
        ).thenAnswer(
          (_) async => const SubmitToolResultsRejected(
            reason: AgentRuntimeRejectionReason.busy,
          ),
        );
        await begin(session);
        events.add(started(transcript: handedToRun));
        await runTool();
        expect(session.failure, isNotNull);
        expect(session.busy, isFalse);
        verify(agent.cancel).called(1);
        final replies = session.transcript.entries
            .whereType<MessageEntry>()
            .expand((row) => row.entry.toolResponseBlocks);
        expect(replies.single.response.callId, 'tc1');
      },
    );

    test('a changed call at dispatch cannot start the sealed group', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentToolsRequested(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            entry: toolCallTE('original'),
            toolCalls: const [
              ToolCallDefault(id: 'different', name: 'bash', arguments: {}),
            ],
          ),
        );
      await pump();
      expect(session.failure, isNotNull);
      verifyNever(
        () => toolOrchestrator.start(
          any(),
          responseId: any(named: 'responseId'),
          definitions: toolDefinitions,
          maxOutputChars: any(named: 'maxOutputChars'),
        ),
      );
    });

    test('a rejected tool group launches nothing', () async {
      await begin(session);
      events.add(started());
      await pump();
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const WriteConflict());
      await runTool();
      verifyNever(
        () => toolOrchestrator.start(
          any(),
          responseId: any(named: 'responseId'),
          definitions: toolDefinitions,
          maxOutputChars: any(named: 'maxOutputChars'),
        ),
      );
      expect((session.state as ConversationIdle).failure, isNotNull);
    });

    test(
      'a mismatched result cannot enter the next model submission',
      () async {
        await begin(session);
        when(() => toolOrchestrator.answer('tc1')).thenAnswer(
          (_) async => const ToolCallSucceeded(
            callId: 'tc1',
            toolName: 'different',
            content: 'wrong',
          ),
        );
        events.add(started(transcript: handedToRun));
        await runTool();
        verifyNever(
          () => agent.submitToolResults(any(), stepId: any(named: 'stepId')),
        );
        expect((session.state as ConversationIdle).failure, isNotNull);
      },
    );

    test('only an owned request may report progress during its turn', () async {
      final request = _Request();
      when(() => toolOrchestrator.owns(request)).thenReturn(true);
      when(
        () => toolOrchestrator.artifact('tc1'),
      ).thenReturn(const ToolArtifact('/work/output', 3));
      expect(session.ownsRequest(request), isFalse);
      expect(session.acceptsTool('missing'), isFalse);
      final busy = <bool>[];
      final activity = session.activityChanges.listen(
        (_) => busy.add(session.busy),
      );
      addTearDown(activity.cancel);
      final output = <TurnEvent>[];
      final sub = session.turnEvents.listen(output.add);
      addTearDown(sub.cancel);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await runTool();
      expect(session.ownsRequest(request), isTrue);
      progress.add(const TurnToolProgress('tc1', JobProgress('reading')));
      session.cancel();
      await pump();
      progress.add(const TurnToolProgress('tc1', JobProgress('late')));
      await pump();
      expect(session.ownsRequest(request), isFalse);
      expect(busy.first, isTrue);
      expect(busy.last, isFalse);
      expect(
        output.whereType<TurnToolProgress>().single.update.label,
        'reading',
      );
    });

    test(
      'starts a tool only once the group finishes, then joins and submits',
      () async {
        const result = ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'search',
          content: 'found',
        );
        when(
          () => toolOrchestrator.join(any(), aborted: any(named: 'aborted')),
        ).thenAnswer((_) async => [result]);
        when(
          () => toolOrchestrator.answer('tc1'),
        ).thenAnswer((_) async => result);

        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();
        const call = ToolCallDefault(id: 'tc1', name: 'search', arguments: {});
        final entryId = TranscriptEntryId.v7();

        events.add(
          AgentToolCallEmitted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            entryId: entryId,
            blockId: TranscriptBlockId.v7(),
            toolCall: call,
          ),
        );
        await pump();
        verifyNever(
          () => toolOrchestrator.start(
            call,
            responseId: any(named: 'responseId'),
            definitions: toolDefinitions,
            maxOutputChars: any(named: 'maxOutputChars'),
          ),
        );

        events.add(
          AgentToolsRequested(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            entry: TranscriptEntry(
              id: entryId,
              role: Role.assistant,
              blocks: [
                TranscriptToolCallBlock(
                  id: TranscriptBlockId.v7(),
                  stat: BlockStat(
                    startedAt: DateTime.utc(2026),
                    endedAt: DateTime.utc(2026),
                  ),
                  toolCall: call,
                ),
              ],
            ),
            toolCalls: const [call],
          ),
        );
        await pump();

        verify(
          () => toolOrchestrator.start(
            call,
            responseId:
                (session.transcript as AgentJournal).position!.responseId!,
            definitions: toolDefinitions,
            maxOutputChars: any(named: 'maxOutputChars'),
          ),
        ).called(1);

        final replies =
            verify(
                  () => agent.submitToolResults(
                    captureAny(),
                    stepId: any(named: 'stepId'),
                  ),
                ).captured.single
                as List<ToolReply>;
        expect(replies.single.response, result);

        final inProgress = session.state as TurnInProgress;
        final activity = inProgress.timeline.items
            .whereType<ToolActivityTimelineItem>()
            .single;
        expect(activity.toolCall.name, 'search');
        expect(activity.result, isNull);
        expect(activity.running, isTrue);
      },
    );

    test(
      'an applied error result is not surfaced as a separate alert',
      () async {
        await begin(session);
        events
          ..add(started(transcript: handedToRun))
          ..add(
            resultApplied(
              const ToolCallFailed(
                callId: 'tc1',
                toolName: 'search',
                message: 'nope',
              ),
            ),
          );
        await pump();
        events.add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: emptyTranscript(),
          ),
        );
        await pump();

        // The failure lives on the tool result block, not as a floating notice.
        expect(session.timeline.items.whereType<NoticeTimelineItem>(), isEmpty);
      },
    );

    group('backgrounded jobs', () {
      const job = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'tc1',
        ),
        toolName: 'bash',
      );

      test(
        'persists a resume after the tool reply and before the next answer',
        () async {
          final session = live();
          addTearDown(session.dispose);
          await begin(session);
          events.add(started(transcript: handedToRun));
          await runTool();
          session
            ..setLiveModelStatus(modelSnapshot())
            ..recordModelResume(modelSnapshot(phase: ModelCardPhase.ready));
          expect(
            session.timeline.items.whereType<ModelCardTimelineItem>(),
            hasLength(1),
          );
          final answered = ts([
            ...session.transcript.transcript.entries,
            asstTE('answer'),
          ]);
          events.add(
            AgentUpdated(
              timestamp: DateTime.utc(2025),
              agent: agentHandle,
              transcript: answered,
            ),
          );
          await pump();
          final liveItems = session.timeline.items;
          expect(liveItems.whereType<ModelCardTimelineItem>(), hasLength(1));
          expect(
            liveItems.indexWhere((item) => item is ModelCardTimelineItem),
            lessThan(
              liveItems.indexWhere(
                (item) => item is MessageTimelineItem && item.text == 'answer',
              ),
            ),
          );
          events.add(
            AgentCompleted(
              timestamp: DateTime.utc(2025),
              agent: agentHandle,
              transcript: answered,
            ),
          );
          await pump();
          expect(session.transcript.entries.map((e) => e.runtimeType), [
            MessageEntry,
            MessageEntry,
            MessageEntry,
            ModelChangeEntry,
            MessageEntry,
          ]);
        },
      );

      test('files one behind the answer, before the model replies', () async {
        // The row has to land between the tool result and whatever the model
        // says next, or it reads as though the work started afterwards.
        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();

        await runTool();
        session.noteRunningInBackground(job);

        final answered = ts([
          ...session.transcript.transcript.entries,
          asstTE('I started that for you.'),
        ]);
        events.add(
          AgentUpdated(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: answered,
          ),
        );
        await pump();
        final liveItems = session.timeline.items;
        expect(liveItems.whereType<BackgroundJobTimelineItem>(), hasLength(1));
        expect(
          liveItems.indexWhere((item) => item is BackgroundJobTimelineItem),
          lessThan(
            liveItems.indexWhere(
              (item) =>
                  item is MessageTimelineItem &&
                  item.text == 'I started that for you.',
            ),
          ),
        );
        events.add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: answered,
          ),
        );
        await pump();

        final kinds = session.transcript.entries.map((e) => e.runtimeType);
        expect(kinds, [
          MessageEntry, // the question
          MessageEntry, // the call
          MessageEntry, // the result
          JobRunningInBackgroundEntry, // the job it left running
          MessageEntry, // only then, the reply
        ]);
      });

      test('files one from a live turn after the turn it came from', () async {
        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();

        session.noteRunningInBackground(job);

        // Visible at once all the same, without waiting for the turn to end.
        expect(
          session.timeline.items.whereType<BackgroundJobTimelineItem>(),
          hasLength(1),
        );

        events.add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: ts([userTE('q'), asstTE('a')]),
          ),
        );
        await pump();

        expect(session.transcript.entries.map((e) => e.runtimeType), [
          MessageEntry,
          MessageEntry,
          JobRunningInBackgroundEntry,
        ]);
      });

      test('files one announced between turns straight away', () async {
        final session = live();
        addTearDown(session.dispose);

        session.noteRunningInBackground(job);
        await pump();

        expect(
          session.transcript.entries.single,
          isA<JobRunningInBackgroundEntry>(),
        );
        expect(session.timeline.items.single, isA<BackgroundJobTimelineItem>());
      });

      test('keeps one from a turn the runtime refuses to start', () async {
        // A rejection lands after the turn is already open, so a job could in
        // principle be announced into that window. Nothing commits on this
        // path, so the scratch flush is the only thing that would file it.
        late final AgentSession opening;
        when(
          () => agent.run(
            any(),
            config: any(named: 'config'),
            snapshots: any(named: 'snapshots'),
            context: any(named: 'context'),
            goal: any(named: 'goal'),
          ),
        ).thenAnswer((
          _,
        ) async {
          opening.noteRunningInBackground(job);
          return const RunRejected(reason: AgentRuntimeRejectionReason.busy);
        });
        final session = live();
        addTearDown(session.dispose);
        opening = session;

        await begin(session);

        // The message that opened the turn stays, and the job files behind it.
        expect(session.transcript.entries.map((entry) => entry.runtimeType), [
          MessageEntry,
          JobRunningInBackgroundEntry,
        ]);
      });

      test('keeps one from a turn that never commits', () async {
        // A rejected turn files nothing of its own, but the job it started is
        // still out there running.
        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();
        session
          ..noteRunningInBackground(job)
          ..cancel();
        await pump();

        expect(
          session.transcript.entries.whereType<JobRunningInBackgroundEntry>(),
          hasLength(1),
        );
      });
    });

    test('summary deltas stream onto a live compaction marker', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 640))
        ..add(
          AgentSummaryDelta(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            text: 'rolling ',
          ),
        )
        ..add(
          AgentSummaryDelta(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            text: 'memory',
          ),
        );
      await pump();

      final marker = session.state.timelineItems
          .whereType<CompactionMarkerTimelineItem>()
          .single;
      expect(marker.running, isTrue);
      expect(marker.summary, 'rolling memory');
      expect(marker.tokensBefore, 640);
      expect(
        (session.state as TurnInProgress).activity,
        TurnActivity.compacting,
      );
    });

    test('a completed compaction materialises a marker at commit', () async {
      await begin(session, message: 'q');
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 512))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('the summary'),
          ),
        );
      await pump();
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([
            userTE('q'),
            asstTE('a'),
            summaryTE('the summary', tokensBefore: 512),
          ]),
        ),
      );
      await pump();

      final markers = session.state.timelineItems
          .whereType<CompactionMarkerTimelineItem>();
      expect(markers, hasLength(1));
      expect(markers.first.summary, 'the summary');
      expect(markers.first.tokensBefore, 512);
      expect(markers.first.running, isFalse);
    });

    test('a live fold anchors its marker inline', () async {
      await begin(session, message: 'q');
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 512))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('folded'),
          ),
        );
      await pump();
      // The runtime publishes the folded transcript mid-turn: the summary
      // checkpoint sits between the retained turn and the resumed answer, so
      // the locked marker anchors at its fold boundary rather than the tail.
      events.add(
        AgentUpdated(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([
            userTE('q'),
            summaryTE('folded', tokensBefore: 512),
            asstTE('a'),
          ]),
        ),
      );
      await pump();

      final items = session.state.timelineItems;
      final markerAt = items.indexWhere(
        (i) => i is CompactionMarkerTimelineItem,
      );
      final answerAt = items.indexWhere(
        (i) => i is MessageTimelineItem && i.role == Role.assistant,
      );
      expect(markerAt, isNonNegative);
      expect(answerAt, greaterThan(markerAt));
      final marker = items.whereType<CompactionMarkerTimelineItem>().single;
      expect(marker.running, isFalse);
      expect(marker.summary, 'folded');
      expect(marker.tokensBefore, 512);
    });

    test('each compaction keeps its own pre-fold token count', () async {
      await begin(session, message: 'q');
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 3600))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('first'),
          ),
        )
        ..add(compactionStarted(tokensBefore: 1500))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('second'),
          ),
        );
      await pump();
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([
            userTE('q'),
            summaryTE('first', tokensBefore: 3600),
            asstTE('a'),
            summaryTE('second', tokensBefore: 1500),
          ]),
        ),
      );
      await pump();

      final markers = session.state.timelineItems
          .whereType<CompactionMarkerTimelineItem>()
          .toList();
      expect(markers.map((m) => m.summary), ['first', 'second']);
      expect(markers.map((m) => m.tokensBefore), [3600, 1500]);
    });

    test('a refused checkpoint cannot continue the runtime', () async {
      await begin(session);
      final id = TranscriptEntryId.v7();
      when(
        () => agent.acknowledgeCheckpoint(id),
      ).thenAnswer((_) async => false);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCheckpointRequested(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            stepId: id,
          ),
        );
      await pump();
      expect(session.failure?.message, contains('rejected the checkpoint'));
      verify(() => agent.cancel()).called(1);
    });

    test('a displaced checkpoint never authorizes continuation', () async {
      await begin(session);
      final checkpoint = asstTE('partial');
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const WriteConflict());
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCheckpointRequested(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            stepId: checkpoint.id,
            entry: checkpoint,
          ),
        );
      await pump();
      verifyNever(() => agent.acknowledgeCheckpoint(any()));
      verify(() => agent.cancel()).called(1);
    });

    test('a compaction whose checkpoint folds away still persists', () async {
      await begin(session, message: 'q');
      final checkpoint = summaryTE('folded', tokensBefore: 900);
      when(
        () => agent.acknowledgeCheckpoint(checkpoint.id),
      ).thenAnswer((_) async => true);
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 900))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('folded'),
          ),
        )
        ..add(
          AgentCheckpointRequested(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            stepId: checkpoint.id,
            entry: checkpoint,
          ),
        );
      await pump();
      // The final transcript carries no surviving summary checkpoint.
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([userTE('q'), asstTE('a')]),
        ),
      );
      await pump();

      final marker = session.state.timelineItems
          .whereType<CompactionMarkerTimelineItem>()
          .single;
      expect(marker.summary, 'folded');
      expect(marker.tokensBefore, 900);
    });

    test('cancel before adoption drops the un-adopted fold', () async {
      await begin(session, message: 'q');
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 700))
        ..add(
          AgentCompactionCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            outcome: compaction('unadopted'),
          ),
        );
      await pump();

      // A fold not adopted by the runtime must not leave a marker.
      session.cancel();
      await pump();

      expect(
        session.timeline.items.whereType<CompactionMarkerTimelineItem>(),
        isEmpty,
      );
    });

    test('a new session starts without the preceding failure', () async {
      await begin(session, message: 'q');
      events.add(started(transcript: handedToRun));
      await pump();
      events.add(
        AgentFailed(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          reason: AgentRunFailureReason.loopFailed,
          message: 'boom',
        ),
      );
      await pump();
      verify(toolOrchestrator.abortTurn).called(1);
      expect((session.state as ConversationIdle).failure, isNotNull);

      await session.dispose();
      session = live();

      expect((session.state as ConversationIdle).failure, isNull);
    });

    test('completing the turn commits messages and idles', () async {
      await begin(session, message: 'question');
      events
        ..add(started(transcript: handedToRun))
        ..add(text('answer'));
      await pump();
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([userTE('question'), asstTE('answer')]),
        ),
      );
      await pump();

      expect(session.state, isA<ConversationIdle>());
      expect(session.conversationPhase, ConversationPhase.idle);
      final user = rows(session).firstWhere((m) => m.role == Role.user);
      final assistant = rows(
        session,
      ).firstWhere((m) => m.role == Role.assistant);
      expect(user.text, 'question');
      expect(assistant.text, 'answer');
      // Once for the message that opened the turn, once for what it produced.
      verify(() => store.commit(any())).called(2);
    });

    test('a failed turn surfaces a typed failure and idles', () async {
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      events.add(
        AgentFailed(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          reason: AgentRunFailureReason.loopFailed,
          message: 'boom',
        ),
      );
      await pump();

      final state = session.state as ConversationIdle;
      expect(state.failure?.reason, AgentRunFailureReason.loopFailed);
      expect(state.failure?.message, 'boom');
    });

    test('a failed turn commits line-split blocks', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('one\ntwo'));
      await pump();
      events.add(
        AgentFailed(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          reason: AgentRunFailureReason.loopFailed,
          message: 'boom',
        ),
      );
      await pump();

      final blocks = committedAssistant(
        session,
      ).blocks.whereType<TranscriptParagraphBlock>().toList();
      expect(blocks.map((b) => b.text), ['one\n', 'two']);
    });

    test('an unsolicited cancel commits the partial turn', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('partial'));
      await pump();
      events.add(
        AgentCancelled(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([userTE('hello'), asstTE('partial')]),
        ),
      );
      await pump();

      expect(session.state, isA<ConversationIdle>());
      expect(
        rows(session).where((m) => m.role == Role.assistant).single.text,
        'partial',
      );
    });

    test('events after the turn settles are ignored', () async {
      await begin(session);
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([userTE('hello'), asstTE('done')]),
        ),
      );
      await pump();
      final committed = session.timeline.items.length;

      events.add(text('ghost'));
      await pump();

      expect(session.timeline.items, hasLength(committed));
    });
  });

  group('headline', () {
    AgentMessage told(MessageBody body) =>
        AgentMessage(from: 'primary', name: primaryAgentName, body: body);

    test('is null before anything is said', () {
      final session = live();
      addTearDown(session.dispose);

      expect(session.headline, isNull);
    });

    test('reports only distinct changes from the observed snapshot', () async {
      final session = live();
      addTearDown(session.dispose);
      final changes = <String?>[];
      final sub = session.headlines.listen(changes.add);
      addTearDown(sub.cancel);
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('Looking'))
        ..add(text(' '))
        ..add(text('around'));
      await pump();
      expect(changes, ['Looking', 'Looking around']);
      expect(session.snapshot.value.headline, changes.last);
    });

    test('reads what the agent was told until it says anything', () async {
      final session = live();
      addTearDown(session.dispose);

      await session.acceptMessage(
        told(const TextBody('  Find the\nflaky test.  ')),
      );
      await pump();

      expect(session.headline, 'Find the flaky test.');
    });

    test('skips a message with no words in it', () async {
      final session = live();
      addTearDown(session.dispose);

      await session.acceptMessage(told(const SettledBody(RunStopped())));
      await pump();

      expect(session.headline, isNull);
    });

    test("never reads the user's own words", () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session, message: 'do the thing');

      expect(session.headline, isNull);
    });

    test('follows the live turn, its latest thought then its words', () async {
      final session = live();
      addTearDown(session.dispose);
      await session.acceptMessage(told(const TextBody('Find the flaky test.')));
      await pump();
      events.add(started(transcript: handedToRun));
      await pump();
      expect(session.headline, 'Find the flaky test.');

      events.add(reasoning('checking the clock'));
      await pump();
      expect(session.headline, 'checking the clock');

      events.add(text('It is the clock test.'));
      await pump();
      expect(session.headline, 'It is the clock test.');
    });

    test("keeps the final answer's opening once the turn is over", () async {
      final session = live();
      addTearDown(session.dispose);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await runTool();
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([
            ...session.transcript.transcript.entries,
            asstTE('All green now.'),
          ]),
        ),
      );
      await pump();

      expect(session.headline, 'All green now.');
    });
  });

  group('live reasoning snippet + prefill', () {
    late AgentSession session;

    setUp(() => session = live());
    tearDown(() => session.dispose());

    test('surfaces the latest reasoning block as a one-line snippet', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('thinking about cows'));
      await pump();

      final state = session.state;
      expect(state, isA<TurnInProgress>());
      expect((state as TurnInProgress).reasoningSnippet, 'thinking about cows');
    });

    test('collapses runs of whitespace in the snippet', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('lots   of\t\tspace'));
      await pump();

      expect(
        (session.state as TurnInProgress).reasoningSnippet,
        'lots of space',
      );
    });

    test('elides an overlong reasoning snippet', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('x' * 200));
      await pump();

      final snippet = (session.state as TurnInProgress).reasoningSnippet!;
      expect(snippet.length, 121);
      expect(snippet.codeUnitAt(snippet.length - 1), 0x2026);
    });

    test('elides a long many-line block after collapsing it', () async {
      final words = [for (var index = 0; index < 60; index++) 'cow$index'];
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('\n  ${words.join(' \n\t ')}  \n'));
      await pump();

      expect(
        (session.state as TurnInProgress).reasoningSnippet,
        '${words.join(' ').substring(0, 120)}…',
      );
    });

    test('keeps a snippet that lands exactly on the limit whole', () async {
      final exact = '${'a' * 59} ${'b' * 60}';
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('  $exact  '));
      await pump();

      expect((session.state as TurnInProgress).reasoningSnippet, exact);
    });

    test('has no snippet while reasoning is only whitespace', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning(' \n\t '));
      await pump();

      expect((session.state as TurnInProgress).reasoningSnippet, isNull);
    });

    test('has no snippet before any reasoning streams', () async {
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      expect((session.state as TurnInProgress).reasoningSnippet, isNull);
    });

    test(
      'surfaces prefill progress on the live pending-response row',
      () async {
        await begin(session);
        events.add(prefill(completed: 30, total: 120));
        await pump();

        expect(_prefillFraction(session), closeTo(0.25, 1e-9));
      },
    );

    test('shows the encoding phase even when row counts stay fixed', () async {
      await begin(session);
      for (final stage in ImageStage.values) {
        events.add(
          AgentPrefillProgress(
            timestamp: DateTime.utc(2026),
            agent: agentHandle,
            completed: 2,
            total: 80,
            imageStage: stage,
          ),
        );
        await pump();
        final row = session.state.timelineItems
            .whereType<ReasoningStubTimelineItem>()
            .last;
        expect(row.imageStage, stage);
        expect(row.prefillFraction, isNull);
      }
    });

    test('clears the prefill fraction once the prompt is caught up', () async {
      await begin(session);
      events
        ..add(prefill(completed: 60, total: 120))
        ..add(prefill(completed: 120, total: 120));
      await pump();

      expect(_prefillFraction(session), isNull);
    });

    test('ignores an empty prefill total', () async {
      await begin(session);
      events.add(prefill(completed: 0, total: 0));
      await pump();

      expect(_prefillFraction(session), isNull);
    });

    test('drops the prefill bar the moment the model streams', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(prefill(completed: 30, total: 120))
        ..add(text('hi'));
      await pump();

      // Prefill and streaming are mutually exclusive: the first token means
      // reprocessing is done, so the bar clears even without a terminal
      // full-prefill signal.
      expect(_prefillFraction(session), isNull);
    });

    test('a streaming summary clears the compaction prefill bar', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(compactionStarted(tokensBefore: 640))
        ..add(prefill(completed: 30, total: 120))
        ..add(
          AgentSummaryDelta(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            text: 'rolling',
          ),
        );
      await pump();

      final marker = session.state.timelineItems
          .whereType<CompactionMarkerTimelineItem>()
          .single;
      expect(marker.running, isTrue);
      expect(marker.summary, 'rolling');
    });

    test('does not re-emit when the prefill fraction is unchanged', () async {
      await begin(session);
      final emissions = <ConversationState>[];
      final sub = session.stream.listen(emissions.add);

      events
        ..add(prefill(completed: 30, total: 120))
        ..add(prefill(completed: 30, total: 120));
      await pump();

      expect(emissions, hasLength(1));
      await sub.cancel();
    });
  });

  // The regression this redesign exists to kill: turn N+1 must seed the agent
  // with turn N's *authoritative* entries unchanged, not a reconstruction, or
  // the prefix diverges near position 0 and the whole KV cache is thrown away.
  group('prefix-cache stability', () {
    test('turn two reuses turn one committed entries verbatim', () async {
      final session = live();
      addTearDown(session.dispose);
      final t1Asst = asstTE('a1');

      await begin(session, message: 'q1');
      final t1User = handedToRun!.entries.single;
      events.add(
        AgentCompleted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: ts([t1User, t1Asst]),
        ),
      );
      await pump();

      await begin(session, message: 'q2');

      final sent = verify(
        () => agent.run(
          captureAny(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).captured.cast<Transcript>();

      expect(sent, hasLength(2));
      final turnTwo = sent[1];
      expect(turnTwo.entries, hasLength(3));
      expect(turnTwo.entries[0], t1User);
      expect(turnTwo.entries[1], t1Asst);
      expect(turnTwo.entries[2].role, Role.user);
      expect(
        (turnTwo.entries[2].blocks.single as TranscriptParagraphBlock).text,
        'q2',
      );
    });
  });

  group('cancel', () {
    late AgentSession session;

    setUp(() => session = live());
    tearDown(() => session.dispose());

    test('idles after cancelling the active turn', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half'));
      await pump();

      session.cancel();
      await pump();

      verify(() => agent.cancel()).called(1);
      expect(session.state, isA<ConversationIdle>());
      expect(session.conversationPhase, ConversationPhase.idle);
    });

    test('stops the tool work the turn had running', () async {
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      session.cancel();

      verify(toolOrchestrator.abortTurn).called(1);
    });

    test('leaves tool work alone when the turn completes', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          AgentCompleted(
            timestamp: DateTime.utc(2025),
            agent: agentHandle,
            transcript: emptyTranscript(),
          ),
        );
      await pump();

      verifyNever(toolOrchestrator.abortTurn);
    });

    test('a later AgentCancelled does not double-commit', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half'));
      await pump();
      session.cancel();
      await pump();
      final committed = session.timeline.items.length;

      events.add(
        AgentCancelled(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          transcript: emptyTranscript(),
        ),
      );
      await pump();

      expect(session.timeline.items, hasLength(committed));
    });

    test('is a no-op when no turn is active', () {
      session.cancel();
      verifyNever(() => agent.cancel());
    });

    test('a second cancel while the first settles is a no-op', () async {
      final cancelled = Completer<CancelResult>();
      when(agent.cancel).thenAnswer((_) => cancelled.future);
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      session
        ..cancel()
        ..cancel();
      cancelled.complete(const CancelAccepted());
      await pump();
      verify(() => agent.cancel()).called(1);
      expect(session.conversationPhase, ConversationPhase.idle);
    });

    test('does not commit a tool-failure notice when cancelling', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(
          resultApplied(
            const ToolCallFailed(
              callId: 'tc1',
              toolName: 'search',
              message: 'nope',
            ),
          ),
        );
      await pump();

      session.cancel();

      // A tool failure is not turned into a committed notice.
      expect(session.timeline.items.whereType<NoticeTimelineItem>(), isEmpty);
    });

    test('commits line-split paragraph blocks with the mirror stat', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('line one\nline '))
        ..add(text('two'));
      await pump();

      session.cancel();
      await pump();

      final blocks = committedAssistant(
        session,
      ).blocks.whereType<TranscriptParagraphBlock>().toList();
      expect(blocks.map((b) => b.text), ['line one\n', 'line two']);
      for (final block in blocks) {
        expect(block.stat?.startedAt, DateTime.utc(2025));
        expect(block.stat?.endedAt, DateTime.utc(2025));
        expect(block.stat?.tokenCount, isNull);
      }
    });

    test('commits line-split reasoning blocks with the mirror stat', () async {
      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(reasoning('think a\nthink b'));
      await pump();

      session.cancel();
      await pump();

      final blocks = committedAssistant(
        session,
      ).blocks.whereType<TranscriptReasoningBlock>().toList();
      expect(blocks.map((b) => b.text), ['think a\n', 'think b']);
      for (final block in blocks) {
        expect(block.stat?.startedAt, DateTime.utc(2025));
        expect(block.stat?.endedAt, DateTime.utc(2025));
        expect(block.stat?.tokenCount, isNull);
      }
    });

    Future<void> emitToolCall(String id) async {
      events.add(
        AgentToolCallEmitted(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          entryId: TranscriptEntryId.v7(),
          blockId: TranscriptBlockId.v7(),
          toolCall: ToolCallDefault(
            id: id,
            name: 'search',
            arguments: const {},
          ),
        ),
      );
      await pump();
    }

    test(
      'answers each unfinished call once before reporting cancellation',
      () async {
        final output = <TurnEvent>[];
        final subscription = session.turnEvents.listen(output.add);
        addTearDown(subscription.cancel);
        await begin(session);
        events.add(started(transcript: handedToRun));
        await pump();
        await emitToolCall('tc1');
        await emitToolCall('tc2');

        session.cancel();
        await pump();

        final blocks = session.transcript.transcript.entries
            .expand((entry) => entry.blocks)
            .toList();
        final callIds = {
          for (final b in blocks)
            if (b is TranscriptToolCallBlock) b.toolCall.id,
        };
        final resultsById = {
          for (final b in blocks)
            if (b is TranscriptToolCallResponseBlock)
              b.response.callId: b.response,
        };
        expect(callIds, {'tc1', 'tc2'});
        expect(
          resultsById.keys,
          containsAll(callIds),
          reason: 'every committed tool_use must be answered by a tool_result',
        );
        expect(resultsById.values, everyElement(isA<ToolCallCanceled>()));
        expect(output, [
          isA<TurnCall>(),
          isA<TurnCall>(),
          for (final id in ['tc1', 'tc2'])
            isA<TurnReply>().having(
              (e) => e.response,
              'reply',
              resultsById[id],
            ),
          isA<TurnStopped>(),
        ]);
      },
    );

    test('feeds the next turn a well-formed transcript', () async {
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();
      await emitToolCall('tc1');

      session.cancel();
      await pump();

      await begin(session, message: 'again');

      final transcript =
          verify(
                () => agent.run(
                  captureAny(),
                  config: any(named: 'config'),
                  snapshots: any(named: 'snapshots'),
                  context: any(named: 'context'),
                  goal: any(named: 'goal'),
                ),
              ).captured.last
              as Transcript;
      final blocks = transcript.entries.expand((entry) => entry.blocks);
      final callIds = {
        for (final b in blocks)
          if (b is TranscriptToolCallBlock) b.toolCall.id,
      };
      final resultIds = {
        for (final b in transcript.entries.expand((entry) => entry.blocks))
          if (b is TranscriptToolCallResponseBlock) b.response.callId,
      };
      expect(resultIds, containsAll(callIds));
    });

    test('the next turn waits for cancellation to settle', () async {
      final gate = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => gate.future);

      await begin(session);
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half'));
      await pump();

      session.cancel();
      await pump();
      // First turn's run is the only one so far; drain that expectation.
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);

      // A new turn is requested while the cancellation is still in flight.
      final next = begin(session, message: 'again');
      await pump();
      verifyNever(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      );

      gate.complete(const CancelAccepted());
      await next;
      await pump();
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      ).called(1);
    });
  });

  group('model status + change', () {
    late AgentSession session;

    setUp(() => session = live());
    tearDown(() => session.dispose());

    test('prompt readiness follows the initial model save', () async {
      final saved = Completer<CommitResult>();
      when(() => store.commit(any())).thenAnswer((_) => saved.future);
      session.recordModelChange(modelSnapshot(phase: ModelCardPhase.ready));
      final ready = session.promptReady;
      expect(session.prompt('early', options), isA<PromptRejected>());
      saved.complete(const Committed());
      expect(await ready, isTrue);
      expect(await session.promptReady, isTrue);
    });

    test('a failed initial save releases the readiness wait', () async {
      final history = journal();
      final owner = live(history: history);
      addTearDown(owner.dispose);
      when(() => store.commit(any())).thenAnswer(
        (_) async => const RolledBack('full'),
      );
      owner.recordModelChange(modelSnapshot(phase: ModelCardPhase.ready));
      expect(await owner.promptReady, isFalse);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await history.retryPending(), isTrue);
      expect(await owner.promptReady, isTrue);
    });

    test('setLiveModelStatus projects a live status row, no persist', () {
      session.setLiveModelStatus(modelSnapshot());

      final state = session.state as ConversationIdle;
      expect(
        state.timelineItems.whereType<ModelCardTimelineItem>(),
        hasLength(1),
      );
      verifyNever(() => store.commit(any()));
    });

    test('setLiveModelStatus(null) clears the live status row', () {
      session
        ..setLiveModelStatus(modelSnapshot())
        ..setLiveModelStatus(null);

      expect(
        session.timeline.items.whereType<ModelCardTimelineItem>(),
        isEmpty,
      );
    });

    test(
      'recordModelChange persists a model card and clears live status',
      () async {
        session
          ..setLiveModelStatus(modelSnapshot())
          ..recordModelChange(modelSnapshot(phase: ModelCardPhase.ready));
        await pump();

        expect(
          session.timeline.items.whereType<ModelCardTimelineItem>(),
          hasLength(1),
        );
        verify(() => store.commit(any())).called(1);
      },
    );

    test('consecutive resumes survive the next model selection', () async {
      final card = modelSnapshot(phase: ModelCardPhase.ready);
      session
        ..recordModelResume(card)
        ..recordModelResume(card)
        ..recordModelChange(card);
      await pump();
      expect(
        session.transcript.entries.whereType<ModelChangeEntry>().map(
          (e) => e.resumed,
        ),
        [true, true, false],
      );
    });

    test('recordModelChange replaces a card already at the tail', () async {
      session
        ..recordModelChange(modelSnapshot(phase: ModelCardPhase.ready))
        ..recordModelChange(modelSnapshot(phase: ModelCardPhase.ready));
      await pump();

      expect(
        session.transcript.entries.whereType<ModelChangeEntry>(),
        hasLength(1),
      );
      // Back-to-back changes settle into the one write that records them.
      verify(() => store.commit(any())).called(1);
    });
  });

  group('surviving the end of a session', () {
    test(
      'the message that opens a turn is saved before the agent runs',
      () async {
        final session = live();
        addTearDown(session.dispose);

        final gate = Completer<CommitResult>();
        when(() => store.commit(any())).thenAnswer((_) => gate.future);
        addTearDown(() {
          if (!gate.isCompleted) gate.complete(const Committed());
        });
        final admitted = session.submitInput('will it survive', options);
        await pump();
        expect(handedToRun, isNull);
        expect(session.transcript.entries, isEmpty);
        gate.complete(const Committed());
        expect(await admitted, isTrue);
        expect(textOf(handedToRun!.entries.single), 'will it survive');

        expect(
          committedEntries(store)
              .whereType<MessageEntry>()
              .single
              .entry
              .blocks
              .whereType<TranscriptParagraphBlock>()
              .single
              .text,
          'will it survive',
        );
      },
    );

    test(
      'the opening message shows in the timeline while the turn runs',
      () async {
        final session = live();
        addTearDown(session.dispose);

        await begin(session, message: 'asked');

        expect(session.conversationPhase, ConversationPhase.turnInFlight);
        expect(rows(session).single.text, 'asked');
      },
    );

    test('disposing mid-turn commits what the turn produced', () async {
      final session = live();
      await begin(session, message: 'asked');
      events
        ..add(started(transcript: handedToRun))
        ..add(text('half an ans'));
      await pump();

      await session.dispose();

      final texts = committedEntries(store).whereType<MessageEntry>().map(
        (entry) => entry.entry.blocks
            .whereType<TranscriptParagraphBlock>()
            .map((block) => block.text)
            .join(),
      );
      expect(texts, ['asked', 'half an ans']);
    });

    test('disposing mid-turn stops the agent and the tools', () async {
      final session = live();
      await begin(session);
      events.add(started(transcript: handedToRun));
      await pump();

      await session.dispose();

      verify(agent.cancel).called(1);
      verify(toolOrchestrator.abortTurn).called(1);
    });

    test('dispose does not complete until the history is written', () async {
      final written = Completer<void>();
      var landed = false;
      when(() => store.commit(any())).thenAnswer((_) async {
        await written.future;
        landed = true;
        return const Committed();
      });

      final session = live();
      await begin(session, message: 'asked');

      final disposed = session.dispose().then((_) => expect(landed, isTrue));
      written.complete();
      await disposed;
    });
  });

  test('a quit preserves the interrupted answer on a fresh open', () async {
    final state = journal();
    final session = live(history: state);
    await begin(session, message: 'what happened here');
    events
      ..add(started(transcript: handedToRun))
      ..add(text('It looks like'));
    await pump();
    await session.dispose();
    final restored = openTestSession(
      MockConversationStore(),
      initial: state.selected.value,
    );
    final rows = restored.history(primaryAgentSessionId)!.entries;
    expect(rows.whereType<MessageEntry>().map((row) => textOf(row.entry)), [
      'what happened here',
      'It looks like',
    ]);
  });

  group('persistence + dispose', () {
    test(
      'a rejected turn write keeps the draft without invoking the model',
      () async {
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const RolledBack('disk full'));

        final session = live();
        addTearDown(session.dispose);
        await begin(session);
        expect(session.followUps.state.draft, 'hello');
        expect(handedToRun, isNull);
        expect(session.transcript.entries, isEmpty);
        verify(() => store.commit(any())).called(1);
        expect(session.state, isA<ConversationIdle>());
      },
    );

    test('dispose is idempotent', () async {
      final session = live();
      await session.dispose();
      await session.dispose();
    });
  });
}

/// The prefill fraction currently hosted on a live row, or null if none.
double? _prefillFraction(AgentSession session) => session.state.timelineItems
    .whereType<ReasoningStubTimelineItem>()
    .map((row) => row.prefillFraction)
    .firstWhere((fraction) => fraction != null, orElse: () => null);
