import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart'
    show ProviderModelRef, ProviderModelRefMapper;

part 'provider_settings.mapper.dart';

/// What the user asked to run: which model, and how many agents at once.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class ProviderSettings with ProviderSettingsMappable {
  const ProviderSettings({required this.model, required this.maxAgents});

  final ProviderModelRef? model;

  final int maxAgents;

  /// Whether there is enough here to attempt a connection.
  bool get isComplete => model != null && maxAgents > 0;

  @override
  String toString() =>
      'ProviderSettings(model: ${model?.qualified}, maxAgents: $maxAgents)';
}
