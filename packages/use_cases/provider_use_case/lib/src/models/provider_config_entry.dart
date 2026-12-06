import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:provider_protocol/provider_protocol.dart';

part 'provider_config_entry.mapper.dart';

/// The editor a provider uses in the configuration UI.
@model
@MappableEnum()
enum ProviderEditorKind { local, openRouter, fireworks, genericEndpoint }

/// Safe provider configuration shown by the editor. Credentials are absent.
@immutable
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class ProviderConfigEntry with ProviderConfigEntryMappable {
  const ProviderConfigEntry({
    required this.id,
    required this.displayName,
    required this.kind,
    required this.availability,
    this.baseUrl,
    this.hasApiKey = false,
  });

  final String id;
  final String displayName;
  final ProviderEditorKind kind;
  final ProviderAvailability availability;
  final Uri? baseUrl;
  final bool hasApiKey;

  bool get configured => availability is ProviderReady;

  String get statusLabel => switch (kind) {
    ProviderEditorKind.local => 'Local models',
    ProviderEditorKind.genericEndpoint =>
      configured ? 'Configured' : 'URL needed',
    _ => configured ? 'Configured' : 'API key needed',
  };
}

/// The providers and their current configuration, without any secrets.
@immutable
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class ProviderConfigSnapshot with ProviderConfigSnapshotMappable {
  const ProviderConfigSnapshot(this.entries, {this.selectedProviderId});

  final List<ProviderConfigEntry> entries;
  final String? selectedProviderId;

  ProviderConfigEntry? entry(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }
}
