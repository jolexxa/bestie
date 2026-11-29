import 'package:intentions/intentions.dart';

/// One provider bestie ships, as the model picker scopes by it.
@model
final class ProviderRosterEntry {
  const ProviderRosterEntry({required this.id, required this.displayName});

  /// Stable identifier, e.g. `openrouter`.
  final String id;

  final String displayName;
}
