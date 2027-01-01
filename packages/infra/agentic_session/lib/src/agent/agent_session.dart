import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/src/agent/follow_up_queue.dart';
import 'package:agentic_session/src/agent/model_notification_queue.dart';
import 'package:agentic_session/src/agentic_session.dart';
import 'package:agentic_session/src/history/agent_journal.dart';
import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:agentic_session/src/turn/pending_tool_calls.dart';
import 'package:agentic_session/src/turn/turn_options.dart';
import 'package:agentic_session/src/turn/turn_projector.dart';
import 'package:agentic_session/src/turn/turn_rows.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:prompt_builder/prompt_builder.dart'
    show CompactionPromptContentBuilder, RunningSubagent;
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

part 'session_phase.dart';
part 'session_projection.dart';
part 'tool_step.dart';

/// Synchronous transitions let registration observe a consistent snapshot,
/// even when a tool finishes before a transcript reader subscribes.
abstract interface class TurnObserver {
  void started(AgentSessionId id, Iterable<AgentSessionId> senders);
  void received(AgentSessionId id, Iterable<AgentSessionId> senders);
  void invoked(AgentSessionId id, ToolCall call);
  void replied(
    AgentSessionId id,
    ToolCallResponse response, {
    required String? originId,
  });
  void ended(AgentSessionId id, TurnEnded outcome, {required String? originId});
}

sealed class PromptResult {
  const PromptResult();
}

final class PromptRejected extends PromptResult {
  const PromptRejected();
}

final class PromptReserved extends PromptResult {
  const PromptReserved(this.sequence, this.accepted);
  final int sequence;
  final Future<bool> accepted;
}

/// A session-local sequence survives rewind and failed or cancelled turns.
/// Consumers can drop already queued output without guessing from its text.
final class SessionTurnEvent {
  const SessionTurnEvent(this.sequence, this.event);

  final int sequence;
  final TurnEvent event;
}

/// A stateful, reactive owner of one conversation, projecting it as a
/// [ConversationState] stream that higher layers subscribe to directly.
///
/// The session outlives the agent driving it: an agent attaches to run turns
/// and detaches when its runtime goes, while the conversation, its journal
/// and the state stream stay put.
class AgentSession {
  AgentSession({
    required this.id,
    required this.compactionRatio,
    required this.maxOutputChars,
    required AgenticSession session,
    required this.snapshots,
    required PendingToolCalls tools,
    this.assignmentId,
    this.observer,
  }) : _session = session,
       _tools = tools {
    _projectWaiting();
    _refreshCommitted();
    _lastState = _buildState();
    _snapshots = BehaviorSubject.seeded(_currentSnapshot());
    _progress = _tools.progress.listen(_onProgress);
    _pendingChanges = followUps.stream.listen((pending) {
      if (_disposed || !identical(pending, followUps.state)) return;
      if (!identical(_snapshots.value.followUps, pending)) {
        _snapshots.add(_currentSnapshot());
      }
    });
  }

  /// This session's id within the repository.
  final AgentSessionId id;
  final String? assignmentId;
  final TurnObserver? observer;

  /// What is waiting for the model.
  final FollowUpQueue followUps = FollowUpQueue();
  final _notifications = ModelNotificationQueue();
  final _required = <LiveContext>{};

  void bindContext(LiveContext source) => _required.add(source);
  void unbindContext(LiveContext source) => _required.remove(source);

  /// Holds this session's outstanding tool calls, filing spilled output under
  /// the conversation currently loaded.
  final PendingToolCalls _tools;
  late final StreamSubscription<TurnToolProgress> _progress;

  bool ownsRequest(ToolCallRequest request) =>
      !_disposed && _phase is _InTurn && _tools.owns(request);

  final AgenticSession _session;
  final SnapshotReader snapshots;
  AgentJournal get _journal => _session.journal(id);
  List<ConversationEntry> get answerEntries =>
      _journal.assignmentEntries(assignmentId ?? id, answer: true);
  final _notices = <NoticeEntry>[];
  int _pending = 0;

  Iterable<Delivery> get _waiting => _session.selected.value.revision.waiting(
    id,
    assignmentId: assignmentId,
  );

