import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'open_router_settings.mapper.dart';

/// What the user gave us to reach OpenRouter.
@model
@MappableClass()
final class OpenRouterSettings with OpenRouterSettingsMappable {
  const OpenRouterSettings({required this.apiKey});

  /// Nothing has been given yet.
  static const unset = OpenRouterSettings(apiKey: '');

  final String apiKey;

  bool get isSet => apiKey.isNotEmpty;

  /// Never prints the key.
  @override
  String toString() => 'OpenRouterSettings(apiKey: ${isSet ? 'set' : 'unset'})';
}
