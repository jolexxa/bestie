import 'dart:async';
import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:neuralwatt_client/src/neuralwatt_settings.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// Neuralwatt's OpenAI-compatible chat models and their published limits.
@dataSource
class NeuralwattClient implements ProviderClient {
  NeuralwattClient({required http.Client client, Uri? baseUrl})
    : _client = client,
      baseUrl = baseUrl ?? Uri.parse('https://api.neuralwatt.com/v1');

  /// Where Neuralwatt serves model discovery and chat completions.
  final Uri baseUrl;

  static const _noKey = ProviderAuthFailed(
    'No Neuralwatt API key configured.',
  );
  static const _unexpectedShape = 'expected a "data" list of models with ids.';

  final http.Client _client;
  final _reconfigured = StreamController<ProviderAvailability>.broadcast();
  NeuralwattSettings _settings = NeuralwattSettings.unset;

  @override
  String get id => 'neuralwatt';

  @override
  String get displayName => 'Neuralwatt';

  @override
  ProviderAvailability get availability =>
      _settings.isSet ? const ProviderReady() : const ProviderNotSetUp(_noKey);

  @override
  Stream<ProviderAvailability> get reconfigured => _reconfigured.stream;

  /// Reaches Neuralwatt with [settings] from now on.
  void configure(NeuralwattSettings settings) {
    if (settings == _settings) return;
    _settings = settings;
    _reconfigured.add(availability);
  }

  @override
  Future<CreditsResult> credits() async => const CreditsUnsupported();

  @override
  ProviderModelLoad load(ProviderModelLoadRequest request) =>
      ProviderModelLoad.settled(
        _settings.isSet
            ? ProviderModelLoaded(
                HostedProviderModel(
                  runtime: CompletionAgentRuntime.perAgentWindow(
                    client: OpenAiCompletionClient(
                      baseUrl: baseUrl,
                      apiKey: _settings.apiKey,
                      clientFactory: http.Client.new,
                    ),
                    options: AgentRuntimeOptions(
                      modelId: request.modelId,
                      contextWindow: request.contextWindow,
                      maxAgents: request.maxAgents,
                    ),
                  ),
                  contextWindow: request.contextWindow,
                  maxAgents: request.maxAgents,
                ),
              )
            : const ProviderModelLoadFailed(_noKey),
      );

  @override
  Future<ProviderModelsResult> models() async {
    if (!_settings.isSet) return const ProviderModelsListed([]);
    final http.Response response;
    try {
      response = await _client.get(
        _modelsUrl,
        headers: {'Authorization': 'Bearer ${_settings.apiKey}'},
      );
    } on http.ClientException catch (error) {
      return ProviderModelsFailed(ProviderUnreachable(error.message));
    }
    if (response.statusCode != 200) {
      return ProviderModelsFailed(
        ProviderFailure.forStatus(
          response.statusCode,
          'HTTP ${response.statusCode} listing Neuralwatt models.',
        ),
      );
    }
    final Object? document;
    try {
      document = jsonDecode(response.body);
    } on FormatException catch (error) {
      return ProviderModelsFailed(_malformed(error.message));
    }
    final models = _parseModels(document);
    return models == null
        ? ProviderModelsFailed(_malformed(_unexpectedShape))
        : ProviderModelsListed(models);
  }

  Uri get _modelsUrl => baseUrl.replace(
    path: '${baseUrl.path.replaceAll(RegExp(r'/+$'), '')}/models',
  );

  static ProviderFailure _malformed(String detail) =>
      ProviderResponseMalformed('Unreadable Neuralwatt model list: $detail');

  static List<ProviderModelInfo>? _parseModels(Object? document) {
    if (document is! Map<String, Object?>) return null;
    final entries = document['data'];
    if (entries is! List<Object?>) return null;
    final models = <ProviderModelInfo>[];
    for (final entry in entries) {
      if (entry is! Map<String, Object?>) return null;
      final id = entry['id'];
      if (id is! String) return null;
      if (!_outputsText(entry['architecture'])) continue;
      final metadata = entry['metadata'];
      final facts = metadata is Map<String, Object?> ? metadata : null;
      models.add(
        ProviderModelInfo(
          id: id,
          name: _displayName(facts) ?? id,
          contextLength: _contextLength(entry, facts),
          supportsTools: _capability(facts, 'tools'),
          reasoning: _reasoning(facts),
          promptPricePerToken: _price(facts, 'input_per_million'),
          completionPricePerToken: _price(facts, 'output_per_million'),
        ),
      );
    }
    return models;
  }

  static bool _outputsText(Object? architecture) =>
      architecture is! Map<String, Object?> ||
      switch (architecture['output_modalities']) {
        final List<Object?> modalities => modalities.contains('text'),
        _ => true,
      };

  static String? _displayName(Map<String, Object?>? metadata) =>
      switch (metadata?['display_name']) {
        final String name when name.isNotEmpty => name,
        _ => null,
      };

  static int? _contextLength(
    Map<String, Object?> entry,
    Map<String, Object?>? metadata,
  ) {
    final declared = switch (metadata?['limits']) {
      final Map<String, Object?> limits =>
        limits['max_context_length'] ?? entry['max_model_len'],
      _ => entry['max_model_len'],
    };
    return declared is num ? declared.toInt() : null;
  }

  static bool _capability(Map<String, Object?>? metadata, String name) =>
      switch (metadata?['capabilities']) {
        final Map<String, Object?> capabilities => capabilities[name] == true,
        _ => false,
      };

  static double? _price(Map<String, Object?>? metadata, String name) =>
      switch (metadata?['pricing']) {
        final Map<String, Object?> pricing => switch (pricing[name]) {
          final num price => price / 1000000,
          _ => null,
        },
        _ => null,
      };

  static ProviderReasoning? _reasoning(Map<String, Object?>? metadata) {
    if (!_capability(metadata, 'reasoning')) return null;
    final reasoning = switch (metadata?['reasoning']) {
      final Map<String, Object?> value => value,
      _ => null,
    };
    if (reasoning == null) return const ProviderReasoningToggle();
    final mandatory = reasoning['mandatory'] == true;
    final efforts = switch (reasoning['supported_efforts']) {
      final List<Object?> values => [
        for (final value in values.reversed)
          if (value is String && value != 'none') value,
      ],
      _ => const <String>[],
    };
    final canDisable =
        !mandatory ||
        switch (reasoning['supported_efforts']) {
          final List<Object?> values => values.contains('none'),
          _ => false,
        };
    if (efforts.isNotEmpty) {
      return ProviderReasoningEfforts(
        efforts: efforts,
        canDisable: canDisable,
        defaultEffort: switch (reasoning['default_effort']) {
          'none' => null,
          final String effort => effort,
          _ => null,
        },
      );
    }
    return canDisable
        ? ProviderReasoningToggle(
            enabledByDefault: reasoning['default_enabled'] == true,
          )
        : const ProviderReasoningFixed();
  }
}
