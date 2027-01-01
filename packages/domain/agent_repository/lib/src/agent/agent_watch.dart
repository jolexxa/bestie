import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:agent_repository/src/agent/send_result.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/watch_event.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

export 'package:agent_repository/src/agent/watch_event.dart';

@model
sealed class WatchResult {
  const WatchResult();
}

@model
final class WatchRegistered extends WatchResult {
  const WatchRegistered(this.id);
  final String id;
}

@model
final class WatchSatisfied extends WatchResult {
  const WatchSatisfied(this.summary);
  final String summary;
}

@model
final class WatchCancelled extends WatchResult {
  const WatchCancelled();
}

@model
final class WatchUnknown extends WatchResult {
  const WatchUnknown();
}

@model
final class WatchStale extends WatchResult {
  const WatchStale();
}

@model
final class WatchDenied extends WatchResult {
  const WatchDenied();
}

/// Synchronous transitions let registration observe a consistent snapshot,
/// even when a tool finishes before a transcript reader subscribes.
abstract interface class TurnObserver {
  void started(AgentSessionId id, Iterable<AgentSessionId> senders);
  void received(AgentSessionId id, Iterable<AgentSessionId> senders);
  void invoked(AgentSessionId id, ToolCall call);
  void replied(AgentSessionId id, ToolCallResponse response);
  void ended(AgentSessionId id, TurnEnded outcome);
}

final class _Target {
  _Target(
    this.owner,
    this.role,
    this.label,
    this.events,
    this.ref, {
    this.callId,
  });

  final AgentSessionId owner;
  final SessionRole role;
  final String label;
  final Set<WatchEvent> events;
  String ref;
  final String? callId;
  String? outcome;

  String get reference =>
      events.contains(WatchEvent.turn) ? '$label turn [$ref]' : '$label [$ref]';

  String summary(String result) {
    if (!events.contains(WatchEvent.turn)) return '$label $result.';
    return switch (result) {
      'succeeded' => '$label finished its turn.',
      'cancelled' => '$label’s turn was cancelled.',
      _ => '$label’s turn $result.',
    };
  }

  String get workReference =>
      events.contains(WatchEvent.job) ? 'Job $reference' : 'Tool $reference';
}

/// An approval is current only for the lifetime of its UI request.
final class _PendingApproval {
  _PendingApproval(this.target, this.requestId);

  final _Target target;
  final String requestId;
  final deliveries = <String, AgentSession>{};

  void withdraw() {
    for (final entry in deliveries.entries) {
      entry.value.followUps.discard([entry.key]);
    }
  }
}

final class _Watch {
  _Watch(this.watcher, this.target, this.event);
  final AgentSession watcher;
  final _Target target;
  final WatchEvent event;
}

/// Watches agents.
@PartOf(AgentRepository)
final class WatchRegistry implements TurnObserver {
  WatchRegistry() {
    _trackPrimary();
  }

  String generation = const Uuid().v7();
  int _issued = 0;
  final _targets = <String, _Target>{};
  final _agents = <AgentSessionId, _Target>{};
  final _turns = <AgentSessionId, _Target>{};
  final _calls = <AgentSessionId, Map<String, _Target>>{};
  final _watches = <String, _Watch>{};
  final _recent = <String>[];
  _PendingApproval? _approval;
  AgentSession? _awaitingTurn;

  String _issue() => '$generation.${++_issued}';

  _Target _offer(
    AgentSessionId owner,
    SessionRole role,
    String label,
    Set<WatchEvent> events, {
    String? callId,
  }) {
    final target = _Target(
      owner,
      role,
      label,
      events,
      _issue(),
      callId: callId,
    );
    _targets[target.ref] = target;
    return target;
  }

  void _trackPrimary() {
    _agents[primaryAgentSessionId] = _offer(
      primaryAgentSessionId,
      SessionRole.primary,
      primaryAgentName,
      {WatchEvent.approval},
    );
  }

  void workerStarted(AgentSessionId id, AgentName name) {
    _agents[id] = _offer(id, SessionRole.worker, name, {
      WatchEvent.agent,
      WatchEvent.approval,
    });
  }

  void workerEnded(AgentSessionId id, RunOutcome outcome) {
    final target = _agents.remove(id);
    if (target == null) return;
    if (_approval?.target == target) approvalChanged(null, null);
    // The primary receives the worker's ordinary settlement message.
    _finish(target, outcome.status, deliveredTo: primaryAgentSessionId);
  }

  /// A call can have several messages in the same pending batch. They
  /// will all be received in the same turn and need one notification.
  Sent followReply(AgentSession voice) {
    _awaitingTurn = voice;
    return const Sent(notice: ReplyNotice.turnEnded);
  }

  @override
  void started(AgentSessionId id, Iterable<AgentSessionId> senders) {
    final agent = _agents[id];
    if (agent == null) return;
    _turns[id] = _offer(id, agent.role, agent.label, {
      WatchEvent.turn,
    });
    received(id, senders);
  }

