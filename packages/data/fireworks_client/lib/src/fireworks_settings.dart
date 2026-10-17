import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'fireworks_settings.mapper.dart';

/// What the user gave us to reach Fireworks AI.
@model
@MappableClass()
final class FireworksSettings with FireworksSettingsMappable {
  const FireworksSettings({required this.apiKey});

  /// Nothing has been given yet.
  static const unset = FireworksSettings(apiKey: '');

  final String apiKey;

  bool get isSet => apiKey.isNotEmpty;

  /// Never prints the key.
  @override
  String toString() => 'FireworksSettings(apiKey: ${isSet ? 'set' : 'unset'})';
}
