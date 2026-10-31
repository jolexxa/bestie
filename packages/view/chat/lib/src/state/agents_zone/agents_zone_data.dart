import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Mutable blackboard data for the agents-zone logic block.
@model
final class AgentsZoneData {
  /// The roster, pushed in via `ZoneRosterChanged`.
  List<SubagentSummary> subagents = const [];

  /// The background jobs by agent, pushed in via `ZoneJobsChanged`.
  Map<AgentSessionId, List<JobRunningInBackground>> jobs = const {};

  /// The agent under the highlight, kept by id so a reorder never moves it.
  AgentSessionId highlightedAgentId = primaryAgentSessionId;

  /// The job under the highlight while its jobs have focus.
  JobRunningInBackground? highlightedJob;

  /// Where [highlightedJob] sat, so the highlight lands on a neighbour when
  /// it settles.
  int jobIndex = 0;
}
