import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'neuralwatt_settings.mapper.dart';

/// What the user gave us to reach Neuralwatt.
@model
@MappableClass()
final class NeuralwattSettings with NeuralwattSettingsMappable {
  const NeuralwattSettings({required this.apiKey});

  /// Nothing has been given yet.
  static const unset = NeuralwattSettings(apiKey: '');

  final String apiKey;

  bool get isSet => apiKey.isNotEmpty;

  /// Never prints the key.
  @override
  String toString() => 'NeuralwattSettings(apiKey: ${isSet ? 'set' : 'unset'})';
}
