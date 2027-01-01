import 'package:agent_runtime_protocol/src/runtime/agent_config.dart';
import 'package:agent_runtime_protocol/src/runtime/models/agent_handle.dart';
import 'package:agent_runtime_protocol/src/runtime/models/agent_runtime_event.dart';
import 'package:agent_runtime_protocol/src/runtime/models/cancel_result.dart';
import 'package:agent_runtime_protocol/src/runtime/models/interruption_result.dart';
import 'package:agent_runtime_protocol/src/runtime/models/run_result.dart';
import 'package:agent_runtime_protocol/src/runtime/models/submit_compaction_prompt_result.dart';
import 'package:agent_runtime_protocol/src/runtime/models/submit_tool_results_result.dart';
import 'package:agent_runtime_protocol/src/runtime/models/turn_goal.dart';
import 'package:agent_runtime_protocol/src/snapshot_reader.dart';
import 'package:agent_runtime_protocol/src/transcript/models/transcript.dart';
import 'package:agent_runtime_protocol/src/transcript/models/transcript_entry.dart';
import 'package:agent_runtime_protocol/src/transcript/models/transcript_id.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// A reply with the transcript identities reserved by its owner.
final class ToolReply {
  const ToolReply({
    required this.entryId,
    required this.blockId,
    required this.response,
  });

  final TranscriptEntryId entryId;
  final TranscriptBlockId blockId;
  final ToolCallResponse response;
}

sealed class StepAdmission {
  const StepAdmission();
}

final class StepAdmitted extends StepAdmission {
  StepAdmitted(List<TranscriptEntry> entries)
    : entries = List.unmodifiable(entries);

  final List<TranscriptEntry> entries;
}

final class StepRefused extends StepAdmission {
  const StepRefused(this.reason);

  final String reason;
}

/// A snapshot of required live facts for a single transmission.
abstract interface class SubmissionRequirements {
  List<String> get messages;
  bool get current;
}

/// Bound to one agent and one turn.
abstract interface class SubmissionContext {
  /// Admit the required inputs once per breakpoint step, after compaction.
  Future<StepAdmission> admit(TranscriptEntryId stepId);

  /// Rebuild these inputs at every ordinary handoff, including fallback.
  SubmissionRequirements requirements(List<TranscriptEntry> window);

  /// [activeIds] identifies the history still visible to this submission.
  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds);

  /// Register a single measurement or generation at transport handoff.
  bool launch(List<TranscriptEntry> entries);

  /// Acknowledge exactly the submitted optional batch before forwarding output.
  Future<bool> accept(List<TranscriptEntry> entries);
}

/// A live agent handed back by [AgentRuntime.startPrimary] /
/// [AgentRuntime.startSubagent].
///
/// The runtime owns birth and death (start / dispose); an [Agent] owns
/// everything in between. Its [events] stream carries only this agent's
/// events — no cross-agent demux required.
abstract interface class Agent {
  AgentHandle get handle;

  AgentKind get kind;

  String? get label;

  /// Broadcast events for this agent. Each run can subscribe independently.
  /// New subscribers receive no events queued for a previous subscription.
  Stream<AgentRuntimeEvent> get events;

  /// Runs another turn. A [TurnGoal.compact] turn folds the transcript into a
  /// summary checkpoint and completes without generating a reply.
  Future<RunResult> run(
    Transcript transcript, {
    AgentConfig? config,
    TurnGoal goal = TurnGoal.respond,
    SnapshotReader? snapshots,
    SubmissionContext? context,
  });

  /// Paired replies in the order of the sealed tool calls.
  Future<SubmitToolResultsResult> submitToolResults(
    List<ToolReply> replies, {
    required TranscriptEntryId stepId,
  });

  /// Continue only when the acknowledged checkpoint is still outstanding.
  Future<bool> acknowledgeCheckpoint(TranscriptEntryId stepId);

  /// Cuts the step being streamed short and pauses at a breakpoint.
  Future<InterruptionResult> interrupt();

  /// Continues an in-flight compaction that emitted
  /// [AgentNeedsCompactionPrompt], supplying the summarizer's prompt content.
  Future<SubmitCompactionPromptResult> submitCompactionPrompt(
    CompactionPromptContent content,
  );

  /// Stops the current run. The agent stays alive and can [run] again.
  Future<CancelResult> cancel();
}
