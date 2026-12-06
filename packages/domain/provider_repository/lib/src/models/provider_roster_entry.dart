import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:provider_protocol/provider_protocol.dart';

part 'provider_roster_entry.mapper.dart';

/// One provider available to model pickers and provider configuration.
@immutable
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class ProviderRosterEntry with ProviderRosterEntryMappable {
  const ProviderRosterEntry({
    required this.id,
    required this.displayName,
    required this.availability,
  });

  /// Stable identifier, e.g. `openrouter`.
  final String id;

  final String displayName;

  /// Whether the provider has its required configuration, not whether a
  /// network request has succeeded.
  final ProviderAvailability availability;
}
