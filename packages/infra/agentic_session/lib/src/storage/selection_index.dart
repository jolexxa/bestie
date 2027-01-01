part of 'session_writer.dart';

/// Index only the selected history. Sibling paths cannot supply authority
/// for an observation, a result or a delivery.
final class _SelectionIndex {
  _SelectionIndex(Iterable<HistoryOperation> operations) {
    add(operations);
  }
  final _operations = <String, HistoryOperation>{};
  final _results = <String, CallEvidence>{};
  final _reports = <String, ReportDelivery>{};
  final _stops = <String, String>{};
  final _calls = <String>{};
  final _consumed = <String>{};

  void add(Iterable<HistoryOperation> operations) {
    for (final op in operations) {
      _operations[op.id] = op;
      switch (op) {
        case PositionChanged(:final calls, :final admission):
          _calls.addAll(calls);
          for (final id in admission?.consumed ?? const <String>{}) {
            final delivery = _operations[id];
            if (delivery is Delivery) _consumed.add(delivery.slotId);
          }
        case CallEvidence(:final callId):
          _results[callId] = op;
        case ReportDelivery(:final report):
          _reports[report.callId] = op;
        case AssignmentStop(:final assignmentId):
          _stops[assignmentId] = op.id;
        case MessageDelivery() || HistoryEffect():
          break;
      }
    }
  }

  bool accepts(
    List<HistoryOperation> batch,
    SessionRevision revision,
    Iterable<HistoryOperation> held,
  ) {
    final seen = <String, HistoryOperation>{};
    final last = <String, String?>{};
    final parents = <String, String?>{};
    final calls = <String>{};
    final answers = <String>{};
    final consumed = <String>{};
    final positions = <String>{};
    final settlements = <String>{};
    final stops = <String>{};
    for (final pending in held) {
      switch (pending) {
        case PositionChanged(
          :final agentId,
          :final assignmentId,
          :final outcome,
        ):
          positions.add(agentId);
          calls.addAll(pending.calls);
          if (assignmentId != null && outcome != null) {
            settlements.add(assignmentId);
          }
        case CallEvidence(:final callId):
          answers.add(callId);
          positions.add(pending.agentId);
        case AssignmentStop(:final assignmentId):
          stops.add(assignmentId);
        case Delivery() || HistoryEffect():
          break;
      }
    }
    for (final op in batch) {
      if (_operations.containsKey(op.id) || seen.containsKey(op.id)) {
        return false;
      }
      for (final id in op.references) {
        if (!seen.containsKey(id) && !_operations.containsKey(id)) return false;
      }
      final agent = op.agentId;
      final tip = revision.positions[agent];
      final previous = last[agent] ?? tip?.id;
      switch (op) {
        case PositionChanged():
          if (positions.contains(agent) || op.previousId != previous) {
            return false;
          }
          last[agent] = op.id;
          for (final entry in op.entries) {
            if (entry.parentId != (parents[agent] ?? tip?.headId)) return false;
            parents[agent] = entry.id;
          }
          for (final id in op.calls) {
            if (id.trim().isEmpty || _calls.contains(id) || !calls.add(id)) {
              return false;
            }
          }
          for (final id in op.admission?.consumed ?? const <String>{}) {
            final delivery = _operations[id] ?? seen[id];
            if (delivery is! Delivery ||
                delivery.recipientId != agent ||
                _consumed.contains(delivery.slotId) ||
                !consumed.add(delivery.slotId)) {
              return false;
            }
          }
        case CallEvidence(:final callId):
          final step = _operations[op.stepId] ?? seen[op.stepId];
          if (step is! PositionChanged ||
              previous != step.id ||
              !step.calls.contains(callId) ||
              _results.containsKey(callId) ||
              !answers.add(callId)) {
            return false;
          }
        case AssignmentStop(:final assignmentId):
          if (settlements.contains(assignmentId) ||
              !stops.add(assignmentId) ||
              tip?.assignmentId != assignmentId ||
              tip?.outcome != null ||
              _stops.containsKey(assignmentId)) {
            return false;
          }
        case MessageDelivery(:final targetAssignmentId?):
          if (settlements.contains(targetAssignmentId) ||
              stops.contains(targetAssignmentId)) {
            return false;
          }
        case Delivery() || HistoryEffect():
          break;
      }
      seen[op.id] = op;
    }
    return true;
  }
}
