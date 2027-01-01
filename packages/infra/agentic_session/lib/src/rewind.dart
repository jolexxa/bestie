part of 'agentic_session.dart';

sealed class RewindResult {
  const RewindResult();
}

final class RewindUnavailable extends RewindResult {
  const RewindUnavailable();
}

final class RewindConfirmation extends RewindResult {
  RewindConfirmation(this.target, Set<String> work, {this.agents = 0})
    : work = Set.unmodifiable(work);
  final int agents;
  int get jobs => work.length - agents;

  final RewindTarget target;
  final Set<String> work;

  bool _covers(RewindTarget current, RewindPlan plan) =>
      current.sessionId == target.sessionId &&
      current.openId == target.openId &&
      current.entryId == target.entryId &&
      current.admissionId == target.admissionId &&
      current.responseId == target.responseId &&
      work.containsAll(plan.displacedWork);
}

final class Rewound extends RewindResult {
  const Rewound(
    this.draft,
    this.revoked, {
    this.removedCalls = const {},
    this.removedParticipants = const {},
  });
  final Set<String> removedCalls;
  final Set<String> removedParticipants;
  final RewindDraft draft;
  final Set<String> revoked;
}

final class RewindSaveFailed extends RewindResult {
  const RewindSaveFailed(this.failure);
  final CommitResult failure;
}

extension SessionRewind on AgenticSession {
  Iterable<RewindTarget> get targets =>
      _revision.targets(openId: openId, sessionId: id);

  Future<RewindResult> rewindTo(
    RewindTarget target, {
    RewindConfirmation? confirmed,
  }) async {
    final primary = _revision.positions[primaryId]!;
    if (!canDispatch ||
        selected.value.draft != null ||
        primary.responseId != null && primary.outcome == null) {
      return const RewindUnavailable();
    }
    final plan = _revision.rewind(
      target: target,
      openId: openId,
      sessionId: id,
      revisionId: _newId(),
      newId: _newId,
      live: _live.values,
    );
    if (plan == null) return const RewindUnavailable();
    if (plan.displacedWork.isNotEmpty &&
        !(confirmed?._covers(target, plan) ?? false)) {
      return RewindConfirmation(
        target,
        plan.displacedWork,
        agents: plan.displacedWork
            .where(
              (id) =>
                  _live[id]?.assignmentId != null ||
                  _live[id]?.participantId != null,
            )
            .length,
      );
    }
    final repairs = _repairEntries(plan);
    _changing = plan;
    _checkout = Completer<void>();
    final result = await _writer.select(
      plan: plan,
      draftId: _newId(),
      repairs: repairs,
    );
    return _settleSelection(plan, result);
  }

  RewindResult _settleSelection(RewindPlan plan, CommitResult result) {
    if (result is CommitUnknown) return RewindSaveFailed(result);
    _changing = null;
    _checkout!.complete();
    _checkout = null;
    if (result is Committed) {
      _revoked.addAll(plan.displacedWork);
      _outputs.revoke(plan.displacedWork);
      final rewind = Rewound(
        selected.value.draft!,
        plan.displacedWork,
        removedCalls: plan.removedCalls,
        removedParticipants: Set.unmodifiable({
          for (final id in plan.displacedWork) ?_live[id]?.participantId,
        }),
      );
      _rewinds.add(rewind);
      return rewind;
    }
    return RewindSaveFailed(result);
  }

  List<MessageEntry> _repairEntries(RewindPlan plan) {
    final existing = selected.value.entries;
    final evidence = {
      for (final op in plan.revision.operations.whereType<CallEvidence>())
        op.id: op.response,
    };
    final names = {
      for (final entry in existing.values.whereType<MessageEntry>())
        for (final block in entry.entry.toolCallBlocks)
          block.toolCall.id: block.toolCall.name,
    };
    return [
      for (final op in plan.revision.changes.whereType<PositionChanged>())
        for (final entry in op.entries)
          if (!existing.containsKey(entry.id))
            _reply(
              entry.id,
              evidence[entry.evidenceId] ??
                  ToolCallCanceled(
                    callId: entry.callId!,
                    toolName: names[entry.callId]!,
                    message: 'The tool call was interrupted.',
                  ),
            ),
    ];
  }

  Future<CommitResult> discardDraft(String draftId) => !canDispatch
      ? Future.value(const WriteConflict())
      : _writer.append(
          id: _newId(),
          operations: const [],
          resolvingDraft: draftId,
        );
}
