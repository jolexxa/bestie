import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/status_bar/status_bar.dart';
import 'package:bestie_agents_use_case/bestie_agents_use_case.dart';
import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:bestie_provider_use_case/bestie_provider_use_case.dart';
import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockAgentsUseCase extends Mock implements AgentsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

class _MockAppUseCase extends Mock implements AppUseCase {}

class _MockConfigUseCase extends Mock implements ConfigUseCase {}

class _MockCommandsUseCase extends Mock implements CommandsUseCase {}

class _MockPane extends Mock implements Pane {}

class _MockAddress extends Mock implements ConfigAddressBase {}

class _MockAgentRuntime extends Mock implements AgentRuntime {}

const _modelRef = ProviderModelRef(providerId: 'openrouter', modelId: 'x/y');

final _thinking = ProviderStatusReady(
  model: const ResolvedModel(
    ref: _modelRef,
    name: 'Why',
    providerName: 'OpenRouter',
    contextWindow: 1024,
    supportsTools: true,
    reasoning: ProviderReasoningToggle(),
  ),
  runtime: _MockAgentRuntime(),
  maxAgents: 1,
  deviceBytes: null,
);

const _stats = ChatContextStats(
  contextSize: 262000,
  budgetTokens: 200000,
  cachedTokens: 48000,
  maxOutputTokens: 100,
  safetyMarginTokens: 10,
);

const _idle = ConversationIdle(
  timeline: ConversationTimeline.empty,
  conversationPhase: ConversationPhase.idle,
);

const _size = Size(80, 1);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

final ConfigAddressBase _capAddress = _MockAddress();

/// The bar's surroundings, quiet until a test speaks through them.
class _Bar {
  _Bar() {
    when(() => providers.status).thenAnswer((_) => status);
    when(() => providers.statusStream).thenAnswer((_) => statuses.stream);
    when(() => providers.creditsStream).thenAnswer((_) => credits.stream);
    when(() => providers.lastCredits).thenReturn(null);
    when(providers.refreshCredits).thenAnswer(
      (_) async => const CreditsUnsupported(),
    );
    when(() => chat.conversationStream).thenAnswer((_) => conversations.stream);
    when(() => chat.conversationState).thenReturn(_idle);
    when(() => chat.viewedSessionId).thenReturn(primaryAgentSessionId);
    when(
      () => chat.viewedSessionStream,
    ).thenAnswer((_) => BehaviorSubject.seeded(primaryAgentSessionId));
    when(() => chat.statsFor(any())).thenReturn(null);
    when(() => chat.reasoningMode).thenAnswer((_) => reasoning);
    when(() => sandboxes.readiness).thenAnswer((_) => readiness);
    when(() => sandboxes.pendingWriteAccess).thenAnswer((_) => asks);
    when(
      () => sandboxes.writeGrantsForgotten,
    ).thenAnswer((_) => forgotten.stream);
    when(() => app.overlay).thenAnswer((_) => overlays.value);
    when(() => app.overlayStream).thenAnswer((_) => overlays);
    when(() => app.keyFocusStream).thenAnswer((_) => focuses);
    when(() => config.editingAddress).thenAnswer((_) => editing.value);
    when(() => config.editingStream).thenAnswer((_) => editing);
    when(() => commands.session).thenAnswer((_) => sessions.value);
    when(() => commands.sessionStream).thenAnswer((_) => sessions);
  }

  final providers = _MockProviderUseCase();
  final chat = _MockAgentsUseCase();
  final sandboxes = _MockSandboxUseCase();
  final app = _MockAppUseCase();
  final config = _MockConfigUseCase();
  final commands = _MockCommandsUseCase();
  final statuses = StreamController<ProviderStatus>.broadcast();
  final credits = StreamController<CreditsResult>.broadcast();
  final conversations = StreamController<ConversationState>.broadcast();
  final forgotten = StreamController<WriteGrantsForgotten>.broadcast();
  final readiness = BehaviorSubject<SandboxReadiness>.seeded(
    const SandboxReady(),
  );
  final reasoning = BehaviorSubject<String>.seeded(
    ProviderStatusReady.reasoningAuto,
  );
  final overlays = BehaviorSubject<AppOverlay>.seeded(AppOverlay.none);
  final focuses = BehaviorSubject<KeyFocus>.seeded(KeyFocus.chat);
  final asks = BehaviorSubject<WriteAccessRequest?>.seeded(null);
  final editing = BehaviorSubject<ConfigAddressBase?>.seeded(null);
  final sessions = BehaviorSubject<CommandSession>.seeded(
    const CommandSessionClosed(),
  );
  final banners = BannerNotifier();
  ProviderStatus status = const ProviderStatusUnconfigured();

  Future<void> dispose() async {
    await statuses.close();
    await credits.close();
    await conversations.close();
    await forgotten.close();
    await readiness.close();
    await reasoning.close();
    await overlays.close();
    await focuses.close();
    await asks.close();
    await editing.close();
    await sessions.close();
    await banners.dispose();
  }

