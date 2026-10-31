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
import 'package:command_protocol/command_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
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

final _ready = ProviderStatusReady(
  model: const ResolvedModel(
    ref: _modelRef,
    name: 'Why',
    providerName: 'OpenRouter',
    contextWindow: 1024,
    supportsTools: true,
  ),
  runtime: _MockAgentRuntime(),
  maxAgents: 1,
  deviceBytes: null,
);

const _idle = ConversationIdle(
  timeline: ConversationTimeline.empty,
  conversationPhase: ConversationPhase.idle,
);

const _inFlight = TurnInProgress(
  timeline: ConversationTimeline.empty,
  conversationPhase: ConversationPhase.turnInFlight,
  activity: TurnActivity.thinking,
);

/// Ready on a model that can be told whether to think.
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
  contextSize: 1024,
  budgetTokens: 1000,
  cachedTokens: 300,
  maxOutputTokens: 100,
  safetyMarginTokens: 10,
);

const _fetched = CreditsFetched(
  ProviderCredits(spent: 4, remaining: 6, window: SpendWindow.lifetime),
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

final ConfigAddressBase _capAddress = _MockAddress();

const _browsing = CommandSessionBrowsing(entries: [], error: null);

CommandSessionPane _paneSession(int id, {PaneStatus? status}) =>
    CommandSessionPane(
      trail: const ['Models'],
      panes: [
        PaneSnapshot(
          id: id,
          pane: _MockPane(),
          content: null,
          status: status,
          error: null,
          pendingAction: null,
          listedQuery: '',
        ),
      ],
    );

const _ask = WriteAccessRequest(
  id: 'write-access-1',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get needs to fill the package cache',
  agentId: 'primary',
);

void main() {
  group('StatusBarCubit', () {
    late _MockProviderUseCase providers;
    late _MockAgentsUseCase chat;
    late _MockSandboxUseCase sandboxes;
    late _MockAppUseCase app;
    late _MockConfigUseCase config;
    late _MockCommandsUseCase commands;
    late BehaviorSubject<AppOverlay> overlays;
    late BehaviorSubject<KeyFocus> focuses;
    late BehaviorSubject<WriteAccessRequest?> asks;
    late BehaviorSubject<ConfigAddressBase?> editing;
    late BehaviorSubject<CommandSession> sessions;
    late StreamController<ProviderStatus> statuses;
    late StreamController<CreditsResult> credits;
    late StreamController<ConversationState> conversations;
    late BehaviorSubject<AgentSessionId> viewedSession;
    late BehaviorSubject<SandboxReadiness> readiness;
    late StreamController<WriteGrantsForgotten> forgotten;
    late ConversationState primary;
    late ChatContextStats? stats;
    late BehaviorSubject<String> reasoning;

    setUp(() {
      providers = _MockProviderUseCase();
      chat = _MockAgentsUseCase();
      sandboxes = _MockSandboxUseCase();
      app = _MockAppUseCase();
      overlays = BehaviorSubject.seeded(AppOverlay.none);
      when(() => app.overlay).thenAnswer((_) => overlays.value);
      when(() => app.overlayStream).thenAnswer((_) => overlays);
      focuses = BehaviorSubject.seeded(KeyFocus.chat);
      when(() => app.keyFocusStream).thenAnswer((_) => focuses);
      config = _MockConfigUseCase();
      editing = BehaviorSubject.seeded(null);
      when(() => config.editingAddress).thenAnswer((_) => editing.value);
      when(() => config.editingStream).thenAnswer((_) => editing);
      commands = _MockCommandsUseCase();
      sessions = BehaviorSubject.seeded(const CommandSessionClosed());
      when(() => commands.session).thenAnswer((_) => sessions.value);
      when(() => commands.sessionStream).thenAnswer((_) => sessions);
      statuses = StreamController<ProviderStatus>.broadcast();
      credits = StreamController<CreditsResult>.broadcast();
      conversations = StreamController<ConversationState>.broadcast();
      viewedSession = BehaviorSubject.seeded(primaryAgentSessionId);
      readiness = BehaviorSubject.seeded(const SandboxReady());
      forgotten = StreamController<WriteGrantsForgotten>.broadcast();
      primary = _idle;
      stats = null;
      reasoning = BehaviorSubject.seeded(ProviderStatusReady.reasoningAuto);
      when(
        () => sandboxes.writeGrantsForgotten,
      ).thenAnswer((_) => forgotten.stream);
      when(() => sandboxes.readiness).thenAnswer((_) => readiness);
      asks = BehaviorSubject.seeded(null);
      when(() => sandboxes.pendingWriteAccess).thenAnswer((_) => asks);
      when(() => providers.statusStream).thenAnswer((_) => statuses.stream);
      when(() => providers.creditsStream).thenAnswer((_) => credits.stream);
      when(
        () => providers.status,
      ).thenReturn(const ProviderStatusUnconfigured());
      when(() => providers.lastCredits).thenReturn(null);
      when(providers.refreshCredits).thenAnswer((_) async => _fetched);
      when(
        () => chat.conversationStream,
      ).thenAnswer((_) => conversations.stream);
      when(() => chat.conversationState).thenAnswer((_) => primary);
      when(() => chat.viewedSessionId).thenAnswer((_) => viewedSession.value);
      when(() => chat.viewedSessionStream).thenAnswer((_) => viewedSession);
      when(() => chat.statsFor(any())).thenReturn(null);
      when(
        () => chat.statsFor(primaryAgentSessionId),
      ).thenAnswer((_) => stats);
      when(() => chat.reasoningMode).thenAnswer((_) => reasoning);
    });

    tearDown(() async {
      await statuses.close();
      await credits.close();
      await conversations.close();
      await viewedSession.close();
      await readiness.close();
      await forgotten.close();
      await reasoning.close();
      await overlays.close();
      await focuses.close();
      await asks.close();
      await editing.close();
      await sessions.close();
    });

    StatusBarCubit build() => StatusBarCubit(
      providers: providers,
      chat: chat,
      sandboxes: sandboxes,
      app: app,
      config: config,
      commands: commands,
    );

    test('opens on the provider status and the last known balance', () async {
      when(() => providers.status).thenReturn(_ready);
      when(() => providers.lastCredits).thenReturn(_fetched);
      final cubit = build();
      expect(cubit.state.status, _ready);
      expect(cubit.state.credits, _fetched);
      await cubit.close();
    });

    test('asks for a balance once the provider is ready', () async {
      final cubit = build();
      verifyNever(providers.refreshCredits);

      statuses.add(_ready);
      await _settle();
      verify(providers.refreshCredits).called(1);
      expect(cubit.state.status, _ready);

      // Staying ready is not a reason to ask again.
      statuses.add(_ready);
      await _settle();
      verifyNever(providers.refreshCredits);
      await cubit.close();
    });

    test('asks again when the provider was ready from the start', () async {
      when(() => providers.status).thenReturn(_ready);
      final cubit = build();
      verify(providers.refreshCredits).called(1);
      await cubit.close();
    });

    test('mirrors balances as they arrive', () async {
      final cubit = build();
      credits.add(_fetched);
      await _settle();
      expect(cubit.state.credits, _fetched);

      credits.add(const CreditsUnsupported());
      await _settle();
      expect(cubit.state.credits, isA<CreditsUnsupported>());
      await cubit.close();
    });

    test(
      'asks for a balance when a turn finishes, not while it runs',
      () async {
        final cubit = build();
        primary = _inFlight;
        conversations.add(primary);
        await _settle();
        verifyNever(providers.refreshCredits);

        conversations.add(primary);
        await _settle();
        verifyNever(providers.refreshCredits);

        primary = _idle;
        conversations.add(primary);
        await _settle();
        verify(providers.refreshCredits).called(1);

        // Idle ticks without a turn in between stay quiet.
        conversations.add(primary);
        await _settle();
        verifyNever(providers.refreshCredits);
        await cubit.close();
      },
    );

    test('opens on where the sandbox stands', () async {
      readiness.add(const SandboxPreparingHost());
      final cubit = build();
      expect(cubit.state.sandbox, isA<SandboxPreparingHost>());
      await cubit.close();
    });

    test(
      'follows the sandbox and announces it once when it comes up',
      () async {
        readiness.add(const SandboxPreparingHost());
        final cubit = build();
        final announcements = <SandboxBecameReady>[];
        final sub = cubit.outputsOf<SandboxBecameReady>().listen(
          announcements.add,
        );

        readiness.add(const SandboxProvisioning());
        await _settle();
        expect(cubit.state.sandbox, isA<SandboxProvisioning>());
        expect(announcements, isEmpty);

        readiness.add(const SandboxReady());
        await _settle();
        expect(cubit.state.sandbox, isA<SandboxReady>());
        expect(announcements, hasLength(1));

        // Staying ready is not news.
        readiness.add(const SandboxReady());
        await _settle();
        expect(announcements, hasLength(1));
        await sub.cancel();
        await cubit.close();
      },
    );

    test('a sandbox that was ready from the start is not announced', () async {
      final cubit = build();
      final announcements = <SandboxBecameReady>[];
      final sub = cubit.outputsOf<SandboxBecameReady>().listen(
        announcements.add,
      );

      readiness.add(const SandboxReady());
      await _settle();
      expect(announcements, isEmpty);
      await sub.cancel();
      await cubit.close();
    });

    test('announces how many write grants the sandbox let go of', () async {
      final cubit = build();
      final announcements = <int>[];
      final sub = cubit
          .outputsOf<SandboxForgotWriteGrants>()
          .map((output) => output.count)
          .listen(announcements.add);

      forgotten
        ..add(const WriteGrantsForgotten(directories: ['/a', '/b']))
        ..add(const WriteGrantsForgotten(directories: []));
      await _settle();

      expect(announcements, [2, 0]);
      await sub.cancel();
      await cubit.close();
    });

    test(
      'follows the effort level, shown once the model offers more',
      () async {
        final cubit = build();
        expect(cubit.state.effortLevel, isNull);

        statuses.add(_thinking);
        await _settle();
        expect(cubit.state.effortLevel, ProviderStatusReady.reasoningAuto);

        reasoning.add(ProviderStatusReady.reasoningOn);
        await _settle();
        expect(cubit.state.effortLevel, ProviderStatusReady.reasoningOn);

        statuses.add(const ProviderStatusConnecting(model: _modelRef));
        await _settle();
        expect(cubit.state.effortLevel, isNull);
        await cubit.close();
      },
    );

    test(
      'keeps an effort level to itself when the model has one way',
      () async {
        when(() => providers.status).thenReturn(_ready);
        final cubit = build();
        expect(cubit.state.effortLevel, isNull);
        await cubit.close();
      },
    );

    test('reads the context fill as the conversation moves', () async {
      final cubit = build();
      await _settle();
      final updates = <StatusBarState>[];
      final sub = cubit.stream.listen(updates.add);
      expect(cubit.state.stats, isNull);

      stats = _stats;
      conversations.add(primary);
      await _settle();
      expect(cubit.state.stats, _stats);
      expect(updates, hasLength(1));

      // The same fill again is not news.
      conversations.add(primary);
      await _settle();
      expect(updates, hasLength(1));
      await sub.cancel();
      await cubit.close();
    });

    test('reads the context fill of the session on screen', () async {
      const subagentStats = ChatContextStats(
        contextSize: 1000,
        budgetTokens: 900,
        cachedTokens: 300,
        maxOutputTokens: 50,
        safetyMarginTokens: 10,
      );
      when(() => chat.statsFor('subagent:a')).thenReturn(subagentStats);
      final cubit = build();
      await _settle();
      expect(cubit.state.stats, isNull);

      viewedSession.add('subagent:a');
      await _settle();
      expect(cubit.state.stats, subagentStats);

      viewedSession.add(primaryAgentSessionId);
      await _settle();
      expect(cubit.state.stats, isNull);
      await cubit.close();
    });

    test('reads the balance only when the provider keeps one', () async {
      final cubit = build();
      expect(cubit.state.remaining, isNull);

      credits.add(_fetched);
      await _settle();
      expect(cubit.state.remaining, 6);

      credits.add(
        const CreditsFetched(
          ProviderCredits(spent: 4, window: SpendWindow.monthToDate),
        ),
      );
      await _settle();
      expect(cubit.state.remaining, isNull);
      await cubit.close();
    });

    test('opens on the overlay already up', () async {
      overlays.add(AppOverlay.palette);
      final cubit = build();
      expect(cubit.state.overlay, AppOverlay.palette);
      await cubit.close();
    });

    test('follows the overlay as it changes', () async {
      final cubit = build();
      expect(cubit.state.overlay, AppOverlay.none);

      overlays.add(AppOverlay.palette);
      await _settle();
      expect(cubit.state.overlay, AppOverlay.palette);

      overlays.add(AppOverlay.config);
      await _settle();
      expect(cubit.state.overlay, AppOverlay.config);

      overlays.add(AppOverlay.none);
      await _settle();
      expect(cubit.state.overlay, AppOverlay.none);
      await cubit.close();
    });

    test('opens on where the keys are and follows them', () async {
      focuses.add(KeyFocus.workspace);
      final cubit = build();
      expect(cubit.state.keyFocus, KeyFocus.workspace);

      focuses.add(KeyFocus.terminal);
      await _settle();
      expect(cubit.state.keyFocus, KeyFocus.terminal);
      await cubit.close();
    });

    test('says where Tab moves the keys from, unless an ask for write '
        'access or an overlay has Tab', () async {
      final cubit = build();
      expect(cubit.state.tabFocus, KeyFocus.chat);

      asks.add(_ask);
      await _settle();
      expect(cubit.state.tabFocus, isNull);

      asks.add(null);
      await _settle();
      expect(cubit.state.tabFocus, KeyFocus.chat);

      overlays.add(AppOverlay.palette);
      await _settle();
      expect(cubit.state.tabFocus, isNull);
      await cubit.close();
    });

    test('knows when config is typing a value', () async {
      editing.add(_capAddress);
      final cubit = build();
      expect(cubit.state.configEditing, isTrue);

      editing.add(null);
      await _settle();
      expect(cubit.state.configEditing, isFalse);

      var updates = 0;
      final sub = cubit.stream.listen((_) => updates++);
      editing.add(null);
      await _settle();
      expect(updates, 0);
      await sub.cancel();
      await cubit.close();
    });

    test('follows the command session as it changes phase or pane', () async {
      sessions.add(_browsing);
      final cubit = build();
      expect(cubit.state.commandSession, _browsing);
      await _settle();

      var updates = 0;
      final sub = cubit.stream.listen((_) => updates++);
      sessions.add(_paneSession(1));
      await _settle();
      expect(cubit.state.commandSession, isA<CommandSessionPane>());
      expect(updates, 1);

      sessions.add(_paneSession(1, status: const PaneStatus(spans: [])));
      await _settle();
      expect(updates, 1);

      sessions.add(_paneSession(2));
      await _settle();
      expect(updates, 2);
      await sub.cancel();
      await cubit.close();
    });

    test('stops listening when closed', () async {
      final cubit = build();
      await cubit.close();
      expect(sessions.hasListener, isFalse);
      expect(editing.hasListener, isFalse);
      expect(statuses.hasListener, isFalse);
      expect(credits.hasListener, isFalse);
      expect(conversations.hasListener, isFalse);
      expect(readiness.hasListener, isFalse);
      expect(forgotten.hasListener, isFalse);
      expect(reasoning.hasListener, isFalse);
      expect(overlays.hasListener, isFalse);
    });
  });

  group('readings', () {
    test('the model reads by short name once up, else by its id', () {
      expect(
        modelReading(_ready, effortLevel: 'high'),
        const ModelReading(model: 'Why', effortLevel: 'high'),
      );
      expect(
        modelReading(const ProviderStatusUnconfigured()),
        const ModelReading(model: ''),
      );
      expect(
        modelReading(const ProviderStatusConnecting(model: _modelRef)),
        const ModelReading(model: 'x/y'),
      );
      expect(
        modelReading(
          const ProviderStatusFailed(
            model: _modelRef,
            failure: ProviderUnreachable('nope'),
          ),
        ),
        const ModelReading(model: 'x/y'),
      );
    });

    test('the context fill reads as used of total', () {
      expect(contextReadingOf(null), isNull);
      expect(
        contextReadingOf(_stats),
        const ContextReading(used: 300, total: 1024, remainingPercent: 70),
      );
    });

    test('forgetting write grants reads by how many there were', () {
      expect(
        writeGrantsForgottenReading(0),
        'No granted write directories to forget',
      );
      expect(
        writeGrantsForgottenReading(1),
        'Forgot 1 granted write directory',
      );
      expect(
        writeGrantsForgottenReading(3),
        'Forgot 3 granted write directories',
      );
    });
  });
}
