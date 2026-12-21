import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';

@model
final class LocalModelsConfigKeys {
  const LocalModelsConfigKeys({
    required this.paths,
    required this.huggingFaceToken,
  });

  factory LocalModelsConfigKeys.defaults({
    bool hasEnvironmentToken = false,
  }) => LocalModelsConfigKeys(
    huggingFaceToken: ConfigKey<String>(
      id: 'models.hugging_face_token',
      path: const ['models', 'huggingFaceToken'],
      codec: ConfigCodecs.strings,
      defaultValue: () => '',
      effect: ConfigEffect.onCommit,
      field: OpaqueField(
        label: 'Hugging Face access token',
        secret: true,
        unsetLabel: hasEnvironmentToken ? 'HF_TOKEN' : 'Anonymous',
        description:
            'Read or scoped token saved in ~/.bestie/bestie.json.\n'
            'https://huggingface.co/settings/tokens',
      ),
    ),
    paths: ConfigKey<List<String>>(
      id: 'models.paths',
      path: const ['models', 'paths'],
      codec: ConfigCodecs.stringLists,
      defaultValue: () => const [],
      effect: ConfigEffect.onCommit,
      field: const ListField(
        label: 'Model folders',
        description: 'Folders to look in for model files, one per line.',
      ),
    ),
  );

  /// Folders searched for model files besides bestie's own.
  final ConfigKey<List<String>> paths;
  final ConfigKey<String> huggingFaceToken;

  String? token(String saved, String? environmentToken) {
    final value = saved.trim().isEmpty
        ? environmentToken?.trim()
        : saved.trim();
    return value == null || value.isEmpty ? null : value;
  }
}
