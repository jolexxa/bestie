import 'package:config_repository/config_repository.dart';
import 'package:provider_use_case/src/open_ai_endpoint_config.dart';
import 'package:provider_use_case/src/open_ai_endpoint_preset.dart';

/// Moves the two original generic-provider settings into endpoint instances.
ConfigEdits openAiEndpointMigration({
  required ConfigView config,
  required OpenAiEndpointConfig endpoints,
}) {
  final edits = <ConfigAddressBase, ConfigEditBase>{};
  final existing = config.readMap(endpoints.collection);

  void migrate({
    required ConfigKey<ConfigMap> legacy,
    required OpenAiEndpointPreset preset,
    required List<ConfigKeyBase> fields,
  }) {
    final address = legacy.global;
    final source = config.resolve(address);
    if (source.isEmpty) return;
    final target = switch (existing[preset.id]) {
      final ConfigMap current => copyConfigMap(current),
      _ => preset.entry(),
    };
    for (final field in fields) {
      final decoded = field.decode(source[field.path.single]);
      if (decoded != null) {
        target[field.path.single] = field.encode(decoded);
      }
    }
    edits[endpoints.collection.entry(preset.id)] = ConfigEdit.set(target);
    edits[address] = const ConfigEdit<ConfigMap>.clear();
  }

  migrate(
    legacy: _custom,
    preset: OpenAiEndpointPreset.custom,
    fields: [endpoints.baseUrl, endpoints.apiKey, endpoints.contextWindow],
  );
  migrate(
    legacy: _neuralWatt,
    preset: OpenAiEndpointPreset.neuralWatt,
    fields: [endpoints.apiKey],
  );
  return edits;
}

const legacyOpenAiEndpointKeyIds = {
  'provider.custom.base_url',
  'provider.custom.api_key',
  'provider.custom.context_window',
  'provider.neuralwatt.api_key',
};

/// Applies only legacy fields that changed, leaving other endpoint fields
/// alone while the original configuration UI still exists.
ConfigEdits openAiEndpointLegacyEdits({
  required ConfigChange change,
  required ConfigView config,
  required OpenAiEndpointConfig endpoints,
}) {
  final edits = <ConfigAddressBase, ConfigEditBase>{};
  for (final field in _legacyFields(endpoints)) {
    if (!change.keyIds.contains(field.legacy.id)) continue;
    final source = field.legacy.global;
    if (!config.definesBase(source)) continue;
    final target = field.target.at(
      endpoints.collection.scopeOf(field.providerId),
    );
    edits[target] = SetConfigValue<Object?>(
      field.target.encode(config.resolveBase(source)),
    );
    edits[source] = const ConfigEditBase.clear();
  }
  return edits;
}

List<
  ({
    String providerId,
    ConfigKey<Object?> legacy,
    ConfigKey<Object?> target,
  })
>
_legacyFields(OpenAiEndpointConfig endpoints) => [
  (
    providerId: 'custom',
    legacy: _customBaseUrl,
    target: endpoints.baseUrl,
  ),
  (
    providerId: 'custom',
    legacy: _customApiKey,
    target: endpoints.apiKey,
  ),
  (
    providerId: 'custom',
    legacy: _customContextWindow,
    target: endpoints.contextWindow,
  ),
  (
    providerId: 'neuralwatt',
    legacy: _neuralWattApiKey,
    target: endpoints.apiKey,
  ),
];

final ConfigKey<String> _customBaseUrl = _legacyScalar<String>(
  'provider.custom.base_url',
  const ['provider', 'custom', 'baseUrl'],
  ConfigCodecs.strings,
  '',
);
final ConfigKey<String> _customApiKey = _legacyScalar<String>(
  'provider.custom.api_key',
  const ['provider', 'custom', 'apiKey'],
  ConfigCodecs.strings,
  '',
);
final ConfigKey<int> _customContextWindow = _legacyScalar<int>(
  'provider.custom.context_window',
  const ['provider', 'custom', 'contextWindow'],
  ConfigCodecs.integers,
  32768,
);
final ConfigKey<String> _neuralWattApiKey = _legacyScalar<String>(
  'provider.neuralwatt.api_key',
  const ['provider', 'neuralwatt', 'apiKey'],
  ConfigCodecs.strings,
  '',
);

ConfigKey<T> _legacyScalar<T>(
  String id,
  ConfigPath path,
  ConfigCodec<T> codec,
  T defaultValue,
) => ConfigKey<T>(
  id: id,
  path: path,
  codec: codec,
  defaultValue: () => defaultValue,
  field: OpaqueField<T>(label: id, description: id),
);

final _custom = ConfigKey<ConfigMap>(
  id: 'provider.custom',
  path: const ['provider', 'custom'],
  codec: ConfigCodecs.maps,
  defaultValue: () => <String, Object?>{},
  field: const MapField(label: 'Legacy custom', description: 'Legacy custom.'),
);

final _neuralWatt = ConfigKey<ConfigMap>(
  id: 'provider.neuralwatt',
  path: const ['provider', 'neuralwatt'],
  codec: ConfigCodecs.maps,
  defaultValue: () => <String, Object?>{},
  field: const MapField(
    label: 'Legacy NeuralWatt',
    description: 'Legacy NeuralWatt.',
  ),
);
