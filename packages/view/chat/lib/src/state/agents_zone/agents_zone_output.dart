import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Outputs of the agents-zone logic block.
@model
sealed class AgentsZoneOutput {
  const AgentsZoneOutput();
}

/// The highlight moved to another agent.
@model
final class AgentHighlighted extends AgentsZoneOutput {
  const AgentHighlighted(this.id);

  final AgentSessionId id;
}

/// The highlight moved to another job.
@model
final class JobHighlighted extends AgentsZoneOutput {
  const JobHighlighted(this.job);

  final JobRunningInBackground job;
}

/// Focus left the jobs, so no job is highlighted.
@model
final class JobReleased extends AgentsZoneOutput {
  const JobReleased();
}
