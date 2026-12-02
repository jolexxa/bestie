import 'package:config_repository/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:neuralwatt_client/neuralwatt_client.dart';
import 'package:neuralwatt_repository/neuralwatt_repository.dart';
import 'package:neuralwatt_use_case/neuralwatt_use_case.dart';
import 'package:test/test.dart';

final class _MockRepository extends Mock implements NeuralwattRepository {}

void main() {
  setUpAll(() => registerFallbackValue(NeuralwattSettings.unset));

  group('NeuralwattConfigKeys', () {
    final keys = NeuralwattConfigKeys.defaults();

    test('keeps the key where it was stored, masked', () {
      expect(keys.apiKey.id, 'provider.neuralwatt.api_key');
      expect(keys.apiKey.path, ['provider', 'neuralwatt', 'apiKey']);
      expect(keys.apiKey.defaultValue(), '');
      expect(keys.apiKey.field.label, 'Neuralwatt API key');
      expect(keys.apiKey.field.secret, isTrue);
      expect(keys.settingsKeys, [keys.apiKey]);
    });
  });

  group('NeuralwattUseCase', () {
    late FakeConfigRepository config;
    late _MockRepository repository;

    NeuralwattUseCase useCaseWith([Map<String, Object?> values = const {}]) {
      config = FakeConfigRepository(values);
      repository = _MockRepository();
      when(() => repository.configure(any())).thenReturn(null);
      return NeuralwattUseCase(
        config: config,
        configKeys: NeuralwattConfigKeys.defaults(),
        repository: repository,
      );
    }

    List<NeuralwattSettings> configured() => verify(
      () => repository.configure(captureAny()),
    ).captured.cast<NeuralwattSettings>();

    test('contributes no commands', () {
      expect(useCaseWith().commands, isEmpty);
    });

    test('configures the repository from config at construction', () {
      final useCase = useCaseWith({'provider.neuralwatt.api_key': ' nw \n'});

      expect(useCase.settings, const NeuralwattSettings(apiKey: 'nw'));
      expect(configured(), [const NeuralwattSettings(apiKey: 'nw')]);
    });

    test('leaves the provider unset without a key', () {
      final useCase = useCaseWith({'provider.neuralwatt.api_key': '  '});

      expect(useCase.settings, NeuralwattSettings.unset);
    });

    test('reconfigures when its key changes', () async {
      useCaseWith();
      config['provider.neuralwatt.api_key'] = 'nw-new';
      await pumpEventQueue();

      expect(configured().last, const NeuralwattSettings(apiKey: 'nw-new'));
    });

    test('ignores other keys', () async {
      useCaseWith();
      config['app.theme'] = 'dark';
      await pumpEventQueue();

      expect(configured(), hasLength(1));
    });

    test('stops following config once disposed', () async {
      await useCaseWith().dispose();
      config['provider.neuralwatt.api_key'] = 'nw-new';
      await pumpEventQueue();

      expect(configured(), hasLength(1));
    });
  });
}
