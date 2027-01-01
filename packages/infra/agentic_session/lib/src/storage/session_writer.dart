import 'dart:async';

import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:rxdart/rxdart.dart';

part 'selection_index.dart';

/// One ordered publication point per open session. A receipt from the store
/// is the only event that can make an operation observable.
final class SessionWriter {
  SessionWriter(this._store, SessionRestored initial)
    : session = initial.session,
      _selected = BehaviorSubject.seeded(initial),
      _index = _SelectionIndex(initial.revision.operations);

  final ConversationStore _store;
  final SessionIdentity session;
  final BehaviorSubject<SessionRestored> _selected;
  _SelectionIndex _index;
  final _recovery = <String, Completer<CommitResult>>{};
  final _blocked = BehaviorSubject<bool>.seeded(false);
  ValueStream<bool> get blocked => _blocked.stream;

  final _failed = <String, SessionChange>{};
  SessionChange? _uncertain;
  Future<void> _tail = Future.value();

  ValueStream<SessionRestored> get selected => _selected.stream;
  bool contains(String operationId) =>
      _index._operations.containsKey(operationId);
  PositionChanged step(String id) => _index._operations[id]! as PositionChanged;
  String? messageSender(String id) => switch (_index._operations[id]) {
    MessageDelivery(:final agentId) => agentId,
    _ => null,
  };
  ReportDelivery? report(String callId) => _index._reports[callId];
  String? stopId(String? assignmentId) => _index._stops[assignmentId];
  CallEvidence? result(String callId) => _index._results[callId];
  Set<String> get failedWriteIds => Set.unmodifiable(_failed.keys);
  Future<void> get settled => _tail;
  bool get paused => _uncertain != null;
  bool get hasOutstandingWrites => paused || _failed.isNotEmpty;

  /// A failed required write reserves its participating agents until retry.
  bool reserved(String agentId) => _failed.values.any(
    (change) => change.revision.changes.any((op) => op.agentId == agentId),
  );

  Future<CommitResult> annotate({
    required String id,
    required String operationId,
    required String agentId,
    required ConversationEntry row,
  }) => _order(() async {
    final state = selected.value;
    final position = state.revision.positions[agentId];
    if (position == null ||
        position.responseId != null && position.outcome == null ||
        reserved(agentId) ||
        state.draft != null && agentId == state.revision.primaryId) {
      return const WriteConflict();
    }
    final last = state.entries[position.headId];
    if (row is ModelChangeEntry &&
        !row.resumed &&
        last is ModelChangeEntry &&
        !last.resumed &&
        last.modelId == row.modelId &&
        last.contextSize == row.contextSize &&
        last.provider == row.provider &&
        last.displayName == row.displayName) {
      return const Committed();
    }
    return _save(
      SessionChange(
        session: session,
        updatedAt: clock.now(),
        draft: state.draft,
        entries: [row],
        revision: state.revision.append(
          id: id,
          operations: [
            PositionChanged(
              id: operationId,
              agentId: agentId,
              previousId: position.id,
              outcome: position.outcome,
              entries: [HistoryEntry(id: row.id, parentId: position.headId)],
            ),
          ],
        ),
      ),
    );
  });

  Completer<void>? _pause;
  Future<void> get resumed => _pause?.future ?? Future.value();

  Future<CommitResult> append({
    required String id,
    required Iterable<HistoryOperation> operations,
    Iterable<ConversationEntry> entries = const [],
    String? resolvingDraft,
  }) {
    final batch = List.of(operations);
    final rows = List.of(entries);
    if (paused) {
      return Future.value(const CommitUnknown('Reconciliation required.'));
    }
    return _order(() async {
      if (paused) {
        return CommitUnknown(
          'Queued behind an uncertain commit.',
          recovery: resumed.then(
            (_) => append(
              id: id,
              operations: batch,
              entries: rows,
              resolvingDraft: resolvingDraft,
            ).receipt,
          ),
        );
      }
      final state = selected.value;
      if (resolvingDraft != null && state.draft?.id != resolvingDraft) {
        return const WriteConflict();
      }
      if (batch case [ReportDelivery(:final report)]) {
        final previous = _index._reports[report.callId];
        if (previous != null) {
          if (previous.report == report) return const Committed();
          if (!previous.report.unknown || report.unknown) {
            return const WriteConflict();
          }
        }
        for (final pending in _failed.values) {
          if (pending.revision.changes case [
            ReportDelivery(report: final other),
          ] when other.callId == report.callId) {
            return const WriteConflict();
          }
        }
      }
      if (_failed.containsKey(id) || !_canAppend(batch)) {
        return const WriteConflict();
      }
      if (state.draft != null &&
          resolvingDraft == null &&
          batch.whereType<PositionChanged>().any(
            (op) => op.agentId == state.revision.primaryId,
          )) {
        return const WriteConflict();
      }
      return _save(
        SessionChange(
          session: session,
          revision: state.revision.append(
            id: id,
            operations: [
              for (final op in batch)
                if (op is PositionChanged)
                  op.atRevision(state.revision)
                else
                  op,
            ],
          ),
          updatedAt: clock.now(),
          entries: rows,
          draft: resolvingDraft == null ? state.draft : null,
        ),
      );
    });
  }