  void _projectWaiting({Set<String>? waitingBefore}) {
    followUps.project({
      for (final delivery in _waiting)
        delivery.id: switch (delivery) {
          MessageDelivery(:final message) => AgentMessageFollowUp(message),
          ReportDelivery(:final report) => JobReportFollowUp(report),
        },
    }, waitingBefore: waitingBefore);
  }

  void refreshWaiting({bool wake = false}) {
    final waiting = followUps.state.waiting.whereType<WatchFollowUp>();
    followUps.discard([
      for (final notice in waiting)
        if (!notice.origins.every(_session.selectedOperation)) notice.source,
    ]);
    _projectWaiting(waitingBefore: wake ? const {} : null);
  }

  void selectionChanged({bool wake = false}) {
    _notifications.clear();
    _notices.clear();
    _failure = null;
    refreshWaiting(wake: wake);
    _refreshCommitted();
    emitState();
    _admitTurn();
  }

  late _SessionProjection _projection;
  ModelCardTimelineItem? _liveModelStatus;
  bool _disposed = false;
  bool _frozen = false;

  int _turnSequence = 0;
  int get turnSequence => _turnSequence;
  final _turnEvents = StreamController<SessionTurnEvent>.broadcast();
  Stream<SessionTurnEvent> get sequencedEvents => _turnEvents.stream;
  Stream<TurnEvent> get turnEvents => sequencedEvents.map((item) => item.event);

  void _emitTurn(_OpenTurn turn, TurnEvent event) {
    _turnEvents.add(SessionTurnEvent(turn.sequence, event));
  }

  late final BehaviorSubject<AgentSnapshot> _snapshots;
  late final StreamSubscription<FollowUpQueueState> _pendingChanges;
  AgentJournal get _committed => _projection.journal;
  ComposerDraft? get _draft => _projection.draft;

  ValueStream<AgentSnapshot> get snapshot => _snapshots.stream;

  AgentAvailable _currentSnapshot() => AgentAvailable(
    openId: _session.openId,
    agentId: id,
    positionId: _committed.position?.id,
    committed: _committed,
    headline: _projection.headline(_phase),
    conversation: _lastState,
    followUps: followUps.state,
    draft: _draft,
  );

  late ConversationState _lastState;

  _Phase _phase = const _Detached();
  final _activity = StreamController<void>.broadcast(sync: true);

  /// Includes cancellation until the runtime acknowledges it.
  bool get busy => _phase is _Busy || _pending > 0;
  Stream<void> get activityChanges => _activity.stream;

  final TranscriptBlockLexer _lexer = const TranscriptBlockLexer();

  TurnFailure? _failure;

  // ── Reactive surface ──────────────────────────────────

  /// Broadcast stream of conversation state changes.
  Stream<ConversationState> get stream => snapshot
      .map((value) => value.conversation)
      .whereNotNull()
      .distinct()
      .skip(1);

  /// Current state.
  ConversationState get state => _lastState;

  /// This session's history, to read.
  AgentTranscript get transcript => _journal;

  /// Fraction of the compaction limit at which this session's turns fold
  /// their history. Revised from above when configuration changes.
  double compactionRatio;

  /// Room a tool answer may take, revised as this session's context fills.
  ///
  /// Held here rather than with the pending calls, which are replaced whenever
  /// the conversation is — a resume should not silently restore an older
  /// reading.
  int maxOutputChars;

  /// Current committed + live chat rows.
  ConversationTimeline get timeline =>
      _projection.timeline(_phase, _liveModelStatus);

  // ── The agent ─────────────────────────────────────────

  /// Whether an agent is attached to run turns.
  bool acceptsTool(String name) =>
      _phase.driver?.toolDefinitions.definitionFor(name) != null;

  bool get canRunTurns => !_frozen && _phase is! _Detached;

  /// Whether no turn is running and nothing waits to start one.
  bool get isAtRest => !busy && followUps.isEmpty;

  /// Current lifecycle phase.
  ConversationPhase get conversationPhase =>
      _phase is _InTurn || _phase is _Admitting
      ? ConversationPhase.turnInFlight
      : ConversationPhase.idle;

  /// The attached agent's handle, used to look up its slice of the
  /// shared-pool snapshot. Null while no agent is attached.
  AgentHandle? get agentHandle => _phase.driver?.agent.handle;

