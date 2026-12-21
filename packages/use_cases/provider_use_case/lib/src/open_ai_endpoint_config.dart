import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// Typed keys shared by every OpenAI-compatible endpoint instance.
@model
final class OpenAiEndpointConfig {
  OpenAiEndpointConfig()
    : collection = ConfigMapCollection(
        id: 'provider.endpoints',
        path: const ['provider', 'endpoints'],
        label: 'OpenAI-compatible endpoints',
        description: 'Independently configured OpenAI-compatible servers.',
      ),
      displayName = ConfigKey<String>(
        id: 'provider.endpoints.entry.display_name',
        path: const ['displayName'],
        codec: ConfigCodecs.strings,
        defaultValue: () => 'Custom endpoint',
        field: const OpaqueField(
          label: 'Endpoint name',
          description: 'Name shown for this provider in the model picker.',
        ),
        effect: ConfigEffect.onCommit,
      ),
      baseUrl = ConfigKey<String>(
        id: 'provider.endpoints.entry.base_url',
        path: const ['baseUrl'],
        codec: ConfigCodecs.strings,
        defaultValue: () => '',
        field: const UrlField(
          label: 'Endpoint URL',
          description:
              'Absolute OpenAI-compatible base URL including its version '
              'segment, e.g. http://localhost:8080/v1.',
        ),
        effect: ConfigEffect.onCommit,
      ),
      apiKey = ConfigKey<String>(
        id: 'provider.endpoints.entry.api_key',
        path: const ['apiKey'],
        codec: ConfigCodecs.strings,
        defaultValue: () => '',
        field: const OpaqueField(
          label: 'API key (optional)',
          description: 'Bearer token for the endpoint, if it wants one.',
          secret: true,
        ),
        effect: ConfigEffect.onCommit,
      ),
      contextWindow = ConfigKey<int>(
        id: 'provider.endpoints.entry.context_window',
        path: const ['contextWindow'],
        codec: ConfigCodecs.integers,
        defaultValue: () => OpenAiEndpointDefinition.defaultContextWindow,
        field: const NumericField(
          label: 'Endpoint context window',
          description:
              'Tokens to assume the endpoint can attend to when it does not '
              'say.',
          min: 1024,
          max: 2097152,
          step: 1024,
        ),
        effect: ConfigEffect.onCommit,
      );

  final ConfigMapCollection collection;
  final ConfigKey<String> displayName;
  final ConfigKey<String> baseUrl;
  final ConfigKey<String> apiKey;
  final ConfigKey<int> contextWindow;

  /// Fields shown when one endpoint instance is edited.
  List<ConfigKeyBase> get fields => [
    displayName,
    baseUrl,
    apiKey,
    contextWindow,
  ];

  /// Decodes a map using the same typed codecs as ordinary config fields.
  Iterable<OpenAiEndpointDefinition> decode(ConfigMap endpoints) sync* {
    for (final MapEntry(key: id, value: raw) in endpoints.entries) {
      if (raw is! Map) continue;
      final entry = raw.cast<String, Object?>();
      T resolve<T>(ConfigKey<T> key) {
        final decoded = key.codec.decode(entry[key.path.single]);
        return decoded == null || key.field.validate(decoded) is Invalid
            ? key.defaultValue()
            : decoded;
      }

      final name = resolve(displayName).trim();
      final definition = OpenAiEndpointDefinition(
        id: id,
        displayName: name.isEmpty ? displayName.defaultValue() : name,
        baseUrl: absoluteEndpointUrl(resolve(baseUrl)),
        apiKey: switch (resolve(apiKey).trim()) {
          '' => null,
          final value => value,
        },
        contextWindow: resolve(contextWindow),
      );
      if (definition.hasValidId) yield definition;
    }
  }
}

Uri? absoluteEndpointUrl(String typed) => switch (Uri.tryParse(typed.trim())) {
  final url? when url.hasScheme && url.host.isNotEmpty => url,
  _ => null,
};