  /// The receiving turn is only known once a batch leaves the queue.
  @override
  void received(AgentSessionId id, Iterable<AgentSessionId> senders) {
    if (id != primaryAgentSessionId) return;
    final voice = _awaitingTurn;
    if (voice == null || !senders.contains(voice.id)) return;
    _awaitingTurn = null;
    final turn = _turns[id];
    if (turn == null) return;
    register(voice, SessionRole.voice, turn.ref, WatchEvent.turn);
  }

  @override
  void invoked(AgentSessionId id, ToolCall call) {
    final agent = _agents[id];
    if (agent == null) return;
    final calls = _calls.putIfAbsent(id, () => {});
    calls[call.id] = _offer(id, agent.role, '${agent.label} ${call.name}', {
      WatchEvent.tool,
    }, callId: call.id);
  }

  @override
  void replied(AgentSessionId id, ToolCallResponse response) {
    final target = _calls[id]?[response.callId];
    if (target == null) return;
    if (response is ToolCallInBackground ||
        target.events.contains(WatchEvent.job)) {
      target.events.add(WatchEvent.job);
      return;
    }
    _finish(target, toolOutcome(response));
  }

  @override
  void ended(AgentSessionId id, TurnEnded outcome) {
    final turn = _turns.remove(id);
    if (turn == null) return;
    final result = switch (outcome) {
      TurnStopped() => 'cancelled',
      TurnErrored() => 'failed',
      TurnFinished() => 'succeeded',
    };
    for (final target in [...?_calls[id]?.values]) {
      if (!target.events.contains(WatchEvent.job)) _finish(target, result);
    }
    _finish(turn, result);
  }

  void background(JobRunningInBackground job) {
    final agent = _agents[job.agentId];
    if (agent == null) return;
    final calls = _calls.putIfAbsent(job.agentId, () => {});
    final target = calls.putIfAbsent(
      job.callId,
      () => _offer(
        job.agentId,
        agent.role,
        '${agent.label} ${job.toolName}',
        {WatchEvent.tool},
        callId: job.callId,
      ),
    );
    target.events.add(WatchEvent.job);
  }

  void report(JobReport report) {
    final target = _calls[report.agentId]?[report.callId];
    if (target == null || !target.events.contains(WatchEvent.job)) return;
    _finish(target, switch (report.outcome) {
      JobSucceeded() => 'succeeded',
      JobCanceled() => 'cancelled',
      JobFailed() => 'failed',
    }, deliveredTo: report.agentId);
  }

  void approvalChanged(AgentSessionId? agent, String? request) {
    final target = _agents[agent];
    final current = _approval;
    if (current?.target == target && current?.requestId == request) return;
    current?.withdraw();
    _approval = null;
    if (target == null || request == null) return;
    _approval = _PendingApproval(target, request);
    _notify(
      target,
      'approval pending in the user interface',
      event: WatchEvent.approval,
    );
  }

  String activity(AgentSessionId id, ConversationState state) {
    final phase = switch (state) {
      TurnInProgress(:final activity) => activity.name,
      ConversationIdle() => 'idle',
    };
    final target = _agents[id];
    final pending = target != null && _approval?.target == target;
    return [
      'Activity: $phase',
      if (pending) 'Approval: pending in Bestie' else 'Approval: none',
      'Watch targets (future events only)',
      if (target != null) 'Agent ${target.reference}',
      if (target?.role == SessionRole.primary)
        for (final worker in _agents.values)
          if (worker.role == SessionRole.worker) 'Agent ${worker.reference}',
      if (_turns[id] case final turn?) turn.reference,
      for (final call in _calls[id]?.values ?? const <_Target>[])
        call.workReference,
    ].join('\n');
  }

  /// A worker may finish its answer while its tools still have work to do.
  String? workerJobs(AgentSessionId id) {
    final calls = _calls[id]?.values;
    if (calls == null) return null;
    final jobs = [
      for (final call in calls)
        if (call.role == SessionRole.worker &&
            call.events.contains(WatchEvent.job))
          call.workReference,
    ];
    return jobs.isEmpty ? null : 'Background work:\n${jobs.join('\n')}';
  }

  WatchResult register(
    AgentSession watcher,
    SessionRole role,
    String ref,
    WatchEvent event,
  ) {
    final target = _targets[ref];
    if (target == null) return _missing(ref);
    if (!role.canWatch(target.role, event) || !target.events.contains(event)) {
      return const WatchDenied();
    }
    if (event == WatchEvent.approval) {
      if (target.outcome != null) return const WatchStale();
      if (_approval?.target == target) {
        return WatchSatisfied(
          '${target.label} has a pending approval in the user interface.',
        );
      }
    }
    if (target.outcome case final outcome?) {
      return WatchSatisfied(target.summary(outcome));
    }
    for (final entry in _watches.entries) {
      final watch = entry.value;
      if (watch.watcher == watcher &&
          watch.target == target &&
          watch.event == event) {
        return WatchRegistered(entry.key);
      }
    }
    final id = _issue();
    _watches[id] = _Watch(watcher, target, event);
    return WatchRegistered(id);
  }

