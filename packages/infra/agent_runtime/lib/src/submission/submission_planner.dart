import 'package:agent_runtime/src/mapping/transcript_message_mapper.dart';
import 'package:agent_runtime/src/submission/submission_plan.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

/// Plans a single generation. The caller owns the optional batch and decides
/// when an accepted submission has delivered it.
interface class SubmissionPlanner {
  const SubmissionPlanner({required PromptMeasurer measurer})
    : _measurer = measurer;

  const SubmissionPlanner.unmeasured()
    : this(measurer: const _UnavailableMeasurer());

  final PromptMeasurer _measurer;

  static const _mapper = TranscriptMessageMapper();

  /// [optionalEntries] is one batch of user-role text entries.
  /// Include it whole or leave it for a later submission.
  Future<SubmissionPlanningResult> plan(
    CompletionRequest request, {
    required int contextWindow,
    required CancellationToken cancellationToken,
    LaunchPermit? permit,
    SubmissionRequirements? requirements,
    List<TranscriptEntry> optionalEntries = const [],
  }) {
    if (cancellationToken.isCancellationRequested) {
      return Future.value(const SubmissionPlanningCancelled());
    }
    final base = request.snapshot();
    final entries = List<TranscriptEntry>.unmodifiable(
      optionalEntries.map(_snapshotEntry),
    );
    final candidate = entries.isEmpty
        ? base
        : base.appending(entries.map(_mapper.userMessage));

    SubmissionPlan select(PromptMeasurement measurement) {
      final limit = switch (measurement) {
        PromptTokenCount(:final effectiveLimit) => effectiveLimit,
        MeasurementUnavailable() => null,
      };
      final budget = SubmissionBudget(
        base,
        contextLimit: limit ?? contextWindow,
      );
      final include = budget.allows(measurement);
      return SubmissionPlan(
        request: include ? candidate : base,
        requiredRequest: base,
        includedEntries: include ? entries : const [],
        candidateMeasurement: measurement,
        budget: budget,
      );
    }

    if (entries.isEmpty) {
      return Future.value(select(const MeasurementUnavailable()));
    }
    return Future.any([
      cancellationToken.cancelled.then(
        (_) => const SubmissionPlanningCancelled(),
      ),
      _measurer
          .measure(
            candidate.withRequirements(requirements),
            cancellationToken: cancellationToken,
            permit: permit,
          )
          .then<SubmissionPlanningResult>(
            (measurement) => permit?.refused ?? false
                ? const SubmissionPlanningCancelled()
                : select(measurement),
          ),
    ]);
  }

  static TranscriptEntry _snapshotEntry(TranscriptEntry entry) {
    assert(entry.role == Role.user, 'Optional context must use the user role.');
    assert(
      entry.blocks.every((block) => block is TranscriptParagraphBlock),
      'Optional context must contain only text.',
    );
    return entry.copyWith(blocks: List.unmodifiable(entry.blocks));
  }
}

final class _UnavailableMeasurer implements PromptMeasurer {
  const _UnavailableMeasurer();

  @override
  Future<PromptMeasurement> measure(
    CompletionRequest request, {
    required CancellationToken cancellationToken,
    LaunchPermit? permit,
  }) async => const MeasurementUnavailable();
}

/// The plan retains history and optional content. Live facts are sampled
/// separately for measurement and each generation attempt.
extension LiveSubmission on CompletionRequest {
  CompletionRequest withRequirements(SubmissionRequirements? requirements) {
    if (requirements == null || requirements.messages.isEmpty) return this;
    return appending(requirements.messages.map(CompletionUserMessage.new));
  }
}
