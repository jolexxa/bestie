import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        AgentRunFailureReason,
        AgentRuntime,
        AgentRuntimeRejectionReason,
        ContextPoolSnapshot,
        InterruptionAccepted,
        SamplingOptions;
import 'package:agentic_session/agentic_session.dart'
    show PositionChanged, RewindDraft;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_repository/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_worker_pool/tool_worker_pool.dart';

import '../helpers/platform.dart';
import '../helpers/sound_effects.dart';

class _Speech extends Mock implements SpeechSession {}

class _SpeechRepository extends Mock implements SpeechRepository {}

class _Downloads extends Mock implements AssetDownloadRepository {}

class _Workers extends Mock implements ToolWorkerPool {}

class _Paths extends Mock implements WorkspacePaths {}

class _Sandboxes extends Mock implements SandboxRepository {}

class _Sandbox extends Fake implements Sandbox {}

class _Files extends Mock implements FsTools {}

class _MockProviderRepository extends Mock implements ProviderRepository {}

class _MockAgentRepository extends Mock implements AgentRepository {}

class _Replacement extends Mock implements SessionReplacement {}

const _target = RewindTarget(
  sessionId: '101',
  openId: 'open',
  admissionId: 'input',
  responseId: 'response',
  entryId: 'entry',
);

final _rewound = Rewound(
  RewindDraft(
    id: 'saved',
    original: PositionChanged(
      id: _target.admissionId,
      agentId: primaryAgentSessionId,
      previousId: null,
    ),
  ),
  const {},
);

class _MockAgentSession extends Mock implements AgentSession {}

class _MockAgentRuntime extends Mock implements AgentRuntime {}

class _FakeAgentRuntime extends Fake implements AgentRuntime {}

const _idle = ConversationIdle(
  timeline: ConversationTimeline.empty,
  conversationPhase: ConversationPhase.idle,
);

extension on Command {
  CommandFlow get flow => body as CommandFlow;
}

const _identity = '\n\nYour model is "openrouter:openai/gpt-4o-mini".';
const _systemPrompt = 'prompt [dyn]$_identity';

class _Dispatch extends Mock implements ToolDispatch {}