  /// Last turn failure, if any.
  TurnFailure? get failure => _failure;

  List<String> get currentTurnReasoning => _projection.reasoning(_phase);
  String? get headline => snapshot.value.headline;

  Stream<String?> get headlines => snapshot
      .whereType<AgentAvailable>()
      .map((state) => state.headline)
      .distinct()
      .skip(1);

  /// Puts [agent] in the driver's seat, starting out under [options].
  void attach(
    Agent agent, {
    required TurnOptions options,
    required ToolDefinitions toolDefinitions,
    required CompactionPromptContentBuilder compactionPromptContentBuilder,
    required List<RunningSubagent> runningSubagents,
  }) {
    assert(_phase is _Detached, 'detach the current agent first');
    _phase = _Ready(
      _AttachedAgent(
        agent: agent,
        options: options,
        toolDefinitions: toolDefinitions,
        compactionPromptContentBuilder: compactionPromptContentBuilder,
        runningSubagents: runningSubagents,
      ),
    ).withHold(hold: _frozen);
    emitState();
    _admitTurn();
  }

  List<JobRunningInBackground> _jobs = const [];
  int _jobVersion = 0;

  void updateJobs(List<JobRunningInBackground> running) {
    _jobs = List.unmodifiable(running);
    final count = running.length;
    _notifications.update(
      ModelContextUpdate(
        'jobs',
        ++_jobVersion,
        count == 0
            ? null
            : '<pending>$count job${count == 1 ? "" : "s"} '
                  'still pending, will notify on completion.</pending>',
      ),
    );
  }

  void updateWorkers(List<RunningSubagent> running) {
    _phase.driver?.runningSubagents = List.unmodifiable(running);
  }

  /// Lets the attached agent go, committing whatever turn it had in flight as
  /// cancelled. The conversation stays; turns are refused until the next
  /// [attach]. No-op without an agent.
  Future<void> detach() async {
    if (_phase is _Detached) return;
    cancel();
    final before = _phase;
    _phase = const _Detached();
    if (before is _Settling) await before.cancelling;
    if (before is _Admitting) await before.done.future;
    await _session.settled;
    if (before is _Busy) _activity.add(null);
    _failure = null;
    _refreshCommitted();
    emitState();
  }

  // ── Turns ─────────────────────────────────────────────

  /// What the attached agent's turns run under; null without an agent.
  TurnOptions? get options => _phase.driver?.options;

  /// Ignored without an agent.
  set options(TurnOptions options) {
    _phase.driver?.options = options;
  }

  /// Stops admission permanently while keeping receipt intake open.
  void freeze() {
    if (_frozen) return;
    _frozen = true;
    holdUpdates(hold: true);
    cancel();
  }

  /// Defer queued input at idle and at tool breakpoints without interrupting
  /// an active turn. The hold belongs to the current attachment.
  void holdUpdates({required bool hold}) {
    if (_frozen && !hold) return;
    switch (_phase) {
      case _Detached():
        return;
      case final _Busy busy:
        busy.next = busy.next.withHold(hold: hold);
      case final _AtRest rest:
        _phase = rest.withHold(hold: hold);
        _admitTurn();
    }
  }

  Stream<void> get saveFailures =>
      _session.pendingSaves.where((pending) => pending.affects(id)).map((_) {});

  /// An attachment can still be publishing its initial model card. Wait for
  /// that write or a save failure, without queueing behind a running turn.
  Future<bool> get promptReady async {
    if (_pending > 0 && _phase is _Ready) {
      await Rx.merge<void>([
        activityChanges.where((_) => _pending == 0),
        saveFailures,
      ]).first;
    }
    return _promptTarget != null;
  }

  _Ready? get _promptTarget {
    final ready = _phase;
    if (ready is! _Ready ||
        busy ||
        followUps.canWake ||
        !_session.canDispatch ||
        _session.selected.value.draft != null) {
      return null;
    }
    return ready;
  }

  PromptResult prompt(String text, TurnOptions options) {
    final ready = _promptTarget;
    if (ready == null || text.trim().isEmpty) return const PromptRejected();
    ready.driver.options = options;
    return _reserve(ready, text);
  }

  void cancelPrompt(int sequence) {
    if (sequence == _turnSequence) cancel();
  }

