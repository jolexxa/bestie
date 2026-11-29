import 'dart:async';

import 'package:clock/clock.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:provider_models_store/provider_models_store.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/src/models/model_list.dart';
import 'package:provider_repository/src/models/provider_roster_entry.dart';
import 'package:provider_repository/src/models/provider_settings.dart';
import 'package:provider_repository/src/models/provider_status.dart';
import 'package:provider_repository/src/state/provider_session/provider_session_data.dart';
import 'package:provider_repository/src/state/provider_session/provider_session_input.dart';
import 'package:provider_repository/src/state/provider_session/provider_session_logic.dart';
import 'package:provider_repository/src/state/provider_session/provider_session_output.dart';
import 'package:rxdart/rxdart.dart';

/// Owns the provider session: which model the app runs, on which of the
/// providers' clients, and whether it is usable right now.
@repository
class ProviderRepository {
  ProviderRepository({
    required List<ProviderClient> clients,
    required ProviderModelsStore modelsStore,
    Clock clock = const Clock(),
    Duration modelsCacheTtl = const Duration(days: 1),
  }) : _clients = clients,
       _modelsStore = modelsStore,
       _clock = clock,
       _modelsCacheTtl = modelsCacheTtl {
    _logic = ProviderSessionLogic(clients: clients)..start();
    _statusController = BehaviorSubject<ProviderStatus>.seeded(_project());
    _binding = _logic.bind()
      ..onState<ProviderSessionState>((_) => _publish())
      ..onOutput<ProviderSessionChanged>((_) => _publish())
      ..onOutput<RuntimeReleased>((released) {
        _reloadsStartingController.add(null);
        unawaited(released.runtime.dispose());
      })
      ..onOutput<ModelReleased>(
        (released) => unawaited(released.model.release()),
      )
      ..onOutput<LoadStarted>(_followLoad);
    _reconfigurations = [
      for (final client in clients)
        client.reconfigured.listen((availability) {
          unawaited(_forgetModelsOf(client.id));
          _modelsConfigChanges[client.id] =
              (_modelsConfigChanges[client.id] ?? 0) + 1;
          _logic.input(
            ClientReconfigured(
              providerId: client.id,
              availability: availability,
            ),
          );
        }),
    ];
  }

  static const _unconfigured = ProviderRejected('No model is chosen.');

  /// The longest a cached model list stands in for a fresh ask.
  static const defaultModelsCacheTtl = Duration(days: 1);

  final List<ProviderClient> _clients;
  final ProviderModelsStore _modelsStore;
  final Clock _clock;
  final Duration _modelsCacheTtl;
  late final ProviderSessionLogic _logic;
  late final LogicBlockBinding<ProviderSessionState> _binding;
  late final BehaviorSubject<ProviderStatus> _statusController;
  late final List<StreamSubscription<ProviderAvailability>> _reconfigurations;
  final _reloadsStartingController = StreamController<void>.broadcast(
    sync: true,
  );
  StreamSubscription<ProviderModelLoadProgress>? _loadProgress;

  /// One ask per provider, shared while it is in flight, so concurrent
  /// listings never ask twice.
  final Map<String, Future<ModelList?>> _refreshes = {};

  /// How many times each provider's config has changed, so an in-flight
  /// ask can tell it was answered under an old one.
  final Map<String, int> _modelsConfigChanges = {};

  ProviderSessionData get _data => _logic.get<ProviderSessionData>();

  /// Stream of [ProviderStatus] snapshots.
  Stream<ProviderStatus> get statusStream => _statusController.stream;

  /// Current [ProviderStatus] snapshot.
  ProviderStatus get status => _statusController.value;

  /// Every provider bestie ships, in listing order.
  List<ProviderRosterEntry> get roster => List.unmodifiable([
    for (final client in _clients)
      ProviderRosterEntry(id: client.id, displayName: client.displayName),
  ]);

  /// The settings the session is running under, if any were given.
  ProviderSettings? get settings => _data.settings;

  /// Emits immediately before a live agent runtime is torn down, so
  /// listeners can detach from it first.
  Stream<void> get reloadsStarting => _reloadsStartingController.stream;

  /// Adopt [settings]; a no-op when nothing changed.
  void configure(ProviderSettings settings) {
    if (settings == _data.settings) return;
    _logic.input(ConfigureProvider(settings));
  }

  /// Retry the current settings.
  void reconnect() => _logic.input(const ReconnectProvider());

  /// Stops running the chosen model and lets it go, until the settings
  /// change or a reconnect.
  void stop() => _logic.input(const StopProvider());

  /// The balance of the account the chosen model runs on.
  Future<CreditsResult> credits() async =>
      switch (_data.clients[_data.settings?.model?.providerId]) {
        final client? => await client.credits(),
        null => const CreditsFailed(_unconfigured),
      };

