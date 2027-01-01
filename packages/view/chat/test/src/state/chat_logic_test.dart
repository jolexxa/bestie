import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        AgentRunFailureReason,
        AgentRuntime,
        AgentRuntimeRejectionReason,
        InterruptionAccepted,
        InterruptionRejected;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_data.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart';
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_chat_view/src/state/models/chat_phase.dart';
import 'package:bestie_chat_view/src/state/models/escape_stop.dart';
import 'package:bestie_chat_view/src/state/selection/selection.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

import '../../helpers/rewind.dart';

final RewindTarget _first = target('m1');
final RewindTarget _second = target('m2');

class _MockAgentsUseCase extends Mock implements AgentsUseCase {
  _MockAgentsUseCase() {
    when(() => capabilitiesOf(any())).thenReturn(SessionCapabilities.observer);
    when(
      () => capabilitiesOf(primaryAgentSessionId),
    ).thenReturn(SessionCapabilities.primary);
    when(() => rewindTargets).thenReturn([_first, _second]);
    when(() => voiceChanges).thenAnswer((_) => const Stream.empty());
  }
}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

class _MockAgentRuntime extends Mock implements AgentRuntime {}

class _FakeAgentRuntime extends Fake implements AgentRuntime {}

const _writeAsk = FilesystemApproval(
  id: 'write-access-1',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get',
  agentId: 'primary',
);

ProviderStatusReady _ready({
  ProviderReasoning? reasoning,
  AgentRuntime? runtime,
}) => ProviderStatusReady(
  model: ResolvedModel(
    ref: _modelRef,
    name: 'GPT-4o mini',
    providerName: 'OpenRouter',
    contextWindow: 1024,
    supportsTools: true,
    reasoning: reasoning,
  ),
  runtime: runtime ?? _MockAgentRuntime(),
  maxAgents: 1,
  deviceBytes: null,
);

const _modelRef = ProviderModelRef(
  providerId: 'openrouter',
  modelId: 'openai/gpt-4o-mini',
);

const ProviderStatus _connecting = ProviderStatusConnecting(model: _modelRef);

const ProviderStatus _unconfigured = ProviderStatusUnconfigured();

const ProviderStatus _failed = ProviderStatusFailed(
  failure: ProviderAuthFailed('boom'),
  model: _modelRef,
);

ConversationIdle _idleState({List<TimelineItem> timelineItems = const []}) =>
    ConversationIdle(
      timeline: ConversationTimeline.of(timelineItems),
      conversationPhase: ConversationPhase.idle,
    );

TurnInProgress _turnInProgress({
  List<TimelineItem> timelineItems = const [],
  TurnActivity activity = TurnActivity.thinking,
}) => TurnInProgress(
  timeline: ConversationTimeline.of(timelineItems),
  conversationPhase: ConversationPhase.turnInFlight,
  activity: activity,
);

TranscriptParagraphBlock _para(String text) =>
    TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text);

/// A user message opening the turn [turn]; its id doubles as the turn by
/// default, so consecutive messages open consecutive turns.
MessageTimelineItem _msg(String id, {int? turn}) => MessageTimelineItem(
  id: id,
  role: Role.user,
  timestamp: DateTime.utc(2025),
  responseId: turn ?? id.hashCode,
  blocks: [_para('hi')],
);

MessageTimelineItem _assistant(
  List<TranscriptBlock> blocks, {
  bool running = true,
  String id = 'a',
  int turn = 0,
}) => MessageTimelineItem(
  id: id,
  role: Role.assistant,
  timestamp: DateTime.utc(2025),
  responseId: turn,
  blocks: blocks,
  running: running,
);

List<TimelineItem> _twoMessages() => [_msg('m1'), _msg('m2')];

/// Two user messages, each answered: rewind targets sit at 0 and 2.
List<TimelineItem> _twoExchanges() => [
  _msg('m1', turn: 1),
  _assistant([_para('a')], running: false, id: 'a1', turn: 1),
  _msg('m2', turn: 2),
  _assistant([_para('b')], running: false, id: 'a2', turn: 2),
];

