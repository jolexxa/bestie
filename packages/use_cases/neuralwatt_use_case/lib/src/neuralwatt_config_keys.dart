import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';

/// What the user gives us to reach Neuralwatt, kept under
/// `provider.neuralwatt`.
@model
final class NeuralwattConfigKeys {
  const NeuralwattConfigKeys({required this.apiKey});

  factory NeuralwattConfigKeys.defaults() => NeuralwattConfigKeys(
    apiKey: ConfigKey<String>(
      id: 'provider.neuralwatt.api_key',
      path: const ['provider', 'neuralwatt', 'apiKey'],
      codec: ConfigCodecs.strings,
      defaultValue: () => '',
      field: const OpaqueField(
        label: 'Neuralwatt API key',
        description: 'Your Neuralwatt key. Bestie reconnects when it changes.',
        secret: true,
      ),
      effect: ConfigEffect.onCommit,
    ),
  );

  final ConfigKey<String> apiKey;

  /// Keys the settings are built from.
  Iterable<ConfigKeyBase> get settingsKeys => [apiKey];
}
