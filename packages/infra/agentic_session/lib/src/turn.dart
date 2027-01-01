part of 'agentic_session.dart';

sealed class BeginTurnResult {
  const BeginTurnResult();
}

final class TurnUnavailable extends BeginTurnResult {
  const TurnUnavailable();
}

final class AdmissionFailed extends BeginTurnResult {
  const AdmissionFailed(this.failure);
  final CommitResult failure;
}

final class TurnAdmitted extends BeginTurnResult {
  const TurnAdmitted(this.turn);
  final Turn turn;
}

bool _invalidMessage(MessageEntry row) =>
    row.entry.role != Role.user ||
    row.entry.blocks.isEmpty ||
    row.entry.blocks.every(
      (block) => block is TranscriptParagraphBlock && block.text.trim().isEmpty,
    );

extension SessionTurns on AgenticSession {
  Future<BeginTurnResult> beginTurn({
    required String agentId,
    List<MessageEntry> messages = const [],
    String? draftId,
    String? assignmentId,
    Set<String> dependencies = const {},
    bool compact = false,
  }) async {
    final before = _revision;
    final position = before.positions[agentId];
    final draft = agentId == primaryId ? selected.value.draft : null;
    if (messages.any(_invalidMessage) ||
        compact && (messages.isNotEmpty || draft != null) ||
        !canDispatch ||
        _writer.reserved(agentId) ||
        position == null && assignmentId == null ||
        position?.responseId != null && position?.outcome == null ||
        draft?.id != draftId ||
        draft != null && messages.isEmpty) {
      return const TurnUnavailable();
    }
    final responseId = _newId();
    final retry = draft != null && _unchanged(draft, messages);
    final turn = Turn._(this, agentId, responseId, assignmentId, retry);
    final CommitResult result;
    if (retry) {
      final admission = draft.original.retry(
        id: _newId(),
        responseId: responseId,
        revision: before,
      );
      if (admission == null) return const TurnUnavailable();
      result = await _writer.append(
        id: _newId(),
        operations: [admission],
        resolvingDraft: draftId,
      );
    } else {
      final batch = turn._inputs(messages, includeWaiting: !compact);
      if (!compact && batch.entries.isEmpty) return const TurnUnavailable();
      result = await turn._advance(
        batch.entries,
        admission: batch.admission,
        dependencies: dependencies,
        draftId: draftId,
      );
    }
    if (result is! Committed) return AdmissionFailed(result);
    return TurnAdmitted(turn);
  }

  bool _unchanged(RewindDraft draft, List<MessageEntry> messages) {
    final original = draft.original.entries
        .map((e) => selected.value.entries[e.id])
        .whereType<MessageEntry>()
        .toList();
    if (original.length != messages.length) return false;
    for (var i = 0; i < original.length; i++) {
      final a = original[i];
      final b = messages[i];
      if (a.origin != b.origin ||
          a.entry.blocks.length != b.entry.blocks.length) {
        return false;
      }
      for (var n = 0; n < a.entry.blocks.length; n++) {
        final left = a.entry.blocks[n];
        final right = b.entry.blocks[n];
        if (left is TranscriptParagraphBlock &&
            right is TranscriptParagraphBlock) {
          if (left.text != right.text) return false;
        } else if (left != right) {
          return false;
        }
      }
    }
    return true;
  }

  MessageEntry _reply(String id, ToolCallResponse response) => MessageEntry(
    id: id,
    timestamp: clock.now(),
    responseId: 0,
    entry: TranscriptEntry(
      id: TranscriptEntryId(UuidValue.fromString(id)),
      role: Role.tool,
      name: response.toolName,
      blocks: [
        TranscriptToolCallResponseBlock(
          id: TranscriptBlockId(_ids.v7obj()),
          response: response,
        ),
      ],
    ),
  );
}

final class _Batch {
  const _Batch(this.entries, this.admission);
  final List<ConversationEntry> entries;
  final Admission admission;
}

/// An attempt is bound to the agent that admitted it. It cannot append to
/// another attempt, even after a rewind selects the same entry IDs.
final class Turn {
  Turn._(
    this._session,
    this.agentId,
    this.responseId,
    this.assignmentId,
    this.retry,
  );

  final AgenticSession _session;
  final String agentId;
  final String responseId;
  final String? assignmentId;
  final bool retry;

  SessionRevision get _revision => _session._revision;
  AgentPosition? get _position => _revision.positions[agentId];
  bool get current =>
      _session.canDispatch &&
      _position?.responseId == responseId &&
      _position?.outcome == null;

