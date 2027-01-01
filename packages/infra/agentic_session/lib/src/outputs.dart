part of 'agentic_session.dart';

/// A file is readable only through the operation that observed it.
final class _Outputs implements ToolOutputAccess {
  _Outputs(this._owner);

  final AgenticSession _owner;
  final _active = <String, ToolOutput>{};
  final _reads = <ToolCallIdentity, Set<String>>{};
  final _running = <ToolCallIdentity, JobRunningInBackground>{};
  final _updated = BehaviorSubject<int>.seeded(0);

  final _registrations = <ToolCallIdentity, _Registration>{};

  ToolRegistration? claim(ToolCallIdentity identity) {
    final entry = _registrations[identity];
    if (entry == null || entry.claimed) return null;
    entry.claimed = true;
    return entry;
  }

  List<JobRunningInBackground> jobs(String agentId) => List.unmodifiable([
    for (final job in _running.values)
      if (job.agentId == agentId &&
          _registrations[job.identity]?.retained == true)
        job,
  ]);

  bool background(JobRunningInBackground job) {
    final identity = job.identity;
    final entry = _registrations[identity];
    if (entry == null ||
        !entry.claimed ||
        !entry.retained ||
        job.toolName != _active[identity.callId]?.toolName ||
        _running.containsKey(identity)) {
      return false;
    }
    _running[identity] = job;
    _updated.add(_updated.value + 1);
    return true;
  }

  bool jobEnded(ToolCallIdentity identity) {
    if (_running.remove(identity) == null) return false;
    final registration = _registrations[identity]!;
    _owner.release(registration.id);
    _updated.add(_updated.value + 1);
    return true;
  }

  Future<bool> settledJob(ToolCallIdentity identity, String toolName) async {
    final entry = _registrations[identity];
    if (entry == null || !entry.claimed) return false;
    await entry.receipt.future;
    await entry.resumed;
    return entry.retained &&
        handoff(identity, toolName) != null &&
        _owner._writer.report(identity.callId) == null;
  }

  CallEvidence? handoff(ToolCallIdentity identity, String toolName) {
    final evidence = _owner._writer.result(identity.callId);
    if (evidence == null || !evidence.handoff) return null;
    if (evidence.response.toolName != toolName) return null;
    return _identity(evidence) == identity ? evidence : null;
  }

  bool started(Turn turn, ToolCall call) {
    if (!turn.current ||
        _active.containsKey(call.id) ||
        _owner._writer.result(call.id) != null ||
        !turn.lastEntries
            .whereType<MessageEntry>()
            .expand((row) => row.entry.toolCallBlocks)
            .any((block) => block.toolCall == call)) {
      return false;
    }
    final identity = ToolCallIdentity(
      conversationId: _owner.id,
      agentId: turn.agentId,
      responseId: turn.responseId,
      callId: call.id,
    );
    final id = _owner._newId();
    final work = LiveReservation(
      id: id,
      dependencies: {turn.stepId},
      foregroundStepId: turn.stepId,
    );
    if (!_owner.register(work)) return false;
    _registrations[identity] = _Registration(this, id, identity);
    _active[call.id] = ToolOutput(
      identity: identity,
      toolName: call.name,
      evidenceId: turn.stepId,
      readableBytes: null,
    );
    _updated.add(_updated.value + 1);
    return true;
  }

  LiveReservation? foreground(ToolCallIdentity caller) {
    final registration = _registrations[caller];
    if (_active[caller.callId]?.identity != caller ||
        registration == null ||
        !registration.current) {
      return null;
    }
    return _owner._live[registration.id];
  }

  void observe(ToolCallIdentity reader, Iterable<String> witnesses) {
    final active = _active[reader.callId];
    final entry = _registrations[reader];
    if (active?.identity != reader || entry == null || !entry.current) return;
    final observed = (_reads[reader] ??= {})..addAll(witnesses);
    _owner._live[entry.id] = LiveReservation(
      id: entry.id,
      foregroundStepId: active!.evidenceId,
      dependencies: {active.evidenceId, ...observed},
    );
  }

  Set<String> observed(String callId) =>
      _reads.remove(_active[callId]?.identity) ?? {};

