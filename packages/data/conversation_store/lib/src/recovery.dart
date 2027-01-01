part of 'conversation_catalog.dart';

/// Interrupted attempts are closed in a single transaction without redispatch.
final class _Recovery {
  _Recovery(this._state, this._ids);

  final SessionRestored _state;
  final Uuid _ids;
  final _changes = <HistoryOperation>[];
  final _rows = <String, MessageEntry>{};
  final _results = <String, CallEvidence>{};
  final _steps = <String, PositionChanged>{};
  final _handoffs = <ToolCallIdentity, CallEvidence>{};
  final _reports = <ToolCallIdentity, DeliveredJobReport>{};
  final _assignments = <String, _UnreportedAssignment>{};
  final DateTime _now = clock.now();

  Future<ReadSessionResult> apply(ConversationStore store) async {
    if (_inspect() case final failure?) return failure;
    for (final tip in _state.revision.positions.entries) {
      final position = tip.value;
      final unfinished = switch (position.outcome) {
        HistoryOutcome.stopping => true,
        null => position.responseId != null || position.assignmentId != null,
        _ => false,
      };
      if (!unfinished && !_steps.containsKey(tip.key)) continue;
      if (!_close(tip.key, position)) {
        return const SessionUnreadable('Unrecognized pending tool group.');
      }
    }
    for (final assignment in _assignments.values) {
      _changes.addAll(assignment.settle(_state, _ids));
    }
    for (final MapEntry(key: identity, value: result) in _handoffs.entries) {
      if (_reports.containsKey(identity)) continue;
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

  SessionUnreadable? _inspect() {
    for (final op in _state.revision.operations) {
      switch (op) {
        case PositionChanged(:final calls, :final entries):
          if (op.outcome == HistoryOutcome.interrupted) {
            _assignments.remove(op.assignmentId);
          } else {
            _assignments[op.assignmentId]?.advance(op);
          }
          final pending = _steps.remove(op.agentId);
          if (pending != null && !_joined(pending.calls, entries)) {
            return const SessionUnreadable('Incomplete tool join.');
          }
          if (calls.isNotEmpty) {
            if (op.responseId == null) {
              return const SessionUnreadable('Missing tool response ID.');
            }
            _steps[op.agentId] = op;
          }
        case CallEvidence():
          final step = _steps[op.agentId];
          if (step == null ||
              op.stepId != step.id ||
              !step.calls.contains(op.callId)) {
            return const SessionUnreadable('Unmatched tool evidence.');
          }
          if (_results.containsKey(op.callId)) {
            return const SessionUnreadable('Duplicate tool evidence.');
          }
          _results[op.callId] = op;
          if (op.handoff) {
            final identity = ToolCallIdentity(
              conversationId: _state.session.id,
              agentId: op.agentId,
              responseId: step.responseId!,
              callId: op.callId,
            );
            _handoffs[identity] = op;
          }
        case ReportDelivery(:final report):
          final evidence = _handoffs[report.identity];
          if (op.agentId != op.recipientId ||
              op.agentId != report.identity.agentId) {
            return const SessionUnreadable('Misdirected job report.');
          }
          if (evidence == null ||
              op.producerId != evidence.id ||
              evidence.response.toolName != report.toolName) {
            return const SessionUnreadable('Unmatched job report.');
          }
          final prior = _reports[report.identity];
          if (prior != null && !report.resolves(prior)) {
            return const SessionUnreadable('Conflicting job reports.');
          }
          _reports[report.identity] = report;
        case MessageDelivery(:final opens?):
          _assignments[opens.id] = _UnreportedAssignment(op);
        case MessageDelivery(:final message):
          final assignment = _assignments[message.assignmentId];
          if (message.body is SettledBody &&
              assignment?.opening.recipientId == message.from &&
              assignment?.opening.agentId == op.recipientId) {
            _assignments.remove(message.assignmentId);
          }
        case AssignmentStop(:final assignmentId):
          _assignments[assignmentId]?.stop = op;
        case HistoryEffect():
          break;
      }
    }
    return null;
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
      if (name == null) return false;
      if (evidence != null && evidence.response.toolName != name) {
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
    final worker = _assignments[position.assignmentId];
    final stop = worker?.stop;
    final closed = PositionChanged(
      id: _ids.v7(),
      agentId: agent,
      previousId: position.id,
      assignmentId: position.assignmentId,
      responseId: position.responseId,
      entries: entries,
      dependencies: {?stop?.id},
      outcome: stop == null
          ? HistoryOutcome.interrupted
          : HistoryOutcome.stopped,
    );
    worker?.advance(closed);
    _changes.add(closed);
    return true;
  }
}

/// Only the last response of each unreported assignment can be its answer.
final class _UnreportedAssignment {
  _UnreportedAssignment(this.opening);

  final MessageDelivery opening;
  final _answer = <HistoryEntry>[];
  PositionChanged? _last;
  AssignmentStop? stop;

  void advance(PositionChanged step) {
    if (step.responseId != _last?.responseId) _answer.clear();
    _answer.addAll(step.entries);
    _last = step;
  }

  Iterable<HistoryOperation> settle(SessionRestored state, Uuid ids) sync* {
    final worker = opening.recipientId;
    final assignment = opening.opens!;
    final started = _last;
    final terminal =
        started ??
        PositionChanged(
          id: ids.v7(),
          agentId: worker,
          previousId: state.revision.positions[worker]?.id,
          assignmentId: assignment.id,
          dependencies: {opening.id, ?stop?.id},
          outcome: stop == null
              ? HistoryOutcome.failed
              : HistoryOutcome.stopped,
        );
    if (started == null) yield terminal;
    final outcome = switch (terminal.outcome) {
      HistoryOutcome.completed => RunFinished(tokens: _answerTokens(state)),
      HistoryOutcome.stopped => const RunStopped(),
      _ => RunFailed(
        summary: started == null
            ? 'Interrupted before the assignment started.'
            : 'No successful outcome was recorded.',
      ),
    };
    yield MessageDelivery(
      id: ids.v7(),
      agentId: worker,
      producerId: terminal.id,
      dependencies: {opening.id},
      recipientId: opening.agentId,
      message: AgentMessage(
        from: worker,
        name: AgentName(assignment.name),
        assignmentId: assignment.id,
        body: SettledBody(outcome),
      ),
    );
  }

  int _answerTokens(SessionRestored state) {
    final entries = [for (final row in _answer) state.entries[row.id]!];
    return entries.answerParagraphs.fold(
      0,
      (total, block) => total + block.tokensIn(block.text),
    );
  }
}
