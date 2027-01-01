import 'dart:math' as math;

import 'package:bestie_chat_view/src/state/agents_zone/agents_zone_data.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone_input.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone_output.dart';
import 'package:bestie_chat_view/src/state/agents_zone/models/models.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:tool_protocol/tool_protocol.dart';

// ── Base state ──────────────────────────────────────────────

@model
sealed class AgentsZoneState extends StateLogic<AgentsZoneState> {
  AgentsZoneState() {
    on<ZoneRosterChanged>(
      (input) => settle(agentMoved: _takeRoster(input.subagents)),
    );
    on<ZoneJobsChanged>((input) {
      data.jobs = input.jobs;
      return settle(agentMoved: false);
    });
    on<ZoneShowSession>((input) {
      if (!agents.any((agent) => agent.id == input.id)) return toSelf();
      data.highlightedAgentId = input.id;
      return highlightedAgent.canCompose
          ? to<ZoneIdle>()
          : to<BrowsingAgents>();
    });
    on<ZoneSelectAgent>((input) {
      highlightAgent(agents[input.index.clamp(0, agents.length - 1)].id);
      return to<BrowsingAgents>();
    });
  }

  AgentsZoneData get data => get<AgentsZoneData>();

  /// The Agents tray: the primary, then the roster.
  List<ZoneAgent> get agents => [
    const PrimaryAgent(),
    for (final subagent in data.subagents) SubagentAgent(subagent),
  ];

  int get agentIndex =>
      agents.indexWhere((agent) => agent.id == data.highlightedAgentId);

  ZoneAgent get highlightedAgent => agents[agentIndex];

  /// Where the highlight sits in the Jobs tray.
  int get jobIndex => data.jobIndex;

  List<JobRunningInBackground> jobsOf(AgentSessionId id) =>
      data.jobs[id] ?? const [];

  /// The Jobs tray: the highlighted agent's jobs.
  List<JobRunningInBackground> get highlightedJobs =>
      jobsOf(data.highlightedAgentId);

  /// Whether there is anything for the zone to show beyond the primary.
  bool get shown =>
      data.subagents.isNotEmpty ||
      agents.any((agent) => jobsOf(agent.id).isNotEmpty);

  /// The rows the taller tray needs, before any cap.
  int get rows => agents.fold(
    agents.length,
    (most, agent) => math.max(most, jobsOf(agent.id).length),
  );

  /// How many subagents are still at work.
  int get running => data.subagents
      .where((subagent) => subagent.status == WorkerStatus.running)
      .length;

  /// Delete belongs to an ended call only while browsing its row.
  AgentSessionId? get dismissibleVoice => null;

  /// What Escape stops right now.
  ZoneEscape get escape => const NothingToStop();

  ZoneRowLook agentLook(int index) =>
      index == agentIndex ? ZoneRowLook.focused : ZoneRowLook.rest;

  ZoneRowLook jobLook(int index) => ZoneRowLook.rest;

  /// Where the zone goes once the roster or the jobs changed under it.
  Transition settle({required bool agentMoved});

  void highlightAgent(AgentSessionId id) {
    if (id == data.highlightedAgentId) return;
    data.highlightedAgentId = id;
    output(AgentHighlighted(id));
  }

  /// Focus the highlighted agent's job at [index], if it has any.
  Transition openJobsAt(int index) {
    final jobs = highlightedJobs;
    if (jobs.isEmpty) return toSelf();
    data
      ..jobIndex = index.clamp(0, jobs.length - 1)
      ..highlightedJob = jobs[data.jobIndex];
    return to<BrowsingJobs>();
  }

  /// Takes in [roster], moving the highlight to a neighbour when its agent
  /// left, and says whether it moved.
  bool _takeRoster(List<SubagentSummary> roster) {
    final before = agentIndex;
    final wasVoice = highlightedAgent.isVoice;
    data.subagents = roster;
    if (agentIndex >= 0) return false;
    highlightAgent(
      wasVoice
          ? primaryAgentSessionId
          : agents[math.min(before, agents.length - 1)].id,
    );
    return true;
  }
}

// ── States ──────────────────────────────────────────────────

