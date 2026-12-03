import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/src/open_ai_endpoint_migration.dart';
import 'package:provider_use_case/src/provider_config_keys.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

/// Keeps the provider session in step with configuration and exposes the
/// chosen provider's status and credits to the UI and the palette.
@useCase
class ProviderUseCase implements CommandContribution {
  ProviderUseCase({
    required ConfigRepository config,
    required ProviderConfigKeys configKeys,
    required ProviderRepository providerRepository,
    required AgentRepository agentRepository,
    required UiStateRepository uiState,
  }) : _config = config,
       _configKeys = configKeys,
       _providers = providerRepository,
       _agents = agentRepository,
       _uiState = uiState {
    commands = List.unmodifiable([
      Command(
        id: 'provider.refresh_credits',
        title: 'Refresh credits',
        glyph: r'$',
        description: 'Re-check the remaining provider balance',
        group: 'Provider',
        availability: _readyAvailability(),
        body: CommandFlow(invoke: _refreshCreditsInvoke),
      ),
      Command(
        id: 'provider.select_model',
        title: 'Select model',
        glyph: '↪',
        description: 'Choose the model every new turn runs on',
        tier: CommandTier.primary,
        group: 'Provider',
        availability: _idleAvailability(),
        body: CommandFlow(next: _selectModelFlow, invoke: _selectModelInvoke),
      ),
      Command(
        id: 'provider.reconnect',
        title: 'Reconnect provider',
        glyph: '↻',
        description: 'Reopen the connection to the configured providers',
        group: 'Provider',
        availability: _idleAvailability(),
        body: CommandFlow(invoke: _reconnectInvoke),
      ),
    ]);
    _configureEndpoints();
    _providers.configure(settings);
    _configSub = _config.changes.listen(_onConfigChange);
    _spendSub = _agents.spendStream.listen(_charge);
  }

  @override
  late final List<Command> commands;

  static const _modelKey = ParamKey<String>('model');
  static const _noProvider = 'no provider configured';
  static const _notReady = 'provider is not connected';
  static const _turnInProgress = 'turn in progress';
  static const _creditsUnsupportedReason =
      'this provider does not report credits';

  final ConfigRepository _config;
  final ProviderConfigKeys _configKeys;
  final ProviderRepository _providers;
  final AgentRepository _agents;
  final UiStateRepository _uiState;
  late final StreamSubscription<ConfigChange> _configSub;
  late final StreamSubscription<double> _spendSub;
  final _creditsController = StreamController<CreditsResult>.broadcast();
  CreditsResult? _lastCredits;
  Future<void> _configChangesHandled = Future.value();

  late final Set<String> _settingsKeyIds = {
    for (final key in _configKeys.settingsKeys) key.id,
  };

  late final Set<String> _endpointKeyIds = {
    _configKeys.endpoints.collection.entryKey.id,
    for (final key in _configKeys.endpoints.fields) key.id,
  };

  /// Every configured OpenAI-compatible provider instance.
  List<OpenAiEndpointDefinition> get endpointDefinitions => _configKeys
      .endpoints
      .decode(_config.readMap(_configKeys.endpoints.collection))
      .toList(growable: false);

  /// The session settings as configured right now.
  ProviderSettings get settings => ProviderSettings(
    model: ProviderModelRef.parse(_resolve(_configKeys.model)),
    maxAgents: _resolve(_configKeys.maxAgents),
  );

  ProviderStatus get status => _providers.status;

  Stream<ProviderStatus> get statusStream => _providers.statusStream;

  /// The most recent credits fetch, if any.
  CreditsResult? get lastCredits => _lastCredits;

  /// Every credits fetch as it lands.
  Stream<CreditsResult> get creditsStream => _creditsController.stream;

  Future<CreditsResult> refreshCredits() async {
    final result = await _providers.credits();
    _lastCredits = result;
    _creditsController.add(result);
    return result;
  }

  /// Books a completion's charge against the last fetched balance so the
  /// reading moves before the provider is asked again.
  void _charge(double cost) {
    if (_lastCredits case CreditsFetched(:final credits)) {
      final charged = CreditsFetched(credits.charged(cost));
      _lastCredits = charged;
      _creditsController.add(charged);
    }
  }

  /// Every model across every provider, whether or not it can be used yet.
  Future<ModelList> models() => _providers.models();

  /// The models listing as it opens from the caches and follows the fresh
  /// answers replacing them.
  Stream<ModelList> modelsStream() => _providers.modelsStream();

  void reconnect() => _providers.reconnect();

  /// Persist [modelId] as the model to run; the session follows the change.
  void selectModel(String modelId) => _config.commit({
    _configKeys.model.global: ConfigEdit<String>.set(modelId),
  });

