import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:rxdart/rxdart.dart';

/// One ordered publication point per open session. A receipt from the store
/// is the only event that can make an operation observable.
final class SessionWriter {
  SessionWriter(this._store, SessionRestored initial)
    : session = initial.session,
      _selected = BehaviorSubject.seeded(initial),
      _operations = initial.revision.operations.map((op) => op.id).toSet();

  final ConversationStore _store;
  final SessionIdentity session;
  final BehaviorSubject<SessionRestored> _selected;
  final Set<String> _operations;
  final _failed = <String, SessionChange>{};
  SessionChange? _uncertain;
  Future<void> _tail = Future.value();

  ValueStream<SessionRestored> get selected => _selected.stream;
  bool get paused => _uncertain != null;
  bool get hasOutstandingWrites => paused || _failed.isNotEmpty;

  /// A failed required write reserves its participating agents until retry.
  bool reserved(String agentId) => _failed.values.any(
    (change) => change.revision.changes.any((op) => op.agentId == agentId),
  );

  Future<CommitResult> append({
    required String id,
    required Iterable<HistoryOperation> operations,
    Iterable<ConversationEntry> entries = const [],
    String? resolvingDraft,
  }) {
    final batch = List.of(operations);
    final rows = List.of(entries);
    return _order(() async {
      final state = selected.value;
      if (resolvingDraft != null && state.draft?.id != resolvingDraft) {
        return const WriteConflict();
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
          revision: state.revision.append(id: id, operations: batch),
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
      if (selected.value.draft != null ||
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
    }
    return result;
  });

  Future<void> dispose() async {
    await _tail;
    await _selected.close();
  }

  Future<CommitResult> _order(Future<CommitResult> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {});
    return result;
  }

  bool _canAppend(List<HistoryOperation> batch, {String? retry}) {
    final seen = <String>{};
    final heads = selected.value.revision.positions;
    final last = <String, String?>{
      for (final p in heads.entries) p.key: p.value.id,
    };
    final parents = <String, String?>{
      for (final p in heads.entries) p.key: p.value.headId,
    };
    for (final op in batch) {
      if (retry == null && reserved(op.agentId)) return false;
      if (_operations.contains(op.id) || seen.contains(op.id)) return false;
      if (!op.references.every(
        (key) => seen.contains(key) || _operations.contains(key),
      )) {
        return false;
      }
      if (op is PositionChanged) {
        if (last[op.agentId] != op.previousId) return false;
        last[op.agentId] = op.id;
        for (final entry in op.entries) {
          if (entry.parentId != parents[op.agentId]) return false;
          parents[op.agentId] = entry.id;
        }
      }
      seen.add(op.id);
    }
    return true;
  }

  Future<CommitResult> _save(SessionChange change) async {
    if (paused) return const CommitUnknown('Reconciliation required.');
    final result = await _store.commit(change);
    _finish(change, result);
    return result;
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
      case WriteConflict():
        break;
    }
  }

  void _publish(SessionChange change) {
    final revision = change.revision;
    final previous = selected.value;
    final replaced = revision.sourceId != null;
    if (replaced) _operations.clear();
    final added = replaced ? revision.operations : revision.changes;
    _operations.addAll(added.map((op) => op.id));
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