  void revoke(Set<String> revoked) {
    for (final entry in _registrations.values.toList()) {
      if (!revoked.contains(entry.id)) continue;
      _active.remove(entry.identity.callId);
      _reads.remove(entry.identity);
      if (!entry.receipt.isCompleted) entry.receipt.complete();
      if (!entry.claimed) entry.release();
    }
  }

  void ended(String callId) {
    final identity = _active.remove(callId)?.identity;
    final entry = _registrations[identity];
    if (entry != null) {
      final evidence = _owner._writer.result(callId);
      if (evidence != null &&
          evidence.handoff &&
          _running.containsKey(identity)) {
        _owner._live[entry.id] = LiveReservation(
          id: entry.id,
          dependencies: {evidence.id},
        );
      }
      entry.receipt.complete();
      if (!entry.claimed) entry.release();
    }
    _updated.add(_updated.value + 1);
  }

  @override
  Iterable<ToolOutput> get newest sync* {
    final revision = _owner._revision;
    for (final result
        in revision.operations.whereType<CallEvidence>().toList().reversed) {
      final output = _settled(result);
      if (output != null) yield output;
    }
  }

  ToolCallIdentity? _identity(CallEvidence evidence) {
    final step = _owner._writer.step(evidence.stepId);
    final response = step.responseId;
    if (response == null || step.agentId != evidence.agentId) return null;
    return ToolCallIdentity(
      conversationId: _owner.id,
      agentId: step.agentId,
      responseId: response,
      callId: evidence.callId,
    );
  }

  ToolOutput? _settled(CallEvidence evidence) {
    final identity = _identity(evidence);
    if (identity == null) return null;
    final latest = _owner._writer.report(evidence.callId);
    final report = latest?.report.identity == identity ? latest : null;
    final bytes = report?.report.readableBytes ?? evidence.readableBytes;
    final live =
        evidence.handoff &&
        _running.containsKey(identity) &&
        _registrations[identity]?.retained == true;
    if (!live && (bytes == null || bytes < 0)) return null;
    return ToolOutput(
      identity: identity,
      toolName: evidence.response.toolName,
      evidenceId: report?.id ?? evidence.id,
      readableBytes: live ? null : bytes,
    );
  }

  ToolOutput? _selected(String agentId, String callId, ToolOutputKind? kind) {
    final evidence = _owner._writer.result(callId);
    final output = evidence == null ? _active[callId] : _settled(evidence);
    if (output == null || output.identity.agentId != agentId) return null;
    if (kind != null && output.kind != kind) return null;
    if (evidence == null && _registrations[output.identity]?.retained != true) {
      return null;
    }
    return _owner._writer.contains(output.evidenceId) ? output : null;
  }

  @override
  ToolOutput? lookup(
    String agentId,
    String callId, {
    ToolCallIdentity? reader,
    ToolOutputKind? kind,
  }) {
    if (_owner._closed) return null;
    final selected = _selected(agentId, callId, kind);
    if (reader == null) return selected;
    if (reader.agentId != agentId ||
        _active[reader.callId]?.identity != reader) {
      return null;
    }
    if (_registrations[reader]?.current != true) return null;
    final witness =
        selected?.evidenceId ?? _owner._revision.positions[agentId]?.id;
    if (witness != null) observe(reader, [witness]);
    return selected;
  }

  @override
  Stream<ToolOutput?> watch(String agentId, String callId) => Rx.combineLatest2(
    _owner.selected,
    _updated,
    (_, _) => lookup(agentId, callId),
  ).distinct();

  Future<void> dispose() => _updated.close();
}

final class _Registration implements ToolRegistration {
  _Registration(this._outputs, this.id, this.identity);

  final _Outputs _outputs;
  final String id;
  final ToolCallIdentity identity;
  final receipt = Completer<void>();
  bool claimed = false;

  bool get retained =>
      !_outputs._owner._revoked.contains(id) &&
      identical(_outputs._registrations[identity], this);

  @override
  Future<void> get resumed => _outputs._owner.resumed;

  @override
  bool get current => _outputs._owner.authorized(id);

  @override
  void release() {
    if (!identical(_outputs._registrations[identity], this)) return;
    _outputs._registrations.remove(identity);
    _outputs._running.remove(identity);
    _outputs._owner.release(id);
    _outputs._updated.add(_outputs._updated.value + 1);
  }
}
