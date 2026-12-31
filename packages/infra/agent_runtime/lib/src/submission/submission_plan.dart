import 'dart:math' as math;

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:meta/meta.dart';

@immutable
sealed class SubmissionPlanningResult {
  const SubmissionPlanningResult();
}

final class SubmissionPlanningCancelled extends SubmissionPlanningResult {
  const SubmissionPlanningCancelled();
}

/// The request to send and the frozen fallback for a pre-generation rejection.
final class SubmissionPlan extends SubmissionPlanningResult {
  const SubmissionPlan({
    required this.request,
    required this.requiredRequest,
    required this.includedEntries,
    required this.candidateMeasurement,
    required this.budget,
  });

  final CompletionRequest request;
  final CompletionRequest requiredRequest;
  final List<TranscriptEntry> includedEntries;

  /// Describes the candidate with optional content, even when it was deferred.
  final PromptMeasurement candidateMeasurement;
  final SubmissionBudget budget;
}

/// The prompt must stay strictly below the compaction threshold and leave
/// room for the configured output, or at least one token for uncapped output.
@immutable
final class SubmissionBudget {
  SubmissionBudget(CompletionRequest request, {required this.contextLimit})
    : compactAt = (contextLimit * (request.compactionRatio ?? 1)).floor(),
      outputTokens = request.sampling.maxOutputTokens ?? 1;

  final int contextLimit;
  final int compactAt;
  final int outputTokens;

  int get maxPromptTokens =>
      math.min(compactAt - 1, contextLimit - outputTokens);

  /// Allow ten percent for estimation error, rounding up to a whole token.
  bool allows(PromptMeasurement measurement) => switch (measurement) {
    ExactTokenCount(:final tokens) => tokens <= maxPromptTokens,
    EstimatedTokenCount(:final tokens) =>
      tokens + (tokens + 9) ~/ 10 <= maxPromptTokens,
    MeasurementUnavailable() => true,
  };
}