  WatchResult _missing(String id) =>
      id.contains('.') && !id.startsWith('$generation.')
      ? const WatchStale()
      : const WatchUnknown();

  WatchResult cancel(AgentSessionId from, String id) {
    final watch = _watches[id];
    if (watch == null) return _missing(id);
    if (watch.watcher.id != from) return const WatchDenied();
    _watches.remove(id);
    return const WatchCancelled();
  }

  void cancelAll(AgentSessionId id) {
    if (_awaitingTurn?.id == id) _awaitingTurn = null;
    _watches.removeWhere((_, watch) => watch.watcher.id == id);
    _approval?.deliveries.removeWhere((_, watcher) => watcher.id == id);
  }

  void _finish(_Target target, String outcome, {AgentSessionId? deliveredTo}) {
    target.outcome = outcome;
    if (target.callId case final id?) {
      final calls = _calls[target.owner]!..remove(id);
      if (calls.isEmpty) _calls.remove(target.owner);
    }
    _recent.add(target.ref);
    if (_recent.length > 256) _targets.remove(_recent.removeAt(0));
    _notify(target, outcome, deliveredTo: deliveredTo);
  }

  void _notify(
    _Target target,
    String outcome, {
    WatchEvent? event,
    AgentSessionId? deliveredTo,
  }) {
    final deliveries = <AgentSession, List<String>>{};
    final kinds = <WatchEvent>{};
    _watches.removeWhere((id, watch) {
      if (watch.target != target || event != null && event != watch.event) {
        return false;
      }
      if (watch.watcher.id != deliveredTo) {
        deliveries.putIfAbsent(watch.watcher, () => []).add(id);
        kinds.add(watch.event);
      }
      return true;
    });
    for (final entry in deliveries.entries) {
      final notice = WatchFollowUp(
        ids: entry.value,
        target: target.ref,
        agent: target.owner,
        events: kinds.map((e) => e.key).toList(),
        outcome: outcome,
        summary: target.summary(outcome),
      );
      if (event == WatchEvent.approval) {
        _approval?.deliveries[notice.source] = entry.key;
      }
      entry.key.deliver(notice);
    }
  }

  /// Jobs owned by a removed call or by a worker it spawned.
  Map<AgentSessionId, Set<String>> jobsInCut(Set<String> removed) {
    final jobs = <AgentSessionId, Set<String>>{};
    for (final owner in _calls.entries) {
      for (final call in owner.value.entries) {
        if (!call.value.events.contains(WatchEvent.job)) continue;
        if (owner.key == primaryAgentSessionId
            ? removed.contains(call.key)
            : removed.contains(owner.key)) {
          jobs.putIfAbsent(owner.key, () => {}).add(call.key);
        }
      }
    }
    return jobs;
  }

  /// Invalidate old references, then publish fresh ones for surviving work.
  void rewind(Set<String> removed) {
    for (final id in removed) {
      if (id == primaryAgentSessionId) continue;
      _agents.remove(id);
      _turns.remove(id);
      _calls.remove(id);
    }
    _calls[primaryAgentSessionId]?.removeWhere((id, _) => removed.contains(id));
    _refreshTargets();
  }

  void reset() {
    _calls.clear();
    releaseRuntime();
  }

  /// Background jobs belong to the conversation across model changes.
  void releaseRuntime() {
    _agents.clear();
    _turns.clear();
    for (final calls in _calls.values) {
      calls.removeWhere((_, call) => !call.events.contains(WatchEvent.job));
    }
    _calls.removeWhere((_, calls) => calls.isEmpty);
    _refreshTargets();
    _trackPrimary();
  }

  void _refreshTargets() {
    final pending = _approval;
    _awaitingTurn = null;
    generation = const Uuid().v7();
    _targets.clear();
    _recent.clear();
    _watches.clear();
    approvalChanged(null, null);
    for (final target in [
      ..._agents.values,
      ..._turns.values,
      for (final calls in _calls.values) ...calls.values,
    ]) {
      target.ref = _issue();
      _targets[target.ref] = target;
    }
    if (pending != null && _agents.containsValue(pending.target)) {
      approvalChanged(pending.target.owner, pending.requestId);
    }
  }
}

String toolOutcome(ToolCallResponse response) => switch (response) {
  ToolCallInBackground() => 'running in background',
  ToolCallSucceeded() => 'succeeded',
  ToolCallCanceled() => 'cancelled',
  ToolCallFailed() => 'failed',
};
