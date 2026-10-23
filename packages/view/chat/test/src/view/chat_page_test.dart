import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime;
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_chat_use_case/bestie_chat_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/chat_page.dart';
import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_chat_view/src/view/details/summary_card.dart';
import 'package:bestie_mascot_use_case/bestie_mascot_use_case.dart';
import 'package:bestie_provider_use_case/bestie_provider_use_case.dart';
import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockChatUseCase extends Mock implements ChatUseCase {}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockAppUseCase extends Mock implements AppUseCase {}

class _MockMascotUseCase extends Mock implements MascotUseCase {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _split = Size(140, 40);
const _tiny = Size(40, 12);

/// The page's share of the Tiny board once the router takes the status row.
const _tinyPage = Size(40, 11);
const _single = Size(100, 30);

const _subagents = [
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
];

BehaviorSubject<T> _seeded<T>(T value) => BehaviorSubject<T>.seeded(value);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

MessageTimelineItem _message(
  String id,
  Role role,
  String text, {
  int turn = 1,
}) => MessageTimelineItem(
  id: id,
  role: role,
  timestamp: DateTime.utc(2026),
  responseId: turn,
  blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text)],
);

/// A chat with one exchange, so the page has something to draw and select.
final _exchange = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  _message('m-2', Role.assistant, 'Hello! How can I help?'),
];

final _when = DateTime.utc(2026);

/// A turn's worth of stubs before an answer: reasoning, then a tool call.
class _MockAgentRuntime extends Mock implements AgentRuntime {}

final _ready = ProviderStatusReady(
  model: const ResolvedModel(
    ref: ProviderModelRef(providerId: 'openrouter', modelId: 'test'),
    name: 'Test',
    providerName: 'OpenRouter',
    contextWindow: 1024,
    supportsTools: true,
  ),
  runtime: _MockAgentRuntime(),
  maxAgents: 1,
  deviceBytes: null,
);

/// A turn still running its shell call.
final _runningTurn = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  ToolActivityTimelineItem(
    id: 't-1',
    timestamp: _when,
    stat: BlockStat(startedAt: _when, endedAt: _when),
    toolCall: const ToolCallDefault(id: 'tc-1', name: 'shell', arguments: {}),
    running: true,
  ),
];

final _stubbedTurn = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  ReasoningStubTimelineItem(
    id: 'r-1',
    timestamp: _when,
    text: 'x',
    stat: BlockStat(
      startedAt: _when,
      endedAt: _when.add(const Duration(milliseconds: 1200)),
    ),
  ),
  ToolActivityTimelineItem(
    id: 't-1',
    timestamp: _when,
    stat: BlockStat(startedAt: _when, endedAt: _when),
    toolCall: const ToolCallDefault(id: 'tc-1', name: 'shell', arguments: {}),
  ),
  _message('m-2', Role.assistant, 'Hello! How can I help?'),
];

/// An answer that came with its thought: one item, two rows.
final _thoughtfulTurn = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  MessageTimelineItem(
    id: 'm-2',
    role: Role.assistant,
    timestamp: _when,
    responseId: 0,
    blocks: [
      TranscriptReasoningBlock(
        id: TranscriptBlockId.v7(),
        text: 'x',
        stat: BlockStat(
          startedAt: _when,
          endedAt: _when.add(const Duration(milliseconds: 1200)),
        ),
      ),
      TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'Hello!'),
    ],
  ),
];

/// A thoughtful answer far taller than the screen.
final _longThoughtfulTurn = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  MessageTimelineItem(
    id: 'm-2',
    role: Role.assistant,
    timestamp: _when,
    responseId: 0,
    blocks: [
      TranscriptReasoningBlock(
        id: TranscriptBlockId.v7(),
        text: 'x',
        stat: BlockStat(
          startedAt: _when,
          endedAt: _when.add(const Duration(milliseconds: 1200)),
        ),
      ),
      TranscriptParagraphBlock(
        id: TranscriptBlockId.v7(),
        text: [for (var line = 0; line < 40; line++) 'line $line'].join('\n\n'),
      ),
    ],
  ),
];

