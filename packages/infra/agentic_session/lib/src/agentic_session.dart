import 'package:agentic_session/src/history/agent_journal.dart';
import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:agentic_session/src/storage/session_writer.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

part 'rewind.dart';
part 'turn.dart';

/// Coordinates one open instance. A saved session can be opened many times.
final class AgenticSession {
  AgenticSession({
    required ConversationStore store,
    required SessionRestored initial,
    Uuid ids = const Uuid(),
  }) : _writer = SessionWriter(store, initial),
       _ids = ids,
       openId = ids.v7();

  final SessionWriter _writer;
  final Uuid _ids;
  final String openId;
  final _transcripts = <String, TranscriptId>{};
  final _live = <String, LiveReservation>{};
  final _revoked = <String>{};
  RewindPlan? _changing;
  bool _closed = false;

  String get id => _writer.session.id;
  ValueStream<SessionRestored> get selected => _writer.selected;
  SessionRevision get _revision => selected.value.revision;
  String get primaryId => _revision.primaryId;
  bool get canDispatch => !_closed && !_writer.paused && _changing == null;
  bool get hasOutstandingWrites => _writer.hasOutstandingWrites;
  String _newId() => _ids.v7();

  AgentJournal? history(String agentId) =>
      _revision.positions.containsKey(agentId)
      ? AgentJournal(
          selected.value,
          agentId,
          _transcripts.putIfAbsent(agentId, () => TranscriptId(_ids.v7obj())),
        )
      : null;

  /// Register synchronously before the host starts external work.
  bool register(LiveReservation work) {
    if (!canDispatch ||
        _revoked.contains(work.id) ||
        _live.containsKey(work.id) ||
        !work.dependencies.every(_writer.contains)) {
      return false;
    }
    _live[work.id] = work;
    return true;
  }

  bool authorized(String reservationId) =>
      canDispatch &&
      _live.containsKey(reservationId) &&
      !_revoked.contains(reservationId);

  void release(String reservationId) {
    _live.remove(reservationId);
  }

  Set<String> get failedWriteIds => _writer.failedWriteIds;

  Future<CommitResult> retrySave(String id) => _writer.retry(id);

  Future<CommitResult> reconcile() async {
    final result = await _writer.reconcile();
    if (_changing case final plan?) _settleSelection(plan, result);
    return result;
  }

  Future<CommitResult> record(HistoryOperation operation) {
    if (!canDispatch ||
        operation is PositionChanged ||
        operation is CallEvidence) {
      return Future.value(const WriteConflict());
    }
    return _writer.append(id: _newId(), operations: [operation]);
  }

  Future<bool> close() async {
    _closed = true;
    await _writer.settled;
    if (hasOutstandingWrites || _live.isNotEmpty) return false;
    await _writer.dispose();
    return true;
  }
}
