part of 'session_revision.dart';

final class RewindTarget {
  const RewindTarget({
    required this.openId,
    required this.sessionId,
    required this.admissionId,
    required this.responseId,
    required this.entryId,
  });

  final String openId;
  final String sessionId;
  final String admissionId;
  final String responseId;
  final String entryId;
}

/// Only a foreground wait is coupled to the fate of its siblings. A background
/// job names its own authorizing operations, independently of the assignment.
final class LiveReservation {
  LiveReservation({
    required this.id,
    required Set<String> dependencies,
    this.foregroundStepId,
    this.participantId,
    this.assignmentId,
  }) : dependencies = Set.unmodifiable(dependencies);

  final String id;
  final Set<String> dependencies;
  final String? foregroundStepId;
  final String? participantId;
  final String? assignmentId;
}

final class RewindPlan {
  RewindPlan._({
    required this.revision,
    required this.admission,
    required Set<String> displacedWork,
    required Set<String> removedCalls,
    required Set<String> interruptedAssignments,
  }) : removedCalls = Set.unmodifiable(removedCalls),
       displacedWork = Set.unmodifiable(displacedWork),
       interruptedAssignments = Set.unmodifiable(interruptedAssignments);

  final SessionRevision revision;
  final PositionChanged admission;
  final Set<String> displacedWork;
  final Set<String> removedCalls;
  final Set<String> interruptedAssignments;
}

extension RetryAdmission on PositionChanged {
  /// Retry the exact admitted batch from its restored parent. A breakpoint
  /// rewind also closes the original response without moving the entry head.
  PositionChanged? retry({
    required String id,
    required String responseId,
    required SessionRevision revision,
  }) {
    final position = revision.positions[agentId];
    final input = admission;
    if (position == null ||
        input == null ||
        input.userEntryId == null ||
        entries.isEmpty ||
        position.headId != entries.first.parentId ||
        this.id == id ||
        this.responseId == responseId) {
      return null;
    }
    final closedPrefix =
        position.outcome == HistoryOutcome.interrupted &&
        position.responseId == this.responseId &&
        position.previousId == previousId;
    if (position.id != previousId && !closedPrefix) return null;
    if (input.consumed.isNotEmpty &&
        !revision
            .waiting(agentId, replaying: input.consumed)
            .map((op) => op.id)
            .toSet()
            .containsAll(
              input.consumed,
            )) {
      return null;
    }
    return _admit(input, revision, id, responseId, position.id);
  }

  /// Stamp the actual predecessor after earlier independent writes settle.
  PositionChanged atRevision(SessionRevision revision) {
    final input = admission;
    if (input == null || input.preRevisionId == revision.id) return this;
    return _admit(input, revision, id, responseId, previousId);
  }

  PositionChanged _admit(
    Admission input,
    SessionRevision revision,
    String id,
    String? responseId,
    String? previous,
  ) {
    return PositionChanged(
      id: id,
      agentId: agentId,
      previousId: previous,
      responseId: responseId,
      assignmentId: assignmentId,
      entries: entries,
      dependencies: dependencies,
      admission: Admission(
        preRevisionId: revision.id,
        userEntryId: input.userEntryId,
        consumed: input.consumed,
      ),
    );
  }
}

extension RewindSelection on SessionRevision {
  Iterable<RewindTarget> targets({
    required String openId,
    required String sessionId,
  }) sync* {
    final seen = <String>{};
    for (final operation in operations.whereType<PositionChanged>()) {
      final response = operation.responseId;
      final entry = operation.admission?.userEntryId;
      if (operation.agentId == primaryId &&
          response != null &&
          entry != null &&
          seen.add(response)) {
        yield RewindTarget(
          openId: openId,
          sessionId: sessionId,
          admissionId: operation.id,
          responseId: response,
          entryId: entry,
        );
      }
    }
  }

