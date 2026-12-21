import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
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
  }) : _config = config,
       _keys = keys,
       _serverKeys = serverKeys,
       _server = server,
       _providers = providers;

  final ConfigRepository _config;
  final ProviderConfigKeys _keys;
  final BuiltInServerConfigKeys _serverKeys;
  final BuiltInServerRepository _server;
  final ProviderRepository _providers;

  /// A launch override never becomes a saved setting.
  Future<ProviderStatus> select(String? override) {
    final settings = _keys.readSettings(_config, modelOverride: override);
    if (!settings.isComplete) {
      return Future.value(const ProviderStatusUnconfigured());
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
    if (_providers.status is ProviderStatusConnecting) _providers.stop();
  }

  Future<void> dispose({required bool leaveSharedModelRunning}) async {
    // Disconnect first so other clients can keep using the model.
    if (leaveSharedModelRunning) {
      await _server.dispose();
      await _providers.dispose();
    } else {
      await _providers.dispose();
      await _server.dispose();
    }
  }
}
