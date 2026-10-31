import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_agents_use_case/bestie_agents_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/subagent_zone_bar.dart';
import 'package:bestie_provider_use_case/bestie_provider_use_case.dart';
import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockAgentsUseCase extends Mock implements AgentsUseCase {}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

const _size = Size(40, 6);

const _roster = [
  SubagentSummary(
    id: 'sub-1',
    title: 'Research',
    status: SubagentStatus.running,
  ),
  SubagentSummary(
    id: 'sub-2',
    title: 'Count',
    status: SubagentStatus.completed,
  ),
  SubagentSummary(id: 'sub-3', title: 'Lint', status: SubagentStatus.failed),
];

final _jobs = <AgentSessionId, List<JobRunningInBackground>>{
  primaryAgentSessionId: const [
    JobRunningInBackground(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: 'c-1',
      toolName: 'bash',
    ),
    JobRunningInBackground(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: 'c-2',
      toolName: 'fetch',
    ),
    JobRunningInBackground(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: 'c-3',
      toolName: subagentName,
    ),
  ],
  'sub-1': const [
    JobRunningInBackground(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: 'c-4',
      toolName: 'bash',
    ),
  ],
};

void main() {
  late _MockAgentsUseCase useCase;
  late ChatLogic logic;
  late ChatCubit cubit;

  setUp(() {
    useCase = _MockAgentsUseCase();
    final provider = _MockProviderUseCase();
    final tools = _MockToolsUseCase();
    final sandbox = _MockSandboxUseCase();
    when(
      () => sandbox.readiness,
    ).thenAnswer((_) => _seeded(const SandboxReady()));
    when(
      () => sandbox.pendingWriteAccess,
    ).thenAnswer((_) => _seeded<WriteAccessRequest?>(null));
    const idle = ConversationIdle(
      timeline: ConversationTimeline.empty,
      conversationPhase: ConversationPhase.idle,
    );
    when(() => useCase.conversationState).thenReturn(idle);
    when(() => useCase.conversationStateOf(any())).thenReturn(idle);
    when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
    when(
      () => useCase.viewedSessionStream,
    ).thenAnswer((_) => _seeded(primaryAgentSessionId));
    when(
      () => useCase.conversationStreamOf(any()),
    ).thenAnswer((_) => const Stream.empty());
    when(() => useCase.viewSession(any())).thenReturn(null);
    when(() => useCase.stopSubagent(any())).thenReturn(null);
    when(() => provider.status).thenReturn(const ProviderStatusUnconfigured());
    when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
    when(
      () => useCase.conversationStream,
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => useCase.subagentSummariesStream,
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => useCase.conversationReplacements,
    ).thenAnswer((_) => const Stream.empty());
    when(() => useCase.rewindRequests).thenAnswer((_) => const Stream.empty());
    when(() => useCase.reasoningMode).thenAnswer((_) => _seeded('auto'));
    when(() => useCase.debugView).thenAnswer((_) => _seeded(false));
    when(
      () => useCase.followUpsStateOf(any()),
    ).thenReturn(FollowUpQueueState.empty);
    when(
      () => useCase.followUpsOf(any()),
    ).thenAnswer((_) => const Stream.empty());
    when(() => tools.activeJobs).thenAnswer((_) => _seeded(0));
    when(() => tools.backgroundJobs).thenAnswer((_) => _seeded(_jobs));
    logic = ChatLogic(
      useCase: useCase,
      providerUseCase: provider,
      toolsUseCase: tools,
      sandboxUseCase: sandbox,
    )..start();
    cubit = ChatCubit(logic: logic);
    logic.input(const SubagentsChanged(_roster));
  });

  tearDown(() async {
    await cubit.close();
  });

  Future<void> pumpBar(NoctermTester tester) => tester.pumpComponent(
    BlocProvider<ChatCubit>.value(
      value: cubit,
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: SelectionInputHost(
            child: Builder(
              builder: (context) => Focusable(
                focused: true,
                onKeyEvent: SelectionInputHost.of(context).tryHandle,
                child: BlocBuilder<ChatCubit, ChatState>(
                  builder: (context, state) =>
                      SubagentZoneBar(state: state, rows: 4),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  test('draws Primary and every subagent with its running jobs', () async {
    await testNocterm('zone rows', size: _size, (tester) async {
      await pumpBar(tester);

      final rows = screenText(tester).split('\n');
      expect(rows[0], contains('Primary'));
      expect(rows[0], endsWith('2 jobs'));
      expect(rows[1], contains('Research'));
      expect(rows[1], endsWith('1 job'));
      expect(rows[2], contains('✓ Count'));
      expect(rows[2].trim(), endsWith('Count'));
      expect(rows[3], contains('✗ Lint'));

      await tester.pumpComponent(const SizedBox());
    });
  });

  test('sits on a raised tray and lifts the hovered row', () async {
    await testNocterm('zone tray', size: _size, (tester) async {
      await pumpBar(tester);

      Color? background() =>
          tester.terminalState.getCellAt(20, 2)!.style.backgroundColor;
      expect(background(), appThemeDefault.surfaceRaised);

      await tester.hover(20, 2);
      expect(background(), appThemeDefault.surfaceRaisedHover);

      await tester.pumpComponent(const SizedBox());
    });
  });

  test('a click on a row views that agent', () async {
    await testNocterm('zone click', size: _size, (tester) async {
      await pumpBar(tester);

      await tester.sendMouseEvent(
        const MouseEvent(button: MouseButton.left, x: 5, y: 1, pressed: true),
      );
      await tester.sendMouseEvent(
        const MouseEvent(button: MouseButton.left, x: 5, y: 1, pressed: false),
      );
      await tester.pump();

      verify(() => useCase.viewSession('sub-1')).called(1);
    });
  });

  test('with the zone active the arrows browse and Esc stops', () async {
    await testNocterm('zone keys', size: _size, (tester) async {
      await pumpBar(tester);
      logic.input(const EnterSubagentZone());
      await tester.pump();
      await tester.pump();

      await tester.sendKeyEvent(
        const KeyboardEvent(logicalKey: LogicalKey.arrowDown),
      );
      await tester.sendKeyEvent(
        const KeyboardEvent(logicalKey: LogicalKey.escape),
      );
      await tester.pump();

      verify(() => useCase.stopSubagent('sub-1')).called(1);

      await tester.sendKeyEvent(
        const KeyboardEvent(logicalKey: LogicalKey.arrowUp),
      );
      await tester.pump();

      expect(logic.value.highlightedSubagentIndex, 0);
    });
  });

  test('scrolls once the roster outgrows the visible rows', () async {
    await testNocterm('zone overflow', size: _size, (tester) async {
      logic.input(
        SubagentsChanged([
          for (var index = 0; index < 6; index++)
            SubagentSummary(
              id: 'sub-$index',
              title: 'Agent $index',
              status: SubagentStatus.completed,
            ),
        ]),
      );
      await pumpBar(tester);
      logic.input(const EnterSubagentZone());
      for (var index = 0; index < 6; index++) {
        logic.input(const MoveSubagentDown());
      }
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(tester.terminalState, containsText('Agent 5'));
      expect(tester.terminalState, isNot(containsText('Primary')));
    });
  });
}

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}
