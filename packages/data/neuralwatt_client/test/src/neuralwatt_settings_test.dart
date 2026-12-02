import 'package:neuralwatt_client/neuralwatt_client.dart';
import 'package:test/test.dart';

void main() {
  group('NeuralwattSettings', () {
    test('compares by value', () {
      expect(
        const NeuralwattSettings(apiKey: 'nw'),
        const NeuralwattSettings(apiKey: 'nw'),
      );
      expect(
        const NeuralwattSettings(apiKey: 'nw').hashCode,
        const NeuralwattSettings(apiKey: 'nw').hashCode,
      );
      expect(
        const NeuralwattSettings(apiKey: 'nw'),
        isNot(NeuralwattSettings.unset),
      );
    });

    test('is set once it has a key', () {
      expect(NeuralwattSettings.unset.isSet, isFalse);
      expect(const NeuralwattSettings(apiKey: 'nw').isSet, isTrue);
    });

    test('never prints the key', () {
      expect(
        const NeuralwattSettings(apiKey: 'nw-secret').toString(),
        'NeuralwattSettings(apiKey: set)',
      );
      expect(
        NeuralwattSettings.unset.toString(),
        'NeuralwattSettings(apiKey: unset)',
      );
    });
  });
}