  PromptReserved _reserve(_Ready ready, String text, {String? draftId}) {
    final admitted = Completer<bool>();
    final unchanged = _draft?.text == text;
    unawaited(
      _start(
        ready,
        followUps.reserve(draftsOnly: unchanged),
        TurnGoal.respond,
        admitted: admitted,
        prompt: unchanged
            ? _projection.original
            : [_userMessage(UserDraft(text), clock.now(), 0)],
        draftId: draftId,
      ),
    );
    return PromptReserved(_turnSequence, admitted.future);
  }

  Future<bool> submitInput(
    String text,
    TurnOptions options, {
    String? draftId,
  }) {
    final phase = _phase;
    if (!canRunTurns ||
        !_session.canDispatch ||
        text.trim().isEmpty ||
        _session.selected.value.draft?.id != draftId) {
      return Future.value(false);
    }
    if (phase is _Ready && _pending == 0 && followUps.state.drafts.isEmpty) {
      phase.driver.options = options;
      return _reserve(phase, text, draftId: draftId).accepted;
    }
    if (draftId != null) return Future.value(false);
    phase.driver!.options = options;
    return Future.value(submit(text));
  }

  /// Queues the user's [text] for the model.
  bool submit(String text, {MessageOrigin origin = MessageOrigin.written}) {
    if (!canRunTurns ||
        !_session.canDispatch ||
        text.trim().isEmpty ||
        id == _session.primaryId && _session.selected.value.draft != null) {
      return false;
    }
    followUps.appendDraft(text, origin: origin);
    _admitTurn();
    return true;
  }

  void deliver(WatchFollowUp notice) {
    if (!_disposed && followUps.add(notice)) _admitTurn();
  }

  Future<CommitResult> acceptMessage(
    AgentMessage message, {
    String? producerId,
  }) => _receive(
    _session.deliver(
      id,
      message: message,
      targetAssignmentId: assignmentId,
      producerId: producerId,
    ),
    wake: true,
  );

  Future<CommitResult> acceptReport(
    DeliveredJobReport report, {
    required bool wake,
  }) => _receive(_session.saveReport(report), wake: wake);

  /// A worker must stay open to receive an accepted message. An open-ended
  /// participant can keep answering while the sender retries its delivery.
  Future<CommitResult> _receive(
    Future<CommitResult> write, {
    required bool wake,
  }) async {
    final waitingBefore = wake ? {for (final item in _waiting) item.id} : null;
    final receipt = await _hold(
      assignmentId == null ? write : write.settledWrite(),
    );
    if (receipt.recovery case final retry?) {
      _activity.add(null);
      _admitTurn();
      return _publishWrite(await retry, waitingBefore: waitingBefore);
    }
    return _publishWrite(receipt, waitingBefore: waitingBefore);
  }

  Future<CommitResult> _hold(Future<CommitResult> write) async {
    _pending++;
    _activity.add(null);
    final result = await write;
    _pending--;
    return result;
  }

  Future<CommitResult> _record(Future<CommitResult> write) async =>
      _publishWrite(await _hold(write.settledWrite()));

  CommitResult _publishWrite(
    CommitResult result, {
    Set<String>? waitingBefore,
  }) {
    if (_disposed) return result;
    if (result is Committed) {
      _projectWaiting(waitingBefore: waitingBefore);
      if (_phase is! _InTurn) _refreshCommitted();
      _admitTurn();
    }
    emitState();
    _activity.add(null);
    return result;
  }

  void updateContext(ModelContextUpdate update) =>
      _notifications.update(update);

  /// Offers a Bestie update on the next ordinary submission without starting
  /// or interrupting a turn. Replaces any pending update for [key].
  void notifyModel({required String key, required String text}) {
    if (_disposed) return;
    _notifications.post(key: key, text: text);
  }

