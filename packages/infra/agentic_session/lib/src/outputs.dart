part of 'agentic_session.dart';

/// A file is readable only through the operation that observed it.
final class _Outputs implements ToolOutputAccess {
  _Outputs(this._owner);

  final AgenticSession _owner;
  final _active = <String, ToolOutput>{};
  final _reads = <ToolCallIdentity, Set<String>>{};
  final _updated = BehaviorSubject<int>.seeded(0);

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
    _active[call.id] = ToolOutput(
      identity: ToolCallIdentity(
        conversationId: _owner.id,
        agentId: turn.agentId,
        responseId: turn.responseId,
        callId: call.id,
      ),
      toolName: call.name,
      evidenceId: turn.stepId,
      readableBytes: null,
    );
    _updated.add(_updated.value + 1);
    return true;
  }

  Set<String> observed(String callId) =>
      _reads.remove(_active[callId]?.identity) ?? {};

  void ended(String callId) {
    _active.remove(callId);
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

  ToolOutput? _settled(CallEvidence evidence) {
    final step = _owner._writer.step(evidence.stepId);
    final response = step.responseId;
    final report = _owner._writer.report(evidence.callId);
    final bytes = report?.report.readableBytes ?? evidence.readableBytes;
    if (bytes == null || response == null || bytes < 0) return null;
    return ToolOutput(
      identity: ToolCallIdentity(
        conversationId: _owner.id,
        agentId: step.agentId,
        responseId: response,
        callId: evidence.callId,
      ),
      toolName: evidence.response.toolName,
      evidenceId: report?.id ?? evidence.id,
      readableBytes: bytes,
    );
  }

  @override
  ToolOutput? lookup(
    String agentId,
    String callId, {
    ToolCallIdentity? reader,
  }) {
    if (_owner._closed) return null;
    final evidence = _owner._writer.result(callId);
    final output = evidence == null ? _active[callId] : _settled(evidence);
    final permitted =
        output != null &&
        output.identity.agentId == agentId &&
        _owner._writer.contains(output.evidenceId);
    if (reader != null) {
      final active = _active[reader.callId];
      if (reader.agentId != agentId ||
          active?.identity != reader ||
          !_owner._writer.contains(active!.evidenceId)) {
        return null;
      }
      final witness = permitted
          ? output.evidenceId
          : _owner._revision.positions[agentId]?.id;
      if (witness != null) (_reads[reader] ??= {}).add(witness);
    }
    return permitted ? output : null;
  }

  @override
  Stream<ToolOutput?> watch(String agentId, String callId) => Rx.combineLatest2(
    _owner.selected,
    _updated,
    (_, _) => lookup(agentId, callId),
  ).distinct();

  Future<void> dispose() => _updated.close();
}