  /// The dispatch owner retains the reservation until this decision settles.
  Future<CommitResult> select({
    required RewindPlan plan,
    required String draftId,
    Iterable<ConversationEntry> repairs = const [],
  }) {
    final rows = List.of(repairs);
    return _order(() async {
      if (paused ||
          selected.value.draft != null ||
          plan.revision.sourceId != selected.value.revision.id ||
          _failed.isNotEmpty) {
        return const WriteConflict();
      }
      return _save(
        SessionChange(
          session: session,
          revision: plan.revision,
          updatedAt: clock.now(),
          draft: RewindDraft(id: draftId, original: plan.admission),
          entries: rows,
        ),
      );
    });
  }

  Future<CommitResult> retry(String id) => _order(() async {
    final change = _failed[id];
    if (change == null) return const WriteConflict();
    final state = selected.value;
    final batch = change.revision.changes;
    if (!_canAppend(batch, retry: id)) return const WriteConflict();
    return _save(
      SessionChange(
        session: session,
        revision: state.revision.append(id: id, operations: batch),
        entries: change.entries.values,
        updatedAt: change.updatedAt,
        draft: state.draft,
      ),
    );
  });

  Future<CommitResult> reconcile() => _order(() async {
    final change = _uncertain;
    if (change == null) return const WriteConflict();
    final result = await _store.reconcile(change);
    if (result is Committed || result is RolledBack) {
      _uncertain = null;
      _finish(change, result);
      _pause!.complete();
      _pause = null;
    }
    return result;
  });

  Future<void> dispose() async {
    await _tail;
    await _selected.close();
    await _blocked.close();
  }

  Future<CommitResult> _order(Future<CommitResult> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {});
    return result;
  }

  bool _canAppend(List<HistoryOperation> batch, {String? retry}) =>
      (retry != null ||
          !batch.whereType<PositionChanged>().any(
            (op) => reserved(op.agentId),
          )) &&
      _index.accepts(batch, selected.value.revision);

  Future<CommitResult> _save(SessionChange change) async {
    if (paused) return const CommitUnknown('Reconciliation required.');
    final result = await _store.commit(change);
    _finish(change, result);
    final recovery = _recovery[change.revision.id]?.future;
    return switch (result) {
      RolledBack(:final reason) => RolledBack(reason, recovery: recovery),
      CommitUnknown(:final reason) => CommitUnknown(reason, recovery: recovery),
      _ => result,
    };
  }

  void _finish(SessionChange change, CommitResult result) {
    final revision = change.revision;
    switch (result) {
      case Committed():
        _failed.remove(revision.id);
        _publish(change);
      case RolledBack():
        if (revision.sourceId == null &&
            revision.changes.isNotEmpty &&
            !revision.changes.any(
              (op) => op is PositionChanged && op.admission != null,
            )) {
          _failed[revision.id] = change;
        }
      case CommitUnknown():
        _uncertain = change;
        _pause ??= Completer<void>();
      case WriteConflict():
        break;
    }
    if (_blocked.value != hasOutstandingWrites) {
      _blocked.add(hasOutstandingWrites);
    }
    if (result is CommitUnknown || _failed.containsKey(revision.id)) {
      _recovery.putIfAbsent(revision.id, Completer<CommitResult>.new);
    } else {
      _recovery.remove(revision.id)?.complete(result);
    }
  }

  void _publish(SessionChange change) {
    final revision = change.revision;
    final previous = selected.value;
    final replaced = revision.sourceId != null;
    if (replaced) {
      _index = _SelectionIndex(revision.operations);
    } else {
      _index.add(revision.changes);
    }
    final entries = {...previous.entries, ...change.entries};
    if (replaced || previous.draft != null && change.draft == null) {
      final visible = {
        for (final position in revision.operations.whereType<PositionChanged>())
          for (final entry in position.entries) entry.id,
        if (change.draft case final draft?)
          for (final entry in draft.original.entries) entry.id,
      };
      entries.removeWhere((id, _) => !visible.contains(id));
    }
    _selected.add(
      SessionRestored(
        session: session,
        revision: revision,
        updatedAt: change.updatedAt,
        draft: change.draft,
        entries: entries,
      ),
    );
  }
}
