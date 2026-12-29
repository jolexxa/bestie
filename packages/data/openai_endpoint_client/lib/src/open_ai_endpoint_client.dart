import 'dart:async';
import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:openai_endpoint_client/src/open_ai_endpoint_settings.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// An OpenAI-compatible server the user pointed bestie at: it lists models
/// from `GET /models` and serves completions from the same base URL. It
/// lists nothing until it has an address.
@dataSource
class OpenAiEndpointClient implements ProviderClient {
  OpenAiEndpointClient({
    required http.Client client,
    this.id = 'custom',
    String displayName = 'Custom endpoint',
  }) : _client = client,
       _displayName = displayName;

  static const _noUrl = ProviderRejected('Custom endpoint URL is not set.');

  final http.Client _client;
  String _displayName;
  final _reconfigured = StreamController<ProviderAvailability>.broadcast();
  OpenAiEndpointSettings _settings = OpenAiEndpointSettings.unset;

  @override
  final String id;

  @override
  String get displayName => _displayName;

  /// Changes the palette label without replacing the connection.
  set displayName(String value) {
    if (_reconfigured.isClosed || _displayName == value) return;
    _displayName = value;
    _reconfigured.add(availability);
  }

  @override
  ProviderAvailability get availability =>
      _settings.isSet ? const ProviderReady() : const ProviderNotSetUp(_noUrl);

  @override
  Stream<ProviderAvailability> get reconfigured => _reconfigured.stream;

  /// Reaches the server at [settings] from now on.
  void configure(OpenAiEndpointSettings settings) {
    if (_reconfigured.isClosed || settings == _settings) return;
    _settings = settings;
    _reconfigured.add(availability);
  }

  /// Stops reporting configuration changes.
  Future<void> dispose() => _reconfigured.close();

  @override
  Future<CreditsResult> credits() async => const CreditsUnsupported();

  @override
  ProviderModelLoad load(ProviderModelLoadRequest request) =>
      ProviderModelLoad.settled(switch (_settings.baseUrl) {
        null => const ProviderModelLoadFailed(_noUrl),
        final baseUrl => ProviderModelLoaded(
          HostedProviderModel(
            runtime: CompletionAgentRuntime.perAgentWindow(
              planner: const SubmissionPlanner.unmeasured(),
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
        ),
      });

  @override
  Future<ProviderModelsResult> models() async {
    final baseUrl = _settings.baseUrl;
    if (baseUrl == null) return const ProviderModelsListed([]);
    final http.Response response;
    try {
      response = await _client.get(
        _modelsUrl(baseUrl),
        headers: {'Authorization': ?_bearer},
      );
    } on http.ClientException catch (error) {
      return ProviderModelsFailed(
        ProviderUnreachable(error.message),
      );
    }
    if (response.statusCode != 200) {
      return ProviderModelsFailed(_failureForStatus(response));
    }
    final Object? document;
    try {
      document = jsonDecode(response.body);
    } on FormatException catch (error) {
      return ProviderModelsFailed(_malformed(error.message));
    }
    final models = _parseModels(document, _settings.contextWindow);
    return models == null
        ? ProviderModelsFailed(_malformed(_unexpectedShape))
        : ProviderModelsListed(models);
  }

  String? get _bearer => switch (_settings.apiKey) {
    null => null,
    final apiKey => 'Bearer $apiKey',
  };

  static Uri _modelsUrl(Uri baseUrl) => baseUrl.replace(
    path: '${baseUrl.path.replaceAll(RegExp(r'/+$'), '')}/models',
  );

  static const _unexpectedShape = 'expected a "data" list of models with ids.';

  /// Null unless the body is `{"data": [{"id": ...}, ...]}`.
  static List<ProviderModelInfo>? _parseModels(
    Object? document,
    int fallbackContextWindow,
  ) {
    if (document is! Map<String, Object?>) return null;
    final entries = document['data'];
    if (entries is! List<Object?>) return null;
    final models = <ProviderModelInfo>[];
    for (final entry in entries) {
      if (entry is! Map<String, Object?>) return null;
      final id = entry['id'];
      if (id is! String) return null;
      final metadata = _object(entry['metadata']);
      models.add(
        ProviderModelInfo(
          id: id,
          name: _catalogName(entry, metadata) ?? id,
          contextLength:
              _contextLength(entry, metadata) ?? fallbackContextWindow,
          supportsTools: _capability(metadata, 'tools') ?? true,
          reasoning: _reasoning(metadata),
          promptPricePerToken: _price(metadata, 'input_per_million'),
          completionPricePerToken: _price(metadata, 'output_per_million'),
        ),
      );
    }
    return models;
  }

  /// llama.cpp reports training context; gateways use their own catalog
  /// fields. Anything absent gets the window the user said to assume.
  static int? _contextLength(
    Map<String, Object?> entry,
    Map<String, Object?>? metadata,
  ) {
    final declared =
        _object(metadata?['limits'])?['max_context_length'] ??
        _object(entry['meta'])?['n_ctx_train'] ??
        entry['max_model_len'] ??
        entry['context_length'];
    return declared is num ? declared.toInt() : null;
  }

  static Map<String, Object?>? _object(Object? value) =>
      value is Map<String, Object?> ? value : null;

  static String? _catalogName(
    Map<String, Object?> entry,
    Map<String, Object?>? metadata,
  ) => switch (entry['name'] ?? metadata?['display_name']) {
    final String name when name.trim().isNotEmpty => name.trim(),
    _ => null,
  };

  static bool? _capability(Map<String, Object?>? metadata, String name) {
    final capabilities = _object(metadata?['capabilities']);
    if (capabilities == null || !capabilities.containsKey(name)) return null;
    return capabilities[name] == true;
  }

  static double? _price(Map<String, Object?>? metadata, String name) =>
      switch (_object(metadata?['pricing'])?[name]) {
        final num price => price / 1000000,
        _ => null,
      };

  static ProviderReasoning? _reasoning(Map<String, Object?>? metadata) {
    if (_capability(metadata, 'reasoning') != true) return null;
    final reasoning = _object(metadata?['reasoning']);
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

  static ProviderFailure _failureForStatus(http.Response response) =>
      ProviderFailure.forStatus(
        response.statusCode,
        'HTTP ${response.statusCode} listing models.',
      );

  static ProviderFailure _malformed(String detail) =>
      ProviderResponseMalformed('Unreadable model list: $detail');
}
