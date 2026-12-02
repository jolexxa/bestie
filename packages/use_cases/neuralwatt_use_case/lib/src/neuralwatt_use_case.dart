import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:neuralwatt_client/neuralwatt_client.dart';
import 'package:neuralwatt_repository/neuralwatt_repository.dart';
import 'package:neuralwatt_use_case/src/neuralwatt_config_keys.dart';

/// Keeps Neuralwatt configured the way the user set it up.
@useCase
class NeuralwattUseCase implements CommandContribution {
  NeuralwattUseCase({
    required ConfigRepository config,
    required NeuralwattConfigKeys configKeys,
    required NeuralwattRepository repository,
  }) : _config = config,
       _configKeys = configKeys,
       _repository = repository {
    _repository.configure(settings);
    _configSub = _config.changes.listen(_onConfigChange);
  }

  @override
  List<Command> get commands => const [];

  final ConfigRepository _config;
  final NeuralwattConfigKeys _configKeys;
  final NeuralwattRepository _repository;
  late final StreamSubscription<ConfigChange> _configSub;

  late final Set<String> _settingsKeyIds = {
    for (final key in _configKeys.settingsKeys) key.id,
  };

  /// The settings as configured right now.
  NeuralwattSettings get settings => NeuralwattSettings(
    apiKey: _config.resolve(_configKeys.apiKey.global).trim(),
  );

  Future<void> dispose() => _configSub.cancel();

  void _onConfigChange(ConfigChange change) {
    if (!change.keyIds.any(_settingsKeyIds.contains)) return;
    _repository.configure(settings);
  }
}