/// A turn of tool rows taller than the screen, then a reply [replyLines]
/// long.
List<TimelineItem> _longToolTurn({int replyLines = 1}) => [
  _message('m-1', Role.user, 'hi there'),
  for (var call = 0; call < 40; call++)
    ToolActivityTimelineItem(
      id: 't-$call',
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: ToolCallDefault(id: 'tc-$call', name: 'shell', arguments: {}),
    ),
  _message(
    'm-2',
    Role.user,
    [for (var line = 0; line < replyLines; line++) 'reply $line'].join('  \n'),
  ),
];

/// One of every lead the page can draw that the other fixtures leave out.
final _everyLead = <TimelineItem>[
  _message('m-1', Role.user, 'hi there'),
  ReasoningStubTimelineItem(
    id: 'r-live',
    timestamp: _when,
    text: '',
    running: true,
  ),
  ToolCallDraftTimelineItem(id: 'd-1', timestamp: _when),
  NoticeTimelineItem(id: 'n-1', timestamp: _when, text: 'Heads up'),
  ModelCardTimelineItem(
    id: 'c-1',
    timestamp: _when,
    card: const ModelSnapshot(
      modelId: 'org/model',
      displayName: 'Shiny Model',
      contextSize: 4096,
      provider: 'OpenRouter',
      phase: ModelCardPhase.loading,
    ),
  ),
];

/// Two exchanges, so rewind has a choice to make.
final _twoExchanges = <TimelineItem>[
  ..._exchange,
  _message('m-3', Role.user, 'second question', turn: 2),
  _message('m-4', Role.assistant, 'Second answer.', turn: 2),
];

