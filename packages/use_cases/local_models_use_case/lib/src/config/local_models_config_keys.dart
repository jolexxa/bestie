import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

@model
final class LocalModelsConfigKeys {
  const LocalModelsConfigKeys({
    required this.paths,
    required this.preferences,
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
    preferences: ConfigKey<Map<String, LocalModelPreferences>>(
      id: 'models.preferences',
      path: const ['models', 'preferences'],
      codec: const ConfigCodec(decode: _decode, encode: _encode),
      defaultValue: () => const {},
      effect: ConfigEffect.onCommit,
      field: const OpaqueField(
        label: 'Model preferences',
        description: 'Edit in Installed models.',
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
  final ConfigKey<Map<String, LocalModelPreferences>> preferences;

  static Map<String, LocalModelPreferences>? _decode(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    return {
      for (final entry in raw.entries)
        if (entry.value case final Map<String, Object?> item)
          entry.key: LocalModelPreferences(
            profile: ModelProfileId.values.asNameMap()[item['profile']],
            projector: switch (item['projector']) {
              {'mode': 'disabled'} => const DisabledProjector(),
              {'mode': 'selected', 'id': final String id} => SelectedProjector(
                id,
              ),
              _ => const AutomaticProjector(),
            },
          ),
    };
  }

  static Object? _encode(Map<String, LocalModelPreferences>? value) =>
      value?.map(
        (id, p) => MapEntry(id, <String, Object?>{
          'profile': ?p.profile?.name,
          if (p.projector is! AutomaticProjector)
            'projector': switch (p.projector) {
              SelectedProjector(:final id) => {'mode': 'selected', 'id': id},
              _ => {'mode': 'disabled'},
            },
        }),
      );
  final ConfigKey<String> huggingFaceToken;

  String? token(String saved, String? environmentToken) {
    final value = saved.trim().isEmpty
        ? environmentToken?.trim()
        : saved.trim();
    return value == null || value.isEmpty ? null : value;
  }
}
