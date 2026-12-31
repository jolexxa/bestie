import 'package:agent_repository/agent_repository.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/agents_zone_view.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_fit.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _MockAgentsUseCase extends Mock implements AgentsUseCase {
  _MockAgentsUseCase() {
    when(() => capabilitiesOf(any())).thenReturn(SessionCapabilities.observer);
    when(
      () => capabilitiesOf(primaryAgentSessionId),
    ).thenReturn(SessionCapabilities.primary);
    when(() => voiceChanges).thenAnswer((_) => const Stream.empty());
  }
}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

const _calls = [
  VoiceSummary(
    id: 'older',
    callNumber: 1,
    status: VoiceStatus.ended,
    headline: 'First transcript',
  ),
  VoiceSummary(
    id: 'recent',
    callNumber: 2,
    status: VoiceStatus.ended,
    headline: 'Second transcript',
  ),
  VoiceSummary(
    id: 'live',
    callNumber: 3,
    status: VoiceStatus.active,
  ),
];

const _roster = [
  WorkerSummary(
    id: 'sub-1',
    name: AgentName('SCOUT'),
    status: WorkerStatus.running,
    headline: 'Audit palette_list_parts.dart for the fuzzy ranking',
  ),
  WorkerSummary(
    id: 'sub-2',
    name: AgentName('COUNT'),
    status: WorkerStatus.completed,
    headline: 'Find other fuzzyRank callers',
  ),
  WorkerSummary(
    id: 'sub-3',
    name: AgentName('LINT'),
    status: WorkerStatus.failed,
  ),
];

JobRunningInBackground _job(String callId, String toolName) =>
    JobRunningInBackground(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: callId,
      toolName: toolName,
    );

final _jobs = <AgentSessionId, List<JobRunningInBackground>>{
  primaryAgentSessionId: [_job('c-1', 'bash'), _job('c-2', 'fetch')],
  'sub-1': [_job('c-4', 'bash')],
};

/// A zone [width] cells wide, wherever the column sits.
ZoneFit _fit(int width) => ZoneFit.of(
  column: ChatColumn(
    contentLeft: 0,
    measure: width - zoneOverhang,
    hanging: true,
  ),
  paneWidth: 500,
  sidePadding: 0,
);

const _twoTrays = 90;
const _oneTray = 60;