  RewindPlan? rewind({
    required RewindTarget target,
    required String openId,
    required String sessionId,
    required String revisionId,
    required String Function() newId,
    Iterable<LiveReservation> live = const [],
  }) {
    if (target.openId != openId || target.sessionId != sessionId) return null;
    final scan = _Selection();
    PositionChanged? admission;
    for (final operation in operations) {
      if (admission == null &&
          operation is PositionChanged &&
          operation.agentId == primaryId &&
          operation.responseId == target.responseId &&
          operation.admission?.userEntryId != null) {
        if (operation.id != target.admissionId ||
            operation.admission!.userEntryId != target.entryId ||
            !operation.entries.any((entry) => entry.id == target.entryId)) {
          return null;
        }
        admission = operation;
        scan.cut(operation);
      } else {
        scan.consider(operation);
      }
    }
    if (admission == null) return null;
    final reservations = live.toList();
    scan.includeReservations(reservations);
    final base = SessionRevision(
      id: admission.admission!.preRevisionId,
      version: version,
      primaryId: primaryId,
      operations: scan.prefix,
    );
    final retained = SessionRevision._advance(base.positions, scan.suffix);
    final repairs = scan.interrupt(retained, newId);
    return RewindPlan._(
      revision: SessionRevision._(
        id: revisionId,
        version: version + 1,
        primaryId: primaryId,
        parentId: base.id,
        sourceId: id,
        previous: base._last,
        changes: List.unmodifiable([...scan.suffix, ...repairs]),
        positions: base.positions,
      ),
      admission: admission,
      removedCalls: scan.removedCalls,
      displacedWork: {
        for (final work in reservations)
          if (scan.displaces(work, positions[work.participantId])) work.id,
      },
      interruptedAssignments: scan.interruptedAssignments,
    );
  }
}

final class _Selection {
  final _retained = <String, HistoryOperation>{};
  final _evidence = <String, CallEvidence>{};
  final _oldReplies = <String, HistoryEntry>{};
  final removedCalls = <String>{};
  final _cuts = <String>{};
  final _truncated = <String>{};
  final interruptedAssignments = <String>{};
  final prefix = <HistoryOperation>[];
  final suffix = <HistoryOperation>[];
  bool _afterTarget = false;

  void consider(HistoryOperation operation) {
    if (_afterTarget && !operation.references.every(_retained.containsKey)) {
      cut(operation);
      return;
    }
    _retained[operation.id] = operation;
    if (operation is CallEvidence) _evidence[operation.callId] = operation;
    (_afterTarget ? suffix : prefix).add(operation);
  }

  void cut(HistoryOperation operation) {
    _afterTarget = true;
    switch (operation) {
      case PositionChanged(:final previousId, :final entries):
        removedCalls.addAll(operation.calls);
        if (previousId != null) _cuts.add(previousId);
        if (operation.assignmentId case final id?) _truncated.add(id);
        for (final entry in entries) {
          if (entry.callId case final call?) _oldReplies[call] = entry;
        }
      case CallEvidence(:final stepId):
        _cuts.add(stepId);
      case AssignmentStop(:final assignmentId):
        _truncated.add(assignmentId);
      case Delivery() || HistoryEffect():
        break;
    }
  }

  void includeReservations(List<LiveReservation> reservations) {
    for (final work in reservations) {
      if (work.foregroundStepId case final step?) {
        if (!work.dependencies.every(_retained.containsKey)) _cuts.add(step);
      }
    }
  }

  bool displaces(LiveReservation work, AgentPosition? participant) =>
      participant != null && !_retained.containsKey(participant.id) ||
      !work.dependencies.every(_retained.containsKey) ||
      interruptedAssignments.contains(work.assignmentId) ||
      work.foregroundStepId != null &&
          (!_retained.containsKey(work.foregroundStepId) ||
              _cuts.contains(work.foregroundStepId));

  List<HistoryOperation> interrupt(
    Map<String, AgentPosition> positions,
    String Function() newId,
  ) {
    final changes = <HistoryOperation>[];
    for (final position in positions.values) {
      final unfinished =
          position.outcome == null ||
          position.outcome == HistoryOutcome.stopping;
      if (!_truncated.contains(position.assignmentId) &&
          !(unfinished && _cuts.contains(position.id))) {
        continue;
      }
      final step = _retained[position.id]! as PositionChanged;
      if (position.assignmentId case final id?) interruptedAssignments.add(id);
      final replies = <HistoryEntry>[];
      var parent = position.headId;
      for (final call in step.calls) {
        final evidence = _evidence[call];
        final original = _oldReplies[call];
        final reply =
            original != null &&
                original.parentId == parent &&
                original.evidenceId == evidence?.id
            ? original
            : HistoryEntry(
                id: newId(),
                parentId: parent,
                callId: call,
                evidenceId: evidence?.id,
              );
        replies.add(reply);
        parent = reply.id;
      }
      changes.add(
        PositionChanged(
          id: newId(),
          agentId: step.agentId,
          previousId: position.id,
          responseId: position.responseId,
          assignmentId: position.assignmentId,
          outcome: HistoryOutcome.interrupted,
          entries: replies,
        ),
      );
    }
    return changes;
  }
}