  /// Cuts the running step short so what is queued goes in now.
  Future<InterruptionResult> interrupt() => switch (_phase) {
    _InTurn(:final driver) => driver.agent.interrupt(),
    _ => Future.value(
      const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.agentNotRunning,
      ),
    ),
  };

  /// Fold everything since the last compaction into a summary checkpoint,
  /// without generating a reply. Returns whether the turn started; there must
  /// be an agent, foldable history and no turn in flight.
  Future<bool> beginCompactionTurn(TurnOptions options) async {
    if (!_journal.hasFoldableHistory) return false;
    if (_phase case final _Settling settling) {
      await settling.cancelling;
      if (!identical(_phase, settling.next)) return false;
    }
    final ready = _phase;
    if (ready is! _Ready) return false;
    ready.driver.options = options;
    return _start(ready, FollowUpQueueState.empty, TurnGoal.compact);
  }

  void _admitTurn() {
    final ready = _phase;
    if (ready is! _Ready || _pending != 0 || !_session.canDispatch) return;
    if (id == _session.primaryId && _session.selected.value.draft != null) {
      return;
    }
    if (!followUps.canWake) return;
    unawaited(_start(ready, followUps.reserve(), TurnGoal.respond));
  }

  Future<bool> _start(
    _Ready ready,
    FollowUpQueueState batch,
    TurnGoal goal, {
    Completer<bool>? admitted,
    List<MessageEntry>? prompt,
    String? draftId,
  }) async {
    final sequence = ++_turnSequence;
    final opening = _Admitting(ready);
    _phase = opening;
    _activity.add(null);
    emitState();
    final now = clock.now();
    final messages =
        prompt ??
        [
          for (final draft in batch.drafts) _userMessage(draft, now, 0),
        ];
    final result = await _session.beginTurn(
      agentId: id,
      messages: messages,
      notices: batch.notices,
      dependencies: batch.noticeOrigins,
      transientWake: batch.waiting.whereType<WatchFollowUp>().any(
        (notice) => notice.transient,
      ),
      draftId: draftId,
      assignmentId: id == _session.primaryId ? null : assignmentId ?? id,
      compact: goal == TurnGoal.compact,
    );
    try {
      _settleInputs(batch, admitted: result is TurnAdmitted);
      if (result is! TurnAdmitted) {
        if (identical(_phase, opening)) {
          _phase = opening.next;
          _failure = const TurnFailure(
            reason: AgentRunFailureReason.loopFailed,
            message: 'Unable to save the input. Try again.',
          );
          emitState();
          _activity.add(null);
        }
        return false;
      }
      final turn = result.turn;
      if (_disposed || !identical(_phase, opening) || opening.cancelled) {
        await turn.finish(HistoryOutcome.stopped);
        if (identical(_phase, opening)) {
          _phase = opening.next;
          _refreshCommitted();
          emitState();
          _activity.add(null);
          _admitTurn();
        }
        return false;
      }
      admitted?.complete(true);
      _refreshCommitted();
      final journal = _committed;
      return await _runTurn(
        opening.next,
        turn,
        sequence,
        base: journal.transcript,
        responseId: journal.group(turn.responseId),
        goal: goal,
        senders: turn.consumedSenders,
      );
    } finally {
      if (admitted != null && !admitted.isCompleted) admitted.complete(false);
      opening.done.complete();
    }
  }

  MessageEntry _userMessage(UserDraft draft, DateTime now, int responseId) {
    final entry = TranscriptEntry(
      id: TranscriptEntryId.v7(),
      role: Role.user,
      blocks: [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: draft.text),
      ],
    );
    return MessageEntry(
      id: entry.id.value.uuid,
      timestamp: now,
      entry: _lexer.lexEntry(entry),
      origin: draft.origin,
      responseId: responseId,
    );
  }

  /// The shared turn body: opens a turn over [base] and runs the agent
  /// toward [goal], and returns whether the turn started.
  Future<bool> _runTurn(
    _AtRest ready,
    Turn attempt,
    int sequence, {
    required Transcript base,
    required int responseId,
    required TurnGoal goal,
    Iterable<AgentSessionId> senders = const [],
  }) async {
    _failure = null;
    _tools.reset();

    final driver = ready.driver;
    final phase = _InTurn(
      ready,
      this,
      _OpenTurn(
        attempt: attempt,
        sequence: sequence,
        events: driver.agent.events.listen(_onEvent),
        rows: TurnRows(
          tools: driver.toolDefinitions,
          startedAt: clock.now(),
          projector: TurnProjector(
            responseId: responseId,
            committedLength: base.entries.length,
          ),
        ),
      ),
    );
    _phase = phase;
    _activity.add(null);
    observer?.started(id, senders);
    emitState();

    final config = driver.options.toAgentConfig(
      responseId: attempt.responseId,
      compactionRatio: compactionRatio,
      tools: driver.toolDefinitions.definitions,
    );

    final result = await driver.agent.run(
      base,
      config: config,
      goal: goal,
      snapshots: snapshots,
      context: phase.submission,
    );
    if (_disposed || !identical(_phase, phase)) return false;
    if (result is RunRejected) {
      _rejectTurn(phase, result.reason.name);
      return false;
    }

    emitState();
    return true;
  }

  Future<CommitResult>? _stop;

  /// Reserve against natural settlement before waiting for the durable stop.
  Future<bool> requestStop({ToolCallIdentity? caller}) async {
    final assignment = assignmentId;
    if (assignment == null ||
        _stop != null ||
        conversationPhase != ConversationPhase.turnInFlight) {
      return false;
    }
    final stop = _stop = _session
        .stopAssignment(id, assignment, caller: caller)
        .settledWrite();
    if (await stop is! Committed) {
      _stop = null;
      return false;
    }
    freeze();
    followUps.clear();
    return true;
  }

  void cancel() {
    switch (_phase) {
      case final _Admitting opening:
        opening.cancelled = true;
      case final _InTurn phase:
        _finishTurn(
          phase,
          cancelled: true,
          stopping: phase.driver.agent.cancel(),
        );
      case _Detached() || _Settling() || _AtRest():
        break;
    }
  }

  /// One cancellation acknowledgement admits at most one waiting batch.
  Future<void> _settle(_Settling settling) async {
    await settling.cancelling;
    if (!identical(_phase, settling)) return;
    _phase = settling.next;
    _refreshCommitted();
    emitState();
    _admitTurn();
    _activity.add(null);
  }

  // ── Conversation content ──────────────────────────────

  /// Appends a UI-only system notice (welcome / reset lines).
  void addNotice(String text) {
    _notices.add(
      NoticeEntry(id: _nextEntryId(), timestamp: clock.now(), text: text),
    );
    _refreshCommitted();
    emitState();
  }

  /// Records a durable model-change entry and clears any live status.
  void recordModelChange(ModelSnapshot loaded) {
    _liveModelStatus = null;
    if (_draft != null) return;
    unawaited(
      _record(
        _session.annotate(
          id,
          ModelChangeEntry(
            id: _nextEntryId(),
            timestamp: clock.now(),
            modelId: loaded.modelId,
            displayName: loaded.displayName,
            contextSize: loaded.contextSize,
            provider: loaded.provider,
          ),
        ),
      ),
    );
  }

  /// File the reload after any pending tool results without adding content
  /// to the model's prompt.
  void recordModelResume(ModelSnapshot loaded) {
    _liveModelStatus = null;
    if (_draft != null) return;
    final entry = ModelChangeEntry(
      id: _nextEntryId(),
      timestamp: clock.now(),
      modelId: loaded.modelId,
      displayName: loaded.displayName,
      contextSize: loaded.contextSize,
      provider: loaded.provider,
      resumed: true,
    );
    if (_phase case _InTurn(:final turn)) {
      turn.rows.resume(entry);
    } else {
      unawaited(_record(_session.annotate(id, entry)));
    }
    emitState();
  }

  /// Sets (or clears) the transient live model-status overlay row.
  void setLiveModelStatus(ModelSnapshot? card) {
    _liveModelStatus = card == null
        ? null
        : ModelCardTimelineItem(
            id: 'live-model-status',
            timestamp: clock.now(),
            card: card,
          );
    emitState();
  }

  /// Releases resources, and does not complete until this session's history
  /// is on disk. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await detach();
    await _progress.cancel();
    _tools.dispose();
    _notifications.clear();
    await _pendingChanges.cancel();
    _snapshots.add(AgentUnavailable(openId: _session.openId, agentId: id));
    await _snapshots.close();
    await followUps.dispose();
    await _turnEvents.close();
    await _activity.close();
    await _session.settled;
  }

  // ── Shared helpers ────────────────────────────────────

  String _nextEntryId() => const Uuid().v7();

  void _refreshCommitted() {
    _projection = _SessionProjection(
      _journal,
      _notices,
      _session.selected.value,
    );
  }

  ConversationState _buildState() =>
      _projection.state(_phase, _liveModelStatus, failure);

  /// Recomputes and publishes the current state.
  void emitState() {
    if (_disposed) return;
    _lastState = _buildState();
    _snapshots.add(_currentSnapshot());
  }

  // ── Turn machinery ────────────────────────────────────

  void _rejectTurn(_InTurn phase, String reasonName) {
    _failure = TurnFailure(
      reason: AgentRunFailureReason.loopFailed,
      message: 'submission rejected: $reasonName',
    );
    _finishTurn(phase);
  }

  void _onEvent(AgentRuntimeEvent event) {
    if (_disposed) return;
    if (_phase case final _InTurn phase) {
      switch (phase.turn.projector.apply(event)) {
        case TurnProgressed(:final output):
          if (output != null) _emitTurn(phase.turn, output);
          if (output is TurnReply) {
            observer?.replied(
              id,
              output.response,
              originId: _session.resultOrigin(output.response.callId),
            );
          }
          emitState();
        case TurnToolCallEmitted(:final toolCall):
          observer?.invoked(id, toolCall);
          _emitTurn(phase.turn, TurnCall(toolCall));
          emitState();
        case TurnToolsRequested(:final request):
          phase.turn.dispatch = _submitTools(phase, request);
        case TurnCheckpointRequested(:final stepId):
          phase.turn.dispatch = _adoptCheckpoint(phase, stepId);
        case TurnNeedsCompactionPrompt():
          phase.turn.dispatch = _submitCompaction(phase);
        case TurnCompletedProjection():
          _finishTurn(phase);
        case TurnCancelledProjection():
          _finishTurn(phase, cancelled: true);
        case TurnFailedProjection(:final reason, :final message):
          _failTurn(phase, reason, message);
        case TurnProjectionIgnored():
          break;
      }
    }
  }

  void _onProgress(TurnToolProgress progress) {
    if (_phase case _InTurn(:final turn)) {
      turn.projector.toolProgress[progress.callId] = progress.update;
      _emitTurn(turn, progress);
      emitState();
    }
  }

  Future<void> _submitCompaction(_InTurn phase) async {
    final driver = phase.driver;
    final prompt = driver.compactionPromptContentBuilder.build(
      runningJobs: _jobs,
      runningSubagents: driver.runningSubagents,
    );
    final result = await driver.agent.submitCompactionPrompt(prompt);
    if (result is SubmitCompactionPromptRejected) {
      _refused(phase, 'The runtime rejected the compaction prompt.');
    }
  }

  Future<void> _adoptCheckpoint(_InTurn phase, TranscriptEntryId stepId) async {
    final rows = _remaining(phase);
    if (rows.isNotEmpty &&
        await phase.turn.attempt.seal(rows).settledWrite() is! Committed) {
      _refused(phase, 'Unable to save the checkpoint.');
      return;
    }
    await _session.resumed;
    if (!phase.submission.active) return;
    if (!await phase.driver.agent.acknowledgeCheckpoint(stepId)) {
      _refused(phase, 'The runtime rejected the checkpoint.');
    }
  }

  Future<void> _submitTools(_InTurn phase, AgentToolsRequested request) async {
    final step = _ToolStep(phase, _tools, maxOutputChars);
    final result = await step.submit(_remaining(phase), request);
    if (result != null) _refused(phase, result.message);
  }

  void _refused(_InTurn phase, String message) {
    if (!identical(phase, _phase)) return;
    _failTurn(
      phase,
      AgentRunFailureReason.loopFailed,
      message,
      stopping: phase.driver.agent.cancel(),
    );
  }

  void _settleInputs(FollowUpQueueState batch, {required bool admitted}) {
    if (_disposed) return;
    followUps.settle(batch, admitted: admitted);
    _projectWaiting();
  }

  Future<StepAdmission> _admitStep(_InTurn phase) async {
    final turn = phase.turn;
    if (followUps.reserved) {
      return const StepRefused('Another step is admitting queued messages.');
    }
    if (phase.next is _Holding || followUps.isEmpty) {
      return StepAdmitted(const []);
    }
    final attempt = turn.attempt;
    final batch = followUps.reserve(draftsOnly: attempt.retry);
    final previous = attempt.stepId;
    final result = await attempt
        .admit(
          [
            for (final item in batch.drafts) _userMessage(item, clock.now(), 0),
          ],
          notices: batch.notices,
          dependencies: batch.noticeOrigins,
          transientWake: batch.waiting.whereType<WatchFollowUp>().any(
            (notice) => notice.transient,
          ),
        )
        .settledWrite();
    _settleInputs(batch, admitted: result is Committed);
    if (result is! Committed || !identical(_phase, phase)) {
      return const StepRefused('Could not admit the queued messages.');
    }
    if (attempt.stepId == previous) return StepAdmitted(const []);
    final admitted = attempt.lastEntries;
    observer?.received(id, attempt.consumedSenders);
    turn.rows.admit(admitted);
    return StepAdmitted(AgentJournal.promptEntries(admitted));
  }

  void _finishTurn(
    _InTurn phase, {
    bool cancelled = false,
    Future<void>? stopping,
  }) {
    phase.revoke();
    if (cancelled) _tools.abortTurn();
    final result = switch (_failure) {
      final failure? => TurnErrored(failure),
      null => cancelled ? const TurnStopped() : const TurnFinished(),
    };
    final pending = _publish(phase, result, stopping);
    final settling = _Settling(phase.next, pending);
    _phase = settling;
    unawaited(_settle(settling));
  }

  Future<void> _publish(
    _InTurn phase,
    TurnEnded terminal,
    Future<void>? stopping,
  ) async {
    var result = terminal;
    final turn = phase.turn;
    final attempt = turn.attempt;
    await turn.events.cancel();
    await phase.settled;
    await stopping;
    if (await _stop is Committed) result = const TurnStopped();
    await _session.settled;
    if (attempt.current && !attempt.pendingCalls) {
      final remaining = _remaining(phase);
      if (remaining.whereType<MessageEntry>().any(
        (m) => m.entry.toolCallBlocks.isNotEmpty,
      )) {
        await attempt.seal(remaining).settledWrite();
      }
    }
    if (attempt.pendingCalls) {
      final joined = await attempt.interruptCalls();
      if (joined is Committed) {
        for (final entry in attempt.lastEntries.whereType<MessageEntry>()) {
          for (final block in entry.entry.toolResponseBlocks) {
            _emitTurn(turn, TurnReply(block.response));
          }
        }
      }
    }
    if (attempt.current) {
      final outcome = switch (result) {
        TurnStopped() => HistoryOutcome.stopped,
        TurnErrored() => HistoryOutcome.failed,
        TurnFinished() => HistoryOutcome.completed,
      };
      final saved = await attempt
          .finish(
            outcome,
            entries: _remaining(phase),
          )
          .settledWrite();
      if (saved is! Committed) {
        _failure = const TurnFailure(
          reason: AgentRunFailureReason.loopFailed,
          message: 'The last response could not be saved.',
        );
        result = TurnErrored(_failure!);
      }
    }
    for (final alert in turn.projector.alerts) {
      _notices.add(
        NoticeEntry(id: _nextEntryId(), timestamp: clock.now(), text: alert),
      );
    }
    _refreshCommitted();
    final position = _committed.position;
    observer?.ended(
      id,
      result,
      originId:
          position?.responseId == attempt.responseId &&
              position?.outcome != null
          ? position?.id
          : null,
    );
    _emitTurn(turn, result);
  }

  void _failTurn(
    _InTurn phase,
    AgentRunFailureReason reason,
    String? message, {
    Future<void>? stopping,
  }) {
    _tools.abortTurn();
    final failure = TurnFailure(reason: reason, message: message);
    phase.turn.projector.addAlert('Turn failed: ${failure.summary}');
    _failure = failure;
    _finishTurn(phase, stopping: stopping);
  }

  List<ConversationEntry> _remaining(_InTurn phase) =>
      phase.turn.rows.remaining(_session.selected.value.entries);

  /// Appends the UI-only row for a call whose work carried on past it, or
  /// holds it until the turn it belongs to ends.
  void noteRunningInBackground(JobRunningInBackground job) {
    if (_phase case _InTurn(:final turn)) {
      turn.rows.background(job);
      emitState();
      return;
    }
    unawaited(
      _record(_session.annotate(id, TurnRows.jobEntry(job, clock.now()))),
    );
  }
}