/// Everything the page reads from its surroundings, stubbed quiet.
class _Page {
  _Page({
    List<SubagentSummary> subagents = const [],
    List<TimelineItem>? timeline,
    bool canRewind = false,
    bool turnActive = false,
    FollowUpQueueState followUps = FollowUpQueueState.empty,
  }) {
    final conversation = turnActive
        ? TurnInProgress(
            timeline: ConversationTimeline.of(timeline ?? _exchange),
            conversationPhase: ConversationPhase.idle,
            activity: TurnActivity.executingTools,
          )
        : ConversationIdle(
            timeline: ConversationTimeline.of(timeline ?? _exchange),
            conversationPhase: ConversationPhase.idle,
          );
    when(
      () => sandbox.readiness,
    ).thenAnswer((_) => _seeded(const SandboxReady()));
    when(
      () => sandbox.pendingWriteAccess,
    ).thenAnswer((_) => _seeded<WriteAccessRequest?>(null));
    when(() => chat.conversationState).thenReturn(conversation);
    when(() => chat.conversationStateOf(any())).thenReturn(conversation);
    when(() => chat.viewedSessionId).thenReturn(primaryAgentSessionId);
    when(
      () => chat.viewedSessionStream,
    ).thenAnswer((_) => _seeded(primaryAgentSessionId));
    when(
      () => chat.conversationStreamOf(any()),
    ).thenAnswer((_) => const Stream.empty());
    when(() => chat.canSubmit).thenReturn(true);
    when(() => chat.canRewind).thenReturn(canRewind);
    when(() => chat.failure).thenReturn(null);
    when(() => chat.subagents).thenReturn(subagents);
    when(() => chat.conversationStream).thenAnswer(
      (_) => turnActive ? Stream.value(conversation) : const Stream.empty(),
    );
    when(
      () => chat.subagentSummariesStream,
    ).thenAnswer((_) => _seeded(subagents));
    when(
      () => chat.conversationReplacements,
    ).thenAnswer((_) => const Stream.empty());
    when(() => chat.rewindRequests).thenAnswer((_) => const Stream.empty());
    when(() => chat.reasoningMode).thenAnswer((_) => _seeded('auto'));
    when(() => chat.debugView).thenAnswer((_) => _seeded(false));
    when(() => chat.followUpsStateOf(any())).thenReturn(followUps);
    when(
      () => chat.followUpsOf(any()),
    ).thenAnswer((_) => const Stream.empty());
    when(() => provider.status).thenReturn(
      turnActive ? _ready : const ProviderStatusUnconfigured(),
    );
    when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => tools.activeJobs).thenAnswer((_) => _seeded(0));
    when(
      () => tools.backgroundJobs,
    ).thenAnswer(
      (_) => _seeded(const <AgentSessionId, List<JobRunningInBackground>>{}),
    );
    when(() => shell.userShells).thenReturn(const []);
    when(() => shell.userShellsStream).thenAnswer((_) => roster.stream);
    when(() => app.workspaceToggles).thenAnswer((_) => workspaceToggles.stream);
    when(() => mascot.mascot).thenReturn(Mascot.cow);
    when(() => mascot.mascotChanges).thenAnswer((_) => const Stream.empty());
    cubit = ChatCubit(
      logic: ChatLogic(
        useCase: chat,
        providerUseCase: provider,
        toolsUseCase: tools,
        sandboxUseCase: sandbox,
      ),
    )..initialize();
  }

  final chat = _MockChatUseCase();
  final provider = _MockProviderUseCase();
  final tools = _MockToolsUseCase();
  final sandbox = _MockSandboxUseCase();
  final shell = _MockShellUseCase();
  final app = _MockAppUseCase();
  final workspaceToggles = StreamController<void>.broadcast();
  final mascot = _MockMascotUseCase();
  final roster = StreamController<List<ShellSessionSummary>>.broadcast();
  final banners = BannerNotifier();
  late final ChatCubit cubit;
  int configToggles = 0;

  Future<void> dispose() async {
    await cubit.close();
    await roster.close();
    await workspaceToggles.close();
    await banners.dispose();
  }

  /// The page over [statusRows] left for the router's status bar, sized as
  /// the whole terminal.
  Component mounted({required bool workspaceOpen, int statusRows = 0}) =>
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ShellUseCase>.value(value: shell),
          RepositoryProvider<AppUseCase>.value(value: app),
          RepositoryProvider<ToolsUseCase>.value(value: tools),
          RepositoryProvider<MascotUseCase>.value(value: mascot),
          RepositoryProvider<OSPlatformRepository>.value(
            value: _MockOSPlatformRepository(),
          ),
          Provider<BannerNotifier>(value: banners),
          Provider<RouterContext>(
            value: RouterContext(
              mode: AppMode.chat,
              overlayOpen: false,
              switchToMode: (_) {},
              toggleConfig: () => configToggles++,
            ),
          ),
          BlocProvider<ChatCubit>.value(value: cubit),
        ],
        child: AppTheme(
          data: appThemeDefault,
          child: TuiTheme(
            data: appThemeDefault.tui,
            child: SizeClassProvider(
              child: Column(
                children: [
                  Expanded(child: ChatPage(workspaceOpen: workspaceOpen)),
                  SizedBox(height: statusRows.toDouble()),
                ],
              ),
            ),
          ),
        ),
      );
}

/// The row the input's prompt sits on, or -1.
int _inputRow(NoctermTester tester) => screenText(
  tester,
).split('\n').indexWhere((row) => row.contains(_placeholderMark));

/// The start of the composer's placeholder, as much as the narrowest frame
/// shows of it.
const _placeholderMark = 'Messa';

Future<void> _key(
  NoctermTester tester,
  LogicalKey key, {
  bool shift = false,
  bool ctrl = false,
}) async {
  await tester.sendKeyEvent(
    KeyboardEvent(
      logicalKey: key,
      modifiers: ModifierKeys(shift: shift, ctrl: ctrl),
    ),
  );
  await _settle();
  await tester.pump();
}

