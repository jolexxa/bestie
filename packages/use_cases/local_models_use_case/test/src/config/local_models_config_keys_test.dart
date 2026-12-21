import 'package:config_protocol/config_protocol.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/local_models_use_case.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('round trips independent model preferences and tolerates stale IDs', () {
    final codec = LocalModelsConfigKeys.defaults().preferences.codec;
    final raw = codec.encode(const {
      'a': LocalModelPreferences(
        profile: ModelProfileId.gemma4,
        projector: SelectedProjector('vision'),
      ),
      'b': LocalModelPreferences(projector: DisabledProjector()),
      'c': LocalModelPreferences(profile: ModelProfileId.qwen4exp),
    });
    final prefs = codec.decode(raw)!;
    expect(prefs['a']!.profile, ModelProfileId.gemma4);
    expect((prefs['a']!.projector as SelectedProjector).id, 'vision');
    expect(prefs['b']!.projector, isA<DisabledProjector>());
    expect(prefs['c']!.projector, isA<AutomaticProjector>());
    expect(
      codec.decode({
        'a': {'profile': 'missing'},
      })!['a']!.profile,
      isNull,
    );
    expect(codec.decode('bad'), isNull);
  });

  test('models.paths lists folders and defaults to none', () {
    final keys = LocalModelsConfigKeys.defaults();

    expect(keys.paths.id, 'models.paths');
    expect(keys.paths.path, ['models', 'paths']);
    expect(keys.paths.defaultValue(), isEmpty);
    expect(keys.paths.field, isA<ListField>());
    expect(keys.paths.field.label, 'Model folders');
  });
}
