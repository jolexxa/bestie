import 'package:agent_runtime/src/submission/submission_plan.dart';
import 'package:agent_runtime/src/turn/step_images.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

sealed class AgentTurnInput {
  const AgentTurnInput();
}

/// Begin the first step of the turn.
final class StepRequested extends AgentTurnInput {
  const StepRequested();
}

final class SubmissionPreparationFailed extends AgentTurnInput {
  const SubmissionPreparationFailed();
}

final class SubmissionPlanned extends AgentTurnInput {
  const SubmissionPlanned(this.result);

  final SubmissionPlanningResult result;
}

final class SubmissionAcknowledged extends AgentTurnInput {
  const SubmissionAcknowledged(
    this.completionId,
    this.first, {
    required this.saved,
  });
  final int completionId;
  final CompletionEvent first;
  final bool saved;
}

/// One event from the completion stream tagged [completionId].
final class CompletionEventReceived extends AgentTurnInput {
  const CompletionEventReceived({
    required this.completionId,
    required this.event,
  });

  final int completionId;
  final CompletionEvent event;
}

final class CompletionStreamEnded extends AgentTurnInput {
  const CompletionStreamEnded({required this.completionId});

  final int completionId;
}

final class CompletionStreamErrored extends AgentTurnInput {
  const CompletionStreamErrored({
    required this.completionId,
    required this.error,
  });

  final int completionId;
  final Object error;
}

final class CheckpointAcknowledged extends AgentTurnInput {
  const CheckpointAcknowledged();
}

final class ToolResultsSubmitted extends AgentTurnInput {
  const ToolResultsSubmitted({required this.entries});

  final List<TranscriptEntry> entries;
}

final class StepAdmissionResolved extends AgentTurnInput {
  const StepAdmissionResolved(this.stepId, this.result);

  final TranscriptEntryId stepId;
  final StepAdmission result;
}

/// Cut the step being streamed short and pause at a breakpoint.
final class InterruptRequested extends AgentTurnInput {
  const InterruptRequested();
}

final class CompactionPromptSubmitted extends AgentTurnInput {
  const CompactionPromptSubmitted({required this.content});

  final CompactionPromptContent content;
}

final class CancelRequested extends AgentTurnInput {
  const CancelRequested();
}

final class ImagesResolved extends AgentTurnInput {
  const ImagesResolved(this.result);
  final StepImages result;
}