  Future<void> dispose() async {
    await _configSub.cancel();
    await _configChangesHandled;
    await _spendSub.cancel();
    await _creditsController.close();
  }

  T _resolve<T>(ConfigKey<T> key) => _config.resolve(key.global);

  void _onConfigChange(ConfigChange change) {
    _configChangesHandled = _configChangesHandled.then(
      (_) => _handleConfigChange(change),
    );
  }

  void _handleConfigChange(ConfigChange change) {
    if (change.keyIds.any(_settingsKeyIds.contains)) {
      _providers.configure(settings);
    }
    if (change.keyIds.any(legacyOpenAiEndpointKeyIds.contains)) {
      final edits = openAiEndpointLegacyEdits(
        change: change,
        config: _config,
        endpoints: _configKeys.endpoints,
      );
      if (edits.isNotEmpty) _config.commit(edits);
      _providers.configureOpenAiEndpoints(endpointDefinitions);
    } else if (change.keyIds.any(_endpointKeyIds.contains)) {
      _configureEndpoints();
    }
  }

  void _configureEndpoints() {
    final migration = openAiEndpointMigration(
      config: _config,
      endpoints: _configKeys.endpoints,
    );
    if (migration.isNotEmpty) _config.commit(migration);
    _providers.configureOpenAiEndpoints(endpointDefinitions);
  }

  // ── Palette commands ─────────────────────────────────────

  bool get _ready => status is ProviderStatusReady;

  bool get _configured => status is! ProviderStatusUnconfigured;

  Stream<Availability> _readyAvailability() => gatedAvailability(
    () => status,
    statusStream,
    (_) => _ready ? const Available() : const Unavailable(_notReady),
  );

  /// Reconfiguring the provider tears down the live session, so the commands
  /// that do it wait for the primary to finish its turn.
  Availability _idleGate() {
    if (!_configured) return const Unavailable(_noProvider);
    if (_agents.primary.conversationPhase != ConversationPhase.idle) {
      return const Unavailable(_turnInProgress);
    }
    return const Available();
  }

  Stream<Availability> _idleAvailability() => gatedAvailabilityOn([
    statusStream,
    _agents.primaryConversationStream,
  ], _idleGate);

  Future<CommandResult> _refreshCreditsInvoke(Answers answers) async {
    if (!_ready) return const CommandRejected(_notReady);
    return switch (await refreshCredits()) {
      CreditsFetched() => const CommandRan(),
      CreditsFailed(:final failure) => CommandRejected(failure.message),
      CreditsUnsupported() => const CommandRejected(_creditsUnsupportedReason),
    };
  }

  Param? _selectModelFlow(Answers soFar) => soFar.maybe(_modelKey) == null
      ? ChoiceParam<String>.scoped(
          key: _modelKey,
          label: 'Model',
          chips: _modelChips(),
          listing: _modelsUnder,
          initialScope: _uiState.current.modelPickerFilter,
        )
      : null;

  List<OptionChip<String>> _modelChips() => [
    const OptionChip(label: 'All'),
    for (final entry in _providers.roster)
      OptionChip(value: entry.id, label: entry.displayName),
  ];

  Stream<List<Option<String>>> _modelsUnder(Object? scope) {
    _rememberScope(scope as String?);
    return _modelOptions(modelsStream().map((list) => _scoped(list, scope)));
  }

  /// [list] narrowed to the models [scope] names; every model when null.
  static ModelList _scoped(ModelList list, Object? scope) => ModelList(
    models: [
      for (final listed in list.models)
        if (scope == null || listed.ref.providerId == scope) listed,
    ],
    failures: list.failures,
  );

  void _rememberScope(String? scope) {
    if (_uiState.current.modelPickerFilter != scope) {
      _uiState.rememberModelPickerFilter(scope);
    }
  }

  Stream<List<Option<String>>> _modelOptions(Stream<ModelList> listings) =>
      listings.map(
        (list) => [
          for (final listed in list.models)
            Option(
              value: listed.ref.qualified,
              label: listed.model.name,
              detail: _modelDetail(listed),
              keywords: _modelKeywords(listed),
            ),
        ],
      );

  static String _modelKeywords(ListedModel listed) =>
      '${listed.providerName} ${listed.model.name} ${listed.model.id}';

  static String _modelDetail(ListedModel listed) =>
      '${listed.providerName} · ${listed.model.id}'
      '${listed.hasAccess ? '' : ' (not set up)'}';

  Future<CommandResult> _selectModelInvoke(Answers answers) async {
    if (_idleGate() case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    selectModel(answers.get(_modelKey));
    return const CommandRan();
  }

  Future<CommandResult> _reconnectInvoke(Answers answers) async {
    if (_idleGate() case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    reconnect();
    return const CommandRan();
  }
}
