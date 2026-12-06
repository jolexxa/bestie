import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

part 'open_ai_endpoint_draft.mapper.dart';

/// The only values a generic OpenAI-compatible endpoint asks its user for.
@immutable
@model
@MappableClass()
final class OpenAiEndpointDraft with OpenAiEndpointDraftMappable {
  const OpenAiEndpointDraft({this.baseUrl = '', this.apiKey = ''});

  final String baseUrl;
  final String apiKey;

  @override
  String toString() =>
      'OpenAiEndpointDraft(baseUrl: $baseUrl, '
      'apiKey: ${apiKey.isEmpty ? 'unset' : 'set'})';
}
