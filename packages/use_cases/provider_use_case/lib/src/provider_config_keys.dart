import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/src/open_ai_endpoint_config.dart';
import 'package:provider_use_case/src/open_ai_endpoint_preset.dart';

/// The model a fresh install talks to until the user picks another.
const String defaultProviderModel = 'openrouter:openai/gpt-4o-mini';

const int defaultProviderMaxAgents = 3;

/// The settings the session runs under whichever provider is chosen.
@model
final class ProviderConfigKeys {
  ProviderConfigKeys({
    required this.model,
    required this.maxAgents,
    OpenAiEndpointConfig? endpoints,
  }) : endpoints = endpoints ?? OpenAiEndpointConfig();

  factory ProviderConfigKeys.defaults() => ProviderConfigKeys(
    model: ConfigKey<String>(
      id: 'provider.model',
      path: const ['provider', 'model'],
      codec: ConfigCodecs.strings,
      defaultValue: () => defaultProviderModel,
      field: const OpaqueField(
        label: 'Model',
        description:
            'Provider-qualified model id, e.g. '
            'openrouter:openai/gpt-4o-mini. Pick one from the palette '
            'with "Select model".',
      ),
      effect: ConfigEffect.onCommit,
    ),
    maxAgents: ConfigKey<int>(
      id: 'provider.max_agents',
      path: const ['provider', 'maxAgents'],
      codec: ConfigCodecs.integers,
      defaultValue: () => defaultProviderMaxAgents,
      field: const NumericField(
        label: 'Max Agents',
        description: 'How many agents may run at once, including the primary.',
        min: 1,
        max: 8,
        step: 1,
      ),
      effect: ConfigEffect.onCommit,
    ),
  );

  final ConfigKey<String> model;
  final ConfigKey<int> maxAgents;
  final OpenAiEndpointConfig endpoints;

  ConfigCollectionSection accounts({
    required ConfigAddress<String> openRouter,
    required ConfigAddress<String> fireworks,
  }) => ConfigCollectionSection(
    heading: 'Providers',
    collection: endpoints.collection,
    entryLabel: 'endpoint',
    addLabel: 'Add OpenAI-compatible endpoint',
    addDescription: 'URL and optional API key',
    fields: [endpoints.baseUrl, endpoints.apiKey],
    fixedFields: {
      'openrouter': [openRouter],
      'fireworks': [fireworks],
    },
    presets: [
      for (final preset in openAiEndpointPresets)
        ConfigCreationPreset(
          id: preset.id,
          label: preset.displayName,
          description: preset.baseUrl ?? 'Custom OpenAI-compatible server',
          initialField: preset.baseUrl == null
              ? endpoints.baseUrl
              : endpoints.apiKey,
        ),
    ],
  );

  /// Keys the provider settings are built from.
  Iterable<ConfigKeyBase> get settingsKeys => [model, maxAgents];

  ProviderSettings readSettings(ConfigView config, {String? modelOverride}) =>
      ProviderSettings(
        model: ProviderModelRef.parse(
          modelOverride ?? config.resolve(model.global),
        ),
        maxAgents: config.resolve(maxAgents.global),
      );

  List<OpenAiEndpointDefinition> readEndpoints(ConfigView config) => endpoints
      .decode(config.readMap(endpoints.collection))
      .toList(growable: false);
}
