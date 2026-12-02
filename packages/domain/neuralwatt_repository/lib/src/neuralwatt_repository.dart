import 'package:intentions/intentions.dart';
import 'package:neuralwatt_client/neuralwatt_client.dart';

/// Neuralwatt as the user configured it, reached through its client.
@repository
class NeuralwattRepository {
  NeuralwattRepository({required NeuralwattClient client}) : _client = client;

  final NeuralwattClient _client;
  NeuralwattSettings _settings = NeuralwattSettings.unset;

  /// What the user gave us, last configured.
  NeuralwattSettings get settings => _settings;

  /// Reaches Neuralwatt with [settings] from now on.
  void configure(NeuralwattSettings settings) {
    _settings = settings;
    _client.configure(settings);
  }
}
