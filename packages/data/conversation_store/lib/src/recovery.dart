part of 'conversation_catalog.dart';

/// Reopening closes abandoned attempts in one transaction. It never resumes
/// an assignment or dispatches a call.
final class _Recovery {
  _Recovery(this._state, this._ids);

  final SessionRestored _state;
  final Uuid _ids;
  final _changes = <HistoryOperation>[];
  final _rows = <String, MessageEntry>{};
  final _results = <String, CallEvidence>{};
  final _steps = <String, PositionChanged>{};
  final _reported = <ToolCallIdentity>{};
  final _attempts = <String, String>{};
  final DateTime _now = clock.now();

  Future<ReadSessionResult> apply(ConversationStore store) async {
    for (final op in _state.revision.operations) {
      switch (op) {
        case PositionChanged(:final calls, :final entries):
          final pending = _steps.remove(op.agentId);
          if (pending != null && !_joined(pending.calls, entries)) {
            return const SessionUnreadable('Incomplete tool join.');
          }
          if (calls.isNotEmpty) {
            _steps[op.agentId] = op;
            _attempts[op.id] = op.responseId!;
          }
        case CallEvidence():
          _results[op.callId] = op;
        case ReportDelivery():
          if (op.agentId == op.recipientId) {
            _reported.add(op.report.identity);
          }
        case MessageDelivery() || HistoryEffect():
          break;
      }
    }

    for (final tip in _state.revision.positions.entries) {
      final position = tip.value;
      final unfinished =
          position.outcome == HistoryOutcome.stopping ||
          (position.outcome == null &&
              (position.responseId != null || position.assignmentId != null));
      if (unfinished || _steps.containsKey(tip.key)) {
        if (!_close(tip.key, position)) {
          return const SessionUnreadable('Unrecognized pending tool group.');
        }
      }
    }
    for (final result in _results.values) {
      if (!result.handoff) continue;
      final identity = ToolCallIdentity(
        conversationId: _state.session.id,
        agentId: result.agentId,
        responseId: _attempts[result.stepId]!,
        callId: result.callId,
      );
      if (!_reported.contains(identity)) {
        _changes.add(
          ReportDelivery(
            id: _ids.v7(),
            agentId: result.agentId,
            producerId: result.id,
            recipientId: result.agentId,
            report: DeliveredJobReport(
              identity: identity,
              toolName: result.response.toolName,
              succeeded: false,
              unknown: true,
              body: 'No final result was recorded before interruption.',
            ),
          ),
        );
      }
    }
    if (_changes.isEmpty) return _state;
    final revision = _state.revision.append(
      id: _ids.v7(),
      operations: _changes,
    );
    final change = SessionChange(
      session: _state.session,
      revision: revision,
      entries: _rows.values,
      draft: _state.draft,
      updatedAt: _now,
    );
    final result = await store.commit(change);
    final outcome = result is CommitUnknown
        ? await store.reconcile(change)
        : result;
    return switch (outcome) {
      Committed() => SessionRestored(
        session: change.session,
        revision: revision,
        draft: change.draft,
        updatedAt: change.updatedAt,
        entries: {..._state.entries, ..._rows},
      ),
      WriteConflict() => const SessionUnreadable('Recovery write conflict.'),
      RolledBack(:final reason) ||
      CommitUnknown(:final reason) => SessionUnreadable(reason),
    };
  }

  static bool _joined(List<String> calls, List<HistoryEntry> entries) {
    if (entries.length != calls.length) return false;
    for (var i = 0; i < calls.length; i++) {
      if (entries[i].callId != calls[i]) return false;
    }
    return true;
  }

  bool _close(String agent, AgentPosition position) {
    final step = _steps[agent];
    final calls = <String, String>{
      if (step != null)
        for (final placement in step.entries)
          if (_state.entries[placement.id] case MessageEntry(:final entry))
            for (final block in entry.toolCallBlocks)
              block.toolCall.id: block.toolCall.name,
    };
    final entries = <HistoryEntry>[];
    var parent = position.headId;
    for (final call in step?.calls ?? const <String>[]) {
      final name = calls.remove(call);
      final evidence = _results[call];
      if (name == null ||
          evidence != null &&
              (evidence.agentId != agent ||
                  evidence.stepId != step!.id ||
                  evidence.response.toolName != name)) {
        return false;
      }
      final id = _ids.v7obj();
      entries.add(
        HistoryEntry(
          id: id.uuid,
          parentId: parent,
          callId: call,
          evidenceId: evidence?.id,
        ),
      );
      _rows[id.uuid] = MessageEntry(
        id: id.uuid,
        timestamp: _now,
        responseId: 0,
        entry: TranscriptEntry(
          id: TranscriptEntryId(id),
          role: Role.tool,
          name: name,
          blocks: [
            TranscriptToolCallResponseBlock(
              id: TranscriptBlockId(_ids.v7obj()),
              response:
                  evidence?.response ??
                  ToolCallCanceled(
                    callId: call,
                    toolName: name,
                    message:
                        'Interrupted before a result was recorded. '
                        'The external outcome is unknown.',
                  ),
            ),
          ],
        ),
      );
      parent = id.uuid;
    }
    if (calls.isNotEmpty) return false;
    _changes.add(
      PositionChanged(
        id: _ids.v7(),
        agentId: agent,
        previousId: position.id,
        assignmentId: position.assignmentId,
        responseId: position.responseId,
        entries: entries,
        outcome: HistoryOutcome.interrupted,
      ),
    );
    return true;
  }
}
