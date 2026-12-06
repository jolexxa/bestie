import 'package:config_protocol/config_protocol.dart';
import 'package:provider_use_case/src/open_ai_endpoint_config.dart';
import 'package:provider_use_case/src/open_ai_endpoint_preset.dart';

/// The first unused stable ID for a newly saved endpoint.
String openAiEndpointId(
  OpenAiEndpointPreset preset,
  String baseUrl,
  Iterable<String> usedIds,
) {
  final base = switch (preset) {
    OpenAiEndpointPreset.custom => _hostSlug(baseUrl) ?? preset.id,
    _ => preset.id,
  };
  final used = usedIds.toSet();
  if (!used.contains(base)) return base;
  var suffix = 2;
  while (used.contains('$base-$suffix')) {
    suffix++;
  }
  return '$base-$suffix';
}

/// The first unused display name for a newly saved endpoint.
String openAiEndpointDisplayName(
  OpenAiEndpointPreset preset,
  String baseUrl,
  ConfigMap entries,
) {
  final base = switch (preset) {
    OpenAiEndpointPreset.custom => _hostName(baseUrl) ?? preset.displayName,
    _ => preset.displayName,
  };
  final names = {
    for (final raw in entries.values)
      if (raw is Map && raw['displayName'] is String)
        (raw['displayName']! as String).trim(),
  };
  if (!names.contains(base)) return base;
  var suffix = 2;
  while (names.contains('$base $suffix')) {
    suffix++;
  }
  return '$base $suffix';
}

String? _hostName(String baseUrl) {
  final host = absoluteEndpointUrl(baseUrl)?.host.trim();
  return host == null || host.isEmpty ? null : host;
}

String? _hostSlug(String baseUrl) {
  final host = _hostName(baseUrl)?.toLowerCase();
  if (host == null) return null;
  final slug = host
      .replaceAll(RegExp('[^a-z0-9_-]+'), '-')
      .replaceAll(RegExp(r'^[^a-z0-9]+|[^a-z0-9_-]+$'), '');
  return slug.isEmpty ? 'custom' : slug;
}
