import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';

/// The runtime-side operations an [CompletionAgent] forwards to.
abstract interface class AgentRuntimeHost {
  Future<RunResult> run(
    AgentHandle handle,
    Transcript transcript,
    AgentConfig? config,
    TurnGoal goal, {
    SnapshotReader? snapshots,
    SubmissionContext? context,
  });

  Future<SubmitToolResultsResult> submitToolResults(
    AgentHandle handle,
    List<ToolReply> replies,
  );

  Future<SubmitCompactionPromptResult> submitCompactionPrompt(
    AgentHandle handle,
    CompactionPromptContent content,
  );

  Future<InterruptionResult> interrupt(AgentHandle handle);

  Future<CancelResult> cancel(AgentHandle handle);
}

/// A handle onto one agent run by a completion agent runtime.
final class CompletionAgent implements Agent {
  CompletionAgent({
    required this.handle,
    required this.events,
    required AgentRuntimeHost host,
  }) : _host = host;

  final AgentRuntimeHost _host;

  @override
  final AgentHandle handle;

  @override
  final Stream<AgentRuntimeEvent> events;

  @override
  AgentKind get kind => handle.kind;

  @override
  String? get label => handle.label;

  @override
  Future<RunResult> run(
    Transcript transcript, {
    AgentConfig? config,
    TurnGoal goal = TurnGoal.respond,
    SnapshotReader? snapshots,
    SubmissionContext? context,
  }) => _host.run(
    handle,
    transcript,
    config,
    goal,
    snapshots: snapshots,
    context: context,
  );

  @override
  Future<SubmitToolResultsResult> submitToolResults(
    List<ToolReply> replies,
  ) => _host.submitToolResults(handle, replies);

  @override
  Future<SubmitCompactionPromptResult> submitCompactionPrompt(
    CompactionPromptContent content,
  ) => _host.submitCompactionPrompt(handle, content);

  @override
  Future<InterruptionResult> interrupt() => _host.interrupt(handle);

  @override
  Future<CancelResult> cancel() => _host.cancel(handle);
}
