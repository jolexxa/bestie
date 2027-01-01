import 'package:agentic_session/src/history/history_operation.dart';
import 'package:tool_protocol/tool_protocol.dart' show ToolCallIdentity;

export 'package:agentic_session/src/history/history_operation.dart';

part 'rewind_plan.dart';

/// The last selected transition, including attempts producing no entries.
/// A null position ID identifies an empty root.
final class AgentPosition {
  const AgentPosition._({
    this.id,
    this.previousId,
    this.headId,
    this.admissionId,
    this.responseId,
    this.assignmentId,
    this.outcome,
  });

  final String? id;
  final String? previousId;
  final String? headId;
  final String? admissionId;
  final String? responseId;
  final String? assignmentId;
  final HistoryOutcome? outcome;

  AgentPosition _advance(PositionChanged change) {
    final nextResponse = change.responseId ?? responseId;
    return AgentPosition._(
      id: change.id,
      previousId: change.previousId,
      headId: change.entries.lastOrNull?.id ?? headId,
      admissionId: change.admission != null
          ? change.id
          : nextResponse == responseId
          ? admissionId
          : null,
      responseId: nextResponse,
      assignmentId: change.assignmentId ?? assignmentId,
      outcome: change.outcome,
    );
  }
}

/// Immutable selection. The source of a rewind is audit information only.
final class SessionRevision {
  factory SessionRevision({
    required String id,
    required int version,
    required String primaryId,
    required Iterable<HistoryOperation> operations,
    String? parentId,
    String? sourceId,
  }) => SessionRevision._(
    id: id,
    version: version,
    primaryId: primaryId,
    parentId: parentId,
    sourceId: sourceId,
    previous: null,
    changes: List.unmodifiable(operations),
    positions: {primaryId: const AgentPosition._()},
  );

  SessionRevision._({
    required this.id,
    required this.version,
    required this.primaryId,
    required this.parentId,
    required this.sourceId,
    required _Segment? previous,
    required List<HistoryOperation> changes,
    required Map<String, AgentPosition> positions,
  }) : _last = _Segment(previous, changes),
       positions = _advance(positions, changes);

  final String id;
  final int version;
  final String primaryId;
  final String? parentId;
  final String? sourceId;
  final Map<String, AgentPosition> positions;
  final _Segment _last;

  List<HistoryOperation> get changes => _last.changes;

  Iterable<HistoryOperation> get operations sync* {
    final segments = <_Segment>[];
    for (_Segment? next = _last; next != null; next = next.previous) {
      segments.add(next);
    }
    for (final segment in segments.reversed) {
      yield* segment.changes;
    }
  }

  SessionRevision append({
    required String id,
    required Iterable<HistoryOperation> operations,
  }) => SessionRevision._(
    id: id,
    version: version + 1,
    primaryId: primaryId,
    parentId: this.id,
    sourceId: null,
    previous: _last,
    changes: List.unmodifiable(operations),
    positions: positions,
  );

  static Map<String, AgentPosition> _advance(
    Map<String, AgentPosition> positions,
    List<HistoryOperation> changes,
  ) {
    final next = Map.of(positions);
    for (final change in changes.whereType<PositionChanged>()) {
      final position = next[change.agentId] ?? const AgentPosition._();
      next[change.agentId] = position._advance(change);
    }
    return Map.unmodifiable(next);
  }

  /// An opening message is also the immutable delegation record.
  late final Map<String, MessageDelivery> assignments = Map.unmodifiable({
    for (final message in operations.whereType<MessageDelivery>())
      if (message.opens case final assignment?) assignment.id: message,
  });

  late final Map<String, MessageDelivery> workers = Map.unmodifiable({
    for (final start in assignments.values) start.recipientId: start,
  });

  /// Delivery order is independent of any recipient's transcript.
  Iterable<Delivery> waiting(String agentId, {String? assignmentId}) {
    final pending = <String, Delivery>{};
    final receipts = <String, Map<ToolCallIdentity, String>>{};
    final consumed = <String>{};
    for (final operation in operations) {
      if (operation case PositionChanged(admission: final admission?)) {
        consumed.addAll(admission.consumed);
      }
      if (operation is! Delivery || operation.recipientId != agentId) continue;
      if (operation case MessageDelivery(targetAssignmentId: final target?)) {
        if (target != (assignmentId ?? workers[agentId]?.opens?.id)) continue;
      }
      if (operation is ReportDelivery) {
        final byCall = receipts[operation.agentId] ??= {};
        final slot = byCall.putIfAbsent(
          operation.report.identity,
          () => operation.id,
        );
        final previous = pending[slot];
        if (previous is ReportDelivery &&
            !operation.report.resolves(previous.report)) {
          continue;
        }
        pending[slot] = operation;
      } else {
        pending[operation.id] = operation;
      }
    }
    // Admission can record the original observation after its resolution
    // has arrived. Either receipt consumes the same delivery slot.
    return pending.entries
        .where(
          (e) => !consumed.contains(e.key) && !consumed.contains(e.value.id),
        )
        .map((e) => e.value);
  }
}

final class _Segment {
  const _Segment(this.previous, this.changes);

  final _Segment? previous;
  final List<HistoryOperation> changes;
}