  _Batch _inputs(List<MessageEntry> messages, {required bool includeWaiting}) {
    final deliveries = includeWaiting
        ? _revision.waiting(agentId).toList()
        : const <Delivery>[];
    final entries = <ConversationEntry>[
      for (final delivery in deliveries)
        switch (delivery) {
          MessageDelivery(:final message) => AgentMessageEntry(
            id: _session._newId(),
            timestamp: clock.now(),
            responseId: 0,
            messages: [message],
          ),
          ReportDelivery(:final report) => JobReportEntry(
            id: _session._newId(),
            timestamp: clock.now(),
            responseId: 0,
            reports: [report],
          ),
        },
      ...messages,
    ];
    return _Batch(
      entries,
      Admission(
        preRevisionId: _revision.id,
        userEntryId: messages.firstOrNull?.id,
        consumed: {for (final delivery in deliveries) delivery.id},
      ),
    );
  }

  Future<CommitResult> admit(List<MessageEntry> steering) {
    if (!current || _step.calls.isNotEmpty || steering.any(_invalidMessage)) {
      return Future.value(const WriteConflict());
    }
    final batch = _inputs(steering, includeWaiting: !retry);
    if (batch.entries.isEmpty) return Future.value(const Committed());
    return _advance(batch.entries, admission: batch.admission);
  }

  Future<CommitResult> seal(
    List<ConversationEntry> entries, {
    Set<String> dependencies = const {},
  }) {
    if (!current ||
        _step.calls.isNotEmpty ||
        entries.whereType<MessageEntry>().any(
          (row) =>
              row.entry.role != Role.assistant ||
              row.entry.toolResponseBlocks.isNotEmpty,
        )) {
      return Future.value(const WriteConflict());
    }
    return _advance(
      entries,
      dependencies: dependencies,
      calls: [
        for (final row in entries.whereType<MessageEntry>())
          for (final call in row.entry.toolCallBlocks) call.toolCall.id,
      ],
    );
  }

  Future<CommitResult> acknowledge(
    ToolCallResponse response, {
    Set<String> dependencies = const {},
    String? artifact,
    int? readableBytes,
  }) {
    if (!current) return Future.value(const WriteConflict());
    final step = _step;
    final calls = step.entries
        .map((row) => _session.selected.value.entries[row.id])
        .whereType<MessageEntry>()
        .expand((row) => row.entry.toolCallBlocks);
    if (!calls.any(
      (block) =>
          block.toolCall.id == response.callId &&
          block.toolCall.name == response.toolName,
    )) {
      return Future.value(const WriteConflict());
    }
    return _session._writer.append(
      id: _session._newId(),
      operations: [
        CallEvidence(
          id: _session._newId(),
          agentId: agentId,
          stepId: step.id,
          response: response,
          artifact: artifact,
          readableBytes: readableBytes,
          dependencies: dependencies,
        ),
      ],
    );
  }

  PositionChanged get _step => _session._writer.step(_position!.id!);

  Future<CommitResult> join() {
    if (!current) return Future.value(const WriteConflict());
    final step = _step;
    final results = {
      for (final id in step.calls) id: ?_session._writer.result(id),
    };
    if (step.calls.isEmpty || !step.calls.every(results.containsKey)) {
      return Future.value(const WriteConflict());
    }
    return _advance([
      for (final id in step.calls)
        _session._reply(_session._newId(), results[id]!.response),
    ], replies: results);
  }

  Future<CommitResult> finish(
    HistoryOutcome outcome, {
    List<ConversationEntry> entries = const [],
    List<Delivery> deliveries = const [],
  }) {
    if (!current ||
        _step.calls.isNotEmpty ||
        entries.whereType<MessageEntry>().any(
          (row) =>
              row.entry.role != Role.assistant ||
              row.entry.toolCallBlocks.isNotEmpty ||
              row.entry.toolResponseBlocks.isNotEmpty,
        )) {
      return Future.value(const WriteConflict());
    }
    return _advance(entries, outcome: outcome, deliveries: deliveries);
  }

  Future<CommitResult> _advance(
    List<ConversationEntry> rows, {
    Admission? admission,
    String? draftId,
    HistoryOutcome? outcome,
    Set<String> dependencies = const {},
    List<String> calls = const [],
    Map<String, CallEvidence> replies = const {},
    List<Delivery> deliveries = const [],
  }) {
    final placements = <HistoryEntry>[];
    var parent = _position?.headId;
    for (final entry in rows) {
      final call = entry is MessageEntry
          ? entry.entry.toolResponseBlocks.firstOrNull?.response.callId
          : null;
      placements.add(
        HistoryEntry(
          id: entry.id,
          parentId: parent,
          callId: call,
          evidenceId: replies[call]?.id,
        ),
      );
      parent = entry.id;
    }
    final op = PositionChanged(
      id: _session._newId(),
      agentId: agentId,
      previousId: _position?.id,
      responseId: responseId,
      assignmentId: assignmentId,
      admission: admission,
      entries: placements,
      calls: calls,
      outcome: outcome,
      dependencies: dependencies,
    );
    return _session._writer.append(
      id: _session._newId(),
      operations: [op, ...deliveries],
      entries: rows,
      resolvingDraft: draftId,
    );
  }
}