void main() {
  late _MockAgentsUseCase useCase;
  late _MockToolsUseCase tools;
  late ChatLogic logic;
  late ChatCubit cubit;

  setUpAll(() => registerFallbackValue(_job('fallback', 'bash')));

  setUp(() {
    useCase = _MockAgentsUseCase();
    final provider = _MockProviderUseCase();
    tools = _MockToolsUseCase();
    final sandbox = _MockSandboxUseCase();
    when(
      () => sandbox.readiness,
    ).thenAnswer((_) => _seeded(const SandboxReady()));
    when(
      () => sandbox.pendingApproval,
    ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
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
    when(
      () => useCase.endSubagent(any()),
    ).thenReturn(const AgentStopping());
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

  Future<void> pumpZone(
    NoctermTester tester, {
    int width = _twoTrays,
    int rows = 5,
  }) async {
    await pumpEventQueue();
    await tester.pumpComponent(
      BlocProvider<ChatCubit>.value(
        value: cubit,
        child: Motion(
          still: true,
          child: AppTheme(
            data: appThemeDefault,
            child: TuiTheme(
              data: appThemeDefault.tui,
              child: SelectionInputHost(
                child: Builder(
                  builder: (context) => Focusable(
                    focused: true,
                    onKeyEvent: SelectionInputHost.of(context).tryHandle,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: width.toDouble(),
                        height: rows.toDouble(),
                        child: BlocBuilder<ChatCubit, ChatState>(
                          builder: (context, state) => AgentsZoneView(
                            state: state,
                            fit: _fit(width),
                            rows: rows,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> press(NoctermTester tester, LogicalKey key) async {
    await tester.sendKeyEvent(KeyboardEvent(logicalKey: key));
    await tester.pump();
    await tester.pump();
  }

  Future<void> click(NoctermTester tester, int x, int y) async {
    await tester.sendMouseEvent(
      MouseEvent(button: MouseButton.left, x: x, y: y, pressed: true),
    );
    await tester.sendMouseEvent(
      MouseEvent(button: MouseButton.left, x: x, y: y, pressed: false),
    );
    await tester.pump();
  }

  Cell cell(NoctermTester tester, int x, int y) =>
      tester.terminalState.getCellAt(x, y)!;

  List<String> drawn(NoctermTester tester) => screenText(tester).split('\n');

  final agentsWidth = (_fit(_twoTrays) as TwoTrays).agentsWidth;

  group('two trays', () {
    test(
      "draw the agents beside the highlighted one's jobs, bridged",
      () async {
        await testNocterm(
          'agents_zone_two_trays',
          size: Size(_twoTrays.toDouble(), 5),
          (tester) async {
            await pumpZone(tester);

            await expectGolden(tester, 'agents_zone_two_trays');
            final rows = drawn(tester);
            expect(rows[0], contains('Agents'));
            expect(rows[0], contains('↓ Browse'));
            expect(rows[0], contains('Jobs BESTIE'));
            expect(rows[1], contains('♥ BESTIE'));
            expect(rows[1], contains('2 jobs'));
            expect(rows[2], contains('SCOUT Audit'));
            expect(rows[2], contains('…'));
            expect(rows[3], contains('✓ COUNT'));
            expect(rows[4], contains('✗ LINT'));

            expect(cell(tester, 0, 1).char, '┃');
            expect(cell(tester, 0, 1).style.fontWeight, FontWeight.bold);
            expect(
              cell(tester, 0, 1).style.color,
              appThemeDefault.borderFocus,
            );
            for (final x in [agentsWidth, agentsWidth + 1]) {
              expect(
                cell(tester, x, 1).style.backgroundColor,
                appThemeDefault.surfaceSelected,
              );
              expect(
                cell(tester, x, 2).style.backgroundColor,
                isNot(
                  appThemeDefault.surfaceSelected,
                ),
              );
            }
            expect(
              cell(tester, agentsWidth + labelGap + 4, 1).style.backgroundColor,
              appThemeDefault.surfaceRaised,
            );
          },
        );
      },
    );

    test('focus the job with the bar, the agent keeping its fill', () async {
      await testNocterm(
        'agents_zone_two_trays_jobs_focus',
        size: Size(_twoTrays.toDouble(), 5),
        (tester) async {
          await pumpZone(tester);
          logic
            ..input(const EnterAgentsZone())
            ..input(const ZoneIntoJobs());
          await tester.pump();
          await tester.pump();

          await expectGolden(tester, 'agents_zone_two_trays_jobs_focus');
          expect(drawn(tester)[0], contains('↑↓ Jobs'));
          expect(cell(tester, 0, 1).char, ' ');
          expect(
            cell(tester, 0, 1).style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );
          expect(cell(tester, agentsWidth + labelGap, 1).char, '┃');
          expect(
            cell(tester, agentsWidth + labelGap + 6, 1).style.fontWeight,
            FontWeight.bold,
          );
        },
      );
    });

    test('read No jobs for an agent with none', () async {
      await testNocterm('zone no jobs', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);
        logic
          ..input(const EnterAgentsZone())
          ..input(const ZoneDown())
          ..input(const ZoneDown());
        await tester.pump();
        await tester.pump();

        final rows = drawn(tester);
        expect(rows[0], contains('Jobs COUNT'));
        expect(rows[1], contains('No jobs'));
        expect(rows[0], contains('↑↓ Preview'));
        expect(rows[0], isNot(contains('→ Jobs')));
        expect(rows[0], isNot(contains('Esc Stop')));
      });
    });

    test('scroll the agents, the bridge riding the highlight', () async {
      await testNocterm(
        'agents_zone_short_overflow',
        size: Size(_twoTrays.toDouble(), 3),
        (tester) async {
          await pumpZone(tester, rows: 3);
          logic
            ..input(const EnterAgentsZone())
            ..input(const ZoneDown())
            ..input(const ZoneDown())
            ..input(const ZoneDown());
          await tester.pump();
          await tester.pump();
          await tester.pump();

          await expectGolden(tester, 'agents_zone_short_overflow');
          final rows = drawn(tester);
          expect(rows[2], contains('LINT'));
          expect(screenText(tester), isNot(contains('BESTIE ')));
          expect(
            cell(tester, agentsWidth, 2).style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );
          expect(
            cell(tester, agentsWidth, 1).style.backgroundColor,
            isNot(appThemeDefault.surfaceSelected),
          );
        },
      );
    });
  });

  group('one tray', () {
    test('lists the agents', () async {
      await testNocterm(
        'agents_zone_one_tray',
        size: Size(_oneTray.toDouble(), 5),
        (tester) async {
          await pumpZone(tester, width: _oneTray);

          await expectGolden(tester, 'agents_zone_one_tray');
          expect(screenText(tester), isNot(contains('Jobs')));
        },
      );
    });

    test("drills into an agent's jobs and back", () async {
      await testNocterm(
        'agents_zone_drill_in',
        size: Size(_oneTray.toDouble(), 5),
        (tester) async {
          await pumpZone(tester, width: _oneTray);
          logic.input(const EnterAgentsZone());
          await tester.pump();
          await tester.pump();

          await press(tester, LogicalKey.arrowRight);

          await expectGolden(tester, 'agents_zone_drill_in');
          final rows = drawn(tester);
          expect(rows[0], contains('BESTIE › Jobs'));
          expect(rows[1], contains('bash'));
          expect(rows[2], contains('fetch'));

          await press(tester, LogicalKey.arrowLeft);
          expect(drawn(tester)[0], isNot(contains('›')));
          expect(drawn(tester)[1], contains('BESTIE'));
        },
      );
    });

    test('gives up the rightmost hints first when narrow', () async {
      await testNocterm(
        'agents_zone_hints_narrow',
        size: const Size(30, 5),
        (tester) async {
          await pumpZone(tester, width: 30);
          logic
            ..input(const EnterAgentsZone())
            ..input(const ZoneDown());
          await tester.pump();
          await tester.pump();

          await expectGolden(tester, 'agents_zone_hints_narrow');
          final header = drawn(tester)[0];
          expect(header, contains('↑↓ Preview'));
          expect(header, isNot(contains('Esc Stop')));
        },
      );
    });
  });

  test('sums up in one row when that is all it gets', () async {
    await testNocterm(
      'agents_zone_summary',
      size: Size(_oneTray.toDouble(), 1),
      (tester) async {
        await pumpZone(tester, width: _oneTray, rows: 1);

        await expectGolden(tester, 'agents_zone_summary');
        expect(screenText(tester), contains('1 running'));
        expect(screenText(tester), contains('↓ Browse'));
      },
    );
  });

  test('sums up without a count once nothing runs', () async {
    logic.input(
      const SubagentsChanged([
        WorkerSummary(
          id: 'sub-2',
          name: AgentName('COUNT'),
          status: WorkerStatus.completed,
        ),
      ]),
    );
    await testNocterm('zone summary idle', size: Size(_oneTray.toDouble(), 1), (
      tester,
    ) async {
      await pumpZone(tester, width: _oneTray, rows: 1);

      expect(screenText(tester), isNot(contains('running')));
    });
  });

  group('keys', () {
    test('one row identifies the call that Delete would dismiss', () async {
      await testNocterm('past call summary', size: const Size(30, 1), (
        tester,
      ) async {
        await pumpZone(tester, width: 30, rows: 1);
        logic
          ..input(const SubagentsChanged(_calls))
          ..input(const EnterAgentsZone());
        await tester.pump();
        await tester.pump();
        await press(tester, LogicalKey.arrowDown);
        expect(screenText(tester), contains('VOICE #1'));
        expect(screenText(tester), contains('Del Dismiss'));
        await press(tester, LogicalKey.arrowDown);
        expect(screenText(tester), contains('VOICE #2'));
      });
    });

    test('Delete dismisses only the focused ended call', () async {
      when(() => useCase.dismissVoice(any())).thenAnswer((_) async {});
      await testNocterm('zone dismiss key', size: const Size(60, 5), (
        tester,
      ) async {
        await pumpZone(tester, width: _oneTray);
        logic
          ..input(const SubagentsChanged(_calls))
          ..input(const EnterAgentsZone());
        await tester.pump();
        await tester.pump();
        await press(tester, LogicalKey.delete);
        await press(tester, LogicalKey.arrowDown);
        await press(tester, LogicalKey.arrowDown);
        expect(drawn(tester).first, contains('Dismiss'));
        await press(tester, LogicalKey.delete);
        await press(tester, LogicalKey.arrowDown);
        expect(drawn(tester).first, isNot(contains('Dismiss')));
        await press(tester, LogicalKey.delete);
        verify(() => useCase.dismissVoice('recent')).called(1);
        verifyNever(() => useCase.dismissVoice(any()));
        verifyNever(() => useCase.endSubagent(any()));
      });
    });

    test('browse, preview and stop a subagent', () async {
      await testNocterm('zone keys', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);
        logic.input(const EnterAgentsZone());
        await tester.pump();
        await tester.pump();

        await press(tester, LogicalKey.arrowDown);
        await press(tester, LogicalKey.escape);

        verify(() => useCase.viewSession('sub-1')).called(1);
        verify(() => useCase.endSubagent('sub-1')).called(1);

        await press(tester, LogicalKey.arrowUp);
        expect(logic.value.zone.agentIndex, 0);
      });
    });

    test('step into the jobs, stop one, and step back', () async {
      when(
        () => tools.stopJob(_jobs[primaryAgentSessionId]![1]),
      ).thenReturn(const JobsStopping());
      await testNocterm('zone job keys', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);
        logic.input(const EnterAgentsZone());
        await tester.pump();
        await tester.pump();

        await press(tester, LogicalKey.arrowRight);
        await press(tester, LogicalKey.arrowDown);
        await press(tester, LogicalKey.escape);
        verify(
          () => tools.stopJob(_jobs[primaryAgentSessionId]![1]),
        ).called(1);

        await press(tester, LogicalKey.arrowLeft);
        expect(logic.value.zone, isA<BrowsingAgents>());
      });
    });

    test('let Esc through with nothing to stop', () async {
      await testNocterm('zone esc', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);
        logic.input(const EnterAgentsZone());
        await tester.pump();
        await tester.pump();

        await press(tester, LogicalKey.escape);

        verifyNever(() => useCase.endSubagent(any()));
        verifyNever(() => tools.stopJob(any()));
      });
    });
  });

  group('the mouse', () {
    test('hovering an ended call offers a separate dismiss target', () async {
      when(() => useCase.dismissVoice(any())).thenAnswer((_) async {});
      await testNocterm('dismiss voice', size: const Size(90, 5), (
        tester,
      ) async {
        await pumpZone(tester);
        logic.input(const SubagentsChanged(_calls));
        await tester.pump();
        await tester.pump();
        expect(drawn(tester)[2], contains('VOICE #1 · Ended'));
        expect(drawn(tester)[3], contains('VOICE #2 · Ended'));
        expect(drawn(tester)[4], contains('VOICE #3'));
        expect(screenText(tester), isNot(contains('×')));
        await tester.hover(8, 4);
        expect(screenText(tester), isNot(contains('×')));
        await tester.hover(8, 3);
        final x = drawn(tester)[3].indexOf('×');
        expect(x, greaterThan(0));
        await tester.hover(x, 3);
        expect(cell(tester, x, 3).char, '×', reason: drawn(tester)[3]);
        await click(tester, x, 3);
        verify(() => useCase.dismissVoice('recent')).called(1);
        verifyNever(() => useCase.viewSession(any()));
        await tester.hover(8, 2);
        expect(drawn(tester)[3], isNot(contains('×')));
        await click(tester, 8, 2);
        verify(() => useCase.viewSession('older')).called(1);
        verifyNever(() => useCase.dismissVoice(any()));
      });
    });

    test('the closing row and worker rows cannot be dismissed', () async {
      await testNocterm('zone closed gate', size: const Size(60, 5), (
        tester,
      ) async {
        await pumpZone(tester, width: _oneTray);
        logic.input(
          const SubagentsChanged([
            VoiceSummary(
              id: 'closing',
              callNumber: 4,
              status: VoiceStatus.ending,
            ),
            ..._roster,
          ]),
        );
        await tester.pump();
        await tester.pump();
        expect(drawn(tester)[2], contains('VOICE #4 · Ending'));
        for (var y = 1; y <= 4; y++) {
          await tester.hover(8, y);
          expect(screenText(tester), isNot(contains('×')));
        }
        [
          primaryAgentSessionId,
          'closing',
          'sub-2',
          'gone',
        ].forEach(cubit.dismissVoice);
        verifyNever(() => useCase.dismissVoice(any()));
      });
    });

    test('a click on an agent views it', () async {
      await testNocterm(
        'zone agent click',
        size: Size(_twoTrays.toDouble(), 5),
        (
          tester,
        ) async {
          await pumpZone(tester);

          await click(tester, 6, 2);

          verify(() => useCase.viewSession('sub-1')).called(1);
        },
      );
    });

    test('a click on a job focuses it', () async {
      await testNocterm('zone job click', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);

        await click(tester, agentsWidth + labelGap + 6, 2);

        expect(logic.value.zone, isA<BrowsingJobs>());
        expect(logic.value.zone.jobLook(1), ZoneRowLook.focused);
      });
    });

    test('lifts a row at rest', () async {
      await testNocterm('zone hover', size: Size(_twoTrays.toDouble(), 5), (
        tester,
      ) async {
        await pumpZone(tester);

        await tester.hover(10, 3);

        expect(
          cell(tester, 10, 3).style.backgroundColor,
          appThemeDefault.surfaceRaisedHover,
        );
      });
    });
  });
}

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}