  Component mounted({int rows = 1}) =>
      RepositoryProvider<ProviderUseCase>.value(
        value: providers,
        child: RepositoryProvider<AgentsUseCase>.value(
          value: chat,
          child: RepositoryProvider<SandboxUseCase>.value(
            value: sandboxes,
            child: RepositoryProvider<AppUseCase>.value(
              value: app,
              child: RepositoryProvider<ConfigUseCase>.value(
                value: config,
                child: RepositoryProvider<CommandsUseCase>.value(
                  value: commands,
                  child: Provider<BannerNotifier>(
                    value: banners,
                    child: AppTheme(
                      data: appThemeDefault,
                      child: TuiTheme(
                        data: appThemeDefault.tui,
                        child: SizeClassProvider(
                          child: Column(
                            children: [StatusBarComponent(rows: rows)],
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
}

const _ask = WriteAccessRequest(
  id: 'write-access-1',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get needs to fill the package cache',
  agentId: 'primary',
);

void main() {
  late _Bar bar;

  setUp(() => bar = _Bar());

  tearDown(() => bar.dispose());

  Future<void> pump(NoctermTester tester) async {
    await tester.pumpComponent(bar.mounted());
    await _settle();
    await tester.pump();
  }

  test('reads the model, its effort level and the context fill', () async {
    await testNocterm('model', size: _size, (tester) async {
      bar.status = _thinking;
      when(() => bar.chat.statsFor(any())).thenReturn(_stats);
      await pump(tester);
      bar.conversations.add(_idle);
      await _settle();
      await tester.pump();
      await expectGolden(tester, 'status_bar_model');
      final row = screenText(tester);
      expect(row, contains('Why'));
      expect(row, contains('effort auto'));
      expect(row, contains('Ctrl+P Palette'));
      expect(row, contains('48k/262k'));
      expect(row, isNot(contains('left')));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('names where Tab sends the keys, and nothing while a terminal has '
      'them, an ask for write access takes Tab or an overlay is up', () async {
    await testNocterm('focus hint', size: _size, (tester) async {
      await pump(tester);
      expect(screenText(tester), startsWith('   Tab Inspector'));

      bar.focuses.add(KeyFocus.workspace);
      await _settle();
      await tester.pump();
      expect(screenText(tester), startsWith('   Tab Chat'));

      bar.focuses.add(KeyFocus.terminal);
      await _settle();
      await tester.pump();
      expect(screenText(tester), isNot(contains('Tab')));

      bar.focuses.add(KeyFocus.chat);
      bar.asks.add(_ask);
      await _settle();
      await tester.pump();
      expect(screenText(tester), isNot(contains('Inspector')));

      bar.asks.add(null);
      await _settle();
      await tester.pump();
      expect(screenText(tester), startsWith('   Tab Inspector'));

      bar.overlays.add(AppOverlay.config);
      await _settle();
      await tester.pump();
      expect(screenText(tester), isNot(contains('Inspector')));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('names the effort key before the effort, room allowing', () async {
    await testNocterm('effort key', size: const Size(120, 1), (tester) async {
      bar.status = _thinking;
      await pump(tester);
      expect(screenText(tester), contains('Why  Ctrl+E effort auto'));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('shows the balance once the provider keeps one', () async {
    await testNocterm('balance', size: _size, (tester) async {
      await pump(tester);
      bar.credits.add(
        const CreditsFetched(
          ProviderCredits(
            spent: 4,
            remaining: 15.88,
            window: SpendWindow.lifetime,
          ),
        ),
      );
      await _settle();
      await tester.pump();
      expect(screenText(tester), contains(r'$15.88 left'));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('reads an open overlay as its keys', () async {
    await testNocterm('overlay', size: _size, (tester) async {
      bar.status = _thinking;
      await pump(tester);
      expect(screenText(tester), contains('Why'));

      bar.overlays.add(AppOverlay.palette);
      await _settle();
      await tester.pump();
      expect(screenText(tester), startsWith('   Esc Close'));
      expect(screenText(tester), isNot(contains('Why')));

      final pane = _MockPane();
      when(() => pane.backLabel).thenReturn('Back');
      bar.sessions.add(
        CommandSessionPane(
          trail: const ['Models'],
          panes: [
            PaneSnapshot(
              id: 1,
              pane: pane,
              content: null,
              status: null,
              error: null,
              pendingAction: null,
              listedQuery: '',
            ),
          ],
        ),
      );
      await _settle();
      await tester.pump();
      expect(screenText(tester), startsWith('   Esc Back'));

      bar.overlays.add(AppOverlay.config);
      await _settle();
      await tester.pump();
      expect(screenText(tester), contains('Esc Close   Tab Pages'));

      bar.editing.add(_capAddress);
      await _settle();
      await tester.pump();
      expect(screenText(tester), contains('Esc Cancel   Ctrl+N Newline'));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('announces the sandbox coming up and grants let go of', () async {
    await testNocterm('banners', size: _size, (tester) async {
      bar.readiness.add(const SandboxPreparingHost());
      final shown = <BannerNotification>[];
      final sub = bar.banners.notifications.listen(shown.add);
      await pump(tester);

      bar.readiness.add(const SandboxReady());
      bar.forgotten.add(const WriteGrantsForgotten(directories: ['/a']));
      await _settle();
      await _settle();

      expect(shown.map((banner) => banner.message), [
        'Sandbox ready',
        'Forgot 1 granted write directory',
      ]);
      await sub.cancel();
      await tester.pumpComponent(const SizedBox());
    });
  });
}
