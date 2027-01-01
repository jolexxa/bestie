import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/send_result.dart';
import 'package:agent_repository/src/agent/subagent_roster.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';

/// A lookup observes a specific recipient. A subsequent assignment cannot
/// inherit the original wake permission.
@PartOf(AgentRepository)
final class LookupContext implements CallContext {
  LookupContext(
    this.callId,
    this.address,
    this.recipient,
    this.roster,
    this.wakes, {
    required this.voice,
  });

  @override
  final String callId;
  final AgentAddress address;
  final String recipient;
  final SubagentRoster roster;
  final Map<String, String> wakes;
  final bool voice;

  @override
  String? get text {
    final member = roster[recipient];
    if (voice && member?.acceptsMessages != true) {
      return null;
    }
    final wake = address.wake;
    return [
      'Lookup $callId: ${address.name} target ${address.target}.',
      if (wake != null && wakes[recipient] == wake && roster.canWake(recipient))
        'Wake target $wake.',
    ].join(' ');
  }
}

/// Recompute activity at handoff and keep the cursor pinned to the page
/// actually read. Older assignments cannot observe a successor's work.
@PartOf(AgentRepository)
final class ReadContext implements CallContext {
  ReadContext({
    required this.callId,
    required this.target,
    required this.recipient,
    required this.watches,
    required this.roster,
    required this.primary,
    required this.selected,
    this.cursor,
    this.remaining = 0,
  }) : generation = watches.generation;

  @override
  final String callId;
  final String target;
  final String recipient;
  final WatchRegistry watches;
  final SubagentRoster roster;
  final ValueStream<AgentSnapshot> primary;
  final ValueStream<SessionRestored> selected;
  final String generation;
  final String? cursor;
  final int remaining;

  String? get _activity {
    if (recipient == primaryAgentSessionId) {
      return watches.activity(recipient, primary.value.conversation!);
    }
    if (selected.value.revision.workers[recipient]?.opens?.id != target) {
      return null;
    }
    return switch (roster.workerView(recipient)) {
      WorkerActive(:final state) => watches.activity(recipient, state),
      WorkerSettled() || WorkerArchived() => watches.workerJobs(recipient),
      WorkerUnavailable() => null,
    };
  }

  @override
  String? get text {
    if (generation != watches.generation) return null;
    final activity = _activity;
    if (activity == null && cursor == null) return null;
    return [
      'Read $callId: target $target.',
      ?activity,
      if (cursor != null)
        '$remaining more. agent_read(target: "$target", after: "$cursor")',
    ].join('\n');
  }
}
