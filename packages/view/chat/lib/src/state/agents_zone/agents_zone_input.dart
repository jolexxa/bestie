import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Inputs to the agents-zone logic block.
@model
sealed class AgentsZoneInput {
  const AgentsZoneInput();
}

/// An explicit chat switch from outside the zone.
@model
final class ZoneShowSession extends AgentsZoneInput {
  const ZoneShowSession(this.id);
  final AgentSessionId id;
}

/// Give the zone focus, on the highlighted agent.
@model
final class EnterZone extends AgentsZoneInput {
  const EnterZone();
}

/// Hand focus back to the text field.
@model
final class ExitZone extends AgentsZoneInput {
  const ExitZone();
}

/// Move the highlight one row up; up off the first agent leaves the zone.
@model
final class ZoneMoveUp extends AgentsZoneInput {
  const ZoneMoveUp();
}

/// Move the highlight one row down.
@model
final class ZoneMoveDown extends AgentsZoneInput {
  const ZoneMoveDown();
}

/// Move focus into the highlighted agent's jobs.
@model
final class ZoneOpenJobs extends AgentsZoneInput {
  const ZoneOpenJobs();
}

/// Move focus back to the agents.
@model
final class ZoneCloseJobs extends AgentsZoneInput {
  const ZoneCloseJobs();
}

/// Focus the agent at [index] (a click).
@model
final class ZoneSelectAgent extends AgentsZoneInput {
  const ZoneSelectAgent(this.index);

  final int index;
}

/// Focus the highlighted agent's job at [index] (a click).
@model
final class ZoneSelectJob extends AgentsZoneInput {
  const ZoneSelectJob(this.index);

  final int index;
}

/// The roster changed.
@model
final class ZoneRosterChanged extends AgentsZoneInput {
  const ZoneRosterChanged(this.subagents);

  final List<SubagentSummary> subagents;
}

/// The background jobs changed.
@model
final class ZoneJobsChanged extends AgentsZoneInput {
  const ZoneJobsChanged(this.jobs);

  final Map<AgentSessionId, List<JobRunningInBackground>> jobs;
}
