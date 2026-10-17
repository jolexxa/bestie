import 'dart:async';

import 'package:bestie_chat_use_case/bestie_chat_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/chat_page.dart';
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

class _MockMascotUseCase extends Mock implements MascotUseCase {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _split = Size(140, 40);
const _tiny = Size(40, 12);
const _single = Size(100, 30);

BehaviorSubject<T> _seeded<T>(T value) => BehaviorSubject<T>.seeded(value);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

MessageTimelineItem _message(String id, Role role, String text) =>
    MessageTimelineItem(
      id: id,
      role: role,
      timestamp: DateTime.utc(2026),
      responseId: 0,
      blocks: [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
      ],
    );

/// A chat with one exchange, so the page has something to draw and select.
final _conversation = ConversationIdle(
  timelineItems: <TimelineItem>[
    _message('m-1', Role.user, 'hi there'),
    _message('m-2', Role.assistant, 'Hello! How can I help?'),
  ],
  conversationPhase: ConversationPhase.idle,
);

/// Everything the page reads from its surroundings, stubbed quiet.
class _Page {
  _Page() {
    when(
      () => sandbox.readiness,
    ).thenAnswer((_) => _seeded(const SandboxReady()));
    when(
      () => sandbox.pendingWriteAccess,
    ).thenAnswer((_) => _seeded<WriteAccessRequest?>(null));
    when(() => chat.conversationState).thenReturn(_conversation);
    when(() => chat.viewedConversationState).thenReturn(_conversation);
    when(() => chat.viewedSessionId).thenReturn(primaryAgentSessionId);
    when(() => chat.viewingSubagent).thenReturn(false);
    when(() => chat.canSubmit).thenReturn(true);
    when(() => chat.canRewind).thenReturn(false);
    when(() => chat.failure).thenReturn(null);
    when(() => chat.stats).thenReturn(null);
    when(() => chat.subagents).thenReturn(const []);
    when(() => chat.conversationStream).thenAnswer((_) => const Stream.empty());
    when(
      () => chat.subagentSummariesStream,
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => chat.conversationReplacements,
    ).thenAnswer((_) => const Stream.empty());
    when(() => chat.rewindRequests).thenAnswer((_) => const Stream.empty());
    when(() => chat.reasoningMode).thenAnswer((_) => _seeded('auto'));
    when(() => chat.modelView).thenAnswer((_) => _seeded(false));
    when(() => provider.status).thenReturn(const ProviderStatusUnconfigured());
    when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => tools.activeJobs).thenAnswer((_) => _seeded(0));
    when(
      () => tools.backgroundJobs,
    ).thenAnswer(
      (_) => _seeded(const <AgentSessionId, List<JobRunningInBackground>>{}),
    );
    when(() => shell.userShells).thenReturn(const []);
    when(() => shell.userShellsStream).thenAnswer((_) => roster.stream);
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
  final mascot = _MockMascotUseCase();
  final roster = StreamController<List<ShellSessionSummary>>.broadcast();
  final banners = BannerNotifier();
  late final ChatCubit cubit;
  int configToggles = 0;

  Future<void> dispose() async {
    await cubit.close();
    await roster.close();
    await banners.dispose();
  }

  Component mounted({required bool workspaceOpen}) =>
      RepositoryProvider<ShellUseCase>.value(
        value: shell,
        child: RepositoryProvider<ToolsUseCase>.value(
          value: tools,
          child: RepositoryProvider<MascotUseCase>.value(
            value: mascot,
            child: RepositoryProvider<OSPlatformRepository>.value(
              value: _MockOSPlatformRepository(),
              child: Provider<BannerNotifier>(
                value: banners,
                child: Provider<RouterContext>(
                  value: RouterContext(
                    mode: AppMode.chat,
                    overlayOpen: false,
                    switchToMode: (_) {},
                    toggleConfig: () => configToggles++,
                  ),
                  child: AppTheme(
                    data: appThemeDefault,
                    child: TuiTheme(
                      data: appThemeDefault.tui,
                      child: SizeClassProvider(
                        child: BlocProvider<ChatCubit>.value(
                          value: cubit,
                          child: ChatPage(workspaceOpen: workspaceOpen),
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
}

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
        expect(screenText(tester), contains('Bestie'));
        expect(screenText(tester), isNot(contains('Source')));

        await _key(tester, LogicalKey.tab);
        expect(screenText(tester), contains('Source'));
        expect(screenText(tester), isNot(contains('Bestie')));

        await _key(tester, LogicalKey.escape);
        expect(screenText(tester), contains('Bestie'));
        expect(screenText(tester), isNot(contains('Source')));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('at a tiny size', () {
    test('drops the top bar and keeps the chat', () async {
      await testNocterm('tiny', size: _tiny, (tester) async {
        await tester.pumpComponent(page.mounted(workspaceOpen: false));
        await _settle();
        await tester.pump();
        await expectGolden(tester, 'chat_page_tiny');
        expect(screenText(tester), isNot(contains('bestie')));
        expect(screenText(tester), contains('Hello! How can I help?'));
        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}
