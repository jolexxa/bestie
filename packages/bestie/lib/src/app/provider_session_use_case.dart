import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show DisposeRuntimeResult, DisposeRuntimeSucceeded;
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';

/// Owns the provider connection shared by a process's conversations.
@useCase
class ProviderSessionUseCase {
  ProviderSessionUseCase({
    required ConfigRepository config,
    required ProviderConfigKeys keys,
    required BuiltInServerConfigKeys serverKeys,
    required BuiltInServerRepository server,
    required ProviderRepository providers,
    required LocalModelsRepository library,
    required String localProviderId,
  }) : _config = config,
       _keys = keys,
       _serverKeys = serverKeys,
       _server = server,
       _library = library,
       _localProviderId = localProviderId,
       _providers = providers;

  final ConfigRepository _config;
  final ProviderConfigKeys _keys;
  final BuiltInServerConfigKeys _serverKeys;
  final BuiltInServerRepository _server;
  final ProviderRepository _providers;
  final LocalModelsRepository _library;
  final String _localProviderId;
  int _generation = 0;

  /// A launch override never becomes a saved setting.
  Future<ProviderStatus> select(String? override) async {
    final generation = ++_generation;
    final settings = _keys.readSettings(_config, modelOverride: override);
    if (!settings.isComplete) {
      return const ProviderStatusUnconfigured();
    }
    final selected = settings.model!;
    if (selected.providerId == _localProviderId) {
      final publication = await _library.prepareIndex();
      if (generation != _generation) {
        return const ProviderStatusUnconfigured();
      }
      if (publication case IndexPublicationFailed(:final reason)) {
        return ProviderStatusFailed(
          failure: ProviderServerFailed(
            'Could not publish the model index. $reason',
          ),
          model: selected,
        );
      }
    }
    _server.configure(_serverKeys.readOptions(_config));
    final endpoints = _config.view(
      edits: openAiEndpointMigration(
        config: _config,
        endpoints: _keys.endpoints,
      ),
    );
    _providers.configureOpenAiEndpoints(_keys.readEndpoints(endpoints));
    if (_providers.settings == settings &&
        _providers.status is ProviderStatusFailed) {
      _providers.reconnect();
    } else {
      _providers.configure(settings);
    }
    return _providers.statusStream.firstWhere(
      (status) =>
          status is ProviderStatusReady || status is ProviderStatusFailed,
    );
  }

  void cancelStartup() {
    ++_generation;
    if (_providers.status is ProviderStatusConnecting) _providers.stop();
  }

  Future<DisposeRuntimeResult> dispose({
    required bool leaveSharedModelRunning,
  }) async {
    ++_generation;
    final result = leaveSharedModelRunning
        ? await _providers.dispose(unload: false)
        : await _providers.dispose();
    if (result is DisposeRuntimeSucceeded) {
      try {
        await _server.dispose();
      } on Object catch (error, stack) {
        Diagnostics.log(
          'shutdown',
          'Server cleanup failed: ${error.runtimeType}\n$stack',
        );
      }
    }
    return result;
  }
}