  /// Every model every provider lists, in provider order. Models of a
  /// provider that is not set up are listed without access.
  Future<ModelList> models() async {
    final listings = await Future.wait([
      for (final client in _clients) _modelsOf(client),
    ]);
    return ModelList(
      models: [for (final listing in listings) ...listing.models],
      failures: [for (final listing in listings) ...listing.failures],
    );
  }

  /// Every model every provider lists.
  Stream<ModelList> modelsStream() => Rx.combineLatest(
    [for (final client in _clients) _listingsOf(client)],
    (listings) => ModelList(
      models: [for (final listing in listings) ...listing.models],
      failures: [for (final listing in listings) ...listing.failures],
    ),
  );

  /// The provider's list as it becomes known: the cached one first,
  /// however stale, then the answer of a fresh ask.
  Stream<ModelList> _listingsOf(ProviderClient client) async* {
    final cached = await _modelsStore.read(client.id);
    if (cached case StoreLoaded(:final value)) {
      yield _listedModelsOf(client, value.models);
      if (value.freshFor(_modelsCacheTtl, _clock.now())) return;
    } else {
      // An empty place in the opening listing, so a provider with no
      // cache does not hold it up.
      yield const ModelList(models: [], failures: []);
    }
    final listed = await _refreshModelsOf(client);
    // A dropped ask leaves the cached list; a failed one does too when
    // there is a list to leave.
    if (listed == null ||
        (listed.failures.isNotEmpty && cached is StoreLoaded)) {
      return;
    }
    yield listed;
  }

  /// Lets go of the running model and closes every stream.
  Future<void> dispose() async {
    final runtime = _data.runtime;
    final loaded = _data.loaded;
    for (final reconfiguration in _reconfigurations) {
      await reconfiguration.cancel();
    }
    await _loadProgress?.cancel();
    _binding.dispose();
    _logic
      ..stop()
      ..dispose();
    await runtime?.dispose();
    await loaded?.release();
    await _statusController.close();
    await _reloadsStartingController.close();
  }

  /// One provider's list.
  Future<ModelList> _modelsOf(ProviderClient client) async {
    final cached = await _modelsStore.read(client.id);
    if (cached case StoreLoaded(
      :final value,
    ) when value.freshFor(_modelsCacheTtl, _clock.now())) {
      return _listedModelsOf(client, value.models);
    }
    final fresh = await _refreshModelsOf(client);
    return switch (fresh) {
      final listed? => listed,
      _ =>
        cached is StoreLoaded<ProviderModelsEntry>
            ? _listedModelsOf(client, cached.value.models)
            : const ModelList(models: [], failures: []),
    };
  }

  /// One provider's list, straight from the provider.
  Future<ModelList?> _refreshModelsOf(ProviderClient client) {
    final refreshing = _refreshes[client.id];
    if (refreshing != null) return refreshing;
    final configChanges = _modelsConfigChanges[client.id] ?? 0;
    final asking = _askModelsOf(client, configChanges);
    _refreshes[client.id] = asking;
    return asking.whenComplete(() => _refreshes.remove(client.id));
  }

  Future<ModelList?> _askModelsOf(
    ProviderClient client,
    int configChanges,
  ) async {
    final answer = await client.models();
    if (configChanges != (_modelsConfigChanges[client.id] ?? 0)) {
      // The answer arrived under config nobody holds any more.
      return null;
    }
    return switch (answer) {
      ProviderModelsFailed(:final failure) => ModelList(
        models: const [],
        failures: [failure],
      ),
      ProviderModelsListed(:final models) => _rememberModelsOf(
        client,
        models,
      ),
    };
  }

  /// Caches the fresh answer and returns the list it stands for.
  ModelList _rememberModelsOf(
    ProviderClient client,
    List<ProviderModelInfo> models,
  ) {
    unawaited(
      _modelsStore.write(
        client.id,
        ProviderModelsEntry(fetchedAt: _clock.now(), models: models),
      ),
    );
    return _listedModelsOf(client, models);
  }

  ModelList _listedModelsOf(
    ProviderClient client,
    List<ProviderModelInfo> models,
  ) => ModelList(
    models: [
      for (final model in models)
        ListedModel(
          ref: ProviderModelRef(providerId: client.id, modelId: model.id),
          model: model,
          providerName: client.displayName,
          hasAccess: _data.availability[client.id] is ProviderReady,
        ),
    ],
    failures: const [],
  );

  /// Drops the provider's cached list, when its config changes under it.
  Future<void> _forgetModelsOf(String providerId) async =>
      _modelsStore.remove(providerId);

  void _followLoad(LoadStarted started) {
    unawaited(_loadProgress?.cancel());
    _loadProgress = started.progress.listen(
      (progress) => _logic.input(
        LoadProgressed(attempt: started.attempt, progress: progress),
      ),
    );
  }

  ProviderStatus _project() => ProviderStatus.fromState(_logic.value, _data);

  void _publish() => _statusController.add(_project());
}
