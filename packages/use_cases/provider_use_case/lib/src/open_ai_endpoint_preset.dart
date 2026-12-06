import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_use_case/src/models/open_ai_endpoint_draft.dart';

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

  static const charmHyper = OpenAiEndpointPreset(
    id: 'hyper',
    displayName: 'Charm Hyper',
    baseUrl: 'https://hyper.charm.land/v1',
  );

  static const synthetic = OpenAiEndpointPreset(
    id: 'synthetic',
    displayName: 'Synthetic',
    baseUrl: 'https://api.synthetic.new/v1',
  );

  static const openCode = OpenAiEndpointPreset(
    id: 'opencode',
    displayName: 'OpenCode',
    baseUrl: 'https://opencode.ai/inference/openai/v1',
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

  OpenAiEndpointDraft get draft => OpenAiEndpointDraft(baseUrl: baseUrl ?? '');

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
  OpenAiEndpointPreset.charmHyper,
  OpenAiEndpointPreset.synthetic,
  OpenAiEndpointPreset.openCode,
];
