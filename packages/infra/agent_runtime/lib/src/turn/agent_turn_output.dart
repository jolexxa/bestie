import 'package:agent_runtime/src/turn/agent_turn_data.dart';
import 'package:agent_runtime/src/turn/step_images.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

/// Work the owning agent performs on the turn's behalf. Everything else the
/// turn outputs is an `AgentRuntimeEvent` for the event stream.
sealed class AgentTurnWork {
  const AgentTurnWork();
}

final class AdmitStep extends AgentTurnWork {
  const AdmitStep(this.stepId);

  final TranscriptEntryId stepId;
}

/// Plan the ordinary request after images and follow-ups have been resolved.
final class PlanSubmission extends AgentTurnWork {
  const PlanSubmission({required this.stepId, required this.request});

  final TranscriptEntryId stepId;
  final CompletionRequest request;
}

/// Acknowledge only the optional entries on the accepted attempt.
final class SubmissionAccepted extends AgentTurnWork {
  const SubmissionAccepted(this.completionId, this.entries, this.first);

  final int completionId;
  final CompletionEvent first;

  final List<TranscriptEntry> entries;
}

/// Open a completion stream and feed its events back tagged
/// [completionId].
final class CompletionRequested extends AgentTurnWork {
  const CompletionRequested({
    required this.completionId,
    required this.request,
    required this.entries,
  });

  final List<TranscriptEntry> entries;
  final int completionId;
  final CompletionRequest request;
}

/// The agent's token usage changed; the runtime republishes its pool.
final class UsageChanged extends AgentTurnWork {
  const UsageChanged(this.usage);

  final AgentUsage usage;
}

/// A completion reported what it cost, in the provider's currency.
final class SpendReported extends AgentTurnWork {
  const SpendReported(this.cost);

  final double cost;
}

final class ResolveImages extends AgentTurnWork {
  const ResolveImages(this.plan);
  final ImagePlan plan;
}
