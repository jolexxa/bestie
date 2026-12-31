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

/// Optional text offered to ordinary submissions throughout a turn.
/// Reading the current batch leaves it pending. Only the entries actually
/// admitted by the model are acknowledged, by their stable entry ids.
abstract interface class SubmissionContext {
  /// [activeIds] identifies the history still visible to this submission.
  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds);

  void accept(List<TranscriptEntry> entries);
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

  /// Continues a turn paused at an [AgentAtBreakpoint]: [responses] answer
  /// the breakpoint's tool calls, and [followUpMessages] are user-role entries
  /// the model reads before its next step.
  Future<SubmitToolResultsResult> submitToolResults(
    List<ToolCallResponse> responses,
    List<TranscriptEntry> followUpMessages,
  );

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
