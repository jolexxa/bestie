import 'dart:async';
import 'dart:convert';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime;
import 'package:agentic_terminal/agentic_terminal.dart'
    hide Color, MouseButton, MouseEvent;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_chat_view/src/state/models/escape_stop.dart';
import 'package:bestie_chat_view/src/view/chat_page.dart';
import 'package:bestie_chat_view/src/view/components/mascot_icon.dart';
import 'package:bestie_chat_view/src/view/components/message_item.dart';
import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_chat_view/src/view/details/back_link.dart';
import 'package:bestie_chat_view/src/view/inspector/inspector_pane.dart';
import 'package:bestie_chat_view/src/view/inspector/turn_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mascot_use_case/mascot_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:terminal_screen/terminal_screen.dart' as ts;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:vt_parser/vt_parser.dart';

import '../../helpers/agent_snapshot.dart';
import '../../helpers/rewind.dart';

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

class _MockShellUseCase extends Mock
    implements ShellUseCase, WorkspaceShellUseCase {}

class _MockAppUseCase extends Mock implements AppUseCase {}

class _MockMascotUseCase extends Mock implements MascotUseCase {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

class _MockTerminalHost extends Mock implements TerminalHost {}

class _MockAgentTerminal extends Mock implements AgentTerminal {}

const _split = Size(140, 40);
const _tiny = Size(40, 12);

/// The page's share of the Tiny board once the router takes the status row.
const _tinyPage = Size(40, 11);
const _single = Size(100, 30);

const _subagents = [
  WorkerSummary(
    id: 'sub-1',
    name: AgentName('RSRCH'),
    status: WorkerStatus.running,
  ),
  WorkerSummary(
    id: 'sub-2',
    name: AgentName('COUNT'),
    status: WorkerStatus.completed,
  ),
];

BehaviorSubject<T> _seeded<T>(T value) => BehaviorSubject<T>.seeded(value);

const _shellRequest = ShellSessionRequest(
  workingDirectory: '/home/cow',
  executable: '/opt/bestie/bin/brush',
  environment: {'SHELL': '/opt/bestie/bin/brush'},
  launchMode: ShellLaunchMode.interactive,
  rows: 24,
  cols: 80,
  scrollbackBytes: 10000 * 4096,
  forwardHostResize: false,
);

const _writeAccess = FilesystemApproval(
  id: 'write-access-1',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get needs to fill the package cache',
  identity: ToolCallIdentity(
    conversationId: 'session',
    agentId: 'primary',
    responseId: 'response',
    callId: 'write-access-1',
  ),
);

/// A terminal showing one line, quiet otherwise.
_MockAgentTerminal _liveTerminal() {
  final terminal = _MockAgentTerminal();
  final screen = ts.Screen(rows: 4, cols: 8, scrollbackBytes: 0);
  VtParser(sink: screen).advance(utf8.encode('hi'));
  screen.snapshot();
  when(() => terminal.screen).thenReturn(screen);
  when(() => terminal.screenChanges).thenAnswer((_) => const Stream.empty());
  when(() => terminal.exit).thenAnswer((_) => Completer<ProcessExit>().future);
  when(() => terminal.pid).thenAnswer((_) async => 4242);
  when(terminal.close).thenAnswer((_) async {});
  when(() => terminal.writeBytes(any())).thenReturn(null);
  when(
    () => terminal.resize(
      rows: any(named: 'rows'),
      cols: any(named: 'cols'),
    ),
  ).thenAnswer((invocation) {
    screen.resize(
      rows: invocation.namedArguments[#rows] as int,
      cols: invocation.namedArguments[#cols] as int,
    );
  });
  return terminal;
}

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

/// An answer that is only a thought.
final _thoughtOnlyTurn = <TimelineItem>[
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
  for (final stage in ImageStage.values)
    ReasoningStubTimelineItem(
      id: 'r-${stage.name}',
      timestamp: _when,
      text: '',
      running: true,
      imageStage: stage,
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
    ComposerDraft? draft,
    bool turnActive = false,
    ProviderStatus? providerStatus,
    FollowUpQueueState followUps = FollowUpQueueState.empty,
    ApprovalRequest? writeAccess,
    TurnActivity activity = TurnActivity.executingTools,
    SandboxReadiness readiness = const SandboxReady(),
    Map<AgentSessionId, List<JobRunningInBackground>> backgroundJobs = const {},
    bool subagentsRunning = false,
    BehaviorSubject<AgentSessionId>? focus,
    BehaviorSubject<List<SubagentSummary>>? participants,
    AgentSessionId viewed = primaryAgentSessionId,
    AgentName viewedName = primaryAgentName,
  }) {
    final conversation = turnActive
        ? TurnInProgress(
            timeline: ConversationTimeline.of(timeline ?? _exchange),
            conversationPhase: ConversationPhase.idle,
            activity: activity,
          )
        : ConversationIdle(
            timeline: ConversationTimeline.of(timeline ?? _exchange),
            conversationPhase: ConversationPhase.idle,
          );
    setup = _seeded(readiness);
    when(() => sandbox.readiness).thenAnswer((_) => setup);
    when(
      () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
    ).thenReturn(null);
    when(
      () => sandbox.pendingApproval,
    ).thenAnswer((_) => _seeded<ApprovalRequest?>(writeAccess));
    AgentSnapshot selected(AgentSessionId id) => observed(
      id: id,
      conversation: conversations[id] ?? conversation,
      queue: followUps,
    );
    snapshots = _seeded(selected(focus?.value ?? viewed));
    selection = focus?.listen(
      (id) => snapshots.add(
        id == snapshots.value.agentId ? snapshots.value : selected(id),
      ),
    );
    when(() => chat.viewedSnapshot).thenAnswer((_) => snapshots);
    when(() => chat.nameOf(viewed)).thenReturn(viewedName);
    when(() => chat.canSubmit).thenReturn(true);
    when(() => chat.canRewind).thenReturn(canRewind);
    when(() => chat.failure).thenReturn(null);
    when(
      () => chat.subagents,
    ).thenAnswer((_) => participants?.value ?? subagents);
    when(() => chat.conversationStream).thenAnswer(
      (_) => turnActive ? Stream.value(conversation) : const Stream.empty(),
    );
    when(
      () => chat.subagentSummariesStream,
    ).thenAnswer((_) => participants ?? _seeded(subagents));
    when(() => chat.draft).thenReturn(draft);
    when(() => chat.drafts).thenAnswer((_) => drafts.stream);
    when(() => chat.rewindTargets).thenReturn([
      for (final turn in conversation.timeline.turns)
        if (turn.promptIndex case final index?)
          target(conversation.timeline.items[index].id),
    ]);
    when(() => chat.rewindRequests).thenAnswer((_) => const Stream.empty());
    when(() => chat.reasoningMode).thenAnswer((_) => _seeded('auto'));
    when(() => chat.debugView).thenAnswer((_) => _seeded(false));
    when(() => chat.viewSession(any())).thenReturn(null);
    when(
      () => chat.rewindTo(any()),
    ).thenAnswer((_) async => const RewindUnavailable());
    when(chat.cycleReasoning).thenReturn(null);
    when(chat.toggleDebugView).thenReturn(null);
    when(chat.clear).thenAnswer((_) async => const ConversationLoaded());
    when(
      () => chat.endSubagent(any()),
    ).thenAnswer((_) async => const AgentStopping());
    when(
      () => chat.endSubagentsOf(any()),
    ).thenAnswer((_) async => const AgentStopping());
    when(
      () => chat.hasRunningSubagents(any()),
    ).thenReturn(subagentsRunning);
    when(() => provider.status).thenReturn(
      providerStatus ??
          (turnActive ? _ready : const ProviderStatusUnconfigured()),
    );
    when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => tools.stopJobsOf(any())).thenReturn(const JobsStopping());
    when(() => tools.backgroundJobs).thenAnswer((_) => _seeded(backgroundJobs));
    when(() => shell.userShells).thenAnswer((_) => _shellSummaries);
    when(() => shell.userShellsStream).thenAnswer((_) => roster.stream);
    when(() => shell.sessionFor(any())).thenAnswer((invocation) {
      final id = invocation.positionalArguments.first as ShellSessionId;
      return shells.where((session) => session.id == id).firstOrNull;
    });
    when(
      () => shell.openUserShell(
        rows: any(named: 'rows'),
        cols: any(named: 'cols'),
      ),
    ).thenAnswer((_) {
      final session = InteractiveShell(
        id: 'shell:${shells.length + 1}',
        host: host,
        request: _shellRequest,
      );
      shells.add(session);
      roster.add(_shellSummaries);
      return session;
    });
    when(() => shell.close(any())).thenAnswer((invocation) async {
      final id = invocation.positionalArguments.first as ShellSessionId;
      final session = shells.firstWhere((session) => session.id == id);
      shells.remove(session);
      await session.dispose();
      roster.add(_shellSummaries);
    });
    when(
      () => host.spawn(
        superviseTree: true,
        workingDirectory: _shellRequest.workingDirectory,
        executable: _shellRequest.executable,
        arguments: _shellRequest.arguments,
        environment: _shellRequest.environment,
        launchMode: _shellRequest.launchMode,
        rows: _shellRequest.rows,
        cols: _shellRequest.cols,
        scrollbackBytes: _shellRequest.scrollbackBytes,
        forwardHostResize: _shellRequest.forwardHostResize,
      ),
    ).thenAnswer((_) async => TerminalSpawnSucceeded(terminal));
    when(() => app.uiState).thenReturn(const UiState());
    when(() => mascot.mascot).thenReturn(Mascot.cow);
    when(() => platform.copyToClipboard(any())).thenAnswer((_) async {});
    when(() => mascot.mascotChanges).thenAnswer((_) => mascots.stream);
    cubit = ChatCubit(
      logic: ChatLogic(
        useCase: chat,
        providerUseCase: provider,
        toolsUseCase: tools,
        sandboxUseCase: sandbox,
      ),
    )..initialize();
  }

  late final BehaviorSubject<AgentSnapshot> snapshots;
  late final StreamSubscription<AgentSessionId>? selection;
  final conversations = <AgentSessionId, ConversationState>{};
  final chat = _MockAgentsUseCase();
  final provider = _MockProviderUseCase();
  final tools = _MockToolsUseCase();
  final sandbox = _MockSandboxUseCase();
  late final BehaviorSubject<SandboxReadiness> setup;
  final shell = _MockShellUseCase();
  final app = _MockAppUseCase();
  final mascot = _MockMascotUseCase();
  final roster = StreamController<List<ShellSessionSummary>>.broadcast();
  final drafts = StreamController<ComposerDraft?>.broadcast();
  final mascots = StreamController<Mascot>.broadcast();
  final platform = _MockOSPlatformRepository();
  final host = _MockTerminalHost();
  final _MockAgentTerminal terminal = _liveTerminal();

  /// The user shells open right now, in the order they were opened.
  final shells = <ShellSession>[];
  final banners = BannerNotifier();

  List<ShellSessionSummary> get _shellSummaries => [
    for (final session in shells)
      ShellSessionSummary(
        workingDirectory: '/home/cow',
        id: session.id,
        title: session.title,
        status: ShellSessionStatus.running,
        kind: ShellSessionKind.interactive,
      ),
  ];
  late final ChatCubit cubit;
  int configToggles = 0;

  Future<void> dispose() async {
    await cubit.close();
    await selection?.cancel();
    await snapshots.close();
    await setup.close();
    await roster.close();
    await drafts.close();
    await mascots.close();
    await banners.dispose();
  }

  /// The page over [statusRows] left for the router's status bar, sized as
  /// the whole terminal.
  Component mounted({
    int statusRows = 0,
    Size? size,
    bool ownCubit = false,
    ValueListenable<bool>? overlay,
  }) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<AgentsUseCase>.value(value: chat),
      RepositoryProvider<ProviderUseCase>.value(value: provider),
      RepositoryProvider<SandboxUseCase>.value(value: sandbox),
      RepositoryProvider<ShellUseCase>.value(value: shell),
      RepositoryProvider<WorkspaceShellUseCase>.value(value: shell),
      RepositoryProvider<AppUseCase>.value(value: app),
      RepositoryProvider<ToolsUseCase>.value(value: tools),
      RepositoryProvider<MascotUseCase>.value(value: mascot),
      RepositoryProvider<OSPlatformRepository>.value(value: platform),
      Provider<BannerNotifier>(value: banners),
      if (!ownCubit) BlocProvider<ChatCubit>.value(value: cubit),
    ],
    child: Motion(
      still: true,
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: MarkdownScope(
            data: MarkdownStyles(
              markdown: appThemeDefault.markdown,
              highlight: appThemeDefault.syntax,
              math: MathTheme.none,
            ),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size?.width,
                height: size?.height,
                child: SizeClassProvider(
                  child: Column(
                    children: [
                      Expanded(
                        child: ShellWorkspaceScope(
                          child: _routed(
                            overlay,
                            ownCubit ? const ChatPageView() : const ChatPage(),
                          ),
                        ),
                      ),
                      SizedBox(height: statusRows.toDouble()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Component _routed(ValueListenable<bool>? overlay, Component page) {
    Component provided({bool open = false}) => Provider<RouterContext>(
      value: RouterContext(
        mode: AppMode.chat,
        overlayOpen: open,
        switchToMode: (_) {},
        toggleConfig: () => configToggles++,
      ),
      child: page,
    );
    if (overlay == null) return provided();
    return ValueListenableBuilder<bool>(
      valueListenable: overlay,
      builder: (_, open, _) => provided(open: open),
    );
  }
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

Future<void> _press(NoctermTester tester, int x, int y) async {
  await tester.tap(x, y);
  await _settle();
  await tester.pump();
}

/// Where [text] first shows in the chat pane, left of the split handle.
Offset _inChat(NoctermTester tester, String text) {
  final rows = screenText(tester).split('\n');
  for (var row = 0; row < rows.length; row++) {
    final line = rows[row];
    final handle = line.indexOf('│');
    final chat = handle < 0 ? line : line.substring(0, handle);
    final column = chat.indexOf(text);
    if (column >= 0) return Offset(column.toDouble(), row.toDouble());
  }
  throw StateError('$text is not in the chat');
}

/// The first cell of the first exchange's prompt, in the chat pane.
Cell _chatCell(NoctermTester tester) {
  final at = _inChat(tester, 'hi there');
  return tester.terminalState.getCellAt(at.dx.toInt(), at.dy.toInt())!;
}

/// The split seam on the row [_chatCell] sits on: the chat's last column,
/// which dims with it.
Cell _seamCell(NoctermTester tester) {
  final row = _inChat(tester, 'hi there').dy.toInt();
  final column =
      SplitPane.leftWidth(total: _split.width.toInt(), fraction: null) - 1;
  return tester.terminalState.getCellAt(column, row)!;
}

final Color _chatInk = appThemeDefault.text;
final Color _chatDimmedInk = Color.alphaBlend(
  appThemeDefault.chatDim,
  appThemeDefault.text,
);

void main() {
  late _Page page;

  setUp(() {
    registerFallbackValue(primaryAgentSessionId);
    registerFallbackValue(target('fallback'));
    page = _Page();
  });

  tearDown(() => page.dispose());

  group('splitGeometry', () {
    test('lines the brand and chips up with the panes', () {
      final geometry = splitGeometry(width: 140, fraction: null);
      final leftWidth = SplitPane.leftWidth(total: 140, fraction: null);
      expect(geometry.contentLeft, sidePaddingM);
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
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await expectGolden(tester, 'chat_page_split');
        final rows = screenText(tester).split('\n');
        expect(rows[0], startsWith('${' ' * sidePaddingM}♥ bestie'));
        expect(rows[0], contains('Details'));
        expect(rows[0], contains(TopBar.nextTabKey));
        expect(rows[0].trimRight(), endsWith('⚙'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('wraps a crowd of shells onto more top bar rows, the panes under '
        'them', () async {
      await testNocterm('wrapped shells', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        page.roster.add([
          for (var index = 0; index < 12; index++)
            ShellSessionSummary(
              workingDirectory: '/home/cow',
              id: 'shell:$index',
              title: 'zsh',
              status: ShellSessionStatus.running,
              kind: ShellSessionKind.interactive,
            ),
        ]);
        await _settle();
        await tester.pump();
        final rows = screenText(tester).split('\n');
        expect(rows[0], contains('♥ bestie'));
        expect(rows[1], contains('zsh ×'));
        expect(rows[1], isNot(contains('♥ bestie')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Tab enters the workspace and dims the chat; Tab again leaves it, '
        'Ctrl+T steps the tabs', () async {
      await testNocterm('tab cycle', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        page.roster.add(const [
          ShellSessionSummary(
            workingDirectory: '/home/cow',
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
        expect(_chatCell(tester).style.color, _chatInk);
        expect(_seamCell(tester).char, railGlyph);
        expect(_seamCell(tester).style.color, appThemeDefault.scrollbarTrack);

        await _key(tester, LogicalKey.tab);
        expect(fill(details), appThemeDefault.accent.solid);
        expect(_chatCell(tester).style.color, _chatDimmedInk);
        expect(
          _seamCell(tester).style.color,
          Color.alphaBlend(
            appThemeDefault.chatDim,
            appThemeDefault.scrollbarTrack,
          ),
        );

        await _key(tester, LogicalKey.tab);
        expect(_chatCell(tester).style.color, _chatInk);
        expect(fill(details), appThemeDefault.accent.solid);

        // Ctrl+T steps the tabs from the chat, taking the keys along.
        await _key(tester, LogicalKey.keyT, ctrl: true);
        expect(fill(zsh), appThemeDefault.accent.solid);
        expect(fill(details), appThemeDefault.surfaceChip);
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        // Out and back in, the shell is still the tab on show.
        await _key(tester, LogicalKey.tab, shift: true);
        expect(_chatCell(tester).style.color, _chatInk);
        await _key(tester, LogicalKey.tab, shift: true);
        expect(_chatCell(tester).style.color, _chatDimmedInk);
        expect(fill(zsh), appThemeDefault.accent.solid);

        await _key(tester, LogicalKey.keyT, ctrl: true);
        expect(fill(details), appThemeDefault.accent.solid);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Esc hands the keys back without closing the workspace', () async {
      await testNocterm('esc keeps split', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        await _key(tester, LogicalKey.escape);
        expect(_chatCell(tester).style.color, _chatInk);
        final row = screenText(tester).split('\n')[0];
        expect(row, contains('Details'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('typing goes nowhere while the workspace has the keys', () async {
      await testNocterm('typing parked', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);
        await tester.paste('lost');
        await _settle();
        await tester.pump();
        expect(screenText(tester), isNot(contains('lost')));

        await _key(tester, LogicalKey.escape);
        await tester.paste('kept');
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('kept'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Esc climbs out of a drilled step before leaving', () async {
      await page.dispose();
      page = _Page(timeline: _stubbedTurn);
      await testNocterm('esc climbs', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        InspectorState inspector() => page.cubit.state.inspector;
        expect(inspector(), isA<TurnViewState>());

        await _key(tester, LogicalKey.tab);
        await _key(tester, LogicalKey.pageUp);
        await _key(tester, LogicalKey.pageDown);
        await _key(tester, LogicalKey.enter);
        expect(inspector(), isA<TurnViewState>());
        await _key(tester, LogicalKey.pageUp);
        await _key(tester, LogicalKey.enter);
        expect(inspector(), isA<DrilledItemState>());
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        await _key(tester, LogicalKey.escape);
        expect(inspector(), isA<TurnViewState>());
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        await _key(tester, LogicalKey.escape);
        expect(_chatCell(tester).style.color, _chatInk);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test("the thread's keys step a card at a time and re-follow", () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('thread keys', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        TurnViewState thread() => page.cubit.state.inspector as TurnViewState;
        expect(thread().cursor, 0);
        await _key(tester, LogicalKey.tab);

        for (var step = 0; step < 3; step++) {
          await _key(tester, LogicalKey.pageDown);
        }
        expect(thread().cursor, 3);
        await _key(tester, LogicalKey.pageUp);
        expect(thread().cursor, 2);

        // ↑↓ stay the composer's, wherever the keys are.
        await _key(tester, LogicalKey.arrowDown);
        await _key(tester, LogicalKey.arrowUp);
        expect(thread().cursor, 2);

        await _key(tester, LogicalKey.end);
        expect(thread().cursor, thread().cards.length - 1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a click on a card opens it', () async {
      await page.dispose();
      page = _Page(timeline: _stubbedTurn);
      await testNocterm('card click', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final workspaceLeft = splitGeometry(
          width: _split.width.toInt(),
          fraction: null,
        ).workspaceLeft;
        final rows = screenText(tester).split('\n');
        final row = rows.indexWhere(
          (line) =>
              line.length > workspaceLeft &&
              line.substring(workspaceLeft).contains('reasoned'),
        );
        await tester.tap(workspaceLeft + 10, row);
        await _settle();
        await tester.pump();

        final inspector = page.cubit.state.inspector as DrilledItemState;
        expect(inspector.item.id, 'r-1');
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'the mouse leaving the end of a running thread stops it following',
      () async {
        await page.dispose();
        page = _Page(
          turnActive: true,
          timeline: [
            _message('m-1', Role.user, 'hi there'),
            for (var call = 0; call < 40; call++)
              ToolActivityTimelineItem(
                id: 't-$call',
                timestamp: _when,
                stat: BlockStat(startedAt: _when, endedAt: _when),
                toolCall: ToolCallDefault(
                  id: 'tc-$call',
                  name: 'shell',
                  arguments: {},
                ),
                running: call == 39,
              ),
          ],
        );
        await testNocterm('thread unfollow', size: _split, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          TurnViewState thread() => page.cubit.state.inspector as TurnViewState;
          expect(thread().following, isTrue);

          final workspaceLeft = splitGeometry(
            width: _split.width.toInt(),
            fraction: null,
          ).workspaceLeft;
          for (var notch = 0; notch < 30; notch++) {
            await tester.sendMouseEvent(
              MouseEvent(
                button: MouseButton.wheelUp,
                x: workspaceLeft + 10,
                y: 20,
                pressed: true,
              ),
            );
          }
          await _settle();
          await tester.pump();
          expect(thread().following, isFalse);
          expect(thread().cursor, lessThan(thread().cards.length - 1));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('the item view pages and ends', () async {
      await page.dispose();
      page = _Page(
        timeline: [
          _message('m-1', Role.user, 'hi there'),
          ToolActivityTimelineItem(
            id: 't-1',
            timestamp: _when,
            stat: BlockStat(startedAt: _when, endedAt: _when),
            toolCall: const ToolCallDefault(
              id: 'tc-1',
              name: 'shell',
              arguments: {},
            ),
            result: ToolCallSucceeded(
              callId: 'tc-1',
              toolName: 'shell',
              content: [
                for (var line = 1; line <= 60; line++) 'out $line',
              ].join('\n'),
              elapsedMs: 1,
            ),
          ),
          _message('m-2', Role.assistant, 'Hello! How can I help?'),
        ],
      );
      await testNocterm('item keys', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        page.cubit.selectTimelineItem(1);
        await _settle();
        await tester.pump();
        InspectorState inspector() => page.cubit.state.inspector;
        expect(inspector(), isA<ItemFromTimelineState>());
        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains('out 1'));
        expect(screenText(tester), isNot(contains('out 60')));

        int rowOf(String text) => screenText(
          tester,
        ).split('\n').indexWhere((line) => line.contains(text));
        await _key(tester, LogicalKey.end);
        final bottom = rowOf('out 60');
        expect(bottom, greaterThan(0));

        // ↑↓ stay the composer's, wherever the keys are.
        await _key(tester, LogicalKey.arrowUp);
        expect(rowOf('out 60'), bottom);

        await _key(tester, LogicalKey.pageUp);
        expect(rowOf('out 60'), -1);
        await _key(tester, LogicalKey.pageDown);
        expect(rowOf('out 60'), bottom);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the way back keeps the thread as it was left', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('way back', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final workspaceLeft = splitGeometry(
          width: _split.width.toInt(),
          fraction: null,
        ).workspaceLeft;
        List<String> thread() => [
          for (final line in screenText(tester).split('\n'))
            if (line.length > workspaceLeft)
              line.substring(workspaceLeft)
            else
              '',
        ];
        await _key(tester, LogicalKey.tab);
        for (var step = 0; step < 20; step++) {
          await _key(tester, LogicalKey.pageDown);
        }
        await tester.pump();
        final before = thread();
        expect((page.cubit.state.inspector as TurnViewState).cursor, 20);

        await _key(tester, LogicalKey.enter);
        expect(page.cubit.state.inspector, isA<DrilledItemState>());
        final link = thread().indexWhere(
          (line) => line.trimLeft().startsWith(BackLink.hint.key),
        );
        expect(link, greaterThan(0));

        await _key(tester, LogicalKey.escape);
        expect((page.cubit.state.inspector as TurnViewState).cursor, 20);
        expect(thread(), before);

        await _key(tester, LogicalKey.enter);
        await tester.tap(
          workspaceLeft + thread()[link].indexOf(BackLink.hint.label),
          link,
        );
        await _settle();
        await tester.pump();
        expect((page.cubit.state.inspector as TurnViewState).cursor, 20);
        expect(thread(), before);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the live turn is a click away while reading another', () async {
      await page.dispose();
      page = _Page(
        turnActive: true,
        timeline: [
          ..._exchange,
          _message('m-3', Role.user, 'and then?', turn: 2),
          ToolActivityTimelineItem(
            id: 't-2',
            timestamp: _when,
            stat: BlockStat(startedAt: _when, endedAt: _when),
            toolCall: const ToolCallDefault(
              id: 'tc-2',
              name: 'shell',
              arguments: {},
            ),
            responseId: 2,
            running: true,
          ),
        ],
      );
      await testNocterm('live jump', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        TurnViewState thread() => page.cubit.state.inspector as TurnViewState;
        expect(thread().turn.running, isTrue);
        expect(screenText(tester), isNot(contains(InspectorPane.liveJump)));

        page.cubit.selectTimelineItem(0);
        await _settle();
        await tester.pump();
        expect(thread().turn.running, isFalse);
        final rows = screenText(tester).split('\n');
        final row = rows.indexWhere(
          (line) => line.contains(InspectorPane.liveJump),
        );
        expect(row, greaterThan(0));

        await tester.tap(rows[row].indexOf(InspectorPane.liveJump) + 1, row);
        await _settle();
        await tester.pump();
        expect(thread().turn.running, isTrue);
        expect(screenText(tester), isNot(contains(InspectorPane.liveJump)));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a drilled step draws under its way back', () async {
      await page.dispose();
      page = _Page(timeline: _stubbedTurn);
      await testNocterm('chat_page_split_item', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);
        await _key(tester, LogicalKey.pageUp);
        await _key(tester, LogicalKey.enter);
        await expectGolden(tester, 'chat_page_split_item');
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the chat dims while the workspace has the keys', () async {
      await testNocterm('chat_page_split_dimmed', size: _split, (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);
        await expectGolden(tester, 'chat_page_split_dimmed');
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the approval prompt keeps Tab for its choice', () async {
      await page.dispose();
      page = _Page(writeAccess: _writeAccess);
      await testNocterm('write access tab', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(page.cubit.state.approvalChoice, ApprovalChoice.deny);

        await _key(tester, LogicalKey.tab);
        expect(page.cubit.state.approvalChoice, ApprovalChoice.allow);
        expect(_chatCell(tester).style.color, _chatInk);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('selecting the same row keeps Details on screen', () async {
      await testNocterm('reclick', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        Future<void> tapReply() async {
          final reply = _inChat(tester, 'Hello!');
          await tester.tap(reply.dx.toInt(), reply.dy.toInt());
          await _settle();
          await tester.pump();
        }

        await tapReply();
        expect(screenText(tester).split('\n')[0], contains('Details'));

        await tapReply();
        expect(screenText(tester).split('\n')[0], contains(TopBar.nextTabKey));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a click that hands the chat its keys back picks no row', () async {
      await testNocterm('click focuses', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final selected = page.cubit.state.effectiveSelectedIndex;
        await _key(tester, LogicalKey.tab);
        Future<void> clickPrompt() async {
          final prompt = _inChat(tester, 'hi there');
          await _press(tester, prompt.dx.toInt(), prompt.dy.toInt());
        }

        await clickPrompt();
        expect(_chatCell(tester).style.color, _chatInk);
        expect(page.cubit.state.effectiveSelectedIndex, selected);

        await clickPrompt();
        expect(page.cubit.state.effectiveSelectedIndex, 0);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('paging the chat onto a step shows its details', () async {
      await page.dispose();
      page = _Page(timeline: _stubbedTurn);
      await testNocterm('page details', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.pageUp);
        expect(page.cubit.state.effectiveSelectedIndex, 2);
        final inspector = page.cubit.state.inspector;
        expect(inspector, isA<ItemFromTimelineState>());
        expect(inspector.subjectItem?.id, 't-1');
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('paging the chat keeps the workspace visible', () async {
      await testNocterm('page split', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final reply = _inChat(tester, 'Hello!');
        await tester.tap(reply.dx.toInt(), reply.dy.toInt());
        await _settle();
        await tester.pump();
        final selected = page.cubit.state.effectiveSelectedIndex;

        await _key(tester, LogicalKey.pageUp);
        expect(page.cubit.state.effectiveSelectedIndex, lessThan(selected));
        expect(screenText(tester).split('\n')[0], contains('Details'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a click moves the keys between the chat and the workspace', () async {
      await testNocterm('click panes', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final workspaceLeft = splitGeometry(
          width: _split.width.toInt(),
          fraction: null,
        ).workspaceLeft;

        await _press(tester, 10, 20);
        expect(_chatCell(tester).style.color, _chatInk);

        await _press(tester, workspaceLeft + 10, 20);
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        // The top bar is neither pane: nothing moves.
        await _press(tester, 1, 0);
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        await _press(tester, 10, 20);
        expect(_chatCell(tester).style.color, _chatInk);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a modal press over a shell leaves the keys in chat', () async {
      await testNocterm('modal over shell', size: _split, (tester) async {
        final overlay = _Value(false);
        await tester.pumpComponent(
          page.mounted(overlay: overlay),
        );
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.keyN, ctrl: true);
        await _settle();
        await tester.pump();
        expect(page.shells, hasLength(1));
        await _press(tester, 10, 20);
        final x =
            splitGeometry(
              width: _split.width.toInt(),
              fraction: null,
            ).workspaceLeft +
            10;
        await tester.hover(x, 20);
        overlay.value = true;
        await tester.pump();
        await tester.sendRawBytes(utf8.encode('\x1B[<0;${x + 1};21M'));
        await tester.tap(x, 20);
        overlay.value = false;
        await tester.pump();
        await tester.sendRawBytes(const [0x61]);
        verifyNever(() => page.terminal.writeBytes(const [0x61]));
        await tester.sendRawBytes(const [0x10]);
        verifyNever(() => page.terminal.writeBytes(const [0x10]));
        await _press(tester, x, 20);
        await tester.sendRawBytes(const [0x62]);
        verify(() => page.terminal.writeBytes(const [0x62])).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a click on a shell takes the keyboard; one away gives it '
        'back', () async {
      await testNocterm('click shell', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final bar = screenText(tester).split('\n')[0];
        final add = bar.indexOf('+', bar.indexOf('Details'));
        await tester.tap(add, 0);
        await _settle();
        await tester.pump();
        await _settle();
        await tester.pump();
        expect(page.shells, hasLength(1));
        final workspaceLeft = splitGeometry(
          width: _split.width.toInt(),
          fraction: null,
        ).workspaceLeft;

        // Opening a shell hands it the keyboard outright.
        await tester.sendRawBytes(const [0x61]);
        verify(() => page.terminal.writeBytes(const [0x61])).called(1);
        expect(_chatCell(tester).style.color, _chatDimmedInk);

        // A press on the chat takes it back and lights the chat.
        await _press(tester, 10, 20);
        await tester.sendRawBytes(const [0x62]);
        verifyNever(() => page.terminal.writeBytes(const [0x62]));
        expect(_chatCell(tester).style.color, _chatInk);

        // A press on the shell borrows the keyboard without moving the
        // chat's focus: the chat stays lit.
        await _press(tester, workspaceLeft + 10, 20);
        await tester.sendRawBytes(const [0x63]);
        verify(() => page.terminal.writeBytes(const [0x63])).called(1);
        expect(_chatCell(tester).style.color, _chatInk);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+N opens a shell and Ctrl+W closes it back to Details, the '
        'terminal keeping both while it has the keys', () async {
      await testNocterm('shell keys', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.keyN, ctrl: true);
        await _settle();
        await tester.pump();
        expect(page.shells, hasLength(1));

        await tester.sendRawBytes(const [0x17]);
        await tester.pump();
        verify(() => page.terminal.writeBytes(const [0x17])).called(1);
        expect(page.shells, hasLength(1));

        await _key(tester, LogicalKey.bracketRight, ctrl: true);
        await _key(tester, LogicalKey.keyW, ctrl: true);
        await _settle();
        await tester.pump();
        expect(page.shells, hasLength(0));
        final row = screenText(tester).split('\n')[0];
        expect(
          tester.terminalState
              .getCellAt(row.indexOf('Details'), 0)!
              .style
              .backgroundColor,
          appThemeDefault.accent.solid,
        );
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+] passes a shell its keys and takes them back, however the '
        'terminal spells it', () async {
      await testNocterm('ctrl+]', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final bar = screenText(tester).split('\n')[0];
        final add = bar.indexOf('+', bar.indexOf('Details'));
        await tester.tap(add, 0);
        await _settle();
        await tester.pump();
        await _settle();
        await tester.pump();
        expect(page.shells, hasLength(1));

        // The shell has the keys: it keeps the legacy byte for itself.
        await tester.sendRawBytes(const [0x1D]);
        await tester.pump();
        await tester.sendRawBytes(const [0x61]);
        verifyNever(() => page.terminal.writeBytes(any()));

        // Now the page has them, and the kitty key hands them back.
        await _key(tester, LogicalKey.bracketRight, ctrl: true);
        await tester.sendRawBytes(const [0x62]);
        verify(() => page.terminal.writeBytes(const [0x62])).called(1);

        // The kitty spelling in the shell releases; the legacy byte, as the
        // parser hands it to the page, takes the shell again.
        await tester.sendRawBytes(utf8.encode('\x1B[93;5u'));
        await tester.pump();
        await tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey(0x1D, 'unknown'),
            character: '\x1D',
          ),
        );
        await _settle();
        await tester.pump();
        await tester.sendRawBytes(const [0x63]);
        verify(() => page.terminal.writeBytes(const [0x63])).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+D leaves the split visible', () async {
      await testNocterm('fixed split', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n')[0], contains(TopBar.nextTabKey));

        await _key(tester, LogicalKey.keyD, ctrl: true);
        final row = screenText(tester).split('\n')[0];
        expect(row, contains('Details'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the gear opens config', () async {
      await testNocterm('gear', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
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
    test('empty Enter leaves chat in place and Tab switches views', () async {
      await testNocterm('empty enter', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _key(tester, LogicalKey.enter);
        expect(screenText(tester), contains('hi there'));
        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains(TurnView.responseTitle));
        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains('hi there'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+N cannot open a hidden user shell', () async {
      await testNocterm('no user shells', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _key(tester, LogicalKey.keyN, ctrl: true);
        expect(page.shells, hasLength(0));
        expect(screenText(tester), contains('hi there'));
        await _key(tester, LogicalKey.tab);
        await _key(tester, LogicalKey.keyN, ctrl: true);
        expect(page.shells, hasLength(0));
        expect(screenText(tester), contains(TurnView.responseTitle));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'a mounted chat releases and regains keys across an overlay',
      () async {
        await testNocterm('overlay focus', size: _single, (tester) async {
          final overlay = _Value(false);
          var toggles = 0;
          await tester.pumpComponent(
            InputActions(
              actions: [
                KeyAction(
                  key: LogicalKey.keyP,
                  ctrl: true,
                  label: 'Palette',
                  onActivate: () => toggles++,
                ),
              ],
              child: page.mounted(overlay: overlay),
            ),
          );
          await _settle();
          await tester.pump();
          overlay.value = true;
          await tester.pump();
          await tester.enterText('hidden');
          expect(screenText(tester), isNot(contains('hidden')));
          await _key(tester, LogicalKey.keyP, ctrl: true);
          expect(toggles, 0);
          overlay.value = false;
          await tester.pump();
          await tester.enterText('visible');
          expect(screenText(tester), contains('visible'));
          await _key(tester, LogicalKey.keyP, ctrl: true);
          expect(toggles, 1);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('Tab cycles the views and Esc returns to the chat', () async {
      await testNocterm('views', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n')[0], contains('Chat'));
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), isNot(contains(TurnView.responseTitle)));

        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains(TurnView.responseTitle));
        expect(screenText(tester), isNot(contains('hi there')));

        await _key(tester, LogicalKey.escape);
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), isNot(contains(TurnView.responseTitle)));

        // Past the last view, Tab wraps to the chat.
        await _key(tester, LogicalKey.tab);
        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains('hi there'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the views bar picks a view and takes the chat back', () async {
      await testNocterm('views bar', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        String topBar() => screenText(tester).split('\n')[0];

        await tester.tap(topBar().indexOf('Details'), 0);
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains(TurnView.responseTitle));

        await tester.tap(topBar().indexOf('Chat'), 0);
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('hi there'));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the follow-up queue', () {
    final queued = FollowUpQueueState(
      waiting: [
        const JobReportFollowUp(
          DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'c-1',
            ),
            toolName: 'shell',
            succeeded: true,
            body: 'ok',
            labelTemplate: 'dart analyze finished',
          ),
        ),
        const JobReportFollowUp(
          DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'c-2',
            ),
            toolName: 'fetch',
            succeeded: false,
            body: 'nope',
            labelTemplate: r'fetch ${url:host}',
            labelArguments: {'url': 'https://example.com/x'},
          ),
        ),
      ],
      drafts: [const UserDraft('and then check the tests')],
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
        await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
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

  group("a subagent's view", () {
    test('labels its own rows with its name and its opening prompt with '
        'the agent that sent it', () async {
      await page.dispose();
      page = _Page(
        viewed: 'call-1',
        viewedName: const AgentName('SCOUT'),
        timeline: [
          AgentMessageTimelineItem(
            id: 'am-1',
            timestamp: _when,
            responseId: 1,
            message: const AgentMessage(
              from: primaryAgentSessionId,
              name: primaryAgentName,
              body: TextBody('Find the flaky test.'),
            ),
          ),
          _message('m-2', Role.assistant, 'It is the clock test.'),
        ],
      );
      await testNocterm('chat_page_subagent_view', size: _single, (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(
          rows.indexWhere(
            (row) => row.contains('BESTIE    · Find the flaky test.'),
          ),
          lessThan(rows.indexWhere((row) => row.contains('SCOUT'))),
        );
        await expectGolden(tester, 'chat_page_subagent_view');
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
        await tester.pumpComponent(page.mounted());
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

    test(
      'a click on Esc Stop stops the turn and leaves the selection be',
      () async {
        await page.dispose();
        page = _Page(timeline: _runningTurn, turnActive: true);
        await testNocterm('running row stop', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();

          final rows = screenText(tester).split('\n');
          final rowIndex = rows.indexWhere((row) => row.contains('shell'));
          final row = rows[rowIndex];
          expect(row, contains('Esc Stop'));

          final prompt = _inChat(tester, 'hi there');
          await tester.tap(prompt.dx.toInt(), prompt.dy.toInt());
          await _settle();
          expect(page.cubit.state.effectiveSelectedIndex, 0);

          when(
            () => page.chat.hasQueuedFollowUpsFor(primaryAgentSessionId),
          ).thenReturn(false);
          await tester.tap(row.indexOf('Stop'), rowIndex);
          await _settle();
          verify(() => page.chat.cancelTurn(primaryAgentSessionId)).called(1);
          expect(page.cubit.state.effectiveSelectedIndex, 0);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('offers no Esc Stop once the turn is over', () async {
      await page.dispose();
      page = _Page(timeline: _runningTurn);
      await testNocterm('running row idle', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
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
            appThemeDefault.surfaceBase,
          );
        }
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('an answer that is only a thought is its thought row', () async {
      await page.dispose();
      page = _Page(timeline: _thoughtOnlyTurn);
      await testNocterm('thought only', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        final rows = screenText(tester).split('\n');
        expect(rows[4], contains('Thought for 1.2s'));
        expect(rows[5].replaceAll('│', '').trim(), '');
        expect(screenText(tester), isNot(contains(MessageItem.empty)));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('hangs the label beside a block scrolled past its top', () async {
      await page.dispose();
      page = _Page(timeline: _longThoughtfulTurn);
      await testNocterm('floating lead', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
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
        expect(
          tester.terminalState.getCellAt(0, 2)?.style.backgroundColor,
          appThemeDefault.surfaceSelected,
          reason: 'the row selected under the label still fills the margin',
        );
        expect(
          tester.terminalState.getCellAt(30, 2)?.style.backgroundColor,
          appThemeDefault.surfaceBase,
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
        await tester.pumpComponent(page.mounted());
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
            await tester.pumpComponent(page.mounted());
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
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        final screen = screenText(tester);
        expect(screen, contains('Thinking…'));
        expect(screen, contains('Encoding image…'));
        expect(screen, contains('Waiting for the image encoder…'));
        expect(screen, contains('Heads up'));
        expect(screen, contains('Shiny Model'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('rewinding boxes the picked message and rims the rest', () async {
      await page.dispose();
      page = _Page(timeline: _twoExchanges, canRewind: true);
      await testNocterm('rewind box', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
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
    test('a rewind pick taller than the chat shows from its start', () async {
      await page.dispose();
      final long = [for (var line = 1; line <= 60; line++) 'line $line'];
      page = _Page(
        timeline: [
          _message('m-1', Role.user, long.join('\n')),
          _message('m-2', Role.assistant, 'Hello!'),
          _message('m-3', Role.user, long.join('\n'), turn: 2),
          _message('m-4', Role.assistant, 'Again!', turn: 2),
        ],
        canRewind: true,
      );
      await testNocterm('rewind long', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        page.cubit.enterRewind();
        await _settle();
        await tester.pump();
        await tester.pump();
        expect(screenText(tester), contains('line 1 '));

        await _key(tester, LogicalKey.pageUp);
        await tester.pump();
        expect(page.cubit.state.effectiveSelectedIndex, 0);
        expect(screenText(tester), contains('line 1 '));

        await _key(tester, LogicalKey.pageDown);
        await tester.pump();
        expect(page.cubit.state.effectiveSelectedIndex, 2);
        expect(screenText(tester), contains('line 1 '));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the page keys hop between rewind picks like the arrows', () async {
      await page.dispose();
      page = _Page(timeline: _twoExchanges, canRewind: true);
      await testNocterm('rewind paging', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        page.cubit.enterRewind();
        await _settle();
        await tester.pump();
        final second = _twoExchanges.indexWhere((item) => item.id == 'm-3');
        final first = _twoExchanges.indexWhere((item) => item.id == 'm-1');
        expect(page.cubit.state.effectiveSelectedIndex, second);

        await _key(tester, LogicalKey.pageUp);
        expect(page.cubit.state.effectiveSelectedIndex, first);
        await _key(tester, LogicalKey.pageDown);
        expect(page.cubit.state.effectiveSelectedIndex, second);
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('paging', () {
    Future<void> mountLongTurn(NoctermTester tester) async {
      await tester.pumpComponent(page.mounted());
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

    test("steps items, then a thread's cards, while the inspector covers "
        'the chat', () async {
      await page.dispose();
      page = _Page(timeline: _longToolTurn());
      await testNocterm('page inspector', size: _single, (tester) async {
        await mountLongTurn(tester);
        page.cubit.selectTimelineItem(1);
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.tab);

        await _key(tester, LogicalKey.pageDown);
        expect(selected(), 2);
        await _key(tester, LogicalKey.pageUp);
        await _key(tester, LogicalKey.pageUp);
        expect(selected(), 0);

        final thread = page.cubit.state.inspector as TurnViewState;
        for (var step = 0; step < 3; step++) {
          await _key(tester, LogicalKey.pageDown);
        }
        expect(selected(), 0);
        expect(thread.cursor, 3);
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
      bool details = false,
      bool agents = false,
      int statusRows = statusBarRows,
    }) async {
      if (agents) {
        await page.dispose();
        page = _Page(subagents: _subagents);
      }
      await testNocterm(golden, size: size, (tester) async {
        await tester.pumpComponent(
          page.mounted(statusRows: statusRows),
        );
        await _settle();
        await tester.pump();
        if (details) await _key(tester, LogicalKey.keyT, ctrl: true);
        await expectGolden(tester, golden);
        await tester.pumpComponent(const SizedBox());
      });
    }

    test('M splits under the top bar, the workspace full height', () async {
      await frame(
        referenceM,
        'chat_page_m',
        agents: true,
      );
    });

    test('S keeps the input and the zone under the chat', () async {
      await frame(referenceS, 'chat_page_s');
    });

    test('S gives Details everything under the top bar', () async {
      await frame(
        referenceS,
        'chat_page_s_details',
        details: true,
      );
    });

    test('XS gives Details everything under the top bar', () async {
      await frame(
        referenceXs,
        'chat_page_xs_details',
        statusRows: statusBarRowsXs,
        details: true,
      );
    });

    test('40×12 drops blanks and the top bar, the zone to a row', () async {
      await frame(
        _tiny,
        'chat_page_40x12',
        agents: true,
      );
    });

    test('20×5 keeps the timeline and the input', () async {
      await frame(
        const Size(20, 5),
        'chat_page_20x5',
        agents: true,
      );
    });

    test('M draws the workspace flush and down to the bottom', () async {
      await testNocterm('flush', size: referenceM, (tester) async {
        await tester.pumpComponent(
          page.mounted(statusRows: statusBarRows),
        );
        await _settle();
        await tester.pump();
        final width = referenceM.width.toInt();
        final bottom = referenceM.height.toInt() - statusBarRows - 1;
        Color? groundAt(int x, int y) =>
            tester.terminalState.getCellAt(x, y)?.style.backgroundColor;
        // Set back while the chat has the keys.
        expect(
          groundAt(width - 1, bottom),
          Color.alphaBlend(
            appThemeDefault.workspaceDim,
            appThemeDefault.surfaceInspectorWell,
          ),
        );
        expect(
          groundAt(width - 1, 1),
          Color.alphaBlend(
            appThemeDefault.workspaceDim,
            appThemeDefault.accent.subtle,
          ),
        );
        final rows = screenText(tester).split('\n');
        final input = _inputRow(tester);
        expect(rows[input].length, lessThan(width ~/ 2 + 8));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('S with Details open draws no input', () async {
      await testNocterm('no input', (tester) async {
        await tester.pumpComponent(
          page.mounted(),
        );
        await _settle();
        await tester.pump();
        await _key(tester, LogicalKey.keyT, ctrl: true);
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
          await tester.pumpComponent(page.mounted());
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
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          final rows = screenText(tester).split('\n');
          final last = referenceS.height.toInt() - 1;
          expect(rows[last], contains('RSRCH'));
          expect(rows[last - 1], contains('BESTIE'));
          expect(rows[last - 2], contains('Agents'));
          expect(rows[last - 3], '');
          expect(_inputRow(tester), last - 6);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('Regular gives the input six rows under a blank', () async {
      await testNocterm('regular input', size: referenceM, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(_inputRow(tester), referenceM.height.toInt() - 1 - 6);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a tiny screen shrinks the input and keeps the top bar', () async {
      await testNocterm('tiny', size: _tiny, (tester) async {
        await tester.pumpComponent(page.mounted());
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
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          final rows = screenText(tester).split('\n');
          expect(rows[0], isNot(contains('bestie')));
          expect(screenText(tester), contains('Hello! How can I help?'));
          expect(_inputRow(tester), _tinyPage.height.toInt() - 2);
          expect(rows.last, contains('Agents'));
          expect(rows.last, contains('1 running'));
          expect(screenText(tester), isNot(contains('RSRCH')));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('one row is the input alone', () async {
      await testNocterm('one row', size: const Size(20, 1), (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(_inputRow(tester), 0);
        expect(screenText(tester), isNot(contains('Hello')));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the page wiring', () {
    test('ChatPageView builds its own chat from the use cases around it, '
        'split or not by its size', () async {
      await testNocterm('chat page view', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted(ownCubit: true));
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), contains(TurnView.responseTitle));
        await tester.pumpComponent(const SizedBox());
      });
      await testNocterm('chat page view single', size: _single, (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted(ownCubit: true));
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('hi there'));
        expect(screenText(tester), isNot(contains(TurnView.responseTitle)));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'crossing the split breakpoint hands the workspace that side',
      () async {
        final room = _Value(_split);
        await testNocterm('breakpoint', size: _split, (tester) async {
          await tester.pumpComponent(
            ValueListenableBuilder<Size>(
              valueListenable: room,
              builder: (context, size, _) => page.mounted(size: size),
            ),
          );
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains(TurnView.responseTitle));

          room.value = _single;
          await _settle();
          await tester.pump();
          expect(screenText(tester), isNot(contains(TurnView.responseTitle)));

          room.value = _split;
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains(TurnView.responseTitle));
          await tester.pumpComponent(const SizedBox());
        });
        room.dispose();
      },
    );

    test('discarding a restored draft leaves an empty editor', () async {
      await page.dispose();
      page = _Page(draft: const ComposerDraft('saved', 'retrieved'));
      await testNocterm('restored draft', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('retrieved'));
        page.drafts.add(null);
        await _settle();
        await tester.pump();
        expect(screenText(tester), isNot(contains('retrieved')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'draft edits survive reselection and discard restores prior input',
      () async {
        await testNocterm('edit rewind', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.paste('my original');
          const draft = ComposerDraft('saved', 'again');
          page.drafts.add(draft);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('again'));
          expect(screenText(tester), isNot(contains('my original')));
          await tester.paste(' please');
          page.drafts.add(draft);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('again please'));
          page.drafts.add(const ComposerDraft('next', 'different text'));
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('different text'));
          page.drafts.add(null);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('my original'));
          expect(screenText(tester), isNot(contains('again please')));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    for (final removalFirst in [false, true]) {
      test('typing survives a retry with removalFirst=$removalFirst', () async {
        await page.dispose();
        page = _Page(providerStatus: _ready);
        final accepted = Completer<bool>();
        when(
          () => page.chat.submit(
            message: 'again',
            to: primaryAgentSessionId,
            draftId: 'saved',
          ),
        ).thenAnswer((_) => accepted.future);
        when(
          () => page.chat.submit(
            message: 'again please',
            to: primaryAgentSessionId,
          ),
        ).thenAnswer((_) async => true);
        await testNocterm('keep new edits', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.paste('keep this');
          page.drafts.add(const ComposerDraft('saved', 'again'));
          await _settle();
          await tester.pump();
          await _key(tester, LogicalKey.enter);
          await tester.paste(' please');
          if (removalFirst) {
            page.drafts.add(null);
          } else {
            accepted.complete(true);
          }
          await _settle();
          await tester.pump();
          if (removalFirst) {
            accepted.complete(true);
          } else {
            page.drafts.add(null);
          }
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('again please'));
          await _key(tester, LogicalKey.enter);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('keep this'));
          await tester.pumpComponent(const SizedBox());
        });
      });
    }

    test(
      'late acceptance of a retry cannot clear another unsent draft',
      () async {
        await page.dispose();
        page = _Page(providerStatus: _ready);
        final accepted = Completer<bool>();
        when(
          () => page.chat.submit(
            message: 'again',
            to: primaryAgentSessionId,
            draftId: 'saved',
          ),
        ).thenAnswer((_) => accepted.future);
        await testNocterm('late retry', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.paste('keep this');
          page.drafts.add(const ComposerDraft('saved', 'again'));
          await _settle();
          await tester.pump();
          await _key(tester, LogicalKey.enter);
          verify(
            () => page.chat.submit(
              message: 'again',
              to: primaryAgentSessionId,
              draftId: 'saved',
            ),
          ).called(1);
          page.drafts.add(null);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('keep this'));
          accepted.complete(true);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('keep this'));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('a picked tool call with inputs offers its { } tab', () async {
      await page.dispose();
      page = _Page(
        timeline: [
          _message('m-1', Role.user, 'hi there'),
          ToolActivityTimelineItem(
            id: 't-1',
            timestamp: _when,
            stat: BlockStat(startedAt: _when, endedAt: _when),
            toolCall: const ToolCallDefault(
              id: 'tc-1',
              name: 'shell',
              arguments: {'command': 'ls'},
            ),
          ),
        ],
      );
      await testNocterm('properties tab', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n').first, isNot(contains('{ }')));

        page.cubit.selectTimelineItem(1);
        await _settle();
        await tester.pump();
        expect(screenText(tester).split('\n').first, contains('{ }'));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the chat keys', () {
    test(
      'showing VOICE returns focus to the composer on a narrow screen',
      () async {
        await page.dispose();
        const call = 'call';
        final focus = _seeded(primaryAgentSessionId);
        final roster = _seeded(const [
          VoiceSummary(
            id: call,
            callNumber: 1,
            status: VoiceStatus.active,
          ),
        ]);
        addTearDown(focus.close);
        addTearDown(roster.close);
        page = _Page(
          providerStatus: _ready,
          focus: focus,
          participants: roster,
        );
        when(
          () => page.chat.capabilitiesOf(call),
        ).thenReturn(SessionCapabilities.participant);
        when(() => page.chat.nameOf(call)).thenReturn(voiceAgentName);
        when(() => page.chat.voiceState).thenReturn(
          const VoiceCallState(id: call, phase: VoicePhase.textOnly),
        );
        await testNocterm('show voice', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          await _key(tester, LogicalKey.tab);
          expect(screenText(tester), isNot(contains('Message bestie')));
          focus.add(call);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('Message VOICE'));
          await _key(tester, LogicalKey.tab);
          roster.add([...roster.value]);
          await _settle();
          await tester.pump();
          expect(screenText(tester), isNot(contains('Message VOICE')));
          focus.add(call);
          await _settle();
          await tester.pump();
          await tester.paste('still here');
          expect(screenText(tester), contains('still here'));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('hangup keeps the transcript readable beside a fresh call', () async {
      await page.dispose();
      const first = 'first';
      const second = 'second';
      const ended = VoiceSummary(
        id: first,
        callNumber: 1,
        status: VoiceStatus.ended,
      );
      const fresh = VoiceSummary(
        id: second,
        callNumber: 2,
        status: VoiceStatus.active,
      );
      final focus = _seeded(primaryAgentSessionId);
      final roster = _seeded(const [
        VoiceSummary(
          id: first,
          callNumber: 1,
          status: VoiceStatus.active,
        ),
      ]);
      addTearDown(focus.close);
      addTearDown(roster.close);
      page = _Page(providerStatus: _ready, focus: focus, participants: roster);
      for (final id in [first, second]) {
        when(() => page.chat.nameOf(id)).thenReturn(voiceAgentName);
        when(
          () => page.chat.capabilitiesOf(id),
        ).thenReturn(SessionCapabilities.participant);
      }
      when(() => page.chat.voiceState).thenReturn(const VoiceCallState());
      page.conversations[first] = ConversationIdle(
        conversationPhase: ConversationPhase.idle,
        timeline: ConversationTimeline.of([
          _message('first-answer', Role.assistant, 'The saved answer'),
        ]),
      );
      when(() => page.chat.dismissVoice(first)).thenAnswer((_) async {
        roster.add(const [fresh]);
      });
      await testNocterm('past calls', size: _single, (tester) async {
        Future<void> refresh() async {
          await _settle();
          await tester.pump();
        }

        await tester.pumpComponent(page.mounted());
        await refresh();
        await tester.paste('primary draft');
        focus.add(first);
        await refresh();
        await tester.paste('unfinished');
        when(
          () => page.chat.capabilitiesOf(first),
        ).thenReturn(SessionCapabilities.observer);
        roster.add(const [ended]);
        await refresh();
        expect(page.cubit.state.viewedSessionId, first);
        expect(page.cubit.state.zone, isA<BrowsingAgents>());
        expect(page.cubit.state.readonly, isTrue);
        expect(screenText(tester), contains('The saved answer'));
        expect(screenText(tester), isNot(contains('unfinished')));
        await _key(tester, LogicalKey.enter);
        verifyNever(
          () => page.chat.submit(
            message: any(named: 'message'),
            to: first,
          ),
        );

        roster.add(const [ended, fresh]);
        focus.add(second);
        await refresh();
        expect(page.cubit.state.zone, isA<ZoneIdle>());
        await tester.paste('second draft');
        final row = _inChat(tester, 'VOICE #1');
        await tester.hover(row.dx.toInt(), row.dy.toInt());
        final dismiss = _inChat(tester, '×');
        await _press(tester, dismiss.dx.toInt(), dismiss.dy.toInt());
        verify(() => page.chat.dismissVoice(first)).called(1);
        verifyNever(() => page.chat.viewSession(first));
        expect(page.cubit.state.zone.highlightedAgent.id, second);
        expect(screenText(tester), contains('VOICE #2'));
        expect(screenText(tester), isNot(contains('VOICE #1')));
        expect(screenText(tester), contains('second draft'));
        focus.add(primaryAgentSessionId);
        await refresh();
        expect(screenText(tester), contains('primary draft'));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'delayed and rejected submissions preserve per-session drafts',
      () async {
        await page.dispose();
        const call = 'participant';
        final focus = _seeded(primaryAgentSessionId);
        addTearDown(focus.close);
        final participants = _seeded(const [
          VoiceSummary(
            id: call,
            callNumber: 1,
            status: VoiceStatus.active,
          ),
        ]);
        addTearDown(participants.close);
        page = _Page(
          providerStatus: _ready,
          focus: focus,
          participants: participants,
          readiness: const SandboxAwaitingInitialization(),
        );
        when(
          () => page.chat.capabilitiesOf(call),
        ).thenReturn(SessionCapabilities.participant);
        when(() => page.chat.nameOf(call)).thenReturn(voiceAgentName);
        when(() => page.chat.voiceState).thenReturn(
          const VoiceCallState(id: call, phase: VoicePhase.textOnly),
        );
        final accepted = Completer<bool>();
        when(
          () => page.chat.submit(message: 'discuss', to: call),
        ).thenAnswer((_) => accepted.future);
        when(
          () => page.chat.submit(message: 'discuss more', to: call),
        ).thenAnswer((_) async => false);
        await testNocterm('call drafts', size: _single, (tester) async {
          Future<void> select(AgentSessionId id) async {
            focus.add(id);
            await _settle();
            await tester.pump();
            expect(page.cubit.state.zone.highlightedAgent.id, id);
          }

          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          await tester.paste('primary draft');
          await select(call);
          expect(screenText(tester), contains('Message VOICE'));
          expect(screenText(tester), isNot(contains('set up the sandbox')));
          await tester.paste('discuss');
          await _key(tester, LogicalKey.enter);
          verify(
            () => page.chat.submit(message: 'discuss', to: call),
          ).called(1);
          await tester.paste(' more');
          await select(primaryAgentSessionId);
          accepted.complete(true);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('primary draft'));
          await select(call);
          expect(screenText(tester), contains('discuss more'));
          await _key(tester, LogicalKey.enter);
          verify(
            () => page.chat.submit(message: 'discuss more', to: call),
          ).called(1);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('discuss more'));
          when(
            () => page.chat.submit(message: 'discuss more', to: call),
          ).thenAnswer((_) async => true);
          await _key(tester, LogicalKey.enter);
          await _settle();
          await tester.pump();
          expect(screenText(tester), isNot(contains('discuss more')));
          await select(primaryAgentSessionId);
          participants.add(const []);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('primary draft'));
          expect(screenText(tester), isNot(contains('VOICE')));
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('Enter submits the draft without consenting to setup', () async {
      await page.dispose();
      page = _Page(
        providerStatus: _ready,
        readiness: const SandboxAwaitingInitialization(),
      );
      when(
        () => page.chat.submit(
          message: any(named: 'message'),
          to: any(named: 'to'),
        ),
      ).thenAnswer((_) async => true);
      await testNocterm('chat before setup', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final screen = screenText(tester);
        expect(screen, contains('Allow Bestie to set up the sandbox?'));
        expect(screen, contains('Ctrl+P'));
        expect(screen, contains('Skip'));
        expect(screen, contains(_placeholderMark));
        await tester.paste('start a conversation');
        await _key(tester, LogicalKey.enter);
        verify(
          () => page.chat.submit(
            message: 'start a conversation',
            to: primaryAgentSessionId,
          ),
        ).called(1);
        verifyNever(
          () => page.sandbox.answerSetup(SandboxSetupAction.initialize),
        );
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('admin setup is a separate explicit choice', () async {
      page.setup.add(const SandboxAwaitingInitialization());
      await testNocterm('admin setup', size: const Size(50, 20), (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final admin = _inChat(tester, 'Admin (UAC)');
        await _press(tester, admin.dx.toInt(), admin.dy.toInt());
        verify(
          () => page.sandbox.answerSetup(
            SandboxSetupAction.initializeWithParentAccess,
          ),
        ).called(1);
        verifyNever(
          () => page.sandbox.answerSetup(SandboxSetupAction.initialize),
        );
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('setup and retry leave the draft and selection intact', () async {
      page.setup.add(const SandboxAwaitingInitialization());
      await testNocterm('sandbox progress', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        await tester.paste('work in progress');
        final selected = page.cubit.state.selectedTimelineItem;
        final setup = _inChat(tester, 'Standard');
        await _press(tester, setup.dx.toInt(), setup.dy.toInt());
        verify(
          () => page.sandbox.answerSetup(SandboxSetupAction.initialize),
        ).called(1);

        Future<void> show(SandboxReadiness readiness) async {
          page.setup.add(readiness);
          await _settle();
          await tester.pump();
          expect(screenText(tester), contains('work in progress'));
          expect(page.cubit.state.selectedTimelineItem, same(selected));
          expect(page.cubit.state.timelineItems, _exchange);
        }

        await show(const SandboxPreparingHost());
        expect(screenText(tester), contains('Preparing the sandbox'));
        expect(screenText(tester), isNot(contains('Skip')));
        await show(const SandboxProvisioning());
        expect(screenText(tester), contains('Starting the sandbox'));
        await show(const SandboxInitializationFailed('permission denied'));
        expect(screenText(tester), contains('permission denied'));
        final retry = _inChat(tester, 'Retry');
        await _press(tester, retry.dx.toInt(), retry.dy.toInt());
        verify(
          () => page.sandbox.answerSetup(SandboxSetupAction.initialize),
        ).called(1);
        await show(const SandboxReady());
        expect(screenText(tester), isNot(contains('Retry')));
        await show(const SandboxProvisioning());
        await show(const SandboxDisabled());
        expect(screenText(tester), isNot(contains('Starting the sandbox')));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('skip dismisses the setup question on an empty timeline', () async {
      await page.dispose();
      page = _Page(
        timeline: [],
        readiness: const SandboxAwaitingInitialization(),
      );
      await testNocterm('defer setup', size: const Size(50, 20), (
        tester,
      ) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('unavailable'));
        expect(screenText(tester), contains('Ctrl+P'));
        final message = screenText(
          tester,
        ).replaceAll(RegExp('[^A-Za-z]+'), ' ');
        expect(message, contains('Without admin setup'));
        expect(message, contains('common commands and runtimes may fail'));
        expect(message, contains('parent folder attributes'));
        final skip = _inChat(tester, 'Skip');
        await _press(tester, skip.dx.toInt(), skip.dy.toInt());
        verify(
          () => page.sandbox.answerSetup(SandboxSetupAction.skip),
        ).called(1);
        page.setup.add(const SandboxInitializationSkipped());
        await _settle();
        await tester.pump();
        expect(screenText(tester), isNot(contains('Skip')));
        expect(page.cubit.state.timelineItems, hasLength(0));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('write decisions never approve sandbox setup', () async {
      await page.dispose();
      page = _Page(
        writeAccess: _writeAccess,
        readiness: const SandboxAwaitingInitialization(),
      );
      await testNocterm('separate permissions', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains('Standard'));
        expect(screenText(tester), contains('Admin (UAC)'));
        final allow = _inChat(tester, 'y Allow');
        await _press(tester, allow.dx.toInt(), allow.dy.toInt());
        final deny = _inChat(tester, 'n Deny');
        await _press(tester, deny.dx.toInt(), deny.dy.toInt());
        verifyInOrder([
          () => page.sandbox.answerApproval(_writeAccess.id, allow: true),
          () => page.sandbox.answerApproval(_writeAccess.id, allow: false),
        ]);
        for (final action in SandboxSetupAction.values) {
          verifyNever(() => page.sandbox.answerSetup(action));
        }
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('a visible command can be allowed by Y or by confirming', () async {
      await page.dispose();
      const request = CommandApproval(
        id: 'command',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: primaryAgentSessionId,
          responseId: 'response',
          callId: 'call',
        ),
        reason: 'run tests',
        command: 'dart test',
        directory: '/project',
        exclusiveGpu: false,
      );
      page = _Page(writeAccess: request);
      await testNocterm('command approval', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        expect(screenText(tester), contains(request.command));
        await _key(tester, LogicalKey.keyY);
        await _key(tester, LogicalKey.arrowLeft);
        await _key(tester, LogicalKey.enter);
        verify(
          () => page.sandbox.answerApproval(request.id, allow: true),
        ).called(2);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'Y allows, N denies and Enter confirms the permission request',
      () async {
        await page.dispose();
        page = _Page(writeAccess: _writeAccess);
        await testNocterm('write access keys', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          final answers = <bool>[];
          when(
            () => page.sandbox.answerApproval(
              _writeAccess.id,
              allow: any(named: 'allow'),
            ),
          ).thenAnswer((invocation) {
            answers.add(invocation.namedArguments[#allow] as bool);
          });

          await _key(tester, LogicalKey.keyY);
          await _key(tester, LogicalKey.keyN);
          await _key(tester, LogicalKey.enter);
          expect(answers, [true, false, false]);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test("Esc stops the viewed agent's background jobs while any "
        'run', () async {
      await page.dispose();
      page = _Page(
        backgroundJobs: const {
          primaryAgentSessionId: [
            JobRunningInBackground(
              identity: ToolCallIdentity(
                conversationId: 'conversation',
                agentId: primaryAgentSessionId,
                responseId: 'r',
                callId: 'call-1',
              ),
              toolName: 'bash',
            ),
          ],
        },
        subagentsRunning: true,
      );
      await testNocterm('stop jobs', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.escape);
        verify(() => page.tools.stopJobsOf(primaryAgentSessionId)).called(1);
        verifyNever(() => page.chat.endSubagentsOf(any()));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('the Esc hint names what it stops', () {
      expect(const StopsJobs().hint, 'Stop jobs');
      expect(const StopsSubagents().hint, 'Stop agents');
      expect(const PassesEscape().hint, isNull);
    });

    test('Esc stops the subagents the viewed agent started once it has no '
        'jobs', () async {
      await page.dispose();
      page = _Page(subagentsRunning: true);
      await testNocterm('stop agents', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.escape);
        verify(
          () => page.chat.endSubagentsOf(primaryAgentSessionId),
        ).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Esc twice rewinds; the arrows pick, Esc cancels and Enter cuts '
        'back', () async {
      await page.dispose();
      page = _Page(timeline: _twoExchanges, canRewind: true);
      await testNocterm('rewind keys', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final first = _twoExchanges.indexWhere((item) => item.id == 'm-1');
        final second = _twoExchanges.indexWhere((item) => item.id == 'm-3');

        await _key(tester, LogicalKey.escape);
        await _key(tester, LogicalKey.escape);
        expect(page.cubit.state.rewinding, isTrue);
        expect(page.cubit.state.effectiveSelectedIndex, second);

        await _key(tester, LogicalKey.arrowUp);
        expect(page.cubit.state.effectiveSelectedIndex, first);
        await _key(tester, LogicalKey.arrowDown);
        expect(page.cubit.state.effectiveSelectedIndex, second);

        await _key(tester, LogicalKey.escape);
        expect(page.cubit.state.rewinding, isFalse);

        await _key(tester, LogicalKey.escape);
        await _key(tester, LogicalKey.escape);
        await _key(tester, LogicalKey.enter);
        final selected = page.chat.rewindTargets.last;
        verify(() => page.chat.rewindTo(selected)).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test(
      'rewind warns before stopping work and Esc leaves it intact',
      () async {
        await page.dispose();
        page = _Page(timeline: _twoExchanges, canRewind: true);
        final selected = page.chat.rewindTargets.last;
        final warning = RewindConfirmation(selected, {
          'a',
          'b',
          'job',
        }, agents: 2);
        when(
          () => page.chat.rewindTo(selected),
        ).thenAnswer((_) async => warning);
        when(
          () => page.chat.rewindTo(selected, confirmed: warning),
        ).thenAnswer((_) async => rewound(selected));
        await testNocterm('rewind warning', size: _single, (tester) async {
          await tester.pumpComponent(page.mounted());
          await _settle();
          await tester.pump();
          page.cubit.enterRewind();
          await _settle();
          await tester.pump();
          await _key(tester, LogicalKey.enter);
          verify(() => page.chat.rewindTo(selected)).called(1);
          expect(screenText(tester), contains('Stops 2 agents and 1 job'));
          expect(screenText(tester), contains('Enter Confirm'));
          await _key(tester, LogicalKey.escape);
          expect(page.cubit.state.rewinding, isFalse);
          verifyNever(() => page.chat.rewindTo(selected, confirmed: warning));
          page.cubit.enterRewind();
          await _settle();
          await tester.pump();
          await _key(tester, LogicalKey.enter);
          await _key(tester, LogicalKey.arrowUp);
          expect(screenText(tester), isNot(contains('Stops 2 agents')));
          await _key(tester, LogicalKey.arrowDown);
          await _key(tester, LogicalKey.enter);
          verifyNever(() => page.chat.rewindTo(selected, confirmed: warning));
          await _key(tester, LogicalKey.enter);
          verify(
            () => page.chat.rewindTo(selected, confirmed: warning),
          ).called(1);
          await tester.pumpComponent(const SizedBox());
        });
      },
    );

    test('↓ off the input browses the subagents, and Esc stops the one '
        'picked', () async {
      await page.dispose();
      page = _Page(subagents: _subagents);
      await testNocterm('zone keys', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.arrowDown);
        expect(page.cubit.state.zone, isA<ZoneFocused>());
        await _key(tester, LogicalKey.arrowDown);
        expect(page.cubit.state.zone.highlightedAgent, isA<SubagentAgent>());

        await _key(tester, LogicalKey.escape);
        verify(() => page.chat.endSubagent(any())).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('Ctrl+E steps the effort, Ctrl+R clears and Ctrl+F flips the '
        'debug view', () async {
      await testNocterm('chat ctrl keys', size: _single, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();

        await _key(tester, LogicalKey.keyE, ctrl: true);
        verify(page.chat.cycleReasoning).called(1);
        await _key(tester, LogicalKey.keyR, ctrl: true);
        verify(page.chat.clear).called(1);
        await _key(tester, LogicalKey.keyF, ctrl: true);
        verify(page.chat.toggleDebugView).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('the mascot', () {
    test('talks along with a reply and follows a new pick', () async {
      await page.dispose();
      page = _Page(
        timeline: _runningTurn,
        turnActive: true,
        activity: TurnActivity.responding,
      );
      await testNocterm('mascot talks', size: _split, (tester) async {
        await tester.pumpComponent(page.mounted());
        await _settle();
        await tester.pump();
        final cow = MascotIcons.cow.talkingFrames.first[1].trim();
        expect(screenText(tester), contains(cow));

        page.mascots.add(Mascot.cow);
        page.mascots.add(Mascot.values.last);
        await _settle();
        await tester.pump();
        final other = mascotIconsFor(
          Mascot.values.last,
        ).talkingFrames.first[1].trim();
        expect(screenText(tester), contains(other));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}

/// An input a test can change while the page stays mounted.
class _Value<T> extends ChangeNotifier implements ValueListenable<T> {
  _Value(this._value);

  T _value;

  @override
  T get value => _value;

  set value(T next) {
    _value = next;
    notifyListeners();
  }
}
