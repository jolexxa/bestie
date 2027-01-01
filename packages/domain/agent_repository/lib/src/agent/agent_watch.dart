import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/watch_event.dart';
import 'package:agentic_session/agentic_session.dart';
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

/// Read-only proof that one qualified request still owns the prompt.
@model
abstract interface class LiveApproval {
  String get id;
  ToolCallIdentity get identity;
  bool get current;
}

final class _ApprovalAlert implements LiveContext {
  _ApprovalAlert(this.request, this.recipient, this.notice);

  final LiveApproval request;
  final AgentSession recipient;
  final WatchFollowUp notice;

  @override
  String? get text => request.current ? notice.message.body.text : null;

  void withdraw() {
    recipient
      ..unbindContext(this)
      ..followUps.discard([notice.source]);
  }
}

final class _PendingApproval {
  _PendingApproval(this.target, this.request);

  final _Target target;
  final LiveApproval request;
  final deliveries = <_ApprovalAlert>[];

  void withdraw([AgentSessionId? watcher]) {
    deliveries.removeWhere((alert) {
      if (watcher != null && alert.recipient.id != watcher) return false;
      alert.withdraw();
      return true;
    });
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
  AgentSession? voice;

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
    if (_approval?.target == target) approvalChanged(null);
    // The primary receives the worker's ordinary settlement message.
    _finish(target, outcome.status, deliveredTo: primaryAgentSessionId);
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
    final participant = voice;
    if (participant == null || !senders.contains(participant.id)) return;
    final turn = _turns[id];
    if (turn == null) return;
    register(participant, SessionRole.voice, turn.ref, WatchEvent.turn);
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
  void ended(
    AgentSessionId id,
    TurnEnded outcome, {
    required String? originId,
  }) {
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
    _finish(turn, result, originId: originId);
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

  _Target? get _awaitingApproval =>
      _approval?.request.current == true ? _approval?.target : null;

  void approvalChanged(LiveApproval? request) {
    final target = _agents[request?.identity.agentId];
    final current = _approval;
    if (current?.target == target && current?.request.id == request?.id) return;
    current?.withdraw();
    _approval = null;
    if (target == null || request == null || !request.current) return;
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
    final pending = target != null && _awaitingApproval == target;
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
      if (_awaitingApproval == target) {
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
    if (voice?.id == id) voice = null;
    _watches.removeWhere((_, watch) => watch.watcher.id == id);
    _approval?.withdraw(id);
  }

  void _finish(
    _Target target,
    String outcome, {
    AgentSessionId? deliveredTo,
    String? originId,
  }) {
    target.outcome = outcome;
    if (target.callId case final id?) {
      final calls = _calls[target.owner]!..remove(id);
      if (calls.isEmpty) _calls.remove(target.owner);
    }
    _recent.add(target.ref);
    if (_recent.length > 256) _targets.remove(_recent.removeAt(0));
    _notify(target, outcome, deliveredTo: deliveredTo, originId: originId);
  }

  void _notify(
    _Target target,
    String outcome, {
    WatchEvent? event,
    AgentSessionId? deliveredTo,
    String? originId,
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
        transient: event == WatchEvent.approval,
        originId: originId,
        target: target.ref,
        agent: target.owner,
        events: kinds.map((e) => e.key).toList(),
        outcome: outcome,
        summary: target.summary(outcome),
      );
      if (event == WatchEvent.approval) {
        final approval = _approval!;
        final alert = _ApprovalAlert(approval.request, entry.key, notice);
        approval.deliveries.add(alert);
        entry.key.bindContext(alert);
      }
      entry.key.deliver(notice);
    }
  }

  /// Invalidate old references, then publish fresh ones for surviving work.
  void rewind(Set<String> removed) {
    for (final id in removed) {
      if (id == primaryAgentSessionId) continue;
      _agents.remove(id);
      _turns.remove(id);
      _calls.remove(id);
    }
    if (removed.contains(_approval?.request.identity.callId)) {
      approvalChanged(null);
    }
    _calls[primaryAgentSessionId]?.removeWhere((id, _) => removed.contains(id));
    _refreshTargets();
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
    generation = const Uuid().v7();
    _targets.clear();
    _recent.clear();
    _watches.clear();
    approvalChanged(null);
    for (final target in [
      ..._agents.values,
      ..._turns.values,
      for (final calls in _calls.values) ...calls.values,
    ]) {
      target.ref = _issue();
      _targets[target.ref] = target;
    }
    if (pending != null && _agents.containsValue(pending.target)) {
      approvalChanged(pending.request);
    }
  }
}

String toolOutcome(ToolCallResponse response) => switch (response) {
  ToolCallInBackground() => 'running in background',
  ToolCallSucceeded() => 'succeeded',
  ToolCallCanceled() => 'cancelled',
  ToolCallFailed() => 'failed',
};