void main() {
  late _Page page;

  setUp(() {
    registerFallbackValue(primaryAgentSessionId);
    page = _Page();
  });

  tearDown(() => page.dispose());

  group('splitGeometry', () {
    test('lines the brand, toggle and chips up with the panes', () {
      final geometry = splitGeometry(width: 140, fraction: null);
      final leftWidth = SplitPane.leftWidth(total: 140, fraction: null);
      expect(geometry.contentLeft, sidePaddingM);
      expect(
        geometry.contentRight,
        leftWidth - handleWidth - ScrollableShell.railInset,
      );
      expect(geometry.workspaceLeft, leftWidth + insetPadding);
    });

    test('follows a dragged split', () {
      final dragged = splitGeometry(width: 140, fraction: 0.6);
      final left = SplitPane.leftWidth(total: 140, fraction: 0.6);
      expect(dragged.workspaceLeft, left + insetPadding);
      expect(dragged, isNot(splitGeometry(width: 140, fraction: null)));
    });
  });

  group('at a split size', () {
    test('draws the top bar over the chat and the workspace', () async {
      await testNocterm('split', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: true));
        await _settle();
        await tester.pump();
        await expectGolden(tester, 'chat_page_split');
        final rows = screenText(tester).split('\n');
        expect(rows[0], startsWith('${' ' * sidePaddingM}♥ bestie'));
        expect(rows[0], contains('Details'));
        expect(rows[0], contains('Tab'));
        expect(rows[0].trimRight(), endsWith('⚙'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Tab and Shift+Tab step along the workspace tabs', () async {
      await testNocterm('tab cycle', size: _split, (tester) async {
        when(() => page.shell.sessionFor(any())).thenReturn(null);
        await tester.pumpComponent(page.mounted(workspaceOpen: true));
        await _settle();
        await tester.pump();
        page.roster.add(const [
          ShellSessionSummary(
            id: 's1',
            title: 'zsh',
            status: ShellSessionStatus.running,
            kind: ShellSessionKind.interactive,
          ),
        ]);
        await _settle();
        await tester.pump();
        final row = screenText(tester).split('\n')[0];
        final details = row.indexOf('Details');
        final zsh = row.indexOf('zsh');
        Color? fill(int column) =>
            tester.terminalState.getCellAt(column, 0)!.style.backgroundColor;
        expect(fill(details), appThemeDefault.accent.solid);
        expect(fill(zsh), appThemeDefault.surfaceChip);

        await _key(tester, LogicalKey.tab);
        expect(fill(zsh), appThemeDefault.accent.solid);
        expect(fill(details), appThemeDefault.surfaceChip);

        await _key(tester, LogicalKey.tab, shift: true);
        expect(fill(details), appThemeDefault.accent.solid);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+D hides the workspace and shows the collapsed toggle', () async {
      await testNocterm('collapse', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: true));
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n')[0], contains(TopBar.panesOpen));

        await _key(tester, LogicalKey.keyD, ctrl: true);
        verify(() => page.app.toggleWorkspace()).called(1);
        page.workspaceToggles.add(null);
        await _settle();
        await tester.pump();
        final row = screenText(tester).split('\n')[0];
        expect(row, contains(TopBar.panesClosed));
        expect(row, isNot(contains('Details')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the gear opens config', () async {
      await testNocterm('gear', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: true));
        await _settle();
        await tester.pump();
        final gear = screenText(tester).split('\n')[0].trimRight().length - 1;
        await tester.tap(gear, 0);
        await tester.pump();
        expect(page.configToggles, 1);
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('at a single-view size', () {
    test('Tab cycles the views and Esc returns to the chat', () async {
      await testNocterm('views', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n')[0], contains('Chat'));
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), isNot(contains(SummaryCard.debugKey)));

        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains(SummaryCard.debugKey));
        expect(screenText(tester), isNot(contains('hi there')));

        await _key(tester, LogicalKey.escape);
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), isNot(contains(SummaryCard.debugKey)));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the follow-up queue', () {
    const queued = FollowUpQueueState(
      reports: [
        DeliveredJobReport(
          callId: 'c-1',
          toolName: 'shell',
          succeeded: true,
          body: 'ok',
          outstanding: 0,
          labelTemplate: 'dart analyze finished',
        ),
        DeliveredJobReport(
          callId: 'c-2',
          toolName: 'fetch',
          succeeded: false,
          body: 'nope',
          outstanding: 0,
          labelTemplate: r'fetch ${url:host}',
          labelArguments: {'url': 'https://example.com/x'},
        ),
      ],
      draft: 'and then check the tests',
    );

    test('Enter sends while a turn runs', () async {
      await page.dispose();
      page = _Page(timeline: _runningTurn, turnActive: true);
      when(
        () => page.chat.submit(
          message: any(named: 'message'),
          to: any(named: 'to'),
        ),
      ).thenAnswer((_) async => true);
      await testNocterm('send mid-turn', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        await tester.paste('and also');
        await _key(tester, LogicalKey.enter);

        verify(
          () =>
              page.chat.submit(message: 'and also', to: primaryAgentSessionId),
        ).called(1);
        expect(screenText(tester), isNot(contains('and also')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('↑ on the empty field pulls the draft back into it', () async {
      await page.dispose();
      page = _Page(
        timeline: _runningTurn,
        turnActive: true,
        followUps: queued,
      );
      when(
        () => page.chat.takeDraft(primaryAgentSessionId),
      ).thenReturn(queued.draft);
      await testNocterm('recall draft', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.arrowUp);

        verify(() => page.chat.takeDraft(primaryAgentSessionId)).called(1);
        final rows = screenText(tester).split('\n');
        final field = rows.lastWhere((row) => row.contains('YOU'));
        expect(field, contains('and then check the tests'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('shows between the timeline and the input', () async {
      await page.dispose();
      page = _Page(
        timeline: _runningTurn,
        turnActive: true,
        followUps: queued,
      );
      await testNocterm('chat_page_queue', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        final cap = rows.indexWhere((row) => row.contains('▴'));
        expect(rows[cap], contains('◌ ✓ dart analyze finished'));
        expect(rows[cap + 1], contains('◌ ✗ fetch example.com'));
        expect(rows[cap + 2], contains('YOU'));
        expect(rows[cap + 2], contains('and then check the tests'));
        expect(rows[cap + 2], endsWith('↑ Edit'));
        expect(rows[cap + 2], isNot(endsWith('↑ Edit  ')));
        await expectGolden(tester, 'chat_page_queue');
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the chat column', () {
    /// At 100 columns the labels hang: the measure is 70 and the content
    /// starts at column 14, so labels end before column 10.
    const contentLeft = 14;

    test('hangs the labels right-aligned beside the content', () async {
      await testNocterm('hanging labels', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[2], startsWith('${' ' * 7}YOU    hi there  '));
        expect(rows[3].trim(), '│');
        expect(
          rows[4],
          startsWith('${' ' * 4}BESTIE  ┃ Hello! How can I help?'),
        );
        final chip = tester.terminalState.getCellAt(3, 4);
        expect(chip?.style.backgroundColor, appThemeDefault.accent.solid);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('offers Esc Stop on the running row of a live turn', () async {
      await page.dispose();
      page = _Page(timeline: _runningTurn, turnActive: true);
      await testNocterm('running row stop', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final row = screenText(
          tester,
        ).split('\n').firstWhere((row) => row.contains('shell'));
        expect(row, contains('Esc Stop'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('offers no Esc Stop once the turn is over', () async {
      await page.dispose();
      page = _Page(timeline: _runningTurn);
      await testNocterm('running row idle', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        expect(screenText(tester), isNot(contains('Esc Stop')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('stacks the stubs of a turn and sets the answer apart', () async {
      await page.dispose();
      page = _Page(timeline: _stubbedTurn);
      await testNocterm('stacked stubs', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[4], startsWith('${' ' * 4}BESTIE    '));
        expect(rows[4], contains('Thought for'));
        expect(rows[5], startsWith(' ' * contentLeft));
        expect(rows[5].trimLeft(), isNot(startsWith('BESTIE')));
        expect(rows[5], contains('shell'));
        expect(rows[6].trim(), '│');
        expect(
          tester.terminalState.getCellAt(contentLeft, 7)?.char,
          'H',
        );
        expect(
          tester.terminalState.getCellAt(contentLeft - 2, 7)?.char,
          TimelineRow.barGlyph,
        );
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('an answer with a thought is one row set under one bar', () async {
      await page.dispose();
      page = _Page(timeline: _thoughtfulTurn);
      await testNocterm('thoughtful turn', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        page.cubit.selectTimelineItem(1);
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[4], startsWith('${' ' * 4}BESTIE  ┃ ▸ Thought for 1.2s'));
        expect(rows[5].trim(), startsWith('┃'));
        expect(
          tester.terminalState.getCellAt(contentLeft, 6)?.char,
          'H',
        );
        expect(
          tester.terminalState
              .getCellAt(contentLeft - 4, 4)
              ?.style
              .backgroundColor,
          appThemeDefault.accent.solid,
        );
        for (final row in [4, 5, 6]) {
          expect(
            tester.terminalState.getCellAt(contentLeft - 2, row)?.char,
            TimelineRow.barGlyph,
          );
          expect(
            tester.terminalState
                .getCellAt(contentLeft, row)
                ?.style
                .backgroundColor,
            appThemeDefault.surfaceSunken,
          );
        }
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('hangs the label beside a block scrolled past its top', () async {
      await page.dispose();
      page = _Page(timeline: _longThoughtfulTurn);
      await testNocterm('floating lead', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[2], startsWith('${' ' * 4}BESTIE  '));
        expect(screenText(tester), isNot(contains('Thought for')));
        expect(screenText(tester), contains('line 39'));
        expect(screenText(tester), isNot(contains('hi there')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('hangs the label in the margin over a long turn', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('floating label', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[2], startsWith('${' ' * 4}BESTIE    ⚠ shell'));
        expect(rows[3], contains('shell'));
        expect(
          tester.terminalState.getCellAt(4, 2)?.style.backgroundColor,
          isNot(appThemeDefault.accent.solid),
        );

        page.cubit.selectTimelineItem(30);
        await _settle();
        await tester.pump();
        expect(
          tester.terminalState.getCellAt(4, 2)?.style.backgroundColor,
          appThemeDefault.accent.solid,
        );

        await tester.tap(30, 2);
        await _settle();
        await tester.pump();
        final underLabel = page.cubit.state.effectiveSelectedIndex;
        expect(underLabel, greaterThan(1));
        final fill = tester.terminalState.getCellAt(30, 2)?.style;
        expect(
          tester.terminalState.getCellAt(0, 2)?.style.backgroundColor,
          fill?.backgroundColor,
          reason: 'the row selected under the label still fills the margin',
        );
        expect(tester.terminalState.getCellAt(4, 2)?.char, 'B');

        await tester.tap(4, 2);
        await _settle();
        expect(page.cubit.state.effectiveSelectedIndex, 1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('floats a run-in label over the content of a long turn', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('run-in floating label', size: _tinyPage, (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[1], startsWith('${' ' * 4}BESTIE '));
        expect(rows[2].trim(), isIn([railGlyph, gripGlyph]));
        expect(rows[3], contains('shell'));

        await tester.tap(4, 1);
        await _settle();
        expect(page.cubit.state.effectiveSelectedIndex, 1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'a hanging label stays to the last row of its turn, covering nothing',
      () async {
        Future<List<String>> rowsWithReply(int replyLines) async {
          await page.dispose();
          page = _Page(timeline: _longToolTurn(replyLines: replyLines));
          late List<String> rows;
          await testNocterm('label leaving', size: _single, (tester) async {
            await tester.pumpComponent(page.mounted(workspaceOpen: false));
            await _settle();
            await tester.pump();
            rows = screenText(tester).split('\n');
            await tester.pumpComponent(const SizedBox());
          });
          return rows;
        }

        final lastRow = await rowsWithReply(18);
        expect(lastRow[2], contains('BESTIE'));
        expect(lastRow[2], contains('shell'));
        expect(lastRow[3], isNot(contains('shell')));

        final past = await rowsWithReply(19);
        expect(past.take(4).join(), isNot(contains('BESTIE')));
      },
    );

    test('draws a live thought, a draft, a notice and a model card', () async {
      await page.dispose();
      page = _Page(timeline: _everyLead);
      await testNocterm('every lead', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();

        final screen = screenText(tester);
        expect(screen, contains('Thinking…'));
        expect(screen, contains('Heads up'));
        expect(screen, contains('Shiny Model'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('rewinding boxes the picked message and rims the rest', () async {
      await page.dispose();
      page = _Page(timeline: _twoExchanges, canRewind: true);
      await testNocterm('rewind box', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        page.cubit.enterRewind();
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[2], startsWith('${' ' * 7}YOU    '));
        expect(rows[2].replaceAll(' ', ''), 'YOU│');
        expect(rows[3], startsWith('${' ' * contentLeft}hi there'));
        final picked = rows.indexWhere(
          (row) => row.contains('second question'),
        );
        final top = picked - 1;
        expect(rows[top], startsWith('${' ' * 7}YOU  ┏━'));
        final chip = tester.terminalState.getCellAt(contentLeft - 4, top);
        expect(chip?.style.backgroundColor, appThemeDefault.danger.solid);
        final corner = tester.terminalState.getCellAt(contentLeft - 2, top);
        expect(corner?.style.color, appThemeDefault.danger.text);
        expect(
          rows[picked],
          startsWith('${' ' * (contentLeft - 2)}┃ second question'),
        );
        expect(rows[picked + 1], startsWith('${' ' * (contentLeft - 2)}┗━'));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('paging', () {
    Future<void> mountLongTurn(NoctermTester tester) async {
      await tester.pumpComponent(page.mounted(workspaceOpen: false));
      await _settle();
      await tester.pump();
    }

    Future<void> wheel(NoctermTester tester, MouseButton direction) async {
      for (var notch = 0; notch < 30; notch++) {
        await tester.sendMouseEvent(
          MouseEvent(button: direction, x: 50, y: 10, pressed: true),
        );
      }
      await _settle();
      await tester.pump();
    }

    int selected() => page.cubit.state.effectiveSelectedIndex;

    test('steps onto the neighbor when it starts on screen', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('page steps', size: _single, (tester) async {
        await mountLongTurn(tester);
        page.cubit.selectTimelineItem(35);
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 34);
        await _key(tester, LogicalKey.pageDown);
        expect(selected(), 35);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('snaps a cursor scrolled off screen back onto its edge', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('page snaps', size: _single, (tester) async {
        await mountLongTurn(tester);
        page.cubit.selectTimelineItem(41);
        await _settle();
        await tester.pump();

        await wheel(tester, MouseButton.wheelUp);
        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 0);

        await wheel(tester, MouseButton.wheelDown);
        await _key(tester, LogicalKey.pageDown);
        expect(selected(), 41);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('steps between items while the inspector covers the chat', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('page inspector', size: _single, (tester) async {
        await mountLongTurn(tester);
        page.cubit.selectTimelineItem(1);
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);

        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 0);
        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 0);
        for (var step = 0; step < 3; step++) {
          await _key(tester, LogicalKey.pageDown);
        }
        expect(selected(), 3);

        page.cubit.selectTimelineItem(41);
        await _settle();
        await _key(tester, LogicalKey.pageDown);
        expect(selected(), 41);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('scrolls a quarter when no neighbor starts on screen', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('page scrolls', size: _single, (tester) async {
        await mountLongTurn(tester);
        page.cubit.revealTimelineItem(0);
        await _settle();
        await tester.pump();
        await tester.pump();
        expect(screenText(tester), contains('YOU'));
        final before = screenText(tester);

        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 0);
        expect(screenText(tester), before);

        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the frame', () {
    Future<void> frame(
      Size size,
      String golden, {
      required bool workspaceOpen,
      bool agents = false,
      int statusRows = statusBarRows,
    }) async {
      if (agents) {
        await page.dispose();
        page = _Page(subagents: _subagents);
      }
      await testNocterm(golden, size: size, (tester) async {
        await tester.pumpComponent(
          page.mounted(workspaceOpen: workspaceOpen, statusRows: statusRows),
        );
        await _settle();
        await tester.pump();
        await expectGolden(tester, golden);
        await tester.pumpComponent(const SizedBox());
      });
    }

    test('M splits under the top bar, the workspace full height', () async {
      await frame(
        referenceM,
        'chat_page_m',
        workspaceOpen: true,
        agents: true,
      );
    });

    test('S keeps the input and the zone under the chat', () async {
      await frame(referenceS, 'chat_page_s', workspaceOpen: false);
    });

    test('S gives Details everything under the top bar', () async {
      await frame(
        referenceS,
        'chat_page_s_details',
        workspaceOpen: true,
      );
    });

    test('XS gives Details everything under the top bar', () async {
      await frame(
        referenceXs,
        'chat_page_xs_details',
        statusRows: statusBarRowsXs,
        workspaceOpen: true,
      );
    });

    test('40×12 drops blanks and the top bar, the zone to a row', () async {
      await frame(
        _tiny,
        'chat_page_40x12',
        workspaceOpen: false,
        agents: true,
      );
    });

    test('20×5 keeps the timeline and the input', () async {
      await frame(
        const Size(20, 5),
        'chat_page_20x5',
        workspaceOpen: false,
        agents: true,
      );
    });

    test('M draws the workspace flush and down to the bottom', () async {
      await testNocterm('flush', size: referenceM, (tester) async {
        await tester.pumpComponent(
          page.mounted(workspaceOpen: true, statusRows: statusBarRows),
        );
        await _settle();
        await tester.pump();
        final width = referenceM.width.toInt();
        final bottom = referenceM.height.toInt() - statusBarRows - 1;
        Color? groundAt(int x, int y) =>
            tester.terminalState.getCellAt(x, y)?.style.backgroundColor;
        expect(groundAt(width - 1, bottom), appThemeDefault.surfaceInspector);
        expect(groundAt(width - 1, 1), appThemeDefault.surfaceCard);
        final rows = screenText(tester).split('\n');
        final input = _inputRow(tester);
        expect(rows[input].length, lessThan(width ~/ 2 + 8));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('S with Details open draws no input', () async {
      await testNocterm('no input', (tester) async {
        await tester.pumpComponent(
          page.mounted(workspaceOpen: true),
        );
        await _settle();
        await tester.pump();
        expect(_inputRow(tester), -1);
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('screen rows', () {
    test(
      'Short gives the input three rows and no blank above the status bar',
      () async {
        await testNocterm('short input', (tester) async {
          await tester.pumpComponent(page.mounted(workspaceOpen: false));
          await _settle();
          await tester.pump();
          expect(_inputRow(tester), referenceS.height.toInt() - 3);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test(
      'Short with agents keeps the zone at two rows under a blank',
      () async {
        await page.dispose();
        page = _Page(subagents: _subagents);
        await testNocterm('short zone', (tester) async {
          await tester.pumpComponent(page.mounted(workspaceOpen: false));
          await _settle();
          await tester.pump();
          final rows = screenText(tester).split('\n');
          final last = referenceS.height.toInt() - 1;
          expect(rows[last], contains('Count'));
          expect(rows[last - 1], contains('Research'));
          expect(rows[last - 2], contains('Primary'));
          expect(rows[last - 3], '');
          expect(_inputRow(tester), last - 6);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('Regular gives the input six rows under a blank', () async {
      await testNocterm('regular input', size: referenceM, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        expect(_inputRow(tester), referenceM.height.toInt() - 1 - 6);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a tiny screen shrinks the input and keeps the top bar', () async {
      await testNocterm('tiny', size: _tiny, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        await expectGolden(tester, 'chat_page_tiny');
        expect(screenText(tester), contains('bestie'));
        expect(screenText(tester), contains('Hello! How can I help?'));
        expect(_inputRow(tester), _tiny.height.toInt() - 1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'a tiny screen with agents drops the top bar and the zone to one row',
      () async {
        await page.dispose();
        page = _Page(subagents: _subagents);
        await testNocterm('tiny zone', size: _tinyPage, (tester) async {
          await tester.pumpComponent(page.mounted(workspaceOpen: false));
          await _settle();
          await tester.pump();
          final rows = screenText(tester).split('\n');
          expect(rows[0], isNot(contains('bestie')));
          expect(screenText(tester), contains('Hello! How can I help?'));
          expect(_inputRow(tester), _tinyPage.height.toInt() - 2);
          expect(rows.last, contains('Primary'));
          expect(screenText(tester), isNot(contains('Research')));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('one row is the input alone', () async {
      await testNocterm('one row', size: const Size(20, 1), (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        expect(_inputRow(tester), 0);
        expect(screenText(tester), isNot(contains('Hello')));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}
