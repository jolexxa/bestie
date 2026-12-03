import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:openai_endpoint_client/openai_endpoint_client.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/src/provider_repository.dart';

/// Constructs generic OpenAI-compatible clients for the endpoint registry.
@PartOf(ProviderRepository)
class OpenAiEndpointClientFactory {
  OpenAiEndpointClientFactory({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  ProviderClient create(OpenAiEndpointDefinition definition) {
    final client = OpenAiEndpointClient(
      client: _client,
      id: definition.id,
      displayName: definition.displayName,
    );
    configure(client, definition);
    return client;
  }

  void configure(
    ProviderClient client,
    OpenAiEndpointDefinition definition,
  ) {
    if (client is! OpenAiEndpointClient) return;
    client
      ..displayName = definition.displayName
      ..configure(
        OpenAiEndpointSettings(
          baseUrl: definition.baseUrl,
          apiKey: definition.apiKey,
          contextWindow: definition.contextWindow,
        ),
      );
  }

  Future<void> dispose(ProviderClient client) async {
    if (client is OpenAiEndpointClient) await client.dispose();
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
