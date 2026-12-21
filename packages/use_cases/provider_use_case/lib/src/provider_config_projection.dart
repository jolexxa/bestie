import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/src/models/provider_config_entry.dart';
import 'package:provider_use_case/src/open_ai_endpoint_config.dart';

/// Projects live providers and persisted generic metadata without secrets.
@model
final class ProviderConfigProjection {
  const ProviderConfigProjection({required this.endpoints});

  final OpenAiEndpointConfig endpoints;

  ProviderConfigSnapshot call(
    List<ProviderRosterEntry> roster,
    ConfigMap endpointEntries, {
    String? selectedProviderId,
  }) {
    final definitions = {
      for (final definition in endpoints.decode(endpointEntries))
        definition.id: definition,
    };
    return ProviderConfigSnapshot(
      List.unmodifiable([
        for (final provider in roster)
          ProviderConfigEntry(
            id: provider.id,
            displayName: provider.displayName,
            kind: _kind(provider.id),
            availability: provider.availability,
            baseUrl: definitions[provider.id]?.baseUrl,
            hasApiKey: definitions[provider.id]?.apiKey != null,
          ),
      ]),
      selectedProviderId: selectedProviderId,
    );
  }

  static ProviderEditorKind _kind(String id) => switch (id) {
    'local' => ProviderEditorKind.local,
    'openrouter' => ProviderEditorKind.openRouter,
    'fireworks' => ProviderEditorKind.fireworks,
    _ => ProviderEditorKind.genericEndpoint,
  };
}