void main() {
  test('agent history preserves the action and expires routing fields', () {
    for (final definition in [
      agentReadDefinition,
      agentMessageDefinition,
      agentEndDefinition,
      agentWatchDefinition,
    ]) {
      final call = ToolCallDefault(
        id: 'request',
        name: definition.name,
        arguments: {
          'target': 'route',
          if (definition == agentReadDefinition) 'after': 'page',
          if (definition == agentWatchDefinition) 'cancel': 'subscription',
          if (definition == agentMessageDefinition) 'text': 'hello',
        },
      );
      final history = definition.historical(call);
      expect(history.id, call.id);
      expect(history.name, call.name);
      expect(history.arguments, {
        for (final key in call.arguments.keys)
          key: key == 'text' ? 'hello' : '[expired]',
      });
      expect(call.arguments['target'], 'route');
    }
  });

  final permit = _Dispatch();
  setUpAll(() {
    registerSoundFallbacks();
    registerFallbackValue(_FakeAgentRuntime());
    registerFallbackValue(
      ToolCallInvocation(
        identity: const ToolCallIdentity(
          conversationId: 'c-1',
          agentId: primaryAgentSessionId,
          responseId: 'r',
          callId: 'c',
        ),
        toolName: 'tool',
        arguments: {},
        outputPath: 'outputs/c',
        maxOutputChars: 1000,
      ),
    );
    registerFallbackValue(const TextBody(''));
    registerFallbackValue(
      const ToolCallIdentity(
        conversationId: 'conversation-1',
        agentId: primaryAgentSessionId,
        responseId: 'r',
        callId: 'c',
      ),
    );
    registerFallbackValue(const SamplingOptions(seed: 0));
    registerFallbackValue(const TurnOptions.baseline(''));
    registerFallbackValue(
      const AgentConfiguration(
        compactionRatio: defaultCompactionRatio,
        maxToolCallCharacters: defaultMaxToolCallCharacters,
      ),
    );
    registerFallbackValue(
      const ModelSnapshot.remote(
        modelId: 'x',
        displayName: 'x',
        contextSize: 1,
        provider: 'x',
      ),
    );
  });

  group('ChatStrings', () {
    test('formats parameterized strings', () {
      expect(
        ChatStrings.workingDirectoryChanged('/a', '/b'),
        'This conversation started in /a; tools now run in /b.',
      );
    });
  });

  group('AgentsUseCase', () {
    final workers = _Workers();
    final paths = _Paths();
    final sandboxes = _Sandboxes();
    late _MockProviderRepository providers;
    late _MockAgentRepository agents;
    late _Replacement replacement;
    late BehaviorSubject<bool> needsSave;
    late BehaviorSubject<AgentSnapshot> snapshots;
    late BehaviorSubject<bool> availability;

    AgentAvailable snapshot({
      String id = primaryAgentSessionId,
      String openId = 'open',
      ConversationState conversation = _idle,
      FollowUpQueueState queue = FollowUpQueueState.empty,
      ComposerDraft? draft,
    }) => AgentAvailable(
      openId: openId,
      agentId: id,
      committed: _transcript(),
      positionId: null,
      conversation: conversation,
      followUps: queue,
      draft: draft,
    );

    BehaviorSubject<AgentSnapshot> observe(AgentSnapshot value) {
      final stream = BehaviorSubject<AgentSnapshot>.seeded(value);
      when(
        () => agents.observe(value.agentId),
      ).thenAnswer((_) => stream.stream);
      addTearDown(stream.close);
      return stream;
    }

    late _MockAgentSession session;
    late FollowUpQueue followUps;
    late BehaviorSubject<ApprovalRequest?> approvals;
    late FakeConfigRepository config;
    late ChatConfigKeys configKeys;
    late AgentsUseCase useCase;
    late StreamController<ConversationState> convController;
    late StreamController<RuntimeRelease> reloadsStartingController;
    late StreamController<ContextPoolSnapshot> poolController;
    late StreamController<List<SubagentSummary>> subagentsController;
    late StreamController<ModelResume> resumes;
    late StreamController<ProviderStatus> statusController;

    ProviderStatusReady stubReadyPrimary({
      bool supportsReasoning = false,
      String? defaultEffort,
    }) {
      final ready = _ready(
        supportsReasoning: supportsReasoning,
        defaultEffort: defaultEffort,
      );
      when(() => providers.status).thenReturn(ready);
      return ready;
    }

    setUp(() {
      providers = _MockProviderRepository();
      agents = _MockAgentRepository();
      session = _MockAgentSession();
      followUps = FollowUpQueue();
      approvals = BehaviorSubject.seeded(null);
      configKeys = _testConfigKeys();
      config = FakeConfigRepository();
      convController = StreamController<ConversationState>.broadcast();
      reloadsStartingController = StreamController<RuntimeRelease>.broadcast();
      poolController = StreamController<ContextPoolSnapshot>.broadcast();
      subagentsController = StreamController<List<SubagentSummary>>.broadcast();
      statusController = StreamController<ProviderStatus>.broadcast();

      when(() => agents.primary).thenReturn(session);
      when(
        () => agents.capabilitiesOf(primaryAgentSessionId),
      ).thenReturn(SessionCapabilities.primary);
      when(
        () => agents.closeVoice(releasing: any(named: 'releasing')),
      ).thenAnswer((_) async {});
      when(() => agents.allowsTool(any())).thenReturn(true);
      when(() => agents.hasOutstandingWork).thenReturn(false);
      when(() => agents.submitTo(any(), any())).thenReturn(false);
      when(() => agents.sessionFor(any())).thenReturn(null);
      when(() => agents.sessionFor(primaryAgentSessionId)).thenReturn(session);
      when(() => agents.workingDirectory).thenReturn('/work');
      when(() => agents.subagents).thenReturn(const []);
      when(
        () => agents.subagentsStream,
      ).thenAnswer((_) => subagentsController.stream);
      when(() => agents.poolStream).thenAnswer((_) => poolController.stream);
      when(() => agents.statsFor(any())).thenReturn(null);
      replacement = _Replacement();
      when(() => agents.openId).thenReturn('open');
      needsSave = BehaviorSubject.seeded(false);
      when(() => agents.observe(any())).thenAnswer((call) {
        final id = call.positionalArguments.single as AgentSessionId;
        return BehaviorSubject<AgentSnapshot>.seeded(
          AgentUnavailable(
            openId: 'open',
            agentId: id,
          ),
        );
      });
      availability = BehaviorSubject.seeded(true);
      addTearDown(availability.close);
      when(
        () => agents.modelSwitchAvailability,
      ).thenAnswer((_) => availability.stream);
      snapshots = observe(snapshot());
      when(() => agents.needsSave).thenAnswer((_) => needsSave.stream);
      when(() => agents.submit(any(), any())).thenAnswer((_) async => true);
      when(() => agents.rewindTargets).thenReturn(const [_target]);
      when(
        () => replacement.clear('open'),
      ).thenAnswer((_) async => const ConversationLoaded());
      when(
        () => agents.bindRuntime(
          any(),
          contextSize: any(named: 'contextSize'),
          systemPrompt: any(named: 'systemPrompt'),
          modelIdentity: any(named: 'modelIdentity'),
        ),
      ).thenAnswer((_) async => const RuntimeBound());

      when(() => session.stream).thenAnswer((_) => convController.stream);
      when(() => session.state).thenReturn(_idle);
      when(() => session.failure).thenReturn(null);
      when(() => session.conversationPhase).thenReturn(ConversationPhase.idle);
      when(() => session.canRunTurns).thenReturn(true);
      when(() => session.transcript).thenReturn(_transcript());
      when(() => session.addNotice(any())).thenReturn(null);
      when(() => session.recordModelChange(any())).thenReturn(null);
      when(() => session.cancel()).thenReturn(null);
      when(() => session.submit(any())).thenReturn(true);
      when(() => session.followUps).thenReturn(followUps);

      when(
        () => providers.reloadsStarting,
      ).thenAnswer((_) => reloadsStartingController.stream);
      when(
        () => providers.statusStream,
      ).thenAnswer((_) => statusController.stream);
      when(
        () => providers.status,
      ).thenReturn(const ProviderStatusUnconfigured());

      resumes = StreamController<ModelResume>.broadcast(sync: true);
      useCase = AgentsUseCase(
        replacement: replacement,
        voice: const VoiceSupport.headless(),
        approvals: approvals.stream,
        resumes: resumes.stream,
        workers: workers,
        workspacePaths: paths,
        sandboxes: sandboxes,
        providerRepository: providers,
        agentRepository: agents,
        config: config,
        configKeys: configKeys,
        dynamicSystemPrompt: ' [dyn]',
        paths: linuxPlatform.paths,
      );
      stubReadyPrimary();
    });

    tearDown(() async {
      await useCase.dispose();
      await needsSave.close();
      await approvals.close();
      await followUps.dispose();
      await convController.close();
      await reloadsStartingController.close();
      await poolController.close();
      await subagentsController.close();
      await resumes.close();
      await statusController.close();
      await config.dispose();
    });

    group('loading card', () {
      const model = ProviderModelRef(
        providerId: 'local',
        modelId: 'qwen3-8b',
      );

      setUp(
        () => when(() => session.setLiveModelStatus(any())).thenReturn(null),
      );

      test('shows each local resume without reattaching the provider', () {
        resumes.add(const ModelResumeStarted(1));
        verifyNever(() => session.setLiveModelStatus(any()));
        when(
          () => providers.status,
        ).thenReturn(_ready(supportsReasoning: false, providerId: 'local'));
        resumes
          ..add(const ModelResumeStarted(2))
          ..add(const ModelResumeFinished(2, GpuReleased()));
        verify(
          () => session.setLiveModelStatus(
            any(
              that: isA<ModelSnapshot>().having(
                (s) => s.phase,
                'phase',
                ModelCardPhase.loading,
              ),
            ),
          ),
        ).called(1);
        verify(() => session.recordModelResume(any())).called(1);
        resumes
          ..add(const ModelResumeStarted(3))
          ..add(const ModelResumeFinished(3, GpuReleaseFailed('memory')));
        verify(() => session.setLiveModelStatus(null)).called(1);
        verify(
          () => session.addNotice(any(that: contains('memory'))),
        ).called(1);
      });

      test('shows the model loading while its provider loads it', () async {
        statusController.add(
          const ProviderStatusConnecting(
            model: model,
            loading: LoadingModel(
              name: 'Qwen 3 8B',
              providerName: 'Local models',
              contextWindow: 40960,
              progress: ProviderModelLoading(0.62),
            ),
          ),
        );
        await pumpEventQueue();

        verify(
          () => session.setLiveModelStatus(
            const ModelSnapshot(
              modelId: 'qwen3-8b',
              displayName: 'Qwen 3 8B',
              contextSize: 40960,
              provider: 'Local models',
              phase: ModelCardPhase.loading,
              progress: 0.62,
            ),
          ),
        ).called(1);
      });

      test('shows nothing before progress or once the model is up', () async {
        statusController
          ..add(const ProviderStatusConnecting(model: model))
          ..add(_ready(supportsReasoning: false));
        await pumpEventQueue();

        verify(() => session.setLiveModelStatus(null)).called(2);
      });
    });

    group('agent configuration', () {
      test('hands the repository the configured values on construction', () {
        final pushed =
            verify(
                  () => agents.configuration = captureAny(),
                ).captured.last
                as AgentConfiguration;

        expect(pushed.compactionRatio, defaultCompactionRatio);
        expect(pushed.maxToolCallCharacters, defaultMaxToolCallCharacters);
      });

      test('re-pushes whenever configuration changes', () async {
        config.setAll({
          'memory.compaction_ratio': 0.5,
          'tools.max_call_characters': 900,
        });
        await Future<void>.delayed(Duration.zero);

        final pushed =
            verify(
                  () => agents.configuration = captureAny(),
                ).captured.last
                as AgentConfiguration;

        expect(pushed.compactionRatio, 0.5);
        expect(pushed.maxToolCallCharacters, 900);
      });
    });

    // ── Forwarded getters ───────────────────────────────────

    test('publishes available tools as the runtime changes', () async {
      final available = BehaviorSubject.seeded(ToolDefinitions());
      addTearDown(available.close);
      when(() => agents.availableTools).thenAnswer((_) => available.stream);
      final initial = available.value;
      final updated = useCase.definitions;
      final changes = expectLater(
        useCase.availableTools,
        emitsInOrder([initial, updated]),
      );
      available.add(updated);
      await changes;
      expect(useCase.availableTools.value, updated);
    });

    test('forwards conversation stream', () {
      expect(useCase.conversationStream, isA<Stream<ConversationState>>());
    });

    test('pool snapshots leave the primary conversation alone', () async {
      final ticks = <ConversationState>[];
      final listener = useCase.conversationStream.listen(ticks.add);
      addTearDown(listener.cancel);

      poolController.add(
        const ContextPoolSnapshot(
          contextSize: 10,
          reservedClaims: 0,
          leases: [],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(ticks, [same(_idle)]);
    });

    test('subagent summaries replay the roster before live updates', () async {
      const seeded = WorkerSummary(
        id: 'subagent:a',
        name: AgentName('A'),
        status: WorkerStatus.running,
      );
      const later = WorkerSummary(
        id: 'subagent:b',
        name: AgentName('B'),
        status: WorkerStatus.completed,
      );
      when(() => agents.subagents).thenReturn([seeded]);
      when(
        () => agents.subagentsStream,
      ).thenAnswer((_) => Stream.value([seeded, later]));

      expect(useCase.subagents, [seeded]);
      expect(
        await useCase.subagentSummariesStream.toList(),
        [
          [seeded],
          [seeded, later],
        ],
      );
    });

    ToolCallInvocation invocation(
      String toolName, {
      Map<String, Object?> arguments = const {},
      AgentSessionId caller = primaryAgentSessionId,
      int maxOutputChars = defaultMaxToolCallCharacters,
    }) => ToolCallInvocation(
      identity: ToolCallIdentity(
        conversationId: 'conversation-1',
        agentId: caller,
        responseId: 'r',
        callId: 'c',
      ),
      toolName: toolName,
      outputPath: 'outputs/c',
      maxOutputChars: maxOutputChars,
      arguments: arguments,
    );

    Future<String> answer(ToolCallInvocation call) async =>
        switch (await (await useCase.respond(call, permit)).settled) {
          JobSucceeded(:final content) => content,
          JobFailed(:final message) => message,
        };

    test('rejects unknown agent operations and non-text cursors', () async {
      expect(
        await answer(invocation('unrecognized')),
        contains('Unknown agent tool'),
      );
      expect(
        await answer(
          invocation(
            agentReadName,
            arguments: const {'target': 'sub-1', 'after': 9},
          ),
        ),
        contains('cursor string'),
      );
    });

    test('a busy worker reveals only bounded activity', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: 'sub-1',
          wholeTranscript: false,
          maxChars: any(named: 'maxChars'),
        ),
      ).thenAnswer(
        (_) async => const SubagentReadBusy(activity: 'ready to watch'),
      );
      expect(
        await answer(
          invocation(agentReadName, arguments: const {'target': 'sub-1'}),
        ),
        isNot(contains('ready to watch')),
      );
      expect(
        await answer(
          invocation(
            agentReadName,
            arguments: const {'target': 'sub-1'},
            maxOutputChars: 4,
          ),
        ),
        contains('Too much'),
      );
    });

    test('interrupts only the participant with a queue', () async {
      final participant = _MockAgentSession();
      when(
        () => agents.capabilitiesOf('call'),
      ).thenReturn(SessionCapabilities.participant);
      when(
        () => agents.capabilitiesOf('worker'),
      ).thenReturn(SessionCapabilities.observer);
      when(() => agents.sessionFor('call')).thenReturn(participant);
      when(() => participant.followUps).thenReturn(followUps);
      when(
        participant.interrupt,
      ).thenAnswer((_) async => const InterruptionAccepted());
      final call = observe(snapshot(id: 'call'));
      expect(useCase.hasQueuedFollowUpsFor('call'), isFalse);
      followUps.appendDraft('voice draft');
      call.add(snapshot(id: 'call', queue: followUps.state));
      expect(useCase.hasQueuedFollowUpsFor('call'), isTrue);
      expect(await useCase.interruptTurn('call'), isA<InterruptionAccepted>());
      expect(
        await useCase.interruptTurn('worker'),
        isNot(isA<InterruptionAccepted>()),
      );
      verifyNever(session.interrupt);
    });

    test('refuses an absent local path', () async {
      expect(
        await answer(invocation(viewImageName)),
        contains('local image path'),
      );
    });
    test(
      'locks the resolved target and passes only the required sandbox',
      () async {
        registerFallbackValue(
          Future<ToolWorkStart>.value(const ToolWorkRefused('test')),
        );
        registerFallbackValue(ResultSlots(1));
        const target = '/work/source.png';
        when(() => paths.targetOf('file.png')).thenReturn(target);
        final box = _Sandbox();
        for (final decision in [
          const ConfinementRefused('denied'),
          const Unconfined(),
          Confined(box),
        ]) {
          final pending = Completer<ConfinementDecision>();
          when(
            sandboxes.confine,
          ).thenAnswer((_) => pending.future);
          late Future<ToolWorkStart> start;
          when(
            () => workers.run(
              any(),
              lane: target,
              staging: any(named: 'staging'),
              beforeRun: any(named: 'beforeRun'),
              dispatch: permit,
            ),
          ).thenAnswer((call) {
            start =
                (call.namedArguments[#beforeRun]
                    as Future<ToolWorkStart> Function())();
            return Job.done('done');
          });
          await useCase.respond(
            invocation(viewImageName, arguments: {'path': 'file.png'}),
            permit,
          );
          verify(
            () => workers.run(
              any(),
              lane: target,
              staging: any(named: 'staging'),
              beforeRun: any(named: 'beforeRun'),
              dispatch: permit,
            ),
          ).called(1);
          pending.complete(decision);
          final result = await start;
          if (decision is ConfinementRefused) {
            expect((result as ToolWorkRefused).message, 'denied');
            continue;
          }
          final request = (result as ToolWorkReady).request;
          expect(request.invocation.arguments['path'], target);
          expect(request.sandbox, decision is Confined ? box : null);
          final files = _Files();
          final cancelled = Completer<void>().future;
          when(
            () => files.readImage(
              target,
              cancelled: cancelled,
              sandbox: request.sandbox,
              onProgress: any(named: 'onProgress'),
            ),
          ).thenAnswer((call) async {
            (call.namedArguments[#onProgress] as void Function(int, int)?)
                ?.call(4, 8);
            return const JobFailed('bad image');
          });
          final updates = <JobProgress>[];
          await ImageCommandHandler(files)(
            request,
            cancelled,
            report: updates.add,
          );
          expect(updates.single.fraction, 0.5);
          expect(
            (await ImageCommandHandler(files)(request, cancelled) as JobFailed)
                .message,
            'bad image',
          );
        }
      },
    );
    test('advertises every agent tool', () {
      expect(useCase.definitions.definitions.map((d) => d.name), [
        agentStartName,
        agentEndName,
        agentReadName,
        agentMessageName,
        agentWatchName,
        viewImageName,
      ]);
    });

    test('the call can request only read, message and watch', () {
      expect(voiceAgentToolDefinitions.definitions.map((d) => d.name), [
        agentReadName,
        agentMessageName,
        agentWatchName,
      ]);
    });

    group(agentWatchName, () {
      final request = invocation(
        agentWatchName,
        caller: 'call',
        arguments: const {'event': 'job_completed', 'target': 'ref'},
      );
      WatchResult watch() => agents.watch(
        caller: request.identity,
        from: 'call',
        target: 'ref',
        event: WatchEvent.job,
      );

      test(
        'a caller without this capability cannot reach the registry',
        () async {
          when(() => agents.allowsTool(request)).thenReturn(false);
          expect(await answer(request), contains('unavailable'));
          verifyNever(watch);
        },
      );

      test('identifies the watcher by authenticated caller', () async {
        when(watch).thenReturn(const WatchRegistered('watch-1'));
        expect(await answer(request), isNot(contains('watch-1')));
        when(watch).thenReturn(const WatchSatisfied('job complete'));
        expect(await answer(request), 'job complete');
        for (final result in [
          const WatchUnknown(),
          const WatchStale(),
          const WatchDenied(),
        ]) {
          when(watch).thenReturn(result);
          expect(
            await (await useCase.respond(request, permit)).settled,
            isA<JobFailed>(),
          );
        }
      });

      test('gives the right recovery for a target versus a watch ID', () async {
        when(watch).thenReturn(const WatchUnknown());
        expect(await answer(request), contains('ID inside brackets'));
        when(
          () => agents.cancelWatch(from: 'call', id: 'old'),
        ).thenReturn(const WatchUnknown());
        final cancel = invocation(
          agentWatchName,
          caller: 'call',
          arguments: const {'cancel': 'old'},
        );
        expect(await answer(cancel), contains('expired watch ID'));
      });

      test('cancel is exclusive and tied to the caller', () async {
        when(
          () => agents.cancelWatch(from: 'call', id: 'a'),
        ).thenReturn(const WatchCancelled());
        expect(
          await answer(
            invocation(
              agentWatchName,
              caller: 'call',
              arguments: const {'cancel': 'a'},
            ),
          ),
          contains('work continues'),
        );
        for (final arguments in [
          {'event': 'unknown', 'target': 'ref'},
          {'event': 'job_completed', 'target': 'ref', 'cancel': 'a'},
          {'event': 'tool_completed'},
        ]) {
          expect(
            await answer(
              invocation(agentWatchName, caller: 'call', arguments: arguments),
            ),
            contains('Supply event'),
          );
        }
        verify(() => agents.cancelWatch(from: 'call', id: 'a')).called(1);
        verifyNever(watch);
      });
    });

    test('a saved read excludes current activity and tail cursor', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          from: 'call',
          id: primaryAgentSessionId,
          wholeTranscript: false,
          maxChars: any(named: 'maxChars'),
        ),
      ).thenAnswer(
        (_) async => const SubagentReadPage(
          text: 'message',
          activity: 'Activity: executingTools',
          next: 'cursor',
          remaining: 0,
        ),
      );
      expect(
        await answer(
          invocation(
            agentReadName,
            caller: 'call',
            arguments: const {'target': 'open'},
          ),
        ),
        'message',
      );
    });

    test('finished work with live jobs omits a missing cursor', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          from: 'call',
          id: primaryAgentSessionId,
          wholeTranscript: false,
          maxChars: any(named: 'maxChars'),
        ),
      ).thenAnswer(
        (_) async => const SubagentReadPage(
          text: 'message',
          activity: 'Job running',
          next: null,
          remaining: 0,
        ),
      );
      final result = await answer(
        invocation(
          agentReadName,
          caller: 'call',
          arguments: const {'target': 'open'},
        ),
      );
      expect(result, 'message');
      expect(result, isNot(contains('Cursor')));
    });

    test('lets subagents message peers and inspect images', () {
      expect(subagentAgentToolDefinitions.definitions.map((d) => d.name), [
        agentMessageName,
        viewImageName,
      ]);
    });

    setUp(() {
      when(() => agents.resolveAgent(any(), any())).thenReturn(null);
      when(() => agents.resolveAgent(any(), 'open')).thenReturn(
        const AgentAddress(name: 'BESTIE', target: primaryAgentSessionId),
      );
      when(() => agents.resolveAgent(any(), 'sub-1')).thenReturn(
        const AgentAddress(name: 'SUB1', target: 'sub-1'),
      );
    });

    test('expired and missing references cannot reach a successor', () async {
      for (final operation in [agentEndName, agentReadName]) {
        expect(
          await answer(invocation(operation, arguments: {'target': 'ghost'})),
          contains('expired target'),
        );
      }
      expect(
        await answer(invocation(agentEndName)),
        contains('expired target'),
      );
      verifyNever(
        () => agents.endSubagent(any(), caller: any(named: 'caller')),
      );
    });

    group(agentStartName, () {
      void starting(SubagentStartResult result) => when(
        () => agents.startSubagent(
          parent: any(named: 'parent'),
          id: any(named: 'id'),
          name: any(named: 'name'),
          prompt: any(named: 'prompt'),
        ),
      ).thenAnswer((_) async => result);

      test('starts a subagent of the caller by its name, under the call '
          'id', () async {
        starting(const SubagentStarted('c'));

        final content = await answer(
          invocation(
            agentStartName,
            arguments: {'prompt': ' Investigate ', 'name': ' scout '},
          ),
        );

        expect(
          content,
          allOf(contains('Started agent SCOUT'), contains(agentReadName)),
        );
        verify(
          () => agents.startSubagent(
            parent: primaryAgentSessionId,
            id: 'c',
            name: const AgentName('SCOUT'),
            prompt: 'Investigate',
          ),
        ).called(1);
      });

      test('fails with the reason no subagent started', () async {
        starting(const SubagentRejected('At capacity.'));

        final job = await useCase.respond(
          invocation(
            agentStartName,
            arguments: {'prompt': 'Investigate', 'name': 'scout'},
          ),
          permit,
        );

        expect(
          await job.settled,
          isA<JobFailed>().having(
            (failed) => failed.message,
            'message',
            'At capacity.',
          ),
        );
      });

      test('requires a name and a prompt', () {
        expect(agentStartDefinition.parameters['required'], [
          'name',
          'prompt',
        ]);
      });

      test('refuses a missing prompt, or a name that cannot be one, without '
          'reaching the repository', () async {
        expect(
          await answer(
            invocation(
              agentStartName,
              arguments: {'prompt': 'Investigate', 'name': 'Researcher'},
            ),
          ),
          contains('Agent names are'),
        );
        expect(
          await answer(
            invocation(agentStartName, arguments: {'prompt': 'Investigate'}),
          ),
          contains('Agent names are'),
        );
        expect(
          await answer(
            invocation(agentStartName, arguments: {'prompt': ' ', 'name': 'A'}),
          ),
          contains('"prompt"'),
        );
        verifyNever(
          () => agents.startSubagent(
            parent: any(named: 'parent'),
            id: any(named: 'id'),
            name: any(named: 'name'),
            prompt: any(named: 'prompt'),
          ),
        );
      });
    });

    group(agentEndName, () {
      test('answers at once that the subagent is stopping', () async {
        when(
          () => agents.endSubagent(
            'sub-1',
            caller: invocation(agentEndName).identity,
          ),
        ).thenAnswer((_) async => const AgentStopping());

        expect(
          await answer(
            invocation(agentEndName, arguments: {'target': 'sub-1'}),
          ),
          'Ending agent SUB1. A message follows once it has stopped.',
        );
      });

      test('fails when that agent is not running', () async {
        when(
          () => agents.endSubagent(
            'sub-1',
            caller: invocation(agentEndName).identity,
          ),
        ).thenAnswer((_) async => const AgentNotRunning());

        final job = await useCase.respond(
          invocation(agentEndName, arguments: {'target': 'sub-1'}),
          permit,
        );

        expect(await job.settled, isA<JobFailed>());
      });
    });

    group(agentMessageName, () {
      Future<Job> messaging(
        Map<String, Object?> arguments, {
        String from = 'sub-1',
      }) => useCase.respond(
        ToolCallInvocation(
          identity: ToolCallIdentity(
            conversationId: 'conversation-1',
            agentId: from,
            responseId: 'r',
            callId: 'c',
          ),
          toolName: agentMessageName,
          outputPath: 'outputs/c',
          maxOutputChars: defaultMaxToolCallCharacters,
          arguments: arguments,
        ),
        permit,
      );

      test('lookup and wake use separate references', () async {
        when(
          () => agents.lookupAgent(any(), const AgentName('SUB1')),
        ).thenReturn(
          const AgentAddress(name: 'SUB1', target: 'assignment', wake: 'once'),
        );
        final lookup = await messaging({'action': 'lookup', 'name': 'sub1'});
        final result = await lookup.settled as JobSucceeded;
        expect(result.content, 'Looked up SUB1.');
        when(
          () => agents.wakeSubagent(
            caller: any(named: 'caller'),
            target: 'once',
            prompt: 'explain',
          ),
        ).thenAnswer(
          (_) async => const SubagentStarted('sub-1', assignmentId: 'next'),
        );
        final wake = await messaging({
          'action': 'wake',
          'target': 'once',
          'text': 'explain',
        });
        expect((await wake.settled as JobSucceeded).content, contains('next'));
      });

      test(
        'lookup records the permitted name without a live target',
        () async {
          when(() => agents.lookupAgent(any(), any())).thenReturn(null);
          when(
            () => agents.lookupAgent(any(), primaryAgentName),
          ).thenReturn(const AgentAddress(name: 'BESTIE', target: 'open'));
          Future<JobOutcome> lookup(String name) async =>
              (await messaging({'action': 'lookup', 'name': name})).settled;
          expect(await lookup('not a name'), isA<JobFailed>());
          expect(await lookup('GHOST'), isA<JobFailed>());
          expect(
            (await lookup('BESTIE') as JobSucceeded).content,
            'Looked up BESTIE.',
          );
        },
      );

      test('a failed wake reports the refusal without sending', () async {
        when(
          () => agents.wakeSubagent(
            caller: any(named: 'caller'),
            target: 'expired',
            prompt: 'task',
          ),
        ).thenAnswer((_) async => const SubagentRejected('Stale.'));
        final result = await messaging({
          'action': 'wake',
          'target': 'expired',
          'text': 'task',
        });
        expect((await result.settled as JobFailed).message, 'Stale.');
      });

      void sending(SendResult result) => when(
        () => agents.send(
          from: any(named: 'from'),
          to: any(named: 'to'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => result);

      test(
        'a tracked request tells the caller the notification is automatic',
        () async {
          sending(const Sent(notice: ReplyNotice.turnEnded));
          final job = await messaging({
            'action': 'send',
            'target': 'open',
            'text': 'please check',
          }, from: 'voice');
          final result = await job.settled as JobSucceeded;
          expect(result.content, contains('Sent to BESTIE.'));
          expect(result.content, contains('No separate watch needed.'));
        },
      );

      test('sends the text from the caller to the agent it names', () async {
        sending(const Sent());

        final job = await messaging({
          'action': 'send',
          'target': ' open ',
          'text': ' done? ',
        });

        expect(
          await job.settled,
          isA<JobSucceeded>().having(
            (succeeded) => succeeded.content,
            'content',
            'Sent to BESTIE.',
          ),
        );
        final body =
            verify(
                  () => agents.send(
                    from: 'sub-1',
                    to: primaryAgentSessionId,
                    body: captureAny(named: 'body'),
                  ),
                ).captured.single
                as MessageBody;
        expect(
          body,
          isA<TextBody>().having((body) => body.text, 'text', 'done?'),
        );
      });

      test('fails when no running agent can read it', () async {
        when(
          () => agents.resolveAgent(any(), 'sub-2'),
        ).thenReturn(const AgentAddress(name: 'SUB2', target: 'sub-2'));
        sending(const NoSuchAgent());
        final nobody = await messaging({
          'action': 'send',
          'target': 'sub-2',
          'text': 'hi',
        });
        expect(
          await nobody.settled,
          isA<JobFailed>().having(
            (failed) => failed.message,
            'message',
            contains('expired target'),
          ),
        );

        sending(const AgentSettled());
        final settled = await messaging({
          'action': 'send',
          'target': 'sub-2',
          'text': 'hi',
        });
        expect(
          await settled.settled,
          isA<JobFailed>().having(
            (failed) => failed.message,
            'message',
            contains('no longer running'),
          ),
        );
      });

      test('refuses a missing recipient, missing text, or itself without '
          'sending', () async {
        Future<String> refusal(Map<String, Object?> arguments) async =>
            switch (await (await messaging(arguments)).settled) {
              JobFailed(:final message) => message,
              JobSucceeded() => fail('Expected a refusal.'),
            };

        expect(
          await refusal({'action': 'send', 'text': 'hi'}),
          contains('expired target'),
        );
        expect(
          await refusal({'action': 'send', 'target': 'open'}),
          contains('"text"'),
        );
        expect(
          await refusal({'action': 'send', 'target': 'sub-1', 'text': 'hi'}),
          contains('itself'),
        );
        verifyNever(
          () => agents.send(
            from: any(named: 'from'),
            to: any(named: 'to'),
            body: any(named: 'body'),
          ),
        );
      });
    });

    test('asks for the transcript view only when told to', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer((_) async => const SubagentReadEnd());

      await answer(
        invocation(
          agentReadName,
          arguments: {'target': 'sub-1', 'include': agentTranscriptView},
        ),
      );
      await answer(
        invocation(agentReadName, arguments: {'target': 'sub-1'}),
      );

      final asked = verify(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: 'sub-1',
          wholeTranscript: captureAny(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).captured;
      expect(asked, [true, false]);
    });

    test('leaves the read room for the trailer it appends', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer((_) async => const SubagentReadEnd());

      await answer(
        invocation(
          agentReadName,
          arguments: {'target': 'sub-1'},
          maxOutputChars: 1000,
        ),
      );

      final asked =
          verify(
                () => agents.readSubagent(
                  reader: any(named: 'reader'),
                  id: any(named: 'id'),
                  wholeTranscript: any(named: 'wholeTranscript'),
                  maxChars: captureAny(named: 'maxChars'),
                  after: any(named: 'after'),
                ),
              ).captured.single
              as int;
      expect(asked, lessThan(1000));
    });

    test('keeps a continuation out of the replayable page', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer(
        (_) async => const SubagentReadPage(
          text: 'part one',
          next: 'cursor-9',
          remaining: 3,
        ),
      );

      expect(
        await answer(
          invocation(agentReadName, arguments: {'target': 'sub-1'}),
        ),
        'part one',
      );
    });

    test('hands back a whole page bare', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer(
        (_) async =>
            const SubagentReadPage(text: 'all of it', next: null, remaining: 0),
      );

      expect(
        await answer(
          invocation(agentReadName, arguments: {'target': 'sub-1'}),
        ),
        'all of it',
      );
    });

    test('records the absence of a settled answer at read time', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer((_) async => const SubagentReadBusy());

      final job = await useCase.respond(
        invocation(agentReadName, arguments: {'target': 'sub-1'}),
        permit,
      );

      expect(await job.settled, isA<JobSucceeded>());
      expect(
        (job.outcome! as JobSucceeded).content,
        contains('No settled answer'),
      );
    });

    test('distinguishes the end of a read from an empty one', () async {
      when(
        () => agents.readSubagent(
          reader: any(named: 'reader'),
          id: any(named: 'id'),
          wholeTranscript: any(named: 'wholeTranscript'),
          maxChars: any(named: 'maxChars'),
          after: any(named: 'after'),
        ),
      ).thenAnswer((_) async => const SubagentReadEnd());

      expect(
        await answer(
          invocation(
            agentReadName,
            arguments: {'target': 'sub-1', 'after': 'cursor-9'},
          ),
        ),
        contains('Fully read'),
      );
      expect(
        await answer(
          invocation(agentReadName, arguments: {'target': 'sub-1'}),
        ),
        contains('produced nothing'),
      );
    });

    test(
      'explains a subagent with nothing on disk, a lost cursor, and an '
      'oversized block',
      () async {
        final cases = <SubagentRead, String>{
          const SubagentReadUnknown(): 'SUB1 left nothing to read',
          const SubagentReadCursorLost(): 'start over',
          const SubagentReadBlockTooWide(9000): '9000 characters',
        };
        for (final entry in cases.entries) {
          when(
            () => agents.readSubagent(
              reader: any(named: 'reader'),
              id: any(named: 'id'),
              wholeTranscript: any(named: 'wholeTranscript'),
              maxChars: any(named: 'maxChars'),
              after: any(named: 'after'),
            ),
          ).thenAnswer((_) async => entry.key);

          expect(
            await answer(
              invocation(agentReadName, arguments: {'target': 'sub-1'}),
            ),
            contains(entry.value),
          );
        }
      },
    );

    test('forwards conversationState and failure', () {
      const idle = ConversationIdle(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.idle,
      );
      const failure = TurnFailure(reason: AgentRunFailureReason.loopFailed);
      snapshots.add(snapshot());
      when(() => session.failure).thenReturn(failure);

      expect(useCase.conversationState, idle);
      expect(useCase.failure, failure);
    });

    // ── Viewed session (primary vs subagent) ────────────────

    BehaviorSubject<AgentSnapshot> stubSubagent(
      String id,
      ConversationState state,
    ) => observe(snapshot(id: id, conversation: state));

    test('shows the primary until told otherwise', () {
      expect(useCase.viewedSessionId, primaryAgentSessionId);
      expect(useCase.viewedSnapshot.value.agentId, primaryAgentSessionId);
    });

    test('only dismissing the viewed call returns to BESTIE', () async {
      when(
        () => agents.dismissVoice('old'),
      ).thenAnswer((_) async => VoiceDismissal.dismissed);
      when(
        () => agents.dismissVoice('live'),
      ).thenAnswer((_) async => VoiceDismissal.unavailable);
      useCase.viewSession('live');
      await useCase.dismissVoice('live');
      expect(useCase.viewedSessionId, 'live');
      await useCase.dismissVoice('old');
      expect(useCase.viewedSessionId, 'live');
      useCase.viewSession('old');
      await useCase.dismissVoice('old');
      expect(useCase.viewedSessionId, primaryAgentSessionId);
    });

    test('dismissal finishing late respects a new selection', () async {
      final gate = Completer<VoiceDismissal>();
      when(() => agents.dismissVoice('old')).thenAnswer((_) => gate.future);
      useCase.viewSession('old');
      final dismissing = useCase.dismissVoice('old');
      useCase.viewSession('new');
      gate.complete(VoiceDismissal.dismissed);
      await dismissing;
      expect(useCase.viewedSessionId, 'new');
    });

    test('viewSession records the session shown, once per change', () async {
      final seen = <AgentSessionId>[];
      final listener = useCase.viewedSessionStream.listen(seen.add);
      addTearDown(listener.cancel);

      useCase
        ..viewSession('subagent:x')
        ..viewSession('subagent:x')
        ..viewSession(primaryAgentSessionId);
      await Future<void>.delayed(Duration.zero);

      expect(useCase.viewedSessionId, primaryAgentSessionId);
      expect(seen, [
        primaryAgentSessionId,
        'subagent:x',
        primaryAgentSessionId,
      ]);
    });

    test('viewing a session leaves the turn-lifecycle stream alone', () async {
      final subagentStates = stubSubagent('subagent:x', _idle);
      final ticks = <ConversationState>[];
      final listener = useCase.conversationStream.listen(ticks.add);
      addTearDown(listener.cancel);

      useCase.viewSession('subagent:x');
      subagentStates.add(snapshot(id: 'subagent:x'));
      await Future<void>.delayed(Duration.zero);

      expect(ticks, [same(_idle)]);
    });

    test(
      'replays the selected turn and queue and drops obsolete emissions',
      () async {
        const inProgress = TurnInProgress(
          timeline: ConversationTimeline.empty,
          conversationPhase: ConversationPhase.turnInFlight,
          activity: TurnActivity.responding,
        );
        final pending = FollowUpQueueState(
          waiting: const [],
          drafts: const [UserDraft('more')],
        );
        final active = snapshot(
          id: 'Alice',
          conversation: inProgress,
          queue: pending,
        );
        final worker = observe(active);
        useCase.viewSession('Alice');
        expect(useCase.viewedSnapshot.value, same(active));
        expect(await useCase.viewedConversation.first, same(inProgress));
        expect(await useCase.viewedFollowUps.first, same(pending));
        final changes = <AgentSnapshot>[];
        final listener = useCase.viewedSnapshot.listen(changes.add);
        addTearDown(listener.cancel);
        await pumpEventQueue();
        worker
          ..add(snapshot(id: 'Alice', openId: 'old'))
          ..add(snapshot(id: 'another'));
        await pumpEventQueue();
        expect(changes, [same(active)]);
        worker.add(snapshot(id: 'Alice'));
        useCase.viewSession('missing');
        expect(useCase.viewedSnapshot.value, isA<AgentUnavailable>());
        await pumpEventQueue();
        expect(worker.hasListener, isFalse);
        expect(changes.last, isA<AgentUnavailable>());
        expect(await useCase.viewedConversation.first, isNull);
        expect(await useCase.viewedFollowUps.first, isNull);
        useCase.viewSession(primaryAgentSessionId);
        expect(useCase.viewedSnapshot.value, same(snapshots.value));
      },
    );

    test('a previous open cannot provide the new selection', () async {
      final stale = observe(snapshot(id: 'worker', openId: 'obsolete'));
      useCase.viewSession('worker');
      expect(useCase.viewedSnapshot.value, isA<AgentUnavailable>());
      expect(stale.hasListener, isFalse);
      final current = observe(snapshot(id: 'worker'));
      useCase.viewSession('worker');
      expect(useCase.viewedSnapshot.value, same(current.value));
      current.add(const AgentUnavailable(openId: 'open', agentId: 'worker'));
      await pumpEventQueue();
      expect(current.hasListener, isFalse);
      expect(useCase.viewedSnapshot.value, isA<AgentUnavailable>());
    });

    test('stats follow only the selected pool subscription', () async {
      final stats = StreamController<ChatContextStats?>.broadcast();
      addTearDown(stats.close);
      when(
        () => agents.contextStats(primaryAgentSessionId),
      ).thenAnswer((_) => stats.stream);
      when(
        () => agents.contextStats('worker'),
      ).thenAnswer((_) => Stream.value(null));
      final seen = <ChatContextStats?>[];
      final watching = useCase.viewedStats.listen(seen.add);
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(stats.hasListener, isTrue);
      useCase.viewSession('worker');
      await pumpEventQueue();
      expect(stats.hasListener, isFalse);
      expect(seen, [null]);
    });

    test('statsFor reads the repository for that id', () {
      const stats = ChatContextStats(
        contextSize: 100,
        budgetTokens: 80,
        cachedTokens: 40,
        maxOutputTokens: 10,
        safetyMarginTokens: 5,
      );
      when(() => agents.statsFor('subagent:x')).thenReturn(stats);

      expect(useCase.statsFor('subagent:x'), stats);
      expect(useCase.statsFor(primaryAgentSessionId), isNull);
    });

    test('takeDraft is scoped to the requested session', () {
      when(() => agents.takeDraft('subagent:x')).thenReturn('subagent draft');
      when(
        () => agents.takeDraft(primaryAgentSessionId),
      ).thenReturn('primary draft');
      expect(useCase.takeDraft('subagent:x'), 'subagent draft');
      expect(useCase.takeDraft(primaryAgentSessionId), 'primary draft');
      expect(useCase.takeDraft('nobody'), isNull);
    });

    test('hasQueuedFollowUps reads the primary', () {
      expect(useCase.hasQueuedFollowUps, isFalse);

      followUps.appendDraft('waiting');
      expect(useCase.hasQueuedFollowUps, isTrue);
    });

    test('interrupt forwards to the primary', () async {
      when(
        () => session.interrupt(),
      ).thenAnswer((_) async => const InterruptionAccepted());

      expect(await useCase.interrupt(), isA<InterruptionAccepted>());
      verify(() => session.interrupt()).called(1);
    });

    test('conversations forwards to the repo', () async {
      when(() => agents.conversations()).thenAnswer((_) async => const []);
      expect(await useCase.conversations(), isEmpty);
      verify(() => agents.conversations()).called(1);
    });

    group('load', () {
      test('requests replacement with the current open instance', () async {
        when(() => replacement.load('open', 'abc')).thenAnswer(
          (_) async => const ConversationLoaded(),
        );

        expect(await useCase.load('abc'), isA<ConversationLoaded>());
        verify(() => replacement.load('open', 'abc')).called(1);
        verifyNever(() => session.recordModelChange(any()));
        verifyNever(() => session.addNotice(any()));
      });

      test('the loaded session announces its own card and directory', () {
        when(
          () => session.transcript,
        ).thenReturn(_transcript(workingDirectory: '/elsewhere'));
        useCase.announceLoaded();

        verifyInOrder([
          () => session.recordModelChange(any()),
          () => session.addNotice(ChatStrings.conversationLoaded),
          () => session.addNotice(
            ChatStrings.workingDirectoryChanged('/elsewhere', '/work'),
          ),
        ]);
      });

      test('no directory warning when the workspace matches', () {
        useCase.announceLoaded();
        verify(
          () => session.addNotice(ChatStrings.conversationLoaded),
        ).called(1);
        verifyNever(() => session.addNotice(any()));
      });

      test('a missing conversation changes nothing', () async {
        when(() => replacement.load('open', 'abc')).thenAnswer(
          (_) async => const ConversationNotFound(),
        );
        expect(await useCase.load('abc'), isA<ConversationNotFound>());
        verifyNever(() => session.addNotice(any()));
        verifyNever(() => session.recordModelChange(any()));
      });
    });

    group('rewindTo', () {
      test('waits for durable selection and exposes the saved draft', () async {
        final pending = Completer<RewindResult>();
        when(() => agents.rewindTo(_target)).thenAnswer((_) => pending.future);
        expect(useCase.rewindTargets.single, same(_target));
        final request = useCase.rewindTo(_target);
        await pumpEventQueue();
        expect(useCase.draft, isNull);
        const draft = ComposerDraft('saved', 'again');
        snapshots.add(snapshot(draft: draft));
        pending.complete(_rewound);
        expect(await request, same(_rewound));
        expect(useCase.draft, same(draft));
        expect(await useCase.drafts.first, same(draft));
        expect(useCase.canRewind, isFalse);
        expect(await useCase.rewindTo(_target), isA<RewindUnavailable>());
        verify(() => agents.rewindTo(_target)).called(1);
      });

      test('discard requires the selected draft identity', () async {
        when(() => agents.discardDraft('old')).thenAnswer((_) async => false);
        when(
          () => agents.discardDraft('selected'),
        ).thenAnswer((_) async => true);
        expect(await useCase.discardDraft('old'), isFalse);
        expect(await useCase.discardDraft('selected'), isTrue);
      });

      test(
        'a running primary cannot be rewound after the picker opens',
        () async {
          when(
            () => session.conversationPhase,
          ).thenReturn(ConversationPhase.turnInFlight);
          expect(await useCase.rewindTo(_target), isA<RewindUnavailable>());
          verifyNever(() => agents.rewindTo(_target));
        },
      );

      test(
        'passes the exact warning and target back on confirmation',
        () async {
          final warning = RewindConfirmation(_target, {'worker'}, agents: 1);
          when(() => agents.rewindTo(_target)).thenAnswer((_) async => warning);
          when(
            () => agents.rewindTo(_target, confirmed: warning),
          ).thenAnswer((_) async => _rewound);

          expect(await useCase.rewindTo(_target), same(warning));
          verifyNever(() => agents.rewindTo(_target, confirmed: warning));
          expect(
            await useCase.rewindTo(_target, confirmed: warning),
            same(_rewound),
          );
        },
      );

      test('an expired target leaves the editor unchanged', () async {
        when(() => agents.rewindTo(_target)).thenAnswer(
          (_) async => const RewindUnavailable(),
        );
        expect(await useCase.rewindTo(_target), isA<RewindUnavailable>());
        expect(useCase.draft, isNull);
      });
    });

    group('canRewind', () {
      test('is true when idle with a live primary', () {
        expect(useCase.canRewind, isTrue);
      });

      test('is false without a model', () {
        when(
          () => providers.status,
        ).thenReturn(const ProviderStatusUnconfigured());

        expect(useCase.canRewind, isFalse);
      });

      test('is false mid-turn', () {
        when(
          () => session.conversationPhase,
        ).thenReturn(ConversationPhase.turnInFlight);

        expect(useCase.canRewind, isFalse);
      });

      test('allows previewing a cut while a subagent runs', () {
        when(() => agents.hasOutstandingWork).thenReturn(true);
        when(() => agents.subagents).thenReturn(const [
          WorkerSummary(
            id: 'sub',
            name: AgentName('SUB'),
            status: WorkerStatus.running,
          ),
        ]);

        expect(useCase.canRewind, isTrue);
      });
    });

    test('approval notices only forward the pending identity', () async {
      const request = FilesystemApproval(
        id: 'ask',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: primaryAgentSessionId,
          responseId: 'response',
          callId: 'ask',
        ),
        path: '/private',
        shownPath: '/private',
        reason: 'run tests',
      );
      approvals.add(request);
      await Future<void>.delayed(Duration.zero);
      final pending =
          verify(
                () => agents.approvalChanged(
                  captureAny(that: isA<LiveApproval>()),
                ),
              ).captured.single
              as LiveApproval;
      expect(pending.id, request.id);
      expect(pending.identity, request.identity);
      expect(pending.current, isTrue);
      clearInteractions(agents);
      approvals.add(null);
      expect(pending.current, isFalse);
      await Future<void>.delayed(Duration.zero);
      verify(() => agents.approvalChanged()).called(1);
    });

    test(
      'a new provider waits for detachment and skips a stale ready event',
      () async {
        final pending = Completer<RuntimeBinding>();
        when(() => agents.bindRuntime(null)).thenAnswer((_) => pending.future);
        reloadsStartingController.add(RuntimeRelease());
        await Future<void>.delayed(Duration.zero);
        final stale = _ready(supportsReasoning: false);
        statusController.add(stale);
        await Future<void>.delayed(Duration.zero);
        expect(useCase.canSubmit, isFalse);
        pending.complete(const RuntimeDetached());
        expect(await useCase.binding, isA<RuntimeDetached>());
        verifyNever(() => agents.bindRuntime(stale.runtime));
      },
    );

    group('runtime handoff', () {
      Future<RuntimeBinding> bind(ProviderStatusReady ready) =>
          agents.bindRuntime(
            ready.runtime,
            contextSize: any(named: 'contextSize'),
            systemPrompt: any(named: 'systemPrompt'),
            modelIdentity: any(named: 'modelIdentity'),
          );

      test(
        'a delayed bind cannot stamp a different model or change reasoning',
        () async {
          final stale = stubReadyPrimary(supportsReasoning: true);
          final pending = Completer<RuntimeBinding>();
          when(() => bind(stale)).thenAnswer((_) => pending.future);
          statusController.add(stale);
          await pumpEventQueue();
          final first = useCase.binding;
          useCase.cycleReasoning();
          expect(useCase.reasoningMode.value, 'off');
          final fresh = stubReadyPrimary();
          pending.complete(const RuntimeBound());
          expect(await first, isA<RuntimeDetached>());
          verifyNever(() => session.recordModelChange(any()));
          expect(useCase.reasoningMode.value, 'off');
          statusController.add(fresh);
          await pumpEventQueue();
          expect(await useCase.binding, isA<RuntimeBound>());
          verify(() => session.recordModelChange(any())).called(1);
          expect(useCase.reasoningMode.value, 'auto');
        },
      );

      test(
        'an old completion cannot replace a newer in-flight binding',
        () async {
          final first = stubReadyPrimary();
          final pending = Completer<RuntimeBinding>();
          when(() => bind(first)).thenAnswer((_) => pending.future);
          statusController.add(first);
          await pumpEventQueue();
          final stale = useCase.binding;
          final next = stubReadyPrimary();
          final fresh = Completer<RuntimeBinding>();
          when(() => bind(next)).thenAnswer((_) => fresh.future);
          statusController.add(next);
          await pumpEventQueue();
          pending.complete(const RuntimeBound());
          expect(await stale, isA<RuntimeDetached>());
          verifyNever(() => session.recordModelChange(any()));
          fresh.complete(const RuntimeBound());
          expect(await useCase.binding, isA<RuntimeBound>());
          verify(() => session.recordModelChange(any())).called(1);
        },
      );

      test('the latest selection waits for one shared release', () async {
        final pending = Completer<RuntimeBinding>();
        when(() => agents.bindRuntime(null)).thenAnswer((_) => pending.future);
        reloadsStartingController.add(RuntimeRelease());
        final first = stubReadyPrimary();
        statusController.add(first);
        await pumpEventQueue();
        final waiting = useCase.binding;
        reloadsStartingController.add(RuntimeRelease());
        final next = stubReadyPrimary();
        statusController.add(next);
        await pumpEventQueue();
        verify(() => agents.bindRuntime(null)).called(1);
        verifyNever(() => bind(next));
        pending.complete(const RuntimeDetached());
        expect(await waiting, isA<RuntimeBound>());
        verifyNever(() => bind(first));
        verify(() => bind(next)).called(1);
      });

      test('a failed release bars the queued replacement', () async {
        final pending = Completer<RuntimeBinding>();
        when(() => agents.bindRuntime(null)).thenAnswer((_) => pending.future);
        reloadsStartingController.add(RuntimeRelease());
        final ready = stubReadyPrimary();
        statusController.add(ready);
        await pumpEventQueue();
        pending.complete(
          const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy),
        );
        expect(await useCase.binding, isA<RuntimeBindingFailed>());
        verifyNever(() => bind(ready));
      });

      test(
        'shutdown during release is terminal even with a ready successor',
        () async {
          final pending = Completer<RuntimeBinding>();
          when(
            () => agents.bindRuntime(null),
          ).thenAnswer((_) => pending.future);
          reloadsStartingController.add(RuntimeRelease());
          final ready = stubReadyPrimary();
          statusController.add(ready);
          await pumpEventQueue();
          await useCase.beginShutdown();
          pending.complete(const RuntimeDetached());
          expect(await useCase.binding, isA<RuntimeDetached>());
          statusController.add(ready);
          await pumpEventQueue();
          verifyNever(() => bind(ready));
          expect(useCase.canSubmit, isFalse);
        },
      );

      test(
        'a release after shutdown drains once without allowing a rebind',
        () async {
          await useCase.beginShutdown();
          reloadsStartingController
            ..add(RuntimeRelease())
            ..add(RuntimeRelease());
          final ready = stubReadyPrimary();
          statusController.add(ready);
          await pumpEventQueue();
          await useCase.binding;
          verify(() => agents.bindRuntime(null)).called(1);
          verifyNever(() => bind(ready));
          expect(useCase.canSubmit, isFalse);
        },
      );

      test(
        'shutdown keeps the provider release listener until detachment',
        () async {
          final ready = stubReadyPrimary();
          final attaching = Completer<RuntimeBinding>();
          final detaching = Completer<RuntimeBinding>();
          when(() => bind(ready)).thenAnswer((_) => attaching.future);
          when(
            () => agents.bindRuntime(null),
          ).thenAnswer((_) => detaching.future);
          statusController.add(ready);
          await pumpEventQueue();
          final stale = useCase.binding;
          await useCase.beginShutdown();
          await pumpEventQueue();
          final drain = useCase.binding;
          reloadsStartingController.add(RuntimeRelease());
          await pumpEventQueue();
          expect(useCase.binding, same(drain));
          expect(reloadsStartingController.hasListener, isTrue);
          verify(() => agents.bindRuntime(null)).called(1);
          attaching.complete(const RuntimeBound());
          expect(await stale, isA<RuntimeDetached>());
          detaching.complete(const RuntimeDetached());
          expect(await drain, isA<RuntimeDetached>());
          verifyNever(() => session.recordModelChange(any()));
        },
      );

      test('late load completion cannot reopen a closing session', () async {
        final history = Completer<LoadConversationResult>();
        when(
          () => replacement.load('open', 'saved'),
        ).thenAnswer((_) => history.future);
        final loading = useCase.load('saved');
        await useCase.beginShutdown();
        expect(useCase.canSubmit, isFalse);
        history.complete(const ConversationSuperseded());
        expect(await loading, isA<ConversationSuperseded>());
        expect(useCase.canSubmit, isFalse);
        verifyNever(() => session.recordModelChange(any()));
        verifyNever(() => session.addNotice(any()));
      });
    });

    test('headless sessions have no call or audio controls', () async {
      expect(useCase.voiceState.active, isFalse);
      expect(
        useCase.commands.map((c) => c.id),
        isNot(contains(startsWith('voice.'))),
      );
      expect(await useCase.voiceNotices.isEmpty, isTrue);
      expect(await useCase.voiceChanges.isEmpty, isTrue);
      await useCase.toggleMicrophone();
      await useCase.stopVoiceReply();
      useCase.showVoice();
      expect(useCase.viewedSessionId, primaryAgentSessionId);
    });

    test(
      'interactive sessions close their call before replacing history',
      () async {
        const id = 'call';
        const pack = SpeechPackState(
          status: SpeechPackStatus.ready,
        );
        const models = SpeechModels(
          asr: 'asr',
          tts: 'tts',
          voice: 'voice',
        );
        final speech = _Speech();
        final repository = _SpeechRepository();
        when(repository.acquire).thenReturn(SpeechAcquired(speech));
        final downloads = _Downloads();
        final access = Completer<SpeechPackAccess>();
        final closed = Completer<SpeechCloseResult>();
        final packs = BehaviorSubject<SpeechPackState>.seeded(pack);
        await packs.close();
        when(
          downloads.acquireSpeechPack,
        ).thenAnswer((_) => access.future);
        when(downloads.hasSpeechPackFiles).thenAnswer((_) async => true);
        when(() => downloads.speechPacks).thenAnswer((_) => packs.stream);
        when(
          () => agents.openVoice(
            systemPrompt: 'talk',
            tools: voiceAgentToolDefinitions,
            reasoningMode: 'auto',
          ),
        ).thenAnswer((_) async => const SubagentStarted(id));
        observe(snapshot(id: id));
        when(() => agents.revokedVoice).thenAnswer((_) => const Stream.empty());
        when(() => agents.voiceReservationId).thenReturn(id);
        when(() => agents.voiceSessionId).thenReturn(id);
        when(() => agents.voiceReady(id)).thenAnswer((_) async => true);
        when(() => agents.voiceFeed(id)).thenReturn(
          const VoiceTurnFeed(0, Stream.empty(), inTurn: false),
        );
        when(() => speech.events).thenAnswer((_) => const Stream.empty());
        registerFallbackValue(models);
        when(
          () => speech.open(any()),
        ).thenAnswer((_) async => const SpeechOpened());
        when(
          () => speech.setMuted(muted: true),
        ).thenAnswer((_) async => const MuteApplied());
        when(speech.close).thenAnswer((_) => closed.future);
        final interactive = AgentsUseCase(
          voice: VoiceSupport.interactive(
            speech: repository,
            effects: mutedEffects(),
            downloads: downloads,
            prompt: 'talk',
            tools: voiceAgentToolDefinitions,
            slot: VoiceCallSlot(),
          ),
          workers: workers,
          workspacePaths: paths,
          sandboxes: sandboxes,
          providerRepository: providers,
          agentRepository: agents,
          config: config,
          configKeys: configKeys,
          dynamicSystemPrompt: '',
          paths: linuxPlatform.paths,
        );
        addTearDown(() async {
          if (!access.isCompleted) {
            access.complete(const SpeechPackRefused('Cancelled'));
          }
          if (!closed.isCompleted) closed.complete(const SpeechClosed());
          await interactive.dispose();
        });
        final notices = <String>[];
        final updates = interactive.voiceNotices.listen(notices.add);
        addTearDown(updates.cancel);
        expect(
          interactive.commands.map((c) => c.id),
          containsAll(['voice.choose', 'voice.speed']),
        );
        final call = interactive.commands.firstWhere(
          (c) => c.id == 'voice.call',
        );
        expect(
          await call.flow.invoke(const Answers.empty()),
          isA<CommandRan>(),
        );
        final starting = await interactive.voiceChanges.firstWhere(
          (state) => state.id == id,
        );
        expect(starting.phase, VoicePhase.connecting);
        verifyNever(() => speech.open(any()));
        expect(interactive.viewedSessionId, id);
        interactive.viewSession(primaryAgentSessionId);
        expect(interactive.viewedSessionId, primaryAgentSessionId);
        when(
          () => agents.rewindTo(_target),
        ).thenAnswer((_) async => _rewound);
        expect(await interactive.rewindTo(_target), same(_rewound));
        expect(interactive.voiceState.active, isTrue);
        interactive
          ..showVoice()
          ..showVoice();
        expect(interactive.viewedSessionId, id);
        access.complete(
          SpeechPackInUse(
            asr: 'asr',
            tts: 'tts',
            voices: 'voices',
            release: () async {},
          ),
        );
        await interactive.voiceChanges.firstWhere(
          (state) => state.phase == VoicePhase.listening,
        );
        await interactive.toggleMicrophone();
        expect(interactive.voiceState.muted, isTrue);
        await interactive.stopVoiceReply();
        expect(await interactive.clear(), isA<ConversationSuperseded>());
        expect(await interactive.load('abc'), isA<ConversationSuperseded>());
        final clearing = interactive.beginShutdown();
        await Future<void>.delayed(Duration.zero);
        expect(interactive.canSubmit, isFalse);
        expect(interactive.viewedSessionId, id);
        expect(
          await call.flow.invoke(const Answers.empty()),
          isNot(isA<CommandRan>()),
        );
        closed.complete(const SpeechClosed());
        await clearing;
        expect(interactive.canSubmit, isFalse);
        expect(interactive.voiceState.active, isFalse);
        await interactive.closeVoice();
        expect(notices, isEmpty);
      },
    );

    test('reload-start always detaches the primary', () async {
      reloadsStartingController.add(RuntimeRelease());
      await Future<void>.delayed(Duration.zero);

      verify(() => agents.bindRuntime(null)).called(1);
    });

    test('canSubmit is true when primary is ready and idle', () {
      expect(useCase.canSubmit, isTrue);
    });

    test('canSubmit stays true while a turn is in flight', () {
      when(
        () => session.conversationPhase,
      ).thenReturn(ConversationPhase.turnInFlight);
      expect(useCase.canSubmit, isTrue);
    });

    test('canSubmit is false without a live agent', () {
      when(() => session.canRunTurns).thenReturn(false);
      expect(useCase.canSubmit, isFalse);
    });

    test('canSubmit is false when the provider is not ready', () {
      when(
        () => providers.status,
      ).thenReturn(const ProviderStatusUnconfigured());
      expect(useCase.canSubmit, isFalse);
    });

    // ── submit ──────────────────────────────────────────────

    test(
      'headless prompts read the active conversation and refuse overlap',
      () async {
        when(() => session.turnEvents).thenAnswer((_) => const Stream.empty());
        when(() => session.promptReady).thenAnswer((_) async => true);
        when(
          () => session.saveFailures,
        ).thenAnswer((_) => const Stream.empty());
        statusController.add(stubReadyPrimary());
        await pumpEventQueue();
        expect(await useCase.promptReady, isTrue);
        expect(await useCase.promptSaveFailures.isEmpty, isTrue);
        expect(useCase.history, isEmpty);
        expect(await useCase.turnEvents.isEmpty, isTrue);
        when(
          () => agents.prompt('busy', any()),
        ).thenReturn(const PromptRejected());
        expect(useCase.prompt('busy'), isA<PromptRejected>());
        final admitted = Completer<bool>();
        final reservation = PromptReserved(7, admitted.future);
        when(() => agents.prompt('ready', any())).thenReturn(reservation);
        expect(useCase.prompt('ready'), same(reservation));
        admitted.complete(true);
        expect(await reservation.accepted, isTrue);
        useCase.cancelPrompt(7);
        verify(() => agents.cancelPrompt(7)).called(1);
        when(
          () => agents.sequencedEvents,
        ).thenAnswer((_) => const Stream.empty());
        expect(await useCase.sequencedEvents.isEmpty, isTrue);
        when(() => session.canRunTurns).thenReturn(false);
        expect(useCase.prompt('not ready'), isA<PromptRejected>());
        verifyNever(() => agents.prompt('not ready', any()));
      },
    );

    test(
      'submitting a rewind draft waits for admission of that draft',
      () async {
        final admission = Completer<bool>();
        when(
          () => agents.submit('again', any(), draftId: 'current'),
        ).thenAnswer((_) => admission.future);
        final request = useCase.submit(
          message: 'again',
          to: primaryAgentSessionId,
          draftId: 'current',
        );
        verify(
          () => agents.submit('again', any(), draftId: 'current'),
        ).called(1);
        admission.complete(false);
        expect(await request, isFalse);
        verifyNever(() => agents.discardDraft(any()));
      },
    );

    test('submit queues onto a turn in flight', () async {
      when(
        () => session.conversationPhase,
      ).thenReturn(ConversationPhase.turnInFlight);

      final result = await useCase.submit(
        message: 'hi',
        to: primaryAgentSessionId,
      );

      expect(result, isTrue);
      verify(() => agents.submit('hi', any())).called(1);
    });

    test('submit returns false without a live agent', () async {
      when(() => session.canRunTurns).thenReturn(false);

      final result = await useCase.submit(
        message: 'hi',
        to: primaryAgentSessionId,
      );

      expect(result, isFalse);
      verifyNever(() => agents.submit(any(), any()));
    });

    test(
      'submit preserves separate options for a persistent participant',
      () async {
        when(() => agents.submitTo('subagent:x', 'hi')).thenReturn(true);

        final result = await useCase.submit(message: 'hi', to: 'subagent:x');

        expect(result, isTrue);
        verify(() => agents.submitTo('subagent:x', 'hi')).called(1);
        verifyNever(() => agents.submit(any(), any()));
        verifyNever(() => session.options = any());
      },
    );

    test('submit to a settled or unknown subagent is refused', () async {
      stubSubagent('subagent:x', _idle);

      expect(await useCase.submit(message: 'hi', to: 'subagent:x'), isFalse);
      expect(await useCase.submit(message: 'hi', to: 'nobody'), isFalse);
    });

    test(
      'submit returns false when the provider is still connecting',
      () async {
        when(() => providers.status).thenReturn(
          const ProviderStatusConnecting(
            model: ProviderModelRef(
              providerId: 'openrouter',
              modelId: 'openai/gpt-4o-mini',
            ),
          ),
        );

        final result = await useCase.submit(
          message: 'hi',
          to: primaryAgentSessionId,
        );

        expect(result, isFalse);
        verifyNever(() => agents.submit(any(), any()));
      },
    );

    test('submit sets the options, then forwards to the session', () async {
      final result = await useCase.submit(
        message: 'hi',
        to: primaryAgentSessionId,
      );

      expect(result, isTrue);
      final options = _capturedOptions(agents);
      expect(options.systemPrompt, _systemPrompt);
      expect(options.reasoningMode, 'auto');
      expect(options.compactionReasoningMode, 'auto');
    });

    test('submit runs under the reasoning mode set at that moment', () async {
      stubReadyPrimary(supportsReasoning: true);
      useCase
        ..cycleReasoning()
        ..cycleReasoning()
        ..cycleReasoning();

      await useCase.submit(message: 'hi', to: primaryAgentSessionId);

      expect(_capturedOptions(agents).reasoningMode, 'medium');
    });

    test('submit runs under the sampling configured at that moment', () async {
      config
        ..['provider.sampling.seed'] = 11
        ..['provider.sampling.temperature'] = 0.3
        ..['provider.sampling.top_p'] = 0.9
        ..['provider.sampling.frequency_penalty'] = 0.5
        ..['provider.sampling.presence_penalty'] = 0.25;

      await useCase.submit(message: 'hi', to: primaryAgentSessionId);

      final captured = _capturedOptions(agents).sampling;
      expect(captured.seed, 11);
      expect(captured.temperature, 0.3);
      expect(captured.topP, 0.9);
      expect(captured.penaltyFreq, 0.5);
      expect(captured.penaltyPresent, 0.25);
    });

    test('submit leaves unset sampling to the model', () async {
      await useCase.submit(message: 'hi', to: primaryAgentSessionId);

      expect(
        _capturedOptions(agents).sampling,
        const SamplingOptions(seed: 0),
      );
    });

    test(
      'submit lets compaction disable thinking when the model allows',
      () async {
        stubReadyPrimary(supportsReasoning: true);

        await useCase.submit(message: 'hi', to: primaryAgentSessionId);

        expect(_capturedOptions(agents).compactionReasoningMode, 'off');
      },
    );

    // ── compact ─────────────────────────────────────────────

    group('compact', () {
      setUp(() {
        when(() => session.transcript).thenReturn(_foldableTranscript());
        when(
          () => session.beginCompactionTurn(any()),
        ).thenAnswer((_) async => true);
      });

      test('is possible when idle with foldable history', () {
        expect(useCase.canCompact, isTrue);
      });

      test('returns false when the provider is not ready', () async {
        when(
          () => providers.status,
        ).thenReturn(const ProviderStatusUnconfigured());

        expect(useCase.canCompact, isFalse);
        expect(await useCase.compact(), isFalse);
        verifyNever(() => session.beginCompactionTurn(any()));
      });

      test('returns false without a live agent', () async {
        when(() => session.canRunTurns).thenReturn(false);

        expect(await useCase.compact(), isFalse);
        verifyNever(() => session.beginCompactionTurn(any()));
      });

      test('returns false while a turn is in flight', () async {
        when(
          () => session.conversationPhase,
        ).thenReturn(ConversationPhase.turnInFlight);

        expect(await useCase.compact(), isFalse);
        verifyNever(() => session.beginCompactionTurn(any()));
      });

      test('returns false with nothing to fold', () async {
        when(
          () => session.transcript,
        ).thenReturn(_transcript());

        expect(useCase.canCompact, isFalse);
        expect(await useCase.compact(), isFalse);
        verifyNever(() => session.beginCompactionTurn(any()));
      });

      test('starts a compaction turn under the current options', () async {
        stubReadyPrimary(supportsReasoning: true);
        config['provider.sampling.seed'] = 5;

        expect(await useCase.compact(), isTrue);

        final options =
            verify(
                  () => session.beginCompactionTurn(captureAny()),
                ).captured.single
                as TurnOptions;
        expect(options.systemPrompt, _systemPrompt);
        expect(options.sampling.seed, 5);
        expect(options.reasoningMode, 'auto');
        expect(options.compactionReasoningMode, 'off');
      });
    });

    // ── cancel ──────────────────────────────────────────────

    test('cancel forwards to repo', () {
      when(() => session.cancel()).thenReturn(null);
      useCase.cancel();
      verify(() => session.cancel()).called(1);
    });

    // ── attaching the runtime ───────────────────────────────

    test(
      "binds a ready provider's runtime, then stamps its model card",
      () async {
        final ready = stubReadyPrimary();

        statusController.add(ready);
        await pumpEventQueue();

        verifyInOrder([
          () => agents.bindRuntime(
            ready.runtime,
            contextSize: 1024,
            systemPrompt: _systemPrompt,
            modelIdentity: _identity,
          ),
          () => session.recordModelChange(
            const ModelSnapshot.remote(
              modelId: 'openai/gpt-4o-mini',
              displayName: 'GPT-4o mini',
              contextSize: 1024,
              provider: 'OpenRouter',
            ),
          ),
        ]);
      },
    );

    test('resets the reasoning mode once per fresh runtime', () async {
      final ready = stubReadyPrimary(supportsReasoning: true);
      final modes = <String>[];
      useCase.reasoningMode.listen(modes.add);

      statusController.add(ready);
      await pumpEventQueue();
      useCase.cycleReasoning();
      statusController.add(ready);
      await pumpEventQueue();
      final next = stubReadyPrimary(supportsReasoning: true);
      statusController.add(next);
      await pumpEventQueue();

      expect(modes, ['auto', 'auto', 'off', 'auto']);
      verify(() => session.recordModelChange(any())).called(2);
    });

    test('cycles the reasoning mode through what the model offers', () {
      stubReadyPrimary(supportsReasoning: true);

      expect(useCase.reasoningModes, ['auto', 'off', 'low', 'medium', 'high']);
      expect(useCase.canCycleReasoning, isTrue);
      expect(useCase.reasoningMode.value, 'auto');

      useCase.cycleReasoning();
      expect(useCase.reasoningMode.value, 'off');

      useCase
        ..cycleReasoning()
        ..cycleReasoning()
        ..cycleReasoning()
        ..cycleReasoning();
      expect(useCase.reasoningMode.value, 'auto');
    });

    test('sets a mode the model offers and ignores one it does not', () {
      stubReadyPrimary(supportsReasoning: true);

      expect(useCase.setReasoning('high'), isA<ReasoningSet>());
      expect(useCase.reasoningMode.value, 'high');
      expect(
        useCase.setReasoning('max'),
        isA<ReasoningNotOffered>().having(
          (change) => change.mode,
          'mode',
          'max',
        ),
      );
      expect(useCase.reasoningMode.value, 'high');
    });

    test('offers only auto, and does not cycle, without reasoning', () {
      stubReadyPrimary();

      expect(useCase.reasoningModes, ['auto']);
      expect(useCase.canCycleReasoning, isFalse);
      useCase.cycleReasoning();
      expect(useCase.reasoningMode.value, 'auto');

      when(
        () => providers.status,
      ).thenReturn(const ProviderStatusUnconfigured());
      expect(useCase.reasoningModes, ['auto']);
    });

    test('attaching the same runtime again leaves the card alone', () async {
      final ready = stubReadyPrimary();

      statusController
        ..add(ready)
        ..add(ready);
      await pumpEventQueue();

      verify(
        () => agents.bindRuntime(
          ready.runtime,
          contextSize: any(named: 'contextSize'),
          systemPrompt: any(named: 'systemPrompt'),
          modelIdentity: any(named: 'modelIdentity'),
        ),
      ).called(2);
      verify(() => session.recordModelChange(any())).called(1);
    });

    test('attaches a provider that is already ready when built', () async {
      final ready = stubReadyPrimary();

      final built = AgentsUseCase(
        voice: const VoiceSupport.headless(),
        workers: workers,
        workspacePaths: paths,
        sandboxes: sandboxes,
        providerRepository: providers,
        agentRepository: agents,
        config: config,
        configKeys: configKeys,
        dynamicSystemPrompt: ' [dyn]',
        paths: linuxPlatform.paths,
      );
      addTearDown(built.dispose);
      await pumpEventQueue();

      verify(
        () => agents.bindRuntime(
          ready.runtime,
          contextSize: 1024,
          systemPrompt: _systemPrompt,
          modelIdentity: _identity,
        ),
      ).called(1);
    });

    test('attaches nothing while the provider is not ready', () async {
      statusController
        ..add(const ProviderStatusUnconfigured())
        ..add(
          const ProviderStatusConnecting(
            model: ProviderModelRef(providerId: 'openrouter', modelId: 'm'),
          ),
        );
      await pumpEventQueue();

      verifyNever(
        () => agents.bindRuntime(
          any(),
          contextSize: any(named: 'contextSize'),
          systemPrompt: any(named: 'systemPrompt'),
          modelIdentity: any(named: 'modelIdentity'),
        ),
      );
      verifyNever(() => session.recordModelChange(any()));
    });

    // ── clear ───────────────────────────────────────────────

    test(
      'clear requests a fresh graph and leaves the old transcript intact',
      () async {
        expect(await useCase.clear(), isA<ConversationLoaded>());
        verify(() => replacement.clear('open')).called(1);
        verifyNever(() => session.recordModelChange(any()));
        verifyNever(() => session.addNotice(any()));
      },
    );

    test('a refused replacement does not discard the draft', () async {
      const draft = ComposerDraft('id', 'unsent');
      snapshots.add(snapshot(draft: draft));
      when(
        () => replacement.clear('open'),
      ).thenAnswer((_) async => const ConversationBusy());
      expect(await useCase.clear(), isA<ConversationBusy>());
      expect(useCase.draft, same(draft));
      verifyNever(() => agents.discardDraft(any()));
    });

    // ── addSystemMessage ────────────────────────────────────

    test('addSystemMessage forwards a notice to the repo', () {
      useCase.addSystemMessage('hello');
      verify(() => session.addNotice('hello')).called(1);
    });

    // ── subagents ───────────────────────────────────────────

    test('nameOf reads the name from the repo', () {
      when(() => agents.nameOf('sub-1')).thenReturn(const AgentName('SCOUT'));

      expect(useCase.nameOf('sub-1'), 'SCOUT');
    });

    test('endSubagent answers with what the repo did', () async {
      when(
        () => agents.endSubagent(any()),
      ).thenAnswer((_) async => const AgentStopping());

      expect(await useCase.endSubagent('subagent:0'), isA<AgentStopping>());
      verify(() => agents.endSubagent('subagent:0')).called(1);
    });

    test('endSubagentsOf answers with what the repo did', () async {
      when(
        () => agents.endSubagentsOf(primaryAgentSessionId),
      ).thenAnswer((_) async => const AgentNotRunning());

      expect(
        await useCase.endSubagentsOf(primaryAgentSessionId),
        isA<AgentNotRunning>(),
      );
    });

    test('hasRunningSubagents reads the roster from the repo', () {
      when(
        () => agents.hasRunningSubagents(primaryAgentSessionId),
      ).thenReturn(true);

      expect(useCase.hasRunningSubagents(primaryAgentSessionId), isTrue);
    });

    test('clearSettledSubagents forwards to the repo', () {
      when(() => agents.clearSettledSubagents()).thenAnswer((_) async {});
      useCase.clearSettledSubagents();
      verify(() => agents.clearSettledSubagents()).called(1);
    });

    group('debugView', () {
      test('starts on the whole record', () {
        expect(useCase.debugView.value, isFalse);
      });

      test('flips and announces each time', () async {
        final changes = <bool>[];
        final sub = useCase.debugView.listen(changes.add);
        addTearDown(sub.cancel);

        useCase.toggleDebugView();
        expect(useCase.debugView.value, isTrue);
        useCase.toggleDebugView();
        expect(useCase.debugView.value, isFalse);
        await Future<void>.delayed(Duration.zero);

        expect(changes, [false, true, false]);
      });
    });

    // ── palette commands ────────────────────────────────────

    group('palette commands', () {
      Command commandById(String id) =>
          useCase.commands.firstWhere((command) => command.id == id);

      Future<Availability> firstGate(Command command) async {
        final gates = <Availability>[];
        final sub = command.availability.listen(gates.add);
        addTearDown(sub.cancel);
        await Future<void>.delayed(Duration.zero);
        return gates.first;
      }

      const turnInFlight = TurnInProgress(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.turnInFlight,
        activity: TurnActivity.thinking,
      );

      test('contributes the chat commands', () {
        expect(
          useCase.commands.map((command) => command.id),
          containsAll([
            'chat.stop',
            'chat.clear',
            'chat.reasoning_effort',
            'chat.load',
            'chat.rewind',
            'chat.discard_draft',
            'chat.retry_save',
            'chat.compact',
            'chat.debugView',
          ]),
        );
      });

      test('discard only releases a currently held draft', () async {
        final command = commandById('chat.discard_draft');
        const answers = Answers.empty();
        expect(await firstGate(command), isA<Unavailable>());
        expect(await command.flow.invoke(answers), isA<CommandRejected>());
        verifyNever(() => agents.discardDraft(any()));
        snapshots.add(snapshot(draft: const ComposerDraft('held', 'edit')));
        expect(await firstGate(command), isA<Available>());
        when(() => agents.discardDraft('held')).thenAnswer((_) async => false);
        expect(await command.flow.invoke(answers), isA<CommandRejected>());
        when(() => agents.discardDraft('held')).thenAnswer((_) async => true);
        expect(await command.flow.invoke(answers), isA<CommandRan>());
        verify(() => agents.discardDraft('held')).called(2);
      });

      test('retry save tracks pending writes and reports durability', () async {
        final command = commandById('chat.retry_save');
        const answers = Answers.empty();
        expect(await firstGate(command), isA<Unavailable>());
        needsSave.add(true);
        expect(await firstGate(command), isA<Available>());
        when(agents.retrySave).thenAnswer((_) async => false);
        expect(await command.flow.invoke(answers), isA<CommandRejected>());
        when(agents.retrySave).thenAnswer((_) async => true);
        expect(await command.flow.invoke(answers), isA<CommandRan>());
        needsSave.add(false);
        expect(await firstGate(command), isA<Unavailable>());
      });

      group('reasoning effort', () {
        const effortKey = ParamKey<String>('effort');

        test('is found by think, and runs on what the model offers', () async {
          final command = commandById('chat.reasoning_effort');
          expect(command.keywords, contains('think'));
          expect(command.shortcut, 'Ctrl+E');

          stubReadyPrimary();
          expect(await firstGate(command), isA<Unavailable>());
          stubReadyPrimary(supportsReasoning: true);
          expect(await firstGate(command), isA<Available>());
        });

        test('is unavailable without a model', () async {
          when(
            () => providers.status,
          ).thenReturn(const ProviderStatusUnconfigured());

          final gate = await firstGate(commandById('chat.reasoning_effort'));
          expect((gate as Unavailable).reason, 'no model loaded');
        });

        test('rejects a mode the model stopped offering since the pick '
            'opened', () async {
          stubReadyPrimary(supportsReasoning: true);
          final command = commandById('chat.reasoning_effort');
          final param = command.flow.next(const Answers.empty())!;
          final options = await (param as ChoiceParam<String>).options.first;
          expect(options.map((option) => option.value), contains('high'));

          stubReadyPrimary();
          final answers = const Answers.empty().put(effortKey, 'high');
          final result = await command.flow.invoke(answers);

          expect(
            result,
            isA<CommandRejected>().having(
              (rejected) => rejected.reason,
              'reason',
              'the model no longer offers high',
            ),
          );
          expect(useCase.reasoningMode.value, 'auto');
        });

        test('offers each mode, marking the current one and what auto comes '
            'to', () async {
          stubReadyPrimary(supportsReasoning: true, defaultEffort: 'medium');
          useCase.setReasoning('low');
          final command = commandById('chat.reasoning_effort');

          final param = command.flow.next(const Answers.empty())!;
          final options = await (param as ChoiceParam<String>).options.first;
          expect(options.map((option) => option.value), [
            'auto',
            'off',
            'low',
            'medium',
            'high',
          ]);
          expect(options.first.detail, 'the provider picks medium');
          expect(options[2].detail, 'current');
          expect(options[1].detail, isNull);

          final answers = const Answers.empty().put(effortKey, 'high');
          expect(command.flow.next(answers), isNull);
          expect(await command.flow.invoke(answers), isA<CommandRan>());
          expect(useCase.reasoningMode.value, 'high');
        });

        test(
          'marks auto current with the provider default beside it',
          () async {
            stubReadyPrimary(supportsReasoning: true, defaultEffort: 'medium');
            final param = commandById(
              'chat.reasoning_effort',
            ).flow.next(const Answers.empty())!;
            final options = await (param as ChoiceParam<String>).options.first;
            expect(
              options.first.detail,
              'current · the provider picks medium',
            );
          },
        );
      });

      group('debug view', () {
        Future<List<CommandStatus?>> statusesOf(Command command) async {
          final statuses = <CommandStatus?>[];
          final sub = command.status.listen(statuses.add);
          addTearDown(sub.cancel);
          await Future<void>.delayed(Duration.zero);
          return statuses;
        }

        test('is always available', () async {
          expect(
            await firstGate(commandById('chat.debugView')),
            isA<Available>(),
          );
        });

        test('invoking it flips the view', () async {
          expect(
            await commandById(
              'chat.debugView',
            ).flow.invoke(const Answers.empty()),
            isA<CommandRan>(),
          );

          expect(useCase.debugView.value, isTrue);
        });

        test('its row says nothing while the record is shown', () async {
          expect(await statusesOf(commandById('chat.debugView')), [null]);
        });

        test('its row says so while the debug view is on', () async {
          final command = commandById('chat.debugView');
          final statuses = await statusesOf(command);

          useCase.toggleDebugView();
          await Future<void>.delayed(Duration.zero);

          expect(statuses, hasLength(2));
          expect(statuses.last?.spans.single.text, '● debug view');
          expect(statuses.last?.spans.single.tone, PaneTone.info);
        });

        test('its row clears again once the record is back', () async {
          final command = commandById('chat.debugView');
          useCase.toggleDebugView();
          final statuses = await statusesOf(command);

          useCase.toggleDebugView();
          await Future<void>.delayed(Duration.zero);

          expect(statuses.first, isNotNull);
          expect(statuses.last, isNull);
        });
      });

      group('rewind', () {
        test('asks the surface to start the pick', () async {
          final requests = <void>[];
          final sub = useCase.rewindRequests.listen(requests.add);
          addTearDown(sub.cancel);
          final command = commandById('chat.rewind');
          expect(await firstGate(command), isA<Available>());

          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRan>(),
          );

          await Future<void>.delayed(Duration.zero);
          expect(requests, hasLength(1));
        });

        test('is unavailable mid-turn', () async {
          when(() => session.state).thenReturn(turnInFlight);
          when(
            () => session.conversationPhase,
          ).thenReturn(ConversationPhase.turnInFlight);
          final requests = <void>[];
          final sub = useCase.rewindRequests.listen(requests.add);
          addTearDown(sub.cancel);
          final command = commandById('chat.rewind');

          final gate = await firstGate(command);
          expect((gate as Unavailable).reason, 'turn in progress');
          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRejected>(),
          );
          await Future<void>.delayed(Duration.zero);
          expect(requests, isEmpty);
        });
      });

      test('requires confirmation for the same active conversation', () async {
        when(() => session.transcript).thenReturn(_transcript(id: 'now'));
        final command = commandById('chat.clear_all');
        final flow = command.flow;
        const empty = Answers.empty();
        final param = flow.next(empty)! as ConfirmParam;
        expect(param.danger, isTrue);
        expect(await flow.invoke(empty), isA<CommandRejected>());
        expect(
          await flow.invoke(empty.put(param.key, false)),
          isA<CommandRejected>(),
        );
        final confirmed = empty.put(param.key, true);
        expect(flow.next(confirmed), isNull);
        when(() => session.transcript).thenReturn(_transcript(id: 'changed'));
        expect(await flow.invoke(confirmed), isA<CommandRejected>());
        verifyNever(agents.clearOtherConversations);
        when(() => session.transcript).thenReturn(_transcript(id: 'now'));
        when(
          agents.clearOtherConversations,
        ).thenAnswer((_) async => const ConversationsCleared());
        expect(await flow.invoke(confirmed), isA<CommandRan>());
        when(
          agents.clearOtherConversations,
        ).thenAnswer((_) async => const ClearConversationsFailed('locked'));
        expect(await flow.invoke(confirmed), isA<CommandRejected>());
        verifyNever(() => replacement.clear(any()));
      });

      group('load', () {
        const conversationKey = ParamKey<String>('conversation');

        test('lists saved conversations other than the current one', () async {
          when(() => session.transcript).thenReturn(_transcript(id: 'now'));
          when(() => agents.conversations()).thenAnswer(
            (_) async => [
              _summary('now', firstUserMessage: 'this one'),
              _summary('then', firstUserMessage: 'that one'),
            ],
          );
          final command = commandById('chat.load');
          expect(await firstGate(command), isA<Available>());

          final param = command.flow.next(const Answers.empty())!;
          expect(param, isA<ChoiceParam<String>>());
          final choice = param as ChoiceParam<String>;
          expect(choice.filter, isA<SearchFilter<String>>());
          final options = await choice.options.first;
          expect(options.single.value, 'then');
          expect(options.single.detail, 'that one');
          expect(options.single.label, startsWith('~/proj · '));

          final answers = const Answers.empty().put(conversationKey, 'then');
          expect(command.flow.next(answers), isNull);
        });

        test('loads the pick', () async {
          when(
            () => replacement.load('open', 'then'),
          ).thenAnswer((_) async => const ConversationLoaded());
          final answers = const Answers.empty().put(conversationKey, 'then');

          expect(
            await commandById('chat.load').flow.invoke(answers),
            isA<CommandRan>(),
          );
          verify(() => replacement.load('open', 'then')).called(1);
        });

        test('rejects a pick that has since vanished', () async {
          when(
            () => replacement.load('open', 'gone'),
          ).thenAnswer((_) async => const ConversationNotFound());
          final answers = const Answers.empty().put(conversationKey, 'gone');

          final result = await commandById('chat.load').flow.invoke(answers);
          expect(result, isA<CommandRejected>());
          expect(
            (result as CommandRejected).reason,
            'conversation no longer exists',
          );
        });

        test('explains why a superseded load was skipped', () async {
          when(
            () => replacement.load('open', 'then'),
          ).thenAnswer((_) async => const ConversationSuperseded());
          final answers = const Answers.empty().put(conversationKey, 'then');

          final result = await commandById('chat.load').flow.invoke(answers);
          expect(
            (result as CommandRejected).reason,
            'the session changed before the conversation could load',
          );
        });

        test('is unavailable without a model', () async {
          when(
            () => providers.status,
          ).thenReturn(const ProviderStatusUnconfigured());
          final command = commandById('chat.load');

          final gate = await firstGate(command);
          expect((gate as Unavailable).reason, 'no model loaded');
          final answers = const Answers.empty().put(conversationKey, 'x');
          expect(await command.flow.invoke(answers), isA<CommandRejected>());
          verifyNever(() => replacement.load('open', any()));
        });

        test('is unavailable mid-turn', () async {
          when(() => session.state).thenReturn(turnInFlight);
          when(
            () => session.conversationPhase,
          ).thenReturn(ConversationPhase.turnInFlight);

          final gate = await firstGate(commandById('chat.load'));
          expect((gate as Unavailable).reason, 'turn in progress');
        });

        test(
          'is unavailable while a subagent runs, until it settles',
          () async {
            when(() => agents.hasOutstandingWork).thenReturn(true);
            when(() => agents.subagents).thenReturn(const [
              WorkerSummary(
                id: 'sub',
                name: AgentName('SUB'),
                status: WorkerStatus.running,
              ),
            ]);
            final gates = <Availability>[];
            final sub = commandById('chat.load').availability.listen(gates.add);
            addTearDown(sub.cancel);
            await Future<void>.delayed(Duration.zero);
            expect(
              (gates.single as Unavailable).reason,
              'subagents still running',
            );

            when(() => agents.subagents).thenReturn(const [
              WorkerSummary(
                id: 'sub',
                name: AgentName('SUB'),
                status: WorkerStatus.completed,
              ),
            ]);
            when(() => agents.hasOutstandingWork).thenReturn(false);
            availability.add(true);
            await Future<void>.delayed(Duration.zero);
            expect(gates.last, isA<Available>());
          },
        );
      });

      group('compact', () {
        setUp(() {
          when(() => session.transcript).thenReturn(_foldableTranscript());
          when(
            () => session.beginCompactionTurn(any()),
          ).thenAnswer((_) async => true);
        });

        test('runs when idle with foldable history', () async {
          final command = commandById('chat.compact');
          expect(command.flow.next(const Answers.empty()), isNull);
          expect(await firstGate(command), isA<Available>());

          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRan>(),
          );
          verify(() => session.beginCompactionTurn(any())).called(1);
        });

        test('is gated on a loaded model', () async {
          when(
            () => providers.status,
          ).thenReturn(const ProviderStatusUnconfigured());
          final command = commandById('chat.compact');

          final gate = await firstGate(command);
          expect(gate, isA<Unavailable>());
          expect((gate as Unavailable).reason, 'no model loaded');
          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRejected>().having(
              (rejected) => rejected.reason,
              'reason',
              'no model loaded',
            ),
          );
          verifyNever(() => session.beginCompactionTurn(any()));
        });

        test('is gated on the primary being idle', () async {
          when(() => session.state).thenReturn(turnInFlight);
          when(
            () => session.conversationPhase,
          ).thenReturn(ConversationPhase.turnInFlight);
          final command = commandById('chat.compact');

          final gate = await firstGate(command);
          expect(gate, isA<Unavailable>());
          expect((gate as Unavailable).reason, 'turn in progress');
          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRejected>(),
          );
        });

        test('is gated on there being history to fold', () async {
          when(() => session.transcript).thenReturn(
            _transcript(),
          );
          final command = commandById('chat.compact');

          final gate = await firstGate(command);
          expect(gate, isA<Unavailable>());
          expect((gate as Unavailable).reason, 'nothing to compact');
          expect(
            await command.flow.invoke(const Answers.empty()),
            isA<CommandRejected>(),
          );
        });

        test('re-evaluates on every conversation tick', () async {
          final command = commandById('chat.compact');
          final gates = <Availability>[];
          final sub = command.availability.listen(gates.add);
          addTearDown(sub.cancel);
          await Future<void>.delayed(Duration.zero);

          when(() => session.transcript).thenReturn(
            _transcript(),
          );
          snapshots.add(
            snapshot(
              conversation: ConversationIdle(
                timeline: ConversationTimeline.of([]),
                conversationPhase: ConversationPhase.idle,
              ),
            ),
          );
          await Future<void>.delayed(Duration.zero);

          expect(gates, [isA<Available>(), isA<Unavailable>()]);
        });
      });

      test('stop follows a participant while the primary stays idle', () async {
        final command = commandById('chat.stop');
        final participant = _MockAgentSession();
        observe(snapshot(id: 'call', conversation: turnInFlight));
        when(() => participant.stream).thenAnswer((_) => const Stream.empty());
        when(() => agents.sessionFor('call')).thenReturn(participant);
        when(
          () => agents.capabilitiesOf('call'),
        ).thenReturn(SessionCapabilities.participant);
        when(() => agents.submitTo('call', 'hello')).thenReturn(true);
        useCase.viewSession('call');
        expect(useCase.canCompose('call'), isTrue);
        expect(useCase.canRewind, isFalse);
        final rewind = commandById('chat.rewind');
        expect(await firstGate(rewind), isA<Unavailable>());
        expect(
          await rewind.flow.invoke(const Answers.empty()),
          isA<CommandRejected>(),
        );
        expect(await useCase.submit(message: 'hello', to: 'call'), isTrue);
        expect(await firstGate(command), isA<Available>());
        expect(
          await command.flow.invoke(const Answers.empty()),
          isA<CommandRan>(),
        );
        verify(() => agents.cancelTurn('call')).called(1);
        verifyNever(() => agents.cancelTurn(primaryAgentSessionId));
      });

      test('stop is gated on a turn being in flight', () async {
        final command = commandById('chat.stop');
        final idleGate = await firstGate(command);
        expect(idleGate, isA<Unavailable>());
        expect((idleGate as Unavailable).reason, 'no turn running');
        expect(
          await command.flow.invoke(const Answers.empty()),
          isA<CommandRejected>(),
        );

        snapshots.add(snapshot(conversation: turnInFlight));
        await pumpEventQueue();
        expect(await firstGate(command), isA<Available>());
        expect(
          await command.flow.invoke(const Answers.empty()),
          isA<CommandRan>(),
        );
        verify(() => agents.cancelTurn(primaryAgentSessionId)).called(1);
      });

      test('clear confirms then clears when ready', () async {
        final command = commandById('chat.clear');
        expect(await firstGate(command), isA<Available>());

        final confirm = command.flow.next(const Answers.empty())!;
        expect(confirm, isA<ConfirmParam>());
        expect((confirm as ConfirmParam).danger, isTrue);

        final answers = const Answers.empty().put(confirm.key, true);
        expect(command.flow.next(answers), isNull);
        expect(await command.flow.invoke(answers), isA<CommandRan>());
        verify(() => replacement.clear('open')).called(1);
      });

      test(
        'clear is unavailable and rejects when no model is loaded',
        () async {
          when(
            () => providers.status,
          ).thenReturn(const ProviderStatusUnconfigured());
          final command = commandById('chat.clear');
          final gate = await firstGate(command);
          expect(gate, isA<Unavailable>());
          expect((gate as Unavailable).reason, 'no model loaded');

          final answers = const Answers.empty().put(
            const ParamKey<bool>('clearConfirm'),
            true,
          );
          expect(await command.flow.invoke(answers), isA<CommandRejected>());
          verifyNever(() => replacement.clear(any()));
        },
      );
    });
  });
}

