import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/src/open_ai_endpoint_client_factory.dart';
import 'package:provider_repository/src/provider_repository.dart';

/// OpenAI-compatible clients owned by the provider repository.
@PartOf(ProviderRepository)
final class OpenAiEndpointRegistry {
  OpenAiEndpointRegistry({
    required OpenAiEndpointClientFactory factory,
    required void Function(ProviderClient client) onAdded,
    required void Function(String providerId) onRemoved,
  }) : _factory = factory,
       _onAdded = onAdded,
       _onRemoved = onRemoved;

  final OpenAiEndpointClientFactory _factory;
  final void Function(ProviderClient client) _onAdded;
  final void Function(String providerId) _onRemoved;
  final Map<String, ProviderClient> _clients = {};
  final Map<String, OpenAiEndpointDefinition> _definitions = {};

  void configure(Iterable<OpenAiEndpointDefinition> definitions) {
    final desired = <String, OpenAiEndpointDefinition>{};
    for (final definition in definitions) {
      desired.putIfAbsent(definition.id, () => definition);
    }

    for (final id in _clients.keys.toList()) {
      if (desired.containsKey(id)) continue;
      final client = _clients.remove(id)!;
      _definitions.remove(id);
      _onRemoved(id);
      unawaited(_factory.dispose(client));
    }

    for (final entry in desired.entries) {
      final existing = _clients[entry.key];
      if (existing == null) {
        final client = _factory.create(entry.value);
        _clients[entry.key] = client;
        _definitions[entry.key] = entry.value;
        _onAdded(client);
      } else if (_definitions[entry.key] != entry.value) {
        _factory.configure(existing, entry.value);
        _definitions[entry.key] = entry.value;
      }
    }
  }

  Future<void> dispose() async {
    for (final client in _clients.values) {
      await _factory.dispose(client);
    }
    _clients.clear();
    _definitions.clear();
  }
}