/// The text field has focus on a writable conversation.
@model
final class ZoneIdle extends AgentsZoneState {
  ZoneIdle() {
    onEnter(() {
      if (!highlightedAgent.canCompose) highlightAgent(primaryAgentSessionId);
    });
    on<EnterZone>((_) => shown ? to<BrowsingAgents>() : toSelf());
    on<ZoneSelectJob>((input) => openJobsAt(input.index));
  }

  @override
  Transition settle({required bool agentMoved}) =>
      highlightedAgent.canCompose ? toSelf() : to<BrowsingAgents>();
}

/// The zone has focus.
@model
sealed class ZoneFocused extends AgentsZoneState {
  ZoneFocused() {
    on<ExitZone>((_) => to<ZoneIdle>());
  }
}

/// Arrows move between agents; up off the primary leaves the zone.
@model
final class BrowsingAgents extends ZoneFocused {
  BrowsingAgents() {
    on<ZoneMoveUp>((_) {
      if (agentIndex == 0) return to<ZoneIdle>();
      highlightAgent(agents[agentIndex - 1].id);
      return toSelf();
    });
    on<ZoneMoveDown>((_) {
      highlightAgent(agents[math.min(agentIndex + 1, agents.length - 1)].id);
      return toSelf();
    });
    on<ZoneOpenJobs>((_) => openJobsAt(0));
    on<ZoneSelectJob>((input) => openJobsAt(input.index));
  }

  @override
  AgentSessionId? get dismissibleVoice =>
      highlightedAgent.dismissible ? highlightedAgent.id : null;

  @override
  ZoneEscape get escape => switch (highlightedAgent) {
    SubagentAgent(
      summary: WorkerSummary(status: WorkerStatus.running, :final assignmentId),
    ) =>
      StopsSubagent(assignmentId),
    _ => const NothingToStop(),
  };

  @override
  Transition settle({required bool agentMoved}) =>
      shown ? toSelf() : to<ZoneIdle>();
}

/// Arrows move between the highlighted agent's jobs.
@model
final class BrowsingJobs extends ZoneFocused {
  BrowsingJobs() {
    onEnter(() => output(JobHighlighted(highlightedJob)));
    onExit(() {
      data
        ..highlightedJob = null
        ..jobIndex = 0;
      output(const JobReleased());
    });
    on<ZoneMoveUp>((_) => _highlightJobAt(data.jobIndex - 1));
    on<ZoneMoveDown>((_) => _highlightJobAt(data.jobIndex + 1));
    on<ZoneSelectJob>((input) => _highlightJobAt(input.index));
    on<ZoneCloseJobs>((_) => to<BrowsingAgents>());
  }

  JobRunningInBackground get highlightedJob => data.highlightedJob!;

  @override
  ZoneEscape get escape => StopsJob(highlightedJob);

  @override
  ZoneRowLook agentLook(int index) =>
      index == agentIndex ? ZoneRowLook.highlighted : ZoneRowLook.rest;

  @override
  ZoneRowLook jobLook(int index) =>
      index == data.jobIndex ? ZoneRowLook.focused : ZoneRowLook.rest;

  @override
  Transition settle({required bool agentMoved}) {
    if (!shown) return to<ZoneIdle>();
    if (agentMoved || highlightedJobs.isEmpty) return to<BrowsingAgents>();
    final kept = highlightedJobs.indexWhere(
      (job) => job.callId == highlightedJob.callId,
    );
    return _highlightJobAt(kept >= 0 ? kept : data.jobIndex);
  }

  Transition _highlightJobAt(int index) {
    final jobs = highlightedJobs;
    data.jobIndex = index.clamp(0, jobs.length - 1);
    final job = jobs[data.jobIndex];
    final moved = job.callId != highlightedJob.callId;
    data.highlightedJob = job;
    if (moved) output(JobHighlighted(job));
    return toSelf();
  }
}

// ── Logic block ─────────────────────────────────────────────

@model
final class AgentsZoneLogic extends LogicBlock<AgentsZoneState> {
  AgentsZoneLogic() {
    set(AgentsZoneData());
    set(ZoneIdle());
    set(BrowsingAgents());
    set(BrowsingJobs());
  }

  @override
  Transition getInitialState() => to<ZoneIdle>();
}