TurnOptions _capturedOptions(_MockAgentRepository agents) =>
    verify(() => agents.submit('hi', captureAny())).captured.single
        as TurnOptions;

/// A stand-in for the primary's history. The use case reads where the
/// conversation lives and whether it could be folded; the rest of the surface
/// belongs to the repository and never reaches here.
final class _Transcript implements AgentTranscript {
  _Transcript({
    this.conversationId = 'c-1',
    this.workingDirectory = '/work',
    this.hasFoldableHistory = false,
  });

  @override
  final String conversationId;

  @override
  final String workingDirectory;

  @override
  final bool hasFoldableHistory;

  @override
  String get agentId => primaryAgentSessionId;

  @override
  DateTime get createdAt => DateTime.utc(2025);

  @override
  DateTime get updatedAt => DateTime.utc(2025);

  @override
  List<ConversationEntry> get entries => const [];

  @override
  bool get isEmpty => !hasFoldableHistory;

  @override
  Transcript get transcript =>
      throw UnimplementedError('the use case reads the session, not this');

  @override
  ConversationTimeline get timeline =>
      throw UnimplementedError('the use case reads the session, not this');
}

/// An empty primary transcript.
AgentTranscript _transcript({
  String id = 'c-1',
  String workingDirectory = '/work',
}) => _Transcript(conversationId: id, workingDirectory: workingDirectory);