final _epoch = DateTime.utc(2026);

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeAgentRuntime());
    registerFallbackValue(_first);
  });

  group('ReadyState.phase', () {
    late ReadyState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = ReadyState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('is idle while the agent at hand rests', () {
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      expect(state.phase, ChatPhase.idle);
      expect(state.generating, isFalse);
      expect(state.rewinding, isFalse);
    });

    test('rewind and setup belong exclusively to the primary', () {
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.canRewind).thenReturn(true);
      expect(state.canRewind, isTrue);
      when(() => useCase.viewedSessionId).thenReturn('call');
      when(
        () => useCase.capabilitiesOf('call'),
      ).thenReturn(SessionCapabilities.participant);
      when(() => useCase.voiceState).thenReturn(
        const VoiceCallState(
          id: 'call',
          phase: VoicePhase.listening,
          partial: 'hello…',
        ),
      );
      expect(state.canRewind, isFalse);
      expect(state.sandboxSetup, isNull);
      expect(state.readonly, isFalse);
      expect(state.placeholder, 'hello…');
    });

    test('reflects an agent at hand that is still working', () {
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(
        _turnInProgress(activity: TurnActivity.executingTools),
      );
      expect(state.phase, ChatPhase.executingTool);
      expect(state.generating, isTrue);
      expect(state.isPrimaryTurnActive, isFalse);
    });
  });

  group('ReadyState.ConversationStateChanged', () {
    late ReadyState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late SelectionLogic selectionLogic;

    setUp(() {
      state = ReadyState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      selectionLogic = SelectionLogic()
        ..start()
        ..input(const TimelineShapeChanged([0, 0]));
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider)
        ..set<SelectionLogic>(selectionLogic)
        ..set<InspectorLogic>(InspectorLogic()..start());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
    });

    tearDown(() => selectionLogic.dispose());

    test('an unsolicited in-flight turn rides into TurnActiveState', () {
      final turn = _turnInProgress();
      when(() => useCase.conversationState).thenReturn(turn);

      final t = state.handleInput(ConversationStateChanged(turn));

      expect(t.stateType, TurnActiveState);
    });

    test('an idle change stays in ReadyState', () {
      final idle = _idleState();
      when(() => useCase.conversationState).thenReturn(idle);

      final t = state.handleInput(ConversationStateChanged(idle));

      expect(t.stateType, ReadyState);
    });
  });

  group('ReadyState.ProviderStatusChanged', () {
    late ReadyState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = ReadyState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('a ready provider keeps the chat ready', () {
      final t = state.handleInput(ProviderStatusChanged(_ready()));
      expect(t.stateType, ReadyState);
    });

    test('a reconnecting provider moves to ConnectingState', () {
      final t = state.handleInput(const ProviderStatusChanged(_connecting));
      expect(t.stateType, ConnectingState);
    });

    test('Cancel targets an active participant when the primary is idle', () {
      when(() => useCase.viewedSessionId).thenReturn('call');
      when(
        () => useCase.capabilitiesOf('call'),
      ).thenReturn(SessionCapabilities.participant);
      when(
        () => useCase.conversationStateOf('call'),
      ).thenReturn(_turnInProgress());
      when(() => useCase.hasQueuedFollowUpsFor('call')).thenReturn(false);
      state.handleInput(const Cancel());
      verify(() => useCase.cancelTurn('call')).called(1);
      verifyNever(() => useCase.cancelTurn(primaryAgentSessionId));
    });

    test("Cancel stops the viewed agent's jobs instead of a turn", () {
      when(() => useCase.conversationState).thenReturn(_idleState());
      final tools = _MockToolsUseCase();
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => tools.stopJobsOf(primaryAgentSessionId),
      ).thenReturn(const JobsStopping());
      final zoneLogic = AgentsZoneLogic()
        ..start()
        ..input(
          ZoneJobsChanged({
            primaryAgentSessionId: [_job('call-1')],
          }),
        );
      addTearDown(zoneLogic.dispose);
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider)
        ..set<ToolsUseCase>(tools)
        ..set<AgentsZoneLogic>(zoneLogic);

      final t = state.handleInput(const Cancel());

      expect(t.stateType, ReadyState);
      verify(() => tools.stopJobsOf(primaryAgentSessionId)).called(1);
    });
  });

  group('rewind entry', () {
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late _MockToolsUseCase tools;
    late _MockSandboxUseCase sandbox;
    late ChatData data;
    late SelectionLogic selectionLogic;
    late AgentsZoneLogic zoneLogic;
    late FakeContext ctx;

    FakeContext contextFor(ChatState state) => state.createFakeContext()
      ..set<ChatData>(data)
      ..set<AgentsUseCase>(useCase)
      ..set<ProviderUseCase>(provider)
      ..set<ToolsUseCase>(tools)
      ..set<SelectionLogic>(selectionLogic)
      ..set<InspectorLogic>(InspectorLogic()..start())
      ..set<AgentsZoneLogic>(zoneLogic);

    setUp(() {
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      tools = _MockToolsUseCase();
      sandbox = _MockSandboxUseCase();
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxReady()));
      when(
        () => sandbox.pendingApproval,
      ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
      data = ChatData();
      selectionLogic = SelectionLogic()
        ..start()
        ..input(const TimelineShapeChanged([0, 0, 0, 0]));
      zoneLogic = AgentsZoneLogic()..start();
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => useCase.conversationStateOf(any()),
      ).thenReturn(_idleState(timelineItems: _twoExchanges()));
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.canRewind).thenReturn(true);
      when(() => useCase.hasRunningSubagents(any())).thenReturn(false);
      when(
        () => useCase.endSubagentsOf(any()),
      ).thenReturn(const AgentStopping());
      when(() => tools.stopJobsOf(any())).thenReturn(const JobsStopping());
    });

    tearDown(() {
      selectionLogic.dispose();
      zoneLogic.dispose();
    });

    group('ReadyState.EscapePressed', () {
      late ReadyState state;

      setUp(() {
        state = ReadyState();
        ctx = contextFor(state);
      });

      Transition press(Duration at) => withClock(
        Clock.fixed(_epoch.add(at)),
        () => state.handleInput(const EscapePressed()),
      );

      test('one Escape arms the chord and stays put', () {
        final t = press(Duration.zero);

        expect(t.stateType, ReadyState);
        expect(data.escapeArmedAt, _epoch);
        expect(ctx.outputs, isEmpty);
      });

      test('a second Escape inside the window enters rewind', () {
        press(Duration.zero);

        final t = press(escapeChordWindow);

        expect(t.stateType, RewindingState);
        expect(data.escapeArmedAt, isNull);
      });

      test('entering rewind never stops work on the first Escape', () {
        when(() => useCase.hasRunningSubagents(any())).thenReturn(true);
        fakeAsync((time) {
          press(Duration.zero);
          expect(
            press(const Duration(milliseconds: 100)).stateType,
            RewindingState,
          );
          time.elapse(escapeChordWindow);
          verifyNever(() => useCase.endSubagentsOf(any()));
        });
      });

      test('a second Escape past the window only re-arms', () {
        press(Duration.zero);
        final late = escapeChordWindow + const Duration(milliseconds: 1);

        final t = press(late);

        expect(t.stateType, ReadyState);
        expect(data.escapeArmedAt, _epoch.add(late));
      });

      test("stops the viewed agent's jobs on the way, before its "
          'subagents', () {
        when(() => useCase.hasRunningSubagents(any())).thenReturn(true);
        zoneLogic.input(
          ZoneJobsChanged({
            primaryAgentSessionId: [_job('call-1')],
          }),
        );

        expect(state.escapeStop, isA<StopsJobs>());
        fakeAsync((time) {
          press(Duration.zero);
          verifyNever(() => tools.stopJobsOf(any()));
          time.elapse(escapeChordWindow);
        });

        verify(() => tools.stopJobsOf(primaryAgentSessionId)).called(1);
        verifyNever(() => useCase.endSubagentsOf(any()));
      });

      test('stops the subagents the viewed agent started once it has no '
          'jobs', () {
        when(
          () => useCase.hasRunningSubagents(primaryAgentSessionId),
        ).thenReturn(true);

        expect(state.escapeStop, isA<StopsSubagents>());
        fakeAsync((time) {
          press(Duration.zero);
          time.elapse(escapeChordWindow);
        });

        verify(() => useCase.endSubagentsOf(primaryAgentSessionId)).called(1);
        verifyNever(() => tools.stopJobsOf(any()));
      });

      test('Escape with no work and no rewind target stays idle', () {
        when(() => useCase.canRewind).thenReturn(false);
        expect(press(Duration.zero).stateType, ReadyState);
        expect(data.escapeArmedAt, isNull);
        verifyNever(() => tools.stopJobsOf(any()));
        verifyNever(() => useCase.endSubagentsOf(any()));
      });

      test('stops nothing with nothing of the viewed agent running', () {
        expect(state.escapeStop, isA<PassesEscape>());
        press(Duration.zero);

        verifyNever(() => tools.stopJobsOf(any()));
        verifyNever(() => useCase.endSubagentsOf(any()));
      });
    });

    group('ReadyState.EnterRewind', () {
      late ReadyState state;

      setUp(() {
        state = ReadyState();
        ctx = contextFor(state);
        selectionLogic.input(const SelectItem(1));
      });

      test('lands on the latest user message and stashes the cursor', () {
        final t = state.handleInput(const EnterRewind());

        expect(t.stateType, RewindingState);
        expect(selectionLogic.value.position.itemIndex, 2);
        expect(
          data.cursorBeforeRewind,
          const SelectionPosition(itemIndex: 1, subIndex: 0),
        );
        expect(
          ctx.outputs.whereType<CursorMoved>().single.position.itemIndex,
          2,
        );
        expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
      });

      test('leaves the subagent zone first', () {
        zoneLogic
          ..input(
            const ZoneRosterChanged([
              WorkerSummary(
                id: 'sub',
                name: AgentName('SUB'),
                status: WorkerStatus.running,
              ),
            ]),
          )
          ..input(const EnterZone());
        expect(zoneLogic.value, isA<ZoneFocused>());

        state.handleInput(const EnterRewind());

        expect(zoneLogic.value, isA<ZoneIdle>());
      });

      test('offers only the selected history’s valid prompt targets', () {
        when(() => useCase.rewindTargets).thenReturn([_first]);
        expect(state.rewindTargetIndices, [0]);
        state.handleInput(const EnterRewind());
        expect(selectionLogic.value.position.itemIndex, 0);
        when(() => useCase.rewindTargets).thenReturn([]);
        expect(state.handleInput(const EnterRewind()).stateType, ReadyState);
      });

      test('is refused while a subagent is viewed', () {
        when(() => useCase.viewedSessionId).thenReturn('subagent:x');

        final t = state.handleInput(const EnterRewind());

        expect(t.stateType, ReadyState);
        expect(ctx.outputs, isEmpty);
      });

      test('is refused while the history cannot be swapped', () {
        when(() => useCase.canRewind).thenReturn(false);

        final t = state.handleInput(const EnterRewind());

        expect(t.stateType, ReadyState);
        expect(ctx.outputs, isEmpty);
      });

      test('is refused with no user message to rewind to', () {
        when(() => useCase.conversationStateOf(any())).thenReturn(
          _idleState(
            timelineItems: [
              _assistant([_para('a')]),
            ],
          ),
        );

        final t = state.handleInput(const EnterRewind());

        expect(t.stateType, ReadyState);
        expect(ctx.outputs, isEmpty);
      });
    });

    test('FailedState enters rewind too', () {
      final state = FailedState();
      ctx = contextFor(state);

      final t = state.handleInput(const EnterRewind());

      expect(t.stateType, RewindingState);
    });

    group('RewindingState', () {
      late RewindingState state;

      setUp(() {
        state = RewindingState();
        ctx = contextFor(state);
        selectionLogic.input(const SelectItem(2));
        when(() => useCase.rewindTo(any())).thenAnswer(
          (invocation) async =>
              rewound(invocation.positionalArguments.single as RewindTarget),
        );
      });

      test('reads as rewinding', () {
        expect(state.rewinding, isTrue);
        expect(state.phase, ChatPhase.rewinding);
      });

      test('RewindMoveUp hops over the answer to the previous message', () {
        final t = state.handleInput(const RewindMoveUp());

        expect(t.stateType, RewindingState);
        expect(selectionLogic.value.position.itemIndex, 0);
        expect(
          ctx.outputs.whereType<CursorMoved>().single.position.itemIndex,
          0,
        );
      });

      test('RewindMoveUp on the first message stays put', () {
        selectionLogic.input(const SelectItem(0));

        state.handleInput(const RewindMoveUp());

        expect(selectionLogic.value.position.itemIndex, 0);
        expect(ctx.outputs, isEmpty);
      });

      test('RewindMoveDown hops over the answer to the next message', () {
        selectionLogic.input(const SelectItem(0));

        state.handleInput(const RewindMoveDown());

        expect(selectionLogic.value.position.itemIndex, 2);
      });

      test('RewindMoveDown on the last message stays put', () {
        state.handleInput(const RewindMoveDown());

        expect(selectionLogic.value.position.itemIndex, 2);
        expect(ctx.outputs, isEmpty);
      });

      test('a page key hops between messages, whatever the view offers', () {
        state.handleInput(const PageTimeline(up: true, landing: 1));

        expect(selectionLogic.value.position.itemIndex, 0);

        state.handleInput(const PageTimeline(up: false));

        expect(selectionLogic.value.position.itemIndex, 2);
        expect(ctx.outputs.whereType<TimelinePageScrolled>(), isEmpty);
      });

      test('ConfirmRewind cuts back to the message under the cursor', () {
        final t = state.handleInput(const ConfirmRewind());

        expect(t.stateType, RewindingState);
        verify(() => useCase.rewindTo(_second)).called(1);
      });

      test('a participant selection exits rewind before the next key', () {
        when(() => useCase.viewedSessionId).thenReturn('call');
        when(
          () => useCase.capabilitiesOf('call'),
        ).thenReturn(SessionCapabilities.participant);
        final transition = state.handleInput(
          const ViewedSessionChanged('call'),
        );

        expect(transition.stateType, ReadyState);
        expect(ctx.outputs.whereType<ComposerFocusRequested>(), hasLength(1));
        verifyNever(() => useCase.rewindTo(any()));
      });

      test('a stale selection cannot move focus or end rewind', () {
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        final transition = state.handleInput(
          const ViewedSessionChanged('call'),
        );

        expect(transition.stateType, RewindingState);
        expect(ctx.outputs, isEmpty);
      });

      test('confirming during a session switch cannot cut primary history', () {
        when(() => useCase.viewedSessionId).thenReturn('call');
        final transition = state.handleInput(const ConfirmRewind());

        expect(transition.stateType, ReadyState);
        verifyNever(() => useCase.rewindTo(any()));
      });

      test('ConfirmRewind ignores a cursor off the user messages', () {
        selectionLogic.input(const SelectItem(1));

        state.handleInput(const ConfirmRewind());

        verifyNever(() => useCase.rewindTo(any()));
      });

      test('a follow-up that joined a turn is neither hopped to nor cut '
          'back to', () {
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(() => useCase.conversationStateOf(any())).thenReturn(
          _idleState(
            timelineItems: [
              _msg('m1', turn: 1),
              _assistant([_para('a')], running: false, id: 'a1', turn: 1),
              _msg('joined', turn: 1),
              _assistant([_para('b')], running: false, id: 'a2', turn: 1),
            ],
          ),
        );
        selectionLogic.input(const SelectItem(3));

        state.handleInput(const RewindMoveUp());
        expect(selectionLogic.value.position.itemIndex, 0);

        selectionLogic.input(const SelectItem(2));
        state.handleInput(const ConfirmRewind());

        verifyNever(() => useCase.rewindTo(any()));
      });

      test(
        'clicking a message twice cannot confirm stopping a worker',
        () async {
          final warning = RewindConfirmation(_first, {'call'});
          when(() => useCase.rewindTo(_first)).thenAnswer((_) async => warning);
          state.handleInput(const SelectTimelineItem(0));
          await pumpEventQueue();
          state.handleInput(ctx.inputs.whereType<RewindResolved>().single);
          expect(state.composer.confirmation, same(warning));
          state.handleInput(const SelectTimelineItem(0));
          verifyNever(() => useCase.rewindTo(_first, confirmed: warning));
        },
      );

      test('a click cuts back to the clicked message', () {
        state.handleInput(const SelectTimelineItem(0));

        verify(() => useCase.rewindTo(_first)).called(1);
      });

      test('a click on any other row does nothing', () {
        state.handleInput(const SelectTimelineItem(3));

        verifyNever(() => useCase.rewindTo(any()));
        expect(ctx.outputs, isEmpty);
      });

      test('pending rewind cannot be duplicated or retargeted', () async {
        final pending = Completer<RewindResult>();
        when(() => useCase.rewindTo(_second)).thenAnswer((_) => pending.future);
        state
          ..handleInput(const ConfirmRewind())
          ..handleInput(const ConfirmRewind())
          ..handleInput(const RewindMoveUp());
        expect(
          state.handleInput(const CancelRewind()).stateType,
          RewindingState,
        );
        expect(selectionLogic.value.position.itemIndex, 2);
        verify(() => useCase.rewindTo(_second)).called(1);
        expect(ctx.inputs.whereType<RewindResolved>(), isEmpty);

        final stale = target(_second.entryId);
        final ignored = state.handleInput(
          RewindResolved(stale, rewound(stale)),
        );
        expect(ignored.stateType, RewindingState);
        expect(ctx.outputs, isEmpty);

        pending.complete(rewound(_second));
        await pumpEventQueue();
        final result = ctx.inputs.whereType<RewindResolved>().single;
        expect(state.handleInput(result).stateType, ReadyState);
        expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
        expect(ctx.outputs.whereType<DraftSelected>(), isEmpty);
      });

      test('a stale target never reaches the repository', () {
        when(() => useCase.rewindTargets).thenReturn([_first]);
        expect(state.handleInput(const ConfirmRewind()).stateType, ReadyState);
        verifyNever(() => useCase.rewindTo(any()));
      });

      test(
        'a refused rewind reports failure without changing the draft',
        () async {
          when(
            () => useCase.rewindTo(_second),
          ).thenAnswer((_) async => const RewindUnavailable());
          state.handleInput(const ConfirmRewind());
          await pumpEventQueue();
          final result = ctx.inputs.whereType<RewindResolved>().single;
          expect(state.handleInput(result).stateType, ReadyState);
          expect(ctx.outputs.whereType<TurnErrorLog>(), hasLength(1));
          expect(ctx.outputs.whereType<DraftSelected>(), isEmpty);
        },
      );

      test('a late warning cannot select an entry that disappeared', () async {
        final warning = RewindConfirmation(_second, {'job'});
        when(() => useCase.rewindTo(_second)).thenAnswer((_) async => warning);
        state.handleInput(const ConfirmRewind());
        when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
        await pumpEventQueue();
        final result = ctx.inputs.whereType<RewindResolved>().single;
        expect(state.handleInput(result).stateType, ReadyState);
        verifyNever(() => useCase.rewindTo(_second, confirmed: warning));
      });

      test('CancelRewind puts the cursor back and returns to ReadyState', () {
        data.cursorBeforeRewind = const SelectionPosition(
          itemIndex: 1,
          subIndex: 0,
        );

        final t = state.handleInput(const CancelRewind());

        expect(t.stateType, ReadyState);
        expect(selectionLogic.value.position.itemIndex, 1);
        expect(
          ctx.outputs.whereType<CursorMoved>().single.position.itemIndex,
          1,
        );
      });

      test('CancelRewind without a stashed cursor leaves it be', () {
        final t = state.handleInput(const CancelRewind());

        expect(t.stateType, ReadyState);
        expect(selectionLogic.value.position.itemIndex, 2);
      });

      test('an unsolicited in-flight turn rides into TurnActiveState', () {
        final turn = _turnInProgress();
        when(() => useCase.conversationState).thenReturn(turn);

        final t = state.handleInput(ConversationStateChanged(turn));

        expect(t.stateType, TurnActiveState);
      });

      test('an idle change keeps rewinding', () {
        final idle = _idleState();
        when(() => useCase.conversationState).thenReturn(idle);

        final t = state.handleInput(ConversationStateChanged(idle));

        expect(t.stateType, RewindingState);
      });

      test('a ready provider keeps rewinding', () {
        final t = state.handleInput(ProviderStatusChanged(_ready()));

        expect(t.stateType, RewindingState);
      });

      test('a reconnecting provider routes away', () {
        final t = state.handleInput(const ProviderStatusChanged(_connecting));

        expect(t.stateType, ConnectingState);
      });
    });
  });

  group('UninitializedState.Start', () {
    late UninitializedState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = UninitializedState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
      when(() => useCase.addSystemMessage(any())).thenReturn(null);
    });

    test('routes a ready provider to InitializingState', () {
      when(() => provider.status).thenReturn(_ready());
      expect(state.handleInput(const Start()).stateType, InitializingState);
    });

    test('tells the user to configure a missing provider', () {
      when(() => provider.status).thenReturn(_unconfigured);

      expect(state.handleInput(const Start()).stateType, FailedState);
      verify(
        () => useCase.addSystemMessage(ChatStrings.providerUnconfigured),
      ).called(1);
    });

    test('a later status change routes the same way', () {
      final t = state.handleInput(const ProviderStatusChanged(_failed));

      expect(t.stateType, FailedState);
      verify(() => useCase.addSystemMessage('boom')).called(1);
    });

    test('sits idle, neither loading nor in error', () {
      expect(state.phase, ChatPhase.idle);
      expect(state.loading, isFalse);
      expect(state.error, isNull);
    });
  });

  group('InitializingState.ProviderStatusChanged', () {
    late InitializingState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late ChatData data;
    late FakeContext ctx;

    setUp(() {
      state = InitializingState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      data = ChatData();
      ctx = state.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
      when(() => useCase.addSystemMessage(any())).thenReturn(null);
    });

    test('a ready provider moves on to ready', () {
      final t = state.handleInput(ProviderStatusChanged(_ready()));

      expect(t.stateType, ReadyState);
    });

    test('connecting adds no notice of its own', () {
      state.handleInput(ProviderStatusChanged(_ready()));

      verifyNever(() => useCase.addSystemMessage(any()));
    });

    test('a connecting provider refreshes and holds', () {
      final t = state.handleInput(const ProviderStatusChanged(_connecting));

      expect(t.stateType, InitializingState);
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
    });

    test('an unconfigured provider fails with the setup notice', () {
      final t = state.handleInput(const ProviderStatusChanged(_unconfigured));

      expect(t.stateType, FailedState);
      verify(
        () => useCase.addSystemMessage(ChatStrings.providerUnconfigured),
      ).called(1);
    });

    test('a failed provider fails with its message', () {
      final t = state.handleInput(const ProviderStatusChanged(_failed));

      expect(t.stateType, FailedState);
      verify(() => useCase.addSystemMessage('boom')).called(1);
    });

    test('is loading', () {
      expect(state.phase, ChatPhase.loading);
      expect(state.loading, isTrue);
    });
  });

  group('ConnectingState', () {
    late ConnectingState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = ConnectingState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('presents as reloading', () {
      expect(state.loading, isTrue);
      expect(state.phase, ChatPhase.reloading);
    });

    test('holds while the provider is still connecting', () {
      final t = state.handleInput(const ProviderStatusChanged(_connecting));
      expect(t.stateType, ConnectingState);
    });

    test('routes once the provider settles', () {
      final t = state.handleInput(ProviderStatusChanged(_ready()));
      expect(t.stateType, InitializingState);
    });
  });

  group('TurnActiveState.phase', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('returns idle when no turn is in progress', () {
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      expect(state.phase, ChatPhase.idle);
    });

    for (final entry in const {
      TurnActivity.thinking: ChatPhase.reasoning,
      TurnActivity.responding: ChatPhase.responding,
      TurnActivity.draftingToolCall: ChatPhase.draftingTool,
      TurnActivity.executingTools: ChatPhase.executingTool,
      TurnActivity.compacting: ChatPhase.compacting,
    }.entries) {
      final activity = entry.key;
      final phase = entry.value;
      test('presents ${activity.name} as ${phase.name}', () {
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(
          () => useCase.conversationStateOf(any()),
        ).thenReturn(_turnInProgress(activity: activity));
        expect(state.phase, phase);
      });
    }
  });

  group('TurnActiveState.ConversationStateChanged', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late SelectionLogic selectionLogic;
    late FakeContext ctx;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      selectionLogic = SelectionLogic()
        ..start()
        ..input(const TimelineShapeChanged([0, 0]));
      ctx = state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider)
        ..set<SelectionLogic>(selectionLogic)
        ..set<InspectorLogic>(InspectorLogic()..start());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      when(() => useCase.cancel()).thenReturn(null);
    });

    tearDown(() => selectionLogic.dispose());

    test('rides an in-flight turn', () {
      when(() => useCase.conversationState).thenReturn(_turnInProgress());

      final t = state.handleInput(ConversationStateChanged(_turnInProgress()));

      expect(t.stateType, TurnActiveState);
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
      expect(state.isPrimaryTurnActive, isTrue);
    });

    test('a queued message starting the next turn takes the inspector that '
        'showed the last', () {
      void observe(TurnInProgress conversation) {
        when(() => useCase.conversationState).thenReturn(conversation);
        when(
          () => useCase.conversationStateOf(any()),
        ).thenReturn(conversation);
        state.handleInput(ConversationStateChanged(conversation));
      }

      observe(
        _turnInProgress(
          timelineItems: [
            _msg('m1', turn: 1),
            _assistant([_para('a')], id: 'a1', turn: 1),
          ],
        ),
      );
      expect((state.inspector as TurnViewState).turn.responseId, 1);

      observe(
        _turnInProgress(
          timelineItems: [
            _msg('m1', turn: 1),
            _assistant([_para('a')], running: false, id: 'a1', turn: 1),
            _msg('m2', turn: 2),
          ],
        ),
      );
      final shown = state.inspector as TurnViewState;
      expect(shown.turn.responseId, 2);
      expect(shown.face, TurnFace.prompt);
    });

    test('ignores an idle that landed before the turn was seen', () {
      when(() => useCase.conversationState).thenReturn(_idleState());

      final t = state.handleInput(ConversationStateChanged(_idleState()));

      expect(t.stateType, TurnActiveState);
    });

    test('settles into ReadyState once the seen turn finishes', () {
      when(() => useCase.conversationState).thenReturn(_turnInProgress());
      state.handleInput(ConversationStateChanged(_turnInProgress()));
      when(() => useCase.conversationState).thenReturn(_idleState());

      final t = state.handleInput(ConversationStateChanged(_idleState()));

      expect(t.stateType, ReadyState);
    });

    test('a failed turn logs the failure and fails', () {
      const failed = ConversationIdle(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.idle,
        failure: TurnFailure(
          reason: AgentRunFailureReason.loopFailed,
          message: 'nope',
        ),
      );
      when(() => useCase.conversationState).thenReturn(failed);

      final t = state.handleInput(const ConversationStateChanged(failed));

      expect(t.stateType, FailedState);
      expect(
        ctx.outputs.whereType<TurnErrorLog>().single.error,
        'loopFailed: nope',
      );
    });

    test('Dispose cancels the turn', () {
      state.handleInput(const Dispose());

      verify(() => useCase.cancel()).called(1);
    });
  });

  group('TurnActiveState.Cancel', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late ChatData data;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      data = ChatData();
      state.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => useCase.interruptTurn(primaryAgentSessionId),
      ).thenAnswer((_) async => const InterruptionAccepted());
    });

    Transition press(Duration at) => withClock(
      Clock.fixed(_epoch.add(at)),
      () => state.handleInput(const Cancel()),
    );

    test('with nothing queued, cancels the turn', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(false);

      final t = press(Duration.zero);

      expect(t.stateType, TurnActiveState);
      verify(() => useCase.cancelTurn(primaryAgentSessionId)).called(1);
      verifyNever(() => useCase.interruptTurn(primaryAgentSessionId));
      expect(data.escapeArmedAt, isNull);
    });

    test('with follow-ups queued, interrupts and arms the chord', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(true);

      press(Duration.zero);

      verify(() => useCase.interruptTurn(primaryAgentSessionId)).called(1);
      verifyNever(() => useCase.cancelTurn(primaryAgentSessionId));
      expect(data.escapeArmedAt, _epoch);
    });

    test('a second Escape inside the window cancels', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(true);
      press(Duration.zero);

      press(escapeChordWindow);

      verify(() => useCase.interruptTurn(primaryAgentSessionId)).called(1);
      verify(() => useCase.cancelTurn(primaryAgentSessionId)).called(1);
      expect(data.escapeArmedAt, isNull);
    });

    test('a second Escape past the window interrupts again', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(true);
      press(Duration.zero);
      final late = escapeChordWindow + const Duration(milliseconds: 1);

      press(late);

      verify(() => useCase.interruptTurn(primaryAgentSessionId)).called(2);
      verifyNever(() => useCase.cancelTurn(primaryAgentSessionId));
      expect(data.escapeArmedAt, _epoch.add(late));
    });

    test('a refused interrupt changes nothing', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(true);
      when(() => useCase.interruptTurn(primaryAgentSessionId)).thenAnswer(
        (_) async => const InterruptionRejected(
          reason: AgentRuntimeRejectionReason.compacting,
        ),
      );

      final t = press(Duration.zero);

      expect(t.stateType, TurnActiveState);
      verifyNever(() => useCase.cancelTurn(primaryAgentSessionId));
    });

    test('leaving the state disarms the chord', () {
      when(
        () => useCase.hasQueuedFollowUpsFor(primaryAgentSessionId),
      ).thenReturn(true);
      press(Duration.zero);

      state.exit();

      expect(data.escapeArmedAt, isNull);
    });
  });

  group('TurnActiveState.Submit', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late FakeContext ctx;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      ctx = state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<SelectionLogic>(SelectionLogic()..start())
        ..set<InspectorLogic>(InspectorLogic()..start());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      when(() => useCase.canSubmit).thenReturn(true);
      when(
        () => useCase.submit(
          message: any(named: 'message'),
          to: any(named: 'to'),
        ),
      ).thenAnswer((_) async => true);
    });

    test('a primary turn does not prevent typing to a participant', () async {
      when(() => useCase.viewedSessionId).thenReturn('call');
      when(
        () => useCase.capabilitiesOf('call'),
      ).thenReturn(SessionCapabilities.participant);
      state.handleInput(const Submit('new question', revision: 3));
      verify(
        () => useCase.submit(message: 'new question', to: 'call'),
      ).called(1);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      await ctx.task;
      state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);
      final accepted = ctx.outputs.single as MessageAccepted;
      expect(accepted.id, 'call');
      expect(accepted.revision, 3);
    });

    test('a read-only worker declines text and cancel', () {
      when(() => useCase.viewedSessionId).thenReturn('worker');
      state
        ..handleInput(const Submit('secret'))
        ..handleInput(const Cancel());
      verifyNever(() => useCase.submit(message: 'secret', to: 'worker'));
      verifyNever(() => useCase.cancelTurn(any()));
    });

    test('queues the message and stays in the turn', () async {
      final t = state.handleInput(const Submit('and also'));

      expect(t.stateType, TurnActiveState);
      verify(
        () => useCase.submit(message: 'and also', to: primaryAgentSessionId),
      ).called(1);
      await ctx.task;
      state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);
      expect(ctx.outputs.whereType<MessageAccepted>(), hasLength(1));
    });

    test('ignores an empty message', () {
      state.handleInput(const Submit(''));

      verifyNever(
        () => useCase.submit(
          message: any(named: 'message'),
          to: any(named: 'to'),
        ),
      );
      expect(ctx.outputs, isEmpty);
    });

    test('ignores a message the use case cannot take', () {
      when(() => useCase.canSubmit).thenReturn(false);

      state.handleInput(const Submit('and also'));

      verifyNever(
        () => useCase.submit(
          message: any(named: 'message'),
          to: any(named: 'to'),
        ),
      );
      expect(ctx.outputs, isEmpty);
    });
  });

  group('RecallDraft', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late FakeContext ctx;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      ctx = state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
    });

    test('hands the queued draft back', () {
      when(() => useCase.takeDraft(primaryAgentSessionId)).thenReturn('later');

      final t = state.handleInput(const RecallDraft());

      expect(t.stateType, TurnActiveState);
      expect(ctx.outputs.whereType<DraftRecalled>().single.text, 'later');
    });

    test('says nothing without a draft', () {
      when(() => useCase.takeDraft(primaryAgentSessionId)).thenReturn(null);

      state.handleInput(const RecallDraft());

      expect(ctx.outputs, isEmpty);
    });
  });

  group('TurnActiveState.ProviderStatusChanged', () {
    late TurnActiveState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;

    setUp(() {
      state = TurnActiveState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      when(() => useCase.cancel()).thenReturn(null);
      state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('ready status keeps the turn active', () {
      final t = state.handleInput(ProviderStatusChanged(_ready()));
      expect(t.stateType, TurnActiveState);
      verifyNever(() => useCase.cancel());
    });

    test('a reconnecting provider abandons the turn', () {
      final t = state.handleInput(const ProviderStatusChanged(_connecting));

      expect(t.stateType, ConnectingState);
      verify(() => useCase.cancel()).called(1);
    });

    test('failed status abandons the turn and transitions to FailedState', () {
      when(() => useCase.addSystemMessage(any())).thenReturn(null);

      final t = state.handleInput(const ProviderStatusChanged(_failed));

      expect(t.stateType, FailedState);
      verify(() => useCase.cancel()).called(1);
      verify(() => useCase.addSystemMessage('boom')).called(1);
    });
  });

  group('FailedState transitions', () {
    late FailedState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late FakeContext ctx;

    setUp(() {
      state = FailedState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      ctx = state.createFakeContext()
        ..set<ChatData>(ChatData())
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider);
    });

    test('shows the history on entering, with no provider to run turns', () {
      final selectionLogic = SelectionLogic()..start();
      final inspectorLogic = InspectorLogic()..start();
      addTearDown(selectionLogic.dispose);
      addTearDown(inspectorLogic.dispose);
      ctx
        ..set<SelectionLogic>(selectionLogic)
        ..set<InspectorLogic>(inspectorLogic);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(
        ConversationIdle(
          timeline: ConversationTimeline.of(_twoMessages()),
          conversationPhase: ConversationPhase.idle,
        ),
      );

      state.enter();

      expect(inspectorLogic.value, isA<TurnViewState>());
    });

    test('ProviderStatusChanged(ready) routes to InitializingState', () {
      final t = state.handleInput(ProviderStatusChanged(_ready()));
      expect(t.stateType, InitializingState);
    });

    test('ProviderStatusChanged(connecting) routes to ConnectingState', () {
      final t = state.handleInput(const ProviderStatusChanged(_connecting));
      expect(t.stateType, ConnectingState);
    });

    test('ProviderStatusChanged(failed) stays and emits StateUpdated', () {
      final t = state.handleInput(const ProviderStatusChanged(_failed));
      expect(t.stateType, FailedState);
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
    });

    test('ProviderStatusChanged(unconfigured) stays without re-noticing', () {
      final t = state.handleInput(const ProviderStatusChanged(_unconfigured));
      expect(t.stateType, FailedState);
      verifyNever(() => useCase.addSystemMessage(any()));
    });

    test('Submit with a ready provider re-fires input into ReadyState', () {
      when(() => provider.status).thenReturn(_ready());
      const submit = Submit('hi');
      final t = state.handleInput(submit);
      expect(t.stateType, ReadyState);
      expect(ctx.inputs, contains(submit));
    });

    test('Submit with a non-ready provider stays in FailedState', () {
      when(() => provider.status).thenReturn(_failed);
      final t = state.handleInput(const Submit('hi'));
      expect(t.stateType, FailedState);
      expect(ctx.inputs.whereType<Submit>(), isEmpty);
    });

    test('Empty Submit stays in FailedState', () {
      final t = state.handleInput(const Submit(''));
      expect(t.stateType, FailedState);
    });

    test('reports the turn failure when there is one', () {
      const failure = TurnFailure(
        reason: AgentRunFailureReason.loopFailed,
        message: 'the model choked',
      );
      when(() => useCase.failure).thenReturn(failure);
      expect(state.error, 'loopFailed: the model choked');
      expect(state.failure, failure);
    });

    test('falls back to an unknown error', () {
      when(() => useCase.failure).thenReturn(null);
      expect(state.error, 'Unknown error');
    });

    test('is in error', () {
      expect(state.phase, ChatPhase.error);
    });
  });

  group('sandbox setup', () {
    late ReadyState state;
    late _MockAgentsUseCase useCase;
    late _MockSandboxUseCase sandbox;
    late ChatData data;
    late FakeContext ctx;

    setUp(() {
      state = ReadyState();
      useCase = _MockAgentsUseCase();
      sandbox = _MockSandboxUseCase();
      data = ChatData();
      ctx = state.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase)
        ..set<SandboxUseCase>(sandbox);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxReady()));
      when(
        () => sandbox.pendingApproval,
      ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
      when(
        () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
      ).thenReturn(null);
    });

    for (final readiness in const [
      SandboxReady(),
      SandboxDisabled(),
      SandboxInitializationSkipped(),
      SandboxAwaitingInitialization(),
      SandboxPreparingHost(),
      SandboxProvisioning(),
      SandboxInitializationFailed('no'),
    ]) {
      test('allows composing with ${readiness.runtimeType}', () {
        when(() => sandbox.readiness).thenAnswer((_) => _seeded(readiness));
        expect(state.composer, isA<Composing>());
      });
    }

    test('names the viewed agent, or the primary when no agent has its '
        'id', () {
      when(() => useCase.viewedSessionId).thenReturn('subagent:x');
      when(
        () => useCase.nameOf('subagent:x'),
      ).thenReturn(const AgentName('SCOUT'));
      expect(state.viewedName, 'SCOUT');

      when(() => useCase.nameOf('subagent:x')).thenReturn(null);
      expect(state.viewedName, primaryAgentName);
    });

    test('a read-only agent hides setup and the composer', () {
      when(() => useCase.viewedSessionId).thenReturn('subagent:x');
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxAwaitingInitialization()));

      expect(state.composer, isA<ReadOnlyComposer>());
      expect(state.sandboxSetup, isNull);
    });

    test('rewinding takes the composer over everything else', () {
      final rewinding = RewindingState();
      rewinding.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase)
        ..set<SandboxUseCase>(sandbox);
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxAwaitingInitialization()));

      expect(rewinding.composer, isA<RewindingComposer>());
      expect(rewinding.sandboxSetup, isNull);
    });

    test('a change at a source is shown', () {
      state.handleInput(const SourceChanged());

      expect(ctx.outputs.whereType<StateUpdated>(), hasLength(1));
    });

    test('write approval keeps priority during setup', () {
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxProvisioning()));
      data.pendingApproval = _writeAsk;

      expect(
        state.composer,
        isA<ApprovalPrompt>().having(
          (prompt) => prompt.request,
          'request',
          _writeAsk,
        ),
      );
    });

    test('an permission request is put even while viewing a subagent', () {
      when(() => useCase.viewedSessionId).thenReturn('subagent:x');
      data.pendingApproval = _writeAsk;

      expect(state.composer, isA<ApprovalPrompt>());
    });

    test('rewinding takes the composer over an permission request', () {
      final rewinding = RewindingState();
      rewinding.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase)
        ..set<SandboxUseCase>(sandbox);
      data.pendingApproval = _writeAsk;

      expect(rewinding.composer, isA<RewindingComposer>());
      expect(rewinding.sandboxSetup, isNull);
    });

    test('a change in the ask is shown', () {
      data.pendingApproval = _writeAsk;
      state.handleInput(const ApprovalRequestChanged(_writeAsk));
      expect(state.pendingApproval, _writeAsk);
      expect(ctx.outputs.whereType<StateUpdated>(), hasLength(1));

      when(
        () => sandbox.pendingApproval,
      ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
      state.handleInput(const ApprovalRequestChanged(null));
      expect(state.pendingApproval, isNull);
      expect(state.composer, isA<Composing>());
    });

    test('answering the ask passes the answer to the sandbox', () {
      data.pendingApproval = _writeAsk;

      state.handleInput(const AnswerApproval('write-access-1', allow: true));
      verify(
        () => sandbox.answerApproval(_writeAsk.id, allow: true),
      ).called(1);

      state.handleInput(
        const AnswerApproval('write-access-1', allow: false),
      );
      verify(
        () => sandbox.answerApproval(_writeAsk.id, allow: false),
      ).called(1);
      expect(ctx.outputs, isEmpty);
    });

    test('an answer tied to the previous prompt cannot approve the next', () {
      data.pendingApproval = _writeAsk;
      state.handleInput(const AnswerApproval('previous', allow: true));
      verifyNever(
        () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
      );
    });

    test('an answer with no ask in front of the user goes nowhere', () {
      state.handleInput(const AnswerApproval('write-access-1', allow: true));

      verifyNever(
        () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
      );
    });

    test('focus opens on deny and a new ask puts it back there', () {
      expect(state.approvalChoice, ApprovalChoice.deny);

      state.handleInput(const ToggleApprovalChoice());
      expect(state.approvalChoice, ApprovalChoice.allow);
      expect(ctx.outputs.whereType<StateUpdated>(), hasLength(1));

      state.handleInput(const ToggleApprovalChoice());
      expect(state.approvalChoice, ApprovalChoice.deny);

      state
        ..handleInput(const ToggleApprovalChoice())
        ..handleInput(const ApprovalRequestChanged(null));
      expect(state.approvalChoice, ApprovalChoice.deny);
    });

    test('confirming answers with whichever the focus rests on', () {
      data.pendingApproval = _writeAsk;

      state.handleInput(const ConfirmApproval('write-access-1'));
      verify(
        () => sandbox.answerApproval(_writeAsk.id, allow: false),
      ).called(1);

      state
        ..handleInput(const ToggleApprovalChoice())
        ..handleInput(const ConfirmApproval('write-access-1'));
      verify(
        () => sandbox.answerApproval(_writeAsk.id, allow: true),
      ).called(1);
    });

    test('confirming with no ask in front of the user goes nowhere', () {
      state.handleInput(const ConfirmApproval('write-access-1'));

      verifyNever(
        () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
      );
    });
  });

  group('Selection inputs delegate to SelectionLogic', () {
    late ReadyState state;
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late ChatData data;
    late SelectionLogic selectionLogic;
    late InspectorLogic inspectorLogic;
    late FakeContext ctx;

    setUp(() {
      state = ReadyState();
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      data = ChatData();
      selectionLogic = SelectionLogic()
        ..start()
        // Observed, position at the tail (1, 0).
        ..input(const TimelineShapeChanged([0, 0]));
      inspectorLogic = InspectorLogic()
        ..start()
        ..input(TimelineReshaped(ConversationTimeline.of(_twoMessages())));
      ctx = state.createFakeContext()
        ..set<ChatData>(data)
        ..set<AgentsUseCase>(useCase)
        ..set<ProviderUseCase>(provider)
        ..set<SelectionLogic>(selectionLogic)
        ..set<InspectorLogic>(inspectorLogic);
      when(
        () => useCase.conversationState,
      ).thenReturn(_idleState(timelineItems: _twoMessages()));
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => useCase.conversationStateOf(any()),
      ).thenReturn(_idleState(timelineItems: _twoMessages()));
    });

    tearDown(() {
      selectionLogic.dispose();
      inspectorLogic.dispose();
    });

    group('the inspector', () {
      test('shows what a picked row opens', () {
        state.handleInput(const SelectTimelineItem(0));

        final shown = inspectorLogic.value as TurnViewState;
        expect(shown.face, TurnFace.prompt);
        expect(shown.subjectItem.id, 'm1');
      });

      test('reselecting a row still requests the inspector', () {
        state
          ..handleInput(const SelectTimelineItem(0))
          ..handleInput(const SelectTimelineItem(0));

        expect(ctx.outputs.whereType<ItemClicked>(), hasLength(2));
        expect(selectionLogic.value.position.itemIndex, 0);
      });

      test('reselecting a row keeps the drilled step', () {
        final thread = [
          _msg('m1', turn: 1),
          _assistant([_para('a')], running: false, id: 'a1', turn: 1),
          _assistant([_para('b')], running: false, id: 'a2', turn: 1),
        ];
        when(
          () => useCase.conversationStateOf(any()),
        ).thenReturn(_idleState(timelineItems: thread));
        inspectorLogic.input(TimelineReshaped(ConversationTimeline.of(thread)));
        state
          ..handleInput(const SelectTimelineItem(0))
          ..handleInput(const PlaceInspectorCursor(1))
          ..handleInput(const ActivateInspectorCard())
          ..handleInput(const SelectTimelineItem(0));

        expect(inspectorLogic.value, isA<DrilledItemState>());
      });

      test(
        'a click on the reply while the prompt shows opens the response',
        () {
          final exchange = [
            _msg('m1', turn: 1),
            _assistant([_para('a')], running: false, id: 'a1', turn: 1),
          ];
          when(
            () => useCase.conversationStateOf(any()),
          ).thenReturn(_idleState(timelineItems: exchange));
          inspectorLogic
            ..input(TimelineReshaped(ConversationTimeline.of(exchange)))
            ..input(const ShowSubmittedTurn());

          state.handleInput(const SelectTimelineItem(1));

          expect(
            (inspectorLogic.value as TurnViewState).face,
            TurnFace.response,
          );
        },
      );

      test('a page snap shows the row it lands on', () {
        state.handleInput(const PageTimeline(up: true, landing: 0));

        expect(inspectorLogic.value.subjectItem?.id, 'm1');
      });

      test('a cursor riding the tail leaves the subject alone', () {
        state
          ..handleInput(const SelectTimelineItem(0))
          ..handleInput(
            const SelectionPositionChanged(
              SelectionPosition(itemIndex: 1, subIndex: 0),
            ),
          );

        expect(inspectorLogic.value.subjectItem?.id, 'm1');
      });

      test('driving it forwards the key and repaints', () {
        final thread = [
          _msg('m1', turn: 1),
          _assistant([_para('a')], running: false, id: 'a1', turn: 1),
          _assistant([_para('b')], running: false, id: 'a2', turn: 1),
          _msg('m3', turn: 3),
          _assistant([_para('c')], id: 'a3', turn: 3),
        ];
        when(
          () => useCase.conversationStateOf(any()),
        ).thenReturn(_idleState(timelineItems: thread));
        inspectorLogic.input(TimelineReshaped(ConversationTimeline.of(thread)));
        state
          ..handleInput(const SelectTimelineItem(0))
          ..handleInput(const MoveInspectorCursor(1));
        expect((inspectorLogic.value as TurnViewState).cursor, 1);

        state.handleInput(const ActivateInspectorCard());
        expect(inspectorLogic.value, isA<DrilledItemState>());

        state.handleInput(const ClimbInspector());
        expect(inspectorLogic.value, isA<TurnViewState>());

        state.handleInput(const PlaceInspectorCursor(0));
        expect((inspectorLogic.value as TurnViewState).cursor, 0);

        state.handleInput(const ResumeInspectorFollowing());
        expect((inspectorLogic.value as TurnViewState).cursor, 1);

        state.handleInput(const FollowLiveTurn());
        expect((inspectorLogic.value as TurnViewState).turn.responseId, 3);

        expect(ctx.outputs.whereType<StateUpdated>(), hasLength(7));
      });
    });

    test('SelectTimelineItem jumps to the item', () {
      state.handleInput(const SelectTimelineItem(0));

      expect(
        selectionLogic.value.position,
        equals(const SelectionPosition(itemIndex: 0, subIndex: 0)),
      );
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
    });

    test('SelectTimelineItem does not scroll (emits no CursorMoved)', () {
      // A click lands on an already-visible item and may start a text drag,
      // so it must not fire the keep-cursor-visible scroll signal.
      state.handleInput(const SelectTimelineItem(0));
      expect(ctx.outputs.whereType<CursorMoved>(), isEmpty);
    });

    test('RevealTimelineItem jumps to the item and scrolls to it', () {
      state.handleInput(const RevealTimelineItem(0));

      expect(
        selectionLogic.value.position,
        equals(const SelectionPosition(itemIndex: 0, subIndex: 0)),
      );
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
      expect(ctx.outputs.whereType<CursorMoved>(), isNotEmpty);
    });

    test('PageTimeline lands where the view offers and shows it', () {
      state.handleInput(const PageTimeline(up: true, landing: 0));

      expect(
        selectionLogic.value.position,
        equals(const SelectionPosition(itemIndex: 0, subIndex: 0)),
      );
      expect(ctx.outputs.whereType<CursorMoved>(), isNotEmpty);
      expect(ctx.outputs.whereType<ItemClicked>(), isEmpty);
    });

    test('PageTimeline scrolls a page when the view offers no row', () {
      state.handleInput(const PageTimeline(up: true));

      expect(
        ctx.outputs.whereType<TimelinePageScrolled>().single.up,
        isTrue,
      );
      expect(ctx.outputs.whereType<CursorMoved>(), isEmpty);
    });

    test('Clear asks the use case and waits for the replacement', () {
      when(useCase.clear).thenAnswer((_) async => const ConversationLoaded());
      selectionLogic.input(const MoveUp());

      final t = state.handleInput(const Clear());

      expect(t.stateType, ReadyState);
      verify(useCase.clear).called(1);
      expect(ctx.outputs.whereType<DraftSelected>(), isEmpty);
      expect(selectionLogic.value, isA<Observed>());
    });

    test('a committed draft changes the editor without changing focus', () {
      const draft = ComposerDraft('saved', 'edit me');
      selectionLogic.input(const MoveUp());
      final selection = selectionLogic.value.position;
      final t = state.handleInput(const DraftChanged(draft));
      expect(t.stateType, ReadyState);
      expect(selectionLogic.value.position, selection);
      verifyNever(() => useCase.viewSession(any()));
      expect(ctx.outputs.whereType<DraftSelected>().single.draft, same(draft));
      expect(ctx.outputs.whereType<StateUpdated>(), isNotEmpty);
    });

    group('ItemClicked marks a click only', () {
      test('SelectTimelineItem announces it', () {
        state.handleInput(const SelectTimelineItem(0));
        expect(ctx.outputs.whereType<ItemClicked>(), isNotEmpty);
      });

      test('a key stepping onto an item does not', () {
        state.handleInput(const RevealTimelineItem(0));
        expect(ctx.outputs.whereType<ItemClicked>(), isEmpty);
      });

      // The cursor riding the tail onto an item the agent just appended is
      // not the user asking to read anything. Announcing it would pull the
      // details pane forward once per streamed item.
      test('a cursor riding the tail does not', () {
        state.handleInput(
          const SelectionPositionChanged(
            SelectionPosition(itemIndex: 1, subIndex: 0),
          ),
        );
        expect(ctx.outputs.whereType<CursorMoved>(), isNotEmpty);
        expect(ctx.outputs.whereType<ItemClicked>(), isEmpty);
      });
    });

    group('Submit and the anchored selection', () {
      void stubSubmit() {
        when(() => useCase.canSubmit).thenReturn(true);
        when(() => useCase.clearSettledSubagents()).thenReturn(null);
        when(
          () => useCase.submit(
            message: any(named: 'message'),
            to: any(named: 'to'),
          ),
        ).thenAnswer((_) async => true);
      }

      test(
        'snaps a cursor anchored on an earlier message onto the tail',
        () async {
          stubSubmit();
          state.handleInput(const SelectTimelineItem(0)); // read an old message
          when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
          when(() => useCase.conversationStateOf(any())).thenReturn(
            _idleState(timelineItems: [_msg('m1'), _msg('m2'), _msg('m3')]),
          );

          final t = state.handleInput(const Submit('hi'));
          await ctx.task;
          state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);

          expect(t.stateType, ReadyState);
          // Re-anchored onto the live tail so it follows the sent message.
          expect(selectionLogic.value.position.itemIndex, 2);
          expect(selectionLogic.value.followsTail, isTrue);
          expect(ctx.outputs.whereType<CursorMoved>(), isNotEmpty);
        },
      );

      test('shows the turn the sent message opened', () async {
        stubSubmit();
        state.handleInput(const SelectTimelineItem(0));
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(() => useCase.conversationStateOf(any())).thenReturn(
          _idleState(timelineItems: [_msg('m1'), _msg('m2'), _msg('m3')]),
        );

        state.handleInput(const Submit('hi'));
        await ctx.task;
        state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);

        final shown = inspectorLogic.value as TurnViewState;
        expect(shown.face, TurnFace.prompt);
        expect(shown.subjectItem.id, 'm3');
      });

      test('advances a tail-following cursor onto the sent message', () async {
        stubSubmit();
        // No click — the cursor starts on the tail (1, 0), following.
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(() => useCase.conversationStateOf(any())).thenReturn(
          _idleState(timelineItems: [_msg('m1'), _msg('m2'), _msg('m3')]),
        );

        state.handleInput(const Submit('hi'));
        await ctx.task;
        state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);

        expect(selectionLogic.value.position.itemIndex, 2);
      });

      test('reclaims the zone by clearing settled subagents on send', () async {
        stubSubmit();
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(() => useCase.conversationStateOf(any())).thenReturn(
          _idleState(timelineItems: [_msg('m1')]),
        );

        state.handleInput(const Submit('hi'));
        await ctx.task;
        state.handleInput(ctx.inputs.whereType<SubmissionResolved>().single);

        verify(() => useCase.clearSettledSubagents()).called(1);
      });

      test('a blocked submit stays put', () {
        when(() => useCase.canSubmit).thenReturn(false);

        final t = state.handleInput(const Submit('hi'));

        expect(t.stateType, ReadyState);
      });
    });

    group('derived getters', () {
      test('starts with the newest message selected', () {
        expect(state.effectiveSelectedIndex, 1);
        expect(state.selectedTimelineItem, same(state.timelineItems.last));
      });

      test('moving the cursor drives selection and the details item', () {
        selectionLogic.input(const MoveUp()); // (1, 0) → (0, 0)

        expect(state.effectiveSelectedIndex, 0);
        expect(state.selectedTimelineItem, same(state.timelineItems.first));
      });

      test('selectedTimelineItem is null for an empty timeline', () {
        when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
        when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
        expect(state.selectedTimelineItem, isNull);
      });
    });
  });

  group('ChatLogic', () {
    late _MockAgentsUseCase useCase;
    late _MockProviderUseCase provider;
    late _MockToolsUseCase tools;
    late _MockSandboxUseCase sandbox;

    setUp(() {
      useCase = _MockAgentsUseCase();
      provider = _MockProviderUseCase();
      tools = _MockToolsUseCase();
      sandbox = _MockSandboxUseCase();
      when(
        () => sandbox.readiness,
      ).thenAnswer((_) => _seeded(const SandboxReady()));
      when(
        () => sandbox.pendingApproval,
      ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
      when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
      when(
        () => useCase.conversationStream,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => useCase.subagentSummariesStream,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => useCase.drafts,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => useCase.rewindRequests,
      ).thenAnswer((_) => const Stream.empty());
      when(() => useCase.reasoningMode).thenAnswer((_) => _seeded('auto'));
      when(() => useCase.addSystemMessage(any())).thenReturn(null);
      when(() => useCase.debugView).thenAnswer((_) => _seeded(false));
      when(
        () => useCase.viewedSessionStream,
      ).thenAnswer((_) => _seeded(primaryAgentSessionId));
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => useCase.conversationStreamOf(any()),
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => useCase.followUpsStateOf(any()),
      ).thenReturn(FollowUpQueueState.empty);
      when(
        () => useCase.followUpsOf(any()),
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => tools.backgroundJobs,
      ).thenAnswer(
        (_) => _seeded(const <AgentSessionId, List<JobRunningInBackground>>{}),
      );
    });

    test("reads each agent's background jobs live", () async {
      final jobs = _seeded(<AgentSessionId, List<JobRunningInBackground>>{
        primaryAgentSessionId: const [
          JobRunningInBackground(
            conversationId: 'conversation',
            agentId: 'agent',
            callId: 'c-1',
            toolName: 'bash',
          ),
        ],
        'sub-1': const [
          JobRunningInBackground(
            conversationId: 'conversation',
            agentId: 'agent',
            callId: 'c-3',
            toolName: 'fetch',
          ),
        ],
      });
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => tools.backgroundJobs).thenAnswer((_) => jobs);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final repaints = <ChatOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
      addTearDown(binding.dispose);
      await pumpEventQueue();

      expect(
        logic.value.zone.jobsOf(primaryAgentSessionId).map((job) => job.callId),
        ['c-1'],
      );
      expect(logic.value.zone.jobsOf('sub-1'), hasLength(1));
      expect(logic.value.zone.jobsOf('sub-2'), isEmpty);

      jobs.add(const {});
      await pumpEventQueue();

      expect(logic.value.zone.jobsOf(primaryAgentSessionId), isEmpty);
      expect(repaints, isNotEmpty);
    });

    group('the agents zone', () {
      const scout = WorkerSummary(
        id: 'scout',
        name: AgentName('SCOUT'),
        status: WorkerStatus.running,
      );
      const job = JobRunningInBackground(
        conversationId: 'conversation',
        agentId: 'scout',
        callId: 'call-1',
        toolName: 'bash',
      );
      final scoutTimeline = [
        BackgroundJobTimelineItem(
          id: 'job-row',
          timestamp: DateTime.utc(2026),
          job: job,
        ),
      ];
      late BehaviorSubject<List<SubagentSummary>> roster;
      late AgentSessionId viewed;
      late ChatLogic logic;

      setUp(() async {
        viewed = primaryAgentSessionId;
        roster = _seeded(<SubagentSummary>[scout]);
        when(() => provider.status).thenReturn(_unconfigured);
        when(() => useCase.subagentSummariesStream).thenAnswer((_) => roster);
        when(() => tools.backgroundJobs).thenAnswer(
          (_) => _seeded({
            'scout': [job],
          }),
        );
        when(() => useCase.viewedSessionId).thenAnswer((_) => viewed);
        when(() => useCase.viewSession(any())).thenAnswer((invocation) {
          viewed = invocation.positionalArguments.first as AgentSessionId;
        });
        when(() => useCase.conversationStateOf(any())).thenAnswer(
          (_) => _idleState(
            timelineItems: viewed == 'scout' ? scoutTimeline : const [],
          ),
        );
        when(
          () => useCase.endSubagent(any()),
        ).thenReturn(const AgentStopping());
        when(() => tools.stopJob(job)).thenReturn(const JobsStopping());
        logic =
            ChatLogic(
                useCase: useCase,
                providerUseCase: provider,
                toolsUseCase: tools,
                sandboxUseCase: sandbox,
              )
              ..start()
              ..input(const Start());
        addTearDown(
          () => logic
            ..stop()
            ..dispose(),
        );
        await pumpEventQueue();
      });

      test('previews each agent as the highlight reaches it', () {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown());

        expect(logic.value.zone.highlightedAgent.id, 'scout');
        verify(() => useCase.viewSession('scout')).called(1);

        logic
          ..input(const ZoneUp())
          ..input(const ZoneUp());

        expect(logic.value.zone, isA<ZoneIdle>());
        verify(() => useCase.viewSession(primaryAgentSessionId)).called(1);
      });

      test('a roster tick that keeps the agent shown leaves the view '
          'alone', () async {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown());
        clearInteractions(useCase);

        roster.add(const [
          WorkerSummary(
            id: 'scout',
            name: AgentName('SCOUT'),
            status: WorkerStatus.running,
            headline: 'Looking around',
          ),
        ]);
        await pumpEventQueue();

        verifyNever(() => useCase.viewSession(any()));
      });

      test('a roster tick that drops the agent shown returns to the '
          'primary', () async {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown());

        roster.add(const []);
        await pumpEventQueue();

        verify(() => useCase.viewSession(primaryAgentSessionId)).called(1);
      });

      test('removing a past call respects a newer selection even before '
          'its focus event arrives', () async {
        const past = VoiceSummary(
          id: 'past',
          callNumber: 1,
          status: VoiceStatus.ended,
        );
        const live = VoiceSummary(
          id: 'live',
          callNumber: 2,
          status: VoiceStatus.active,
        );
        roster.add(const [past, live]);
        await pumpEventQueue();
        logic.input(const SelectZoneAgent(1));
        expect(viewed, past.id);
        clearInteractions(useCase);

        viewed = live.id;
        roster.add(const [live]);
        await pumpEventQueue();

        verifyNever(() => useCase.viewSession(any()));
        expect(logic.value.zone.highlightedAgent.id, live.id);
        expect(logic.value.zone, isA<ZoneIdle>());
      });

      test('shows the highlighted job in the details, and hands them back '
          'to the cursor on the way out', () {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown())
          ..input(const ZoneIntoJobs());

        expect(logic.value.inspector.showsJob('call-1'), isTrue);

        logic.input(const ZoneBackToAgents());

        expect(logic.value.inspector, isNot(isA<JobSubjectState>()));
        expect(logic.value.zone, isA<BrowsingAgents>());
      });

      test('a click on a job shows it', () {
        logic
          ..input(const SelectZoneAgent(1))
          ..input(const SelectZoneJob(0));

        expect(logic.value.inspector.showsJob('call-1'), isTrue);
      });

      test('stops the highlighted job', () {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown())
          ..input(const ZoneIntoJobs())
          ..input(const ZoneStop());

        verify(() => tools.stopJob(job)).called(1);
        verifyNever(() => useCase.endSubagent(any()));
      });

      test('stops the highlighted subagent, and nothing on the primary', () {
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneStop());
        verifyNever(() => useCase.endSubagent(any()));

        logic
          ..input(const ZoneDown())
          ..input(const ZoneStop());
        verify(() => useCase.endSubagent('scout')).called(1);
      });

      test("the zone's jobs decide what a bare Escape stops", () {
        logic.input(const SelectZoneAgent(1));

        expect(logic.value.escapeStop, isA<StopsJobs>());
      });
    });

    test('reads the queue live and repaints as it changes', () async {
      final followUps = _seeded(FollowUpQueueState.empty);
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => useCase.followUpsOf(any())).thenAnswer((_) => followUps);
      when(
        () => useCase.followUpsStateOf(any()),
      ).thenAnswer((_) => followUps.value);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final repaints = <ChatOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
      addTearDown(binding.dispose);
      expect(logic.value.followUps, FollowUpQueueState.empty);

      const queued = FollowUpQueueState(
        waiting: [],
        drafts: [UserDraft('later')],
      );
      followUps.add(queued);
      await pumpEventQueue();

      expect(logic.value.followUps, queued);
      expect(repaints, isNotEmpty);
    });

    test('follows the session the view points at, as it changes', () async {
      final viewed = _seeded(primaryAgentSessionId);
      final subagentStates = StreamController<ConversationState>.broadcast();
      addTearDown(subagentStates.close);
      final subagentQueue = _seeded(FollowUpQueueState.empty);
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => useCase.viewedSessionStream).thenAnswer((_) => viewed);
      when(() => useCase.viewedSessionId).thenAnswer((_) => viewed.value);
      when(
        () => useCase.followUpsStateOf('subagent:a'),
      ).thenAnswer((_) => subagentQueue.value);
      when(
        () => useCase.conversationStreamOf('subagent:a'),
      ).thenAnswer((_) => subagentStates.stream);
      when(
        () => useCase.followUpsOf('subagent:a'),
      ).thenAnswer((_) => subagentQueue);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final repaints = <ChatOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
      addTearDown(binding.dispose);
      await pumpEventQueue();
      repaints.clear();

      viewed.add('subagent:a');
      await pumpEventQueue();
      subagentStates.add(_idleState());
      const queued = FollowUpQueueState(
        waiting: [],
        drafts: [UserDraft('for a')],
      );
      subagentQueue.add(queued);
      await pumpEventQueue();

      expect(repaints, isNotEmpty);
      expect(logic.value.followUps, queued);

      // Back on the primary, the subagent's streams no longer reach us.
      viewed.add(primaryAgentSessionId);
      await pumpEventQueue();
      repaints.clear();
      subagentStates.add(_idleState());
      subagentQueue.add(FollowUpQueueState.empty);
      await pumpEventQueue();

      expect(repaints, isEmpty);
      expect(logic.value.followUps, FollowUpQueueState.empty);
      expect(logic.value.viewedSessionId, primaryAgentSessionId);
    });

    test('reads the debug view live and repaints when it flips', () async {
      final debugView = _seeded(true);
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => useCase.debugView).thenAnswer((_) => debugView);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final repaints = <ChatOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
      addTearDown(binding.dispose);

      expect(logic.value.debugView, isTrue);

      debugView.add(false);
      await pumpEventQueue();

      expect(logic.value.debugView, isFalse);
      expect(repaints, isNotEmpty);
    });

    test('an activated excerpt reveals its row in the chat', () {
      when(() => provider.status).thenReturn(_ready());
      when(
        () => useCase.conversationStateOf(any()),
      ).thenReturn(_idleState(timelineItems: _twoExchanges()));
      when(
        () => useCase.conversationState,
      ).thenReturn(_idleState(timelineItems: _twoExchanges()));
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final outputs = <ChatOutput>[];
      final binding = logic.bind()
        ..onOutput<CursorMoved>(outputs.add)
        ..onOutput<ItemClicked>(outputs.add);
      addTearDown(binding.dispose);

      logic
        ..input(const SelectTimelineItem(2))
        ..input(const ActivateInspectorCard());

      expect(outputs.whereType<ItemClicked>(), hasLength(1));
      expect(outputs.whereType<CursorMoved>().last.position.itemIndex, 2);
    });

    test('a toggle asks the use case and changes nothing itself', () {
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => useCase.toggleDebugView()).thenReturn(null);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );

      logic.input(const ToggleDebugView());

      verify(() => useCase.toggleDebugView()).called(1);
      expect(logic.value.debugView, isFalse);
    });

    test('reads the think level live and repaints when it moves', () async {
      final modes = _seeded('auto');
      when(() => provider.status).thenReturn(_unconfigured);
      when(() => useCase.reasoningMode).thenAnswer((_) => modes);
      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final repaints = <ChatOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
      addTearDown(binding.dispose);
      expect(logic.value.isReasoningActive, isFalse);

      modes.add('high');
      await pumpEventQueue();

      expect(logic.value.isReasoningActive, isTrue);
      expect(repaints, isNotEmpty);

      modes.add('off');
      await pumpEventQueue();

      expect(logic.value.isReasoningActive, isFalse);
    });

    test(
      'reads the sandbox readiness live and repaints when it moves',
      () async {
        final readiness = _seeded<SandboxReadiness>(
          const SandboxAwaitingInitialization(),
        );
        when(() => provider.status).thenReturn(_unconfigured);
        when(() => sandbox.readiness).thenAnswer((_) => readiness);

        final logic =
            ChatLogic(
                useCase: useCase,
                providerUseCase: provider,
                toolsUseCase: tools,
                sandboxUseCase: sandbox,
              )
              ..start()
              ..input(const Start());
        final repaints = <ChatOutput>[];
        final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
        addTearDown(binding.dispose);
        expect(
          logic.value.sandboxSetup,
          isA<SandboxAwaitingInitialization>(),
        );

        readiness.add(const SandboxReady());
        await pumpEventQueue();

        expect(logic.value.sandboxSetup, isA<SandboxReady>());
        expect(repaints, isNotEmpty);
        logic
          ..stop()
          ..dispose();
      },
    );

    test(
      'reads the permission request live and repaints when it moves',
      () async {
        final asks = _seeded<ApprovalRequest?>(_writeAsk);
        when(() => provider.status).thenReturn(_unconfigured);
        when(() => sandbox.pendingApproval).thenAnswer((_) => asks);

        final logic =
            ChatLogic(
                useCase: useCase,
                providerUseCase: provider,
                toolsUseCase: tools,
                sandboxUseCase: sandbox,
              )
              ..start()
              ..input(const Start());
        final repaints = <ChatOutput>[];
        final binding = logic.bind()..onOutput<StateUpdated>(repaints.add);
        addTearDown(binding.dispose);
        expect(logic.value.pendingApproval, _writeAsk);

        asks.add(null);
        await pumpEventQueue();

        expect(logic.value.pendingApproval, isNull);
        expect(repaints, isNotEmpty);
        logic
          ..stop()
          ..dispose();
      },
    );

    test('boots straight into the setup notice without a provider', () {
      when(() => provider.status).thenReturn(_unconfigured);

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());

      expect(logic.value, isA<FailedState>());
      verify(
        () => useCase.addSystemMessage(ChatStrings.providerUnconfigured),
      ).called(1);
      logic
        ..stop()
        ..dispose();
    });

    test('follows the provider through a reconnect', () async {
      final statuses = StreamController<ProviderStatus>.broadcast();
      addTearDown(statuses.close);
      ProviderStatus current = _ready();
      when(() => provider.status).thenAnswer((_) => current);
      when(() => provider.statusStream).thenAnswer((_) => statuses.stream);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      when(() => useCase.conversationState).thenReturn(_idleState());

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );

      expect(logic.value, isA<ReadyState>());

      current = _connecting;
      statuses.add(_connecting);
      await Future<void>.delayed(Duration.zero);
      expect(logic.value, isA<ConnectingState>());

      current = _ready();
      statuses.add(current);
      await Future<void>.delayed(Duration.zero);
      expect(logic.value, isA<ReadyState>());
    });

    test('repaints the conversation while the provider loads', () async {
      final conversation = StreamController<ConversationState>.broadcast();
      addTearDown(conversation.close);
      const loading = ProviderStatusConnecting(
        model: _modelRef,
        loading: LoadingModel(
          name: 'Qwen3 1.7B',
          providerName: 'Bestie Server',
          contextWindow: 40960,
          progress: ProviderModelLoading(0.62),
        ),
      );
      final withCard = _idleState(
        timelineItems: [
          ModelCardTimelineItem(
            id: 'live-model-status',
            timestamp: DateTime.utc(2025),
            card: const ModelSnapshot(
              modelId: 'qwen3-1.7b',
              displayName: 'Qwen3 1.7B',
              contextSize: 40960,
              provider: 'Bestie Server',
              phase: ModelCardPhase.loading,
              progress: 0.62,
            ),
          ),
        ],
      );
      when(() => provider.status).thenReturn(loading);
      when(
        () => useCase.conversationStream,
      ).thenAnswer((_) => conversation.stream);
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(withCard);
      when(() => useCase.conversationState).thenReturn(withCard);

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      expect(logic.value, isA<ConnectingState>());

      conversation.add(withCard);
      await Future<void>.delayed(Duration.zero);

      expect(updates, isNotEmpty);
      expect(logic.value.timelineItems.single, isA<ModelCardTimelineItem>());
      expect(logic.value.selectionPosition.itemIndex, 0);
    });

    test('forwards draft selection and discard into the editor', () async {
      final replacements = StreamController<ComposerDraft?>();
      addTearDown(replacements.close);
      when(() => provider.status).thenReturn(_ready());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());
      when(() => useCase.conversationState).thenReturn(_idleState());
      when(
        () => useCase.drafts,
      ).thenAnswer((_) => replacements.stream);

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      final switched = <DraftSelected>[];
      final binding = logic.bind()..onOutput<DraftSelected>(switched.add);
      addTearDown(binding.dispose);

      const draft = ComposerDraft('selected', 'edit');
      replacements
        ..add(draft)
        ..add(null);
      await Future<void>.delayed(Duration.zero);

      expect(logic.value, isA<ReadyState>());
      expect(switched.map((event) => event.draft), [draft, null]);
    });

    test('a palette request from the use case enters rewind', () async {
      final requests = StreamController<void>();
      addTearDown(requests.close);
      when(() => provider.status).thenReturn(_ready());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(
        () => useCase.conversationStateOf(any()),
      ).thenReturn(_idleState(timelineItems: _twoExchanges()));
      when(() => useCase.conversationState).thenReturn(_idleState());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.canRewind).thenReturn(true);
      when(() => useCase.rewindRequests).thenAnswer((_) => requests.stream);
      when(() => useCase.reasoningMode).thenAnswer((_) => _seeded('auto'));

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start());
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );
      expect(logic.value, isA<ReadyState>());

      requests.add(null);
      await Future<void>.delayed(Duration.zero);

      expect(logic.value, isA<RewindingState>());
      expect(logic.value.effectiveSelectedIndex, 2);
    });

    test('re-routes when the provider settled before reconnecting began', () {
      when(() => provider.status).thenReturn(_ready());
      when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
      when(() => useCase.conversationStateOf(any())).thenReturn(_idleState());

      final logic =
          ChatLogic(
              useCase: useCase,
              providerUseCase: provider,
              toolsUseCase: tools,
              sandboxUseCase: sandbox,
            )
            ..start()
            ..input(const Start())
            ..input(const ProviderStatusChanged(_connecting));
      addTearDown(
        () => logic
          ..stop()
          ..dispose(),
      );

      expect(logic.value, isA<ReadyState>());
    });

    group('after a failed turn, a newly picked model takes messages', () {
      late StreamController<ProviderStatus> statuses;
      late StreamController<ConversationState> conversation;
      late ProviderStatus currentStatus;
      late ConversationState currentConversation;

      setUp(() {
        statuses = StreamController<ProviderStatus>.broadcast();
        conversation = StreamController<ConversationState>.broadcast();
        currentConversation = _idleState();
        when(() => provider.status).thenAnswer((_) => currentStatus);
        when(() => provider.statusStream).thenAnswer((_) => statuses.stream);
        when(
          () => useCase.conversationStream,
        ).thenAnswer((_) => conversation.stream);
        when(
          () => useCase.conversationState,
        ).thenAnswer((_) => currentConversation);
        when(
          () => useCase.conversationStateOf(any()),
        ).thenAnswer((_) => currentConversation);
        when(() => useCase.failure).thenAnswer(
          (_) => switch (currentConversation) {
            ConversationIdle(:final failure) => failure,
            TurnInProgress() => null,
          },
        );
        when(() => useCase.canSubmit).thenReturn(true);
        when(
          () => useCase.submit(
            message: any(named: 'message'),
            to: any(named: 'to'),
          ),
        ).thenAnswer((_) async => true);
        when(() => useCase.clearSettledSubagents()).thenReturn(null);
      });

      tearDown(() async {
        await statuses.close();
        await conversation.close();
      });

      Future<void> settle() => Future<void>.delayed(Duration.zero);

      Future<void> provide(ProviderStatus status) {
        currentStatus = status;
        statuses.add(status);
        return settle();
      }

      Future<void> converse(ConversationState state) {
        currentConversation = state;
        conversation.add(state);
        return settle();
      }

      Future<void> pickModelAfterFailedTurn(
        ProviderStatus startingStatus,
      ) async {
        currentStatus = startingStatus;
        final logic =
            ChatLogic(
                useCase: useCase,
                providerUseCase: provider,
                toolsUseCase: tools,
                sandboxUseCase: sandbox,
              )
              ..start()
              ..input(const Start());
        addTearDown(
          () => logic
            ..stop()
            ..dispose(),
        );

        await provide(_connecting);
        final first = _MockAgentRuntime();
        await provide(_ready(runtime: first));
        await converse(_idleState());
        expect(logic.value, isA<ReadyState>());

        logic.input(const Submit('hi'));
        await converse(_turnInProgress());
        await converse(
          const ConversationIdle(
            timeline: ConversationTimeline.empty,
            conversationPhase: ConversationPhase.idle,
            failure: TurnFailure(
              reason: AgentRunFailureReason.loopFailed,
              message: 'badRequest: requires more credits',
            ),
          ),
        );
        expect(logic.value, isA<FailedState>());

        await provide(_connecting);
        final second = _MockAgentRuntime();
        await provide(_ready(runtime: second));
        await converse(_idleState());

        expect(logic.value, isA<ReadyState>());

        logic.input(const Submit('hello again'));
        await converse(_turnInProgress());

        expect(logic.value, isA<TurnActiveState>());
        verify(
          () =>
              useCase.submit(message: 'hello again', to: primaryAgentSessionId),
        ).called(1);
      }

      test('when the window started on a busy server', () async {
        await pickModelAfterFailedTurn(
          const ProviderStatusFailed(
            failure: ProviderServerFailed(
              'Another bestie is using Bestie Server.',
            ),
            model: ProviderModelRef(providerId: 'local', modelId: 'qwen3'),
          ),
        );
      });

      test('when the window started on a hosted model', () async {
        await pickModelAfterFailedTurn(_connecting);
      });
    });
  });
}

JobRunningInBackground _job(String callId) => JobRunningInBackground(
  conversationId: 'conversation',
  agentId: primaryAgentSessionId,
  callId: callId,
  toolName: 'bash',
);

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}
