import 'dart:async';

import 'package:agentic_session/src/history/agent_journal.dart';
import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:agentic_session/src/storage/session_writer.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show
        JobRunningInBackground,
        ToolOutput,
        ToolOutputAccess,
        ToolOutputKind,
        ToolRegistration;
import 'package:uuid/uuid.dart';

part 'rewind.dart';
part 'turn.dart';
part 'outputs.dart';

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
  late final _outputs = _Outputs(this);
  ToolOutputAccess get outputs => _outputs;

  void observe(ToolCallIdentity reader, Iterable<String> witnesses) =>
      _outputs.observe(reader, witnesses);
  ToolRegistration? claim(ToolCallIdentity identity) =>
      _outputs.claim(identity);
  bool background(JobRunningInBackground job) => _outputs.background(job);
  bool jobEnded(ToolCallIdentity identity) => _outputs.jobEnded(identity);
  List<JobRunningInBackground> runningJobs(String agentId) =>
      _outputs.jobs(agentId);
  Future<bool> settledJob(ToolCallIdentity identity, String toolName) =>
      _outputs.settledJob(identity, toolName);

  Set<ToolCallIdentity> displacedCalls(Set<String> revoked) => {
    for (final job in _outputs._registrations.values)
      if (revoked.contains(job.id)) job.identity,
  };

  final _transcripts = <String, TranscriptId>{};
  final _live = <String, LiveReservation>{};
  final _revoked = <String>{};
  RewindPlan? _changing;
  Completer<void>? _checkout;
  final _rewinds = StreamController<Rewound>.broadcast(sync: true);
  Stream<Rewound> get rewinds => _rewinds.stream;
  bool _closed = false;

  String get id => _writer.session.id;
  ValueStream<SessionRestored> get selected => _writer.selected;
  SessionRevision get _revision => selected.value.revision;
  String get primaryId => _revision.primaryId;
  bool get canDispatch => !_closed && !_writer.paused && _changing == null;
  bool get hasOutstandingWrites => _writer.hasOutstandingWrites;
  String _newId() => _ids.v7();

  AgentJournal? history(String agentId) =>
      _revision.positions.containsKey(agentId) ? journal(agentId) : null;

  AgentJournal journal(String agentId) => AgentJournal(
    selected.value,
    agentId,
    _transcripts.putIfAbsent(agentId, () => TranscriptId(_ids.v7obj())),
  );

  Future<void> get settled => _writer.settled;

  ValueStream<PendingSaves> get pendingSaves => _writer.pendingSaves;
  ValueStream<bool> get needsSave => _writer.blocked;

  Future<void> get resumed => _checkout?.future ?? _writer.resumed;

  Future<CommitResult> _append({
    required List<HistoryOperation> operations,
    List<ConversationEntry> entries = const [],
    String? resolvingDraft,
  }) async {
    while (!canDispatch && !_closed) {
      await resumed;
    }
    if (_closed) return const WriteConflict();
    return _writer.append(
      id: _newId(),
      operations: operations,
      entries: entries,
      resolvingDraft: resolvingDraft,
    );
  }

  Future<bool> retryPending() async {
    if (_writer.paused) await reconcile();
    if (_writer.paused) return false;
    for (final id in failedWriteIds) {
      if (await retrySave(id) is! Committed) return false;
    }
    return !hasOutstandingWrites;
  }

  Future<CommitResult> annotate(String agentId, ConversationEntry row) =>
      canDispatch
      ? _writer.annotate(
          id: _newId(),
          operationId: _newId(),
          agentId: agentId,
          row: row,
        )
      : Future.value(const WriteConflict());

  /// A live result always belongs to its selected handoff, even after a pause.
  Future<CommitResult> saveReport(DeliveredJobReport report) {
    final identity = report.identity;
    final evidence = _outputs.handoff(identity, report.toolName);
    if (evidence == null) return Future.value(const WriteConflict());
    return _append(
      operations: [
        ReportDelivery(
          id: _newId(),
          agentId: evidence.agentId,
          producerId: evidence.id,
          recipientId: evidence.agentId,
          report: report,
        ),
      ],
    );
  }

  Future<CommitResult> stopAssignment(
    String agentId,
    String assignmentId, {
    ToolCallIdentity? caller,
  }) {
    final start = _revision.workers[agentId];
    if (!canDispatch || start == null || start.opens!.id != assignmentId) {
      return Future.value(const WriteConflict());
    }
    final dependencies = {start.id};
    if (caller != null) {
      final cause = _outputs.foreground(caller);
      if (caller.agentId != primaryId || cause == null) {
        return Future.value(const WriteConflict());
      }
      dependencies.addAll(cause.dependencies);
    }
    final stop = AssignmentStop(
      id: _newId(),
      agentId: agentId,
      assignmentId: assignmentId,
      caller: caller,
      dependencies: dependencies,
    );
    return _writer.append(id: _newId(), operations: [stop]);
  }

  Future<CommitResult> deliver(
    String recipient, {
    required AgentMessage message,
    WorkerAssignment? opens,
    String? targetAssignmentId,
    String? producerId,
  }) {
    if (!canDispatch) return Future.value(const WriteConflict());
    final sender = message.from;
    final producer =
        producerId ??
        _revision.positions[sender]?.id ??
        _revision.positions[recipient]?.id;
    final operations = <HistoryOperation>[];
    final origin = producer ?? _newId();
    if (producer == null) {
      operations.add(
        PositionChanged(
          id: origin,
          agentId: primaryId,
          previousId: _revision.positions[primaryId]?.id,
          outcome: HistoryOutcome.completed,
        ),
      );
    }
    operations.add(
      MessageDelivery(
        id: _newId(),
        agentId: sender,
        producerId: origin,
        recipientId: recipient,
        message: message,
        opens: opens,
        targetAssignmentId: targetAssignmentId,
        dependencies: {
          if (opens != null) ?_revision.positions[recipient]?.id,
          if (targetAssignmentId != null && opens == null)
            ?_revision.assignments[targetAssignmentId]?.id,
        },
      ),
    );
    return _writer.append(id: _newId(), operations: operations);
  }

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

  bool selectedOperation(String id) => _writer.contains(id);

  String? resultOrigin(String callId) => _writer.result(callId)?.id;

  ReportDelivery? report(ToolCallIdentity identity) {
    final delivery = _writer.report(identity.callId);
    return delivery?.report.identity == identity ? delivery : null;
  }

  String? reportOrigin(ToolCallIdentity identity) => report(identity)?.id;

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

  Future<bool> close() async {
    await _writer.settled;
    if (hasOutstandingWrites || _live.isNotEmpty) return false;
    _closed = true;
    await _rewinds.close();
    await _outputs.dispose();
    await _writer.dispose();
    return true;
  }
}
