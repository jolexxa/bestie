import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// A starting point for an OpenAI-compatible endpoint instance.
@model
final class OpenAiEndpointPreset {
  const OpenAiEndpointPreset({
    required this.id,
    required this.displayName,
    this.baseUrl,
    this.contextWindow = OpenAiEndpointDefinition.defaultContextWindow,
  });

  static const custom = OpenAiEndpointPreset(
    id: 'custom',
    displayName: 'Custom endpoint',
  );

  static const neuralWatt = OpenAiEndpointPreset(
    id: 'neuralwatt',
    displayName: 'NeuralWatt',
    baseUrl: 'https://api.neuralwatt.com/v1',
  );

  /// The suggested identity; choosing a preset does not reserve it.
  final String id;
  final String displayName;
  final String? baseUrl;
  final int contextWindow;

  /// Values for a new map entry, without credentials.
  ConfigMap entry({String? displayName}) => {
    'displayName': displayName ?? this.displayName,
    'baseUrl': ?baseUrl,
    'contextWindow': contextWindow,
  };

  /// The suggested identity, or the first free `-2`, `-3`, … variant.
  String availableId(Iterable<String> usedIds) {
    final used = usedIds.toSet();
    if (!used.contains(id)) return id;
    var suffix = 2;
    while (used.contains('$id-$suffix')) {
      suffix++;
    }
    return '$id-$suffix';
  }
}

const List<OpenAiEndpointPreset> openAiEndpointPresets = [
  OpenAiEndpointPreset.custom,
  OpenAiEndpointPreset.neuralWatt,
];
