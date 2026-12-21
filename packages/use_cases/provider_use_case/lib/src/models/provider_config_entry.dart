import 'package:command_protocol/command_protocol.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:provider_protocol/provider_protocol.dart';

import 'package:provider_use_case/src/models/model_picker_launch_context.dart';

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
final class ProviderConfigEntry
    with ProviderConfigEntryMappable
    implements ConfigCollectionEntry {
  const ProviderConfigEntry({
    required this.id,
    required this.displayName,
    required this.kind,
    required this.availability,
    this.baseUrl,
    this.hasApiKey = false,
  });

  @override
  final String id;
  @override
  final String displayName;
  final ProviderEditorKind kind;
  final ProviderAvailability availability;
  final Uri? baseUrl;
  final bool hasApiKey;

  @override
  bool get editable => kind == ProviderEditorKind.genericEndpoint;

  @override
  String get subtitle =>
      editable ? '$statusLabel · ${baseUrl ?? 'No URL'}' : statusLabel;

  @override
  ConfigEntryCommand get command => kind == ProviderEditorKind.local
      ? const ConfigEntryCommand(
          'Local models',
          'Manage installed models',
          CommandOpenRequest('models.installed'),
        )
      : ConfigEntryCommand(
          'Choose model',
          'Open this provider in Select model',
          CommandOpenRequest(
            ModelPickerLaunchContext.commandId,
            launchContext: ModelPickerLaunchContext(id),
          ),
        );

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
final class ProviderConfigSnapshot
    with ProviderConfigSnapshotMappable
    implements ConfigCollectionRoster {
  const ProviderConfigSnapshot(this.entries, {this.selectedProviderId});

  @override
  final List<ProviderConfigEntry> entries;
  final String? selectedProviderId;

  @override
  String? deletionWarning(String id) => selectedProviderId == id
      ? 'Chat will stop until another model is selected'
      : null;

  @override
  ProviderConfigEntry? entry(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }
}
