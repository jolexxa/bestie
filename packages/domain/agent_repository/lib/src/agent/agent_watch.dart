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
  String? originId;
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

  void withdraw({AgentSessionId? watcher, Set<String>? retained}) {
    deliveries.removeWhere((alert) {
      if (watcher != null && alert.recipient.id != watcher) return false;
      if (retained != null && alert.notice.origins.every(retained.contains)) {
        return false;
      }
      alert.withdraw();
      return true;
    });
  }
}

final class _WatchContext implements CallContext {
  _WatchContext(this.callId, this.id, this.registry);

  @override
  final String callId;
  final String id;
  final WatchRegistry registry;

  @override
  String? get text => registry._watches.containsKey(id)
      ? 'Watch $callId: cancel with ID $id.'
      : null;
}

final class _PendingContext implements CallContext {
  _PendingContext(this.callId, this.registry, this.request);

  final WatchRegistry registry;
  @override
  final String callId;
  final LiveApproval request;

  @override
  String? get text =>
      identical(registry._approval?.request, request) && request.current
      ? 'Watch $callId: approval pending in Bestie.'
      : null;
}

final class _Watch {
  _Watch(this.watcher, this.target, this.event, this.registrationId);
  final String? registrationId;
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

  void workerStarted(
    AgentSessionId id,
    AgentName name, {
    required String originId,
  }) {
    _agents[id] = _offer(id, SessionRole.worker, name, {
      WatchEvent.agent,
      WatchEvent.approval,
    })..originId = originId;
  }

  void workerEnded(
    AgentSessionId id,
    RunOutcome outcome, {
    required String? originId,
  }) {
    final target = _agents.remove(id);
    if (target == null) return;
    if (_approval?.target == target) approvalChanged(null);
    // The primary receives the worker's ordinary settlement message.
    _finish(
      target,
      outcome.status,
      deliveredTo: primaryAgentSessionId,
      originId: originId,
    );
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
  void replied(
    AgentSessionId id,
    ToolCallResponse response, {
    required String? originId,
  }) {
    final target = _calls[id]?[response.callId];
    if (target == null) return;
    if (response is ToolCallInBackground ||
        target.events.contains(WatchEvent.job)) {
      target.originId = originId;
      target.events.add(WatchEvent.job);
      return;
    }
    _finish(target, toolOutcome(response), originId: originId);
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
      if (!target.events.contains(WatchEvent.job)) {
        _finish(target, result, originId: originId);
      }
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

  void report(JobReport report, {required String? originId}) {
    final target = _calls[report.agentId]?[report.callId];
    if (target == null || !target.events.contains(WatchEvent.job)) return;
    _finish(
      target,
      switch (report.outcome) {
        JobSucceeded() => 'succeeded',
        JobCanceled() => 'cancelled',
        JobFailed() => 'failed',
      },
      deliveredTo: report.agentId,
      originId: originId,
    );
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

  Iterable<String> get workerOrigins => _agents.values
      .where((target) => target.role == SessionRole.worker)
      .map((target) => target.originId)
      .nonNulls;

  String? origin(String ref) => _targets[ref]?.originId;

  WatchResult register(
    AgentSession watcher,
    SessionRole role,
    String ref,
    WatchEvent event, {
    String? registrationId,
    String? callId,
  }) {
    final target = _targets[ref];
    if (target == null) return _missing(ref);
    if (!role.canWatch(target.role, event) || !target.events.contains(event)) {
      return const WatchDenied();
    }
    if (event == WatchEvent.approval) {
      if (target.outcome != null) return const WatchStale();
      if (_awaitingApproval == target) {
        if (callId != null) {
          watcher.bindContext(
            _PendingContext(callId, this, _approval!.request),
          );
        }
        return WatchSatisfied('Checked approval for ${target.label}.');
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
        return _registered(watcher, callId, entry.key);
      }
    }
    final id = _issue();
    _watches[id] = _Watch(watcher, target, event, registrationId);
    return _registered(watcher, callId, id);
  }

  WatchRegistered _registered(AgentSession watcher, String? callId, String id) {
    if (callId != null) watcher.bindContext(_WatchContext(callId, id, this));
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
    _approval?.withdraw(watcher: id);
  }

  void _finish(
    _Target target,
    String outcome, {
    required String? originId,
    AgentSessionId? deliveredTo,
  }) {
    target
      ..originId = originId
      ..outcome = outcome;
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
    final deliveries = <AgentSession, Map<String, _Watch>>{};
    _watches.removeWhere((id, watch) {
      if (watch.target != target || event != null && event != watch.event) {
        return false;
      }
      if (watch.watcher.id != deliveredTo) {
        (deliveries[watch.watcher] ??= {})[id] = watch;
      }
      return true;
    });
    for (final entry in deliveries.entries) {
      final notice = WatchFollowUp(
        ids: entry.value.keys.toList(),
        registrations: {
          for (final watch in entry.value.values) ?watch.registrationId,
        },
        transient: event == WatchEvent.approval,
        originId: originId,
        target: target.ref,
        agent: target.owner,
        events: entry.value.values.map((watch) => watch.event.key).toList(),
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

  /// Only live subscriptions cross a selection change. A job belongs to its
  /// handoff and can outlive the worker assignment which started it.
  void rewind(Set<String> removed, SessionRevision selection) {
    generation = const Uuid().v7();
    final retained = <String>{};
    final handoffs = <String, CallEvidence>{};
    for (final operation in selection.operations) {
      retained.add(operation.id);
      if (operation is CallEvidence && operation.handoff) {
        handoffs[operation.callId] = operation;
      }
    }
    _agents.removeWhere((id, _) => removed.contains(id));
    _turns.removeWhere((id, _) => removed.contains(id));
    for (final calls in _calls.values) {
      calls.removeWhere((id, target) {
        final handoff = handoffs[id];
        if (handoff != null && handoff.agentId == target.owner) {
          target.originId = handoff.id;
          return false;
        }
        return removed.contains(id) ||
            removed.contains(target.owner) ||
            target.originId != null && !retained.contains(target.originId);
      });
    }
    _calls.removeWhere((_, calls) => calls.isEmpty);
    _recent.removeWhere((ref) => !retained.contains(origin(ref)));
    final current = {
      ..._recent,
      for (final agent in _agents.values) agent.ref,
      for (final turn in _turns.values) turn.ref,
      for (final calls in _calls.values)
        for (final call in calls.values) call.ref,
    };
    _targets.removeWhere((ref, _) => !current.contains(ref));
    _watches.removeWhere(
      (_, watch) =>
          !current.contains(watch.target.ref) ||
          removed.contains(watch.watcher.id) ||
          watch.registrationId != null &&
              !retained.contains(watch.registrationId),
    );

    if (_approval case final pending?) {
      if (!current.contains(pending.target.ref) ||
          removed.contains(pending.request.identity.callId)) {
        approvalChanged(null);
      } else {
        pending.withdraw(retained: retained);
      }
    }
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
  }
}

String toolOutcome(ToolCallResponse response) => switch (response) {
  ToolCallInBackground() => 'running in background',
  ToolCallSucceeded() => 'succeeded',
  ToolCallCanceled() => 'cancelled',
  ToolCallFailed() => 'failed',
};
