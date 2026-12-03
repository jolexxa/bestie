import 'package:meta/meta.dart';

/// One configured OpenAI-compatible endpoint instance.
@immutable
final class OpenAiEndpointDefinition {
  const OpenAiEndpointDefinition({
    required this.id,
    required this.displayName,
    this.baseUrl,
    this.apiKey,
    this.contextWindow = defaultContextWindow,
  }) : assert(contextWindow > 0, 'Context window must be positive.');

  static const int defaultContextWindow = 32768;

  /// Stable provider identity used by `provider:model` and model caches.
  final String id;

  final String displayName;

  /// The OpenAI-compatible base URL, including its version segment.
  final Uri? baseUrl;

  /// Bearer token, when the endpoint requires one.
  final String? apiKey;

  /// Context to assume when the endpoint does not report one.
  final int contextWindow;

  /// Whether this instance is safe to register and reference in model IDs.
  bool get hasValidId => RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id);

  bool get isSet => baseUrl != null;

  /// Never exposes the bearer token in logs or diagnostics.
  @override
  String toString() =>
      'OpenAiEndpointDefinition(id: $id, displayName: $displayName, '
      'baseUrl: ${baseUrl ?? 'unset'}, '
      'apiKey: ${apiKey == null ? 'unset' : 'set'}, '
      'contextWindow: $contextWindow)';

  @override
  bool operator ==(Object other) =>
      other is OpenAiEndpointDefinition &&
      other.id == id &&
      other.displayName == displayName &&
      other.baseUrl == baseUrl &&
      other.apiKey == apiKey &&
      other.contextWindow == contextWindow;

  @override
  int get hashCode => Object.hash(
    id,
    displayName,
    baseUrl,
    apiKey,
    contextWindow,
  );
}
