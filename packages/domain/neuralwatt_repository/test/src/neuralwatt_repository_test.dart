import 'package:mocktail/mocktail.dart';
import 'package:neuralwatt_client/neuralwatt_client.dart';
import 'package:neuralwatt_repository/neuralwatt_repository.dart';
import 'package:test/test.dart';

final class _MockNeuralwattClient extends Mock implements NeuralwattClient {}

void main() {
  setUpAll(() => registerFallbackValue(NeuralwattSettings.unset));

  late _MockNeuralwattClient client;
  late NeuralwattRepository repository;

  setUp(() {
    client = _MockNeuralwattClient();
    repository = NeuralwattRepository(client: client);
  });

  test('starts unset', () {
    expect(repository.settings, NeuralwattSettings.unset);
    verifyNever(() => client.configure(any()));
  });

  test('configures the client and keeps the settings', () {
    const settings = NeuralwattSettings(apiKey: 'nw');

    repository.configure(settings);

    verify(() => client.configure(settings)).called(1);
    expect(repository.settings, settings);
  });
}
