import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_protocol/provider_protocol_mappers.dart';

part 'provider_models_entry.mapper.dart';

/// The models one provider listed.
@model
@MappableClass(caseStyle: CaseStyle.snakeCase)
final class ProviderModelsEntry with ProviderModelsEntryMappable {
  const ProviderModelsEntry({
    required this.fetchedAt,
    required this.models,
  });

  /// When the provider was asked, in UTC.
  final DateTime fetchedAt;

  final List<ProviderModelInfo> models;

  /// Whether [now] falls within [ttl] of [fetchedAt].
  bool freshFor(Duration ttl, DateTime now) =>
      !now.isBefore(fetchedAt) && now.isBefore(fetchedAt.add(ttl));
}
