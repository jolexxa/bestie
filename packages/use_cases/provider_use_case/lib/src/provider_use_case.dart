import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/src/models/endpoint_edit_result.dart';
import 'package:provider_use_case/src/models/model_picker_launch_context.dart';
import 'package:provider_use_case/src/models/open_ai_endpoint_draft.dart';
import 'package:provider_use_case/src/models/provider_config_entry.dart';
import 'package:provider_use_case/src/open_ai_endpoint_config.dart';
import 'package:provider_use_case/src/open_ai_endpoint_identity.dart';
import 'package:provider_use_case/src/open_ai_endpoint_migration.dart';
import 'package:provider_use_case/src/open_ai_endpoint_preset.dart';
import 'package:provider_use_case/src/provider_config_keys.dart';
import 'package:provider_use_case/src/provider_config_projection.dart';
import 'package:rxdart/rxdart.dart';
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
        body: CommandFlow(
          nextWithContext: _selectModelFlow,
          acceptsLaunchContext: _acceptsModelLaunch,
          invoke: _selectModelInvoke,
        ),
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
    _providerConfig = BehaviorSubject.seeded(providerConfig);
    _rosterSub = _providers.rosterStream.listen(
      (_) => _providerConfig.add(providerConfig),
    );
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
  late final BehaviorSubject<ProviderConfigSnapshot> _providerConfig;
  late final StreamSubscription<List<ProviderRosterEntry>> _rosterSub;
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

  /// The provider configuration roster, with no API keys in its snapshots.
  ProviderConfigSnapshot get providerConfig =>
      ProviderConfigProjection(
        endpoints: _configKeys.endpoints,
      )(
        _providers.roster,
        _config.readMap(_configKeys.endpoints.collection),
        selectedProviderId: settings.model?.providerId,
      );

  Stream<ProviderConfigSnapshot> get providerConfigStream =>
      _providerConfig.stream.distinct();

  /// The two editable values for an existing generic endpoint.
  OpenAiEndpointDraft? endpointDraft(String id) {
    final raw = _config.readMap(_configKeys.endpoints.collection)[id];
    if (raw is! Map) return null;
    return OpenAiEndpointDraft(
      baseUrl: switch (raw['baseUrl']) {
        final String value => value,
        _ => '',
      },
      apiKey: switch (raw['apiKey']) {
        final String value => value,
        _ => '',
      },
    );
  }

  /// Validates and saves a generic endpoint as one configuration operation.
  EndpointSaveResult saveEndpoint({
    required OpenAiEndpointPreset preset,
    required OpenAiEndpointDraft draft,
    String? id,
  }) {
    final baseUrl = draft.baseUrl.trim();
    if (baseUrl.isEmpty) {
      return const EndpointSaveRejected('Endpoint URL is required.');
    }
    if (absoluteEndpointUrl(baseUrl) == null) {
      return const EndpointSaveRejected(
        'Must be an absolute URL with a host',
      );
    }
    final collection = _configKeys.endpoints.collection;
    final entries = _config.readMap(collection);
    if (id != null && entries[id] is! Map) {
      return const EndpointSaveMissing();
    }
    final savedId =
        id ??
        openAiEndpointId(preset, baseUrl, {
          ...entries.keys,
          ..._providers.roster.map((entry) => entry.id),
        });
    final existing = switch (id == null ? null : entries[id]) {
      final Map<Object?, Object?> value => copyConfigMap(
        value.cast<String, Object?>(),
      ),
      _ => <String, Object?>{},
    };
    final apiKey = draft.apiKey.trim();
    final entry = <String, Object?>{
      ...existing,
      if (id == null)
        'displayName': openAiEndpointDisplayName(
          preset,
          baseUrl,
          entries,
        ),
      if (id == null) 'contextWindow': preset.contextWindow,
      'baseUrl': baseUrl,
      if (apiKey.isEmpty) 'apiKey': null else 'apiKey': apiKey,
    }..removeWhere((_, value) => value == null);
    _config.commit({
      collection.entry(savedId): ConfigEdit<ConfigMap>.set(entry),
    });
    return EndpointSaved(savedId);
  }

  /// Deletes a generic endpoint and reports its effect on the chosen model.
  EndpointDeleteResult deleteEndpoint(String id) {
    final collection = _configKeys.endpoints.collection;
    if (_config.readMap(collection)[id] is! Map) {
      return const EndpointDeleteMissing();
    }
    _config.commit({
      collection.entry(id): const ConfigEdit<ConfigMap>.clear(),
    });
    return EndpointDeleted(
      selectedModelWasRemoved: settings.model?.providerId == id,
    );
  }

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
    await _rosterSub.cancel();
    await _spendSub.cancel();
    await _providerConfig.close();
    await _creditsController.close();
  }

  T _resolve<T>(ConfigKey<T> key) => _config.resolve(key.global);

  void _onConfigChange(ConfigChange change) {
    _configChangesHandled = _configChangesHandled.then((_) {
      _handleConfigChange(change);
      _providerConfig.add(providerConfig);
    });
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

  bool _acceptsModelLaunch(CommandLaunchContext context) =>
      context is ModelPickerLaunchContext &&
      _providers.roster.any((entry) => entry.id == context.providerId);

  Param? _selectModelFlow(Answers soFar, CommandLaunchContext? context) {
    if (soFar.maybe(_modelKey) != null) return null;
    final launch = context as ModelPickerLaunchContext?;
    final scope = launch?.providerId ?? _uiState.current.modelPickerFilter;
    return ChoiceParam<String>.scoped(
      key: _modelKey,
      label: 'Model',
      chips: _modelChips(),
      listing: _modelsUnder,
      initialOptions: _modelsUnderScope(scope, remember: false),
      initialScope: scope,
    );
  }

  List<OptionChip<String>> _modelChips() => [
    const OptionChip(label: 'All'),
    for (final entry in _providers.roster)
      OptionChip(value: entry.id, label: entry.displayName),
  ];

  Stream<List<Option<String>>> _modelsUnder(Object? scope) =>
      _modelsUnderScope(scope, remember: true);

  Stream<List<Option<String>>> _modelsUnderScope(
    Object? scope, {
    required bool remember,
  }) {
    if (remember) _rememberScope(scope as String?);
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