ConversationSummary _summary(String id, {required String firstUserMessage}) =>
    ConversationSummary(
      id: id,
      workingDirectory: '/home/j/proj',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      firstUserMessage: firstUserMessage,
      searchText: firstUserMessage.toLowerCase(),
    );

/// A transcript with a user message since its last compaction.
AgentTranscript _foldableTranscript() => _Transcript(hasFoldableHistory: true);

ProviderStatusReady _ready({
  required bool supportsReasoning,
  String providerId = 'openrouter',
  String? defaultEffort,
}) => ProviderStatusReady(
  model: ResolvedModel(
    ref: ProviderModelRef(
      providerId: providerId,
      modelId: 'openai/gpt-4o-mini',
    ),
    name: 'GPT-4o mini',
    providerName: 'OpenRouter',
    contextWindow: 1024,
    supportsTools: true,
    reasoning: supportsReasoning
        ? ProviderReasoningEfforts(
            efforts: const ['low', 'medium', 'high'],
            canDisable: true,
            defaultEffort: defaultEffort,
          )
        : null,
  ),
  runtime: _MockAgentRuntime(),
  maxAgents: 3,
  deviceBytes: null,
);

ChatConfigKeys _testConfigKeys() {
  return ChatConfigKeys(
    systemPrompt: _globalString('prompt.system'),
    voice: ChatConfigKeys.defaults(defaultSystemPrompt: '').voice,
    speechSpeed: ChatConfigKeys.defaults(defaultSystemPrompt: '').speechSpeed,
    memoryCompactionRatio: _globalDouble('memory.compaction_ratio'),
    maxToolCallCharacters: _globalInt('tools.max_call_characters'),
    sampling: ChatSamplingConfigKeys.defaults(),
  );
}

ConfigKey<int> _globalInt(String id) => ConfigKey<int>(
  id: id,
  path: [id],
  codec: ConfigCodecs.integers,
  defaultValue: () => defaultMaxToolCallCharacters,
  field: const NumericField(
    label: 'n',
    description: 'd',
    min: 0,
    max: 100000,
    step: 1,
  ),
);

ConfigKey<String> _globalString(String id) => ConfigKey<String>(
  id: id,
  path: [id],
  codec: ConfigCodecs.strings,
  defaultValue: () => 'prompt',
  field: const OpaqueField(label: 's', description: 'd'),
);

ConfigKey<double> _globalDouble(String id) => ConfigKey<double>(
  id: id,
  path: [id],
  codec: ConfigCodecs.doubles,
  defaultValue: () => defaultCompactionRatio,
  field: const NumericField(
    label: 'r',
    description: 'd',
    min: 0,
    max: 1,
    step: 0.05,
  ),
);
