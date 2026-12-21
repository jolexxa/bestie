import 'package:meta/meta.dart';

/// How the runtime drives its model.
@immutable
final class AgentRuntimeOptions {
  const AgentRuntimeOptions({
    required this.modelId,
    required this.contextWindow,
    this.maxAgents = 4,
    this.exactAdmission = false,
    this.supportsImages = false,
    this.maxOutputTokens,
    this.summaryMaxOutputTokens = 2048,
  });

  final String modelId;

  /// The model's context length in tokens; drives compaction.
  final int contextWindow;

  final int maxAgents;
  final bool exactAdmission;
  final bool supportsImages;

  /// Cap on completion tokens per step, or null to let the server decide.
  final int? maxOutputTokens;

  /// Cap on completion tokens when summarizing for compaction.
  final int summaryMaxOutputTokens;
}
