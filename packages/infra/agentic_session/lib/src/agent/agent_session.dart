import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/src/agent/follow_up_queue.dart';
import 'package:agentic_session/src/agent/model_notification_queue.dart';
import 'package:agentic_session/src/agentic_session.dart';
import 'package:agentic_session/src/history/agent_journal.dart';
import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:agentic_session/src/turn/pending_tool_calls.dart';
import 'package:agentic_session/src/turn/tool_label_denormalizer.dart';
import 'package:agentic_session/src/turn/turn_options.dart';
import 'package:agentic_session/src/turn/turn_projector.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:meta/meta.dart';
import 'package:prompt_builder/prompt_builder.dart'
    show CompactionPromptContentBuilder, RunningSubagent;
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

/// Synchronous transitions let registration observe a consistent snapshot,
/// even when a tool finishes before a transcript reader subscribes.
abstract interface class TurnObserver {
  void started(AgentSessionId id, Iterable<AgentSessionId> senders);
  void received(AgentSessionId id, Iterable<AgentSessionId> senders);
  void invoked(AgentSessionId id, ToolCall call);
  void replied(AgentSessionId id, ToolCallResponse response);
  void ended(AgentSessionId id, TurnEnded outcome);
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
    this.observer,
  }) : _session = session,
       _tools = tools {
    _projectWaiting();
    _refreshCommitted();
    _lastState = _buildIdleState();
  }

  /// This session's id within the repository.
  final AgentSessionId id;
  final TurnObserver? observer;

  /// What is waiting for the model.
  final FollowUpQueue followUps = FollowUpQueue();
  final _notifications = ModelNotificationQueue();

  /// Holds this session's outstanding tool calls, filing spilled output under
  /// the conversation currently loaded.
  final PendingToolCalls _tools;

  bool ownsRequest(ToolCallRequest request) =>
      !_disposed && _phase is _InTurn && _tools.owns(request);

  final AgenticSession _session;
  final SnapshotReader snapshots;
  AgentJournal get _journal => _session.journal(id);
  final _notices = <NoticeEntry>[];
  int _pending = 0;

  void _projectWaiting() {
    followUps.project([
      for (final delivery in _session.selected.value.revision.waiting(id))
        switch (delivery) {
          MessageDelivery(:final message) => AgentMessageFollowUp(message),
          ReportDelivery(:final report) => JobReportFollowUp(report),
        },
    ]);
  }

  void selectionChanged() {
    _notifications.clear();
    _notices.clear();
    _failure = null;
    _projectWaiting();
    _refreshCommitted();
    emitState();
    _admitTurn();
  }

  ConversationTimeline _committedTimeline = ConversationTimeline.empty;
  String? _committedHeadline;
  ModelCardTimelineItem? _liveModelStatus;
  bool _disposed = false;

  int _turnSequence = 0;
  int get turnSequence => _turnSequence;
  final _turnEvents = StreamController<SessionTurnEvent>.broadcast();
  Stream<SessionTurnEvent> get sequencedEvents => _turnEvents.stream;
  Stream<TurnEvent> get turnEvents => sequencedEvents.map((item) => item.event);

  void _emitTurn(_OpenTurn turn, TurnEvent event) {
    _turnEvents.add(SessionTurnEvent(turn.sequence, event));
  }

  final _stateController = StreamController<ConversationState>.broadcast();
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
  Stream<ConversationState> get stream => _stateController.stream;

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
  ConversationTimeline get timeline => _currentTimeline();

  // ── The agent ─────────────────────────────────────────

  /// Whether an agent is attached to run turns.
  bool acceptsTool(String name) =>
      _phase.driver?.toolDefinitions.definitionFor(name) != null;

  bool get canRunTurns => _phase is! _Detached;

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

  /// The current turn's reasoning blocks, in order. Empty without a turn.
  List<String> get currentTurnReasoning => switch (_phase) {
    _InTurn(:final turn) => [
      for (final entry in turn.projector.turnEntries)
        if (entry.role == Role.assistant)
          for (final block in entry.blocks)
            if (block is TranscriptReasoningBlock) block.text,
    ],
    _ => const [],
  };

  /// One line on what the agent is up to: its latest thought or words, or
  /// failing those, the latest it was told.
  String? get headline {
    if (_phase case _InTurn(:final turn)) {
      for (final entry in turn.projector.turnEntries.reversed) {
        for (final text in _spokenBy(entry)) {
          if (_snippetOf(text) case final snippet?) return snippet;
        }
      }
    }
    return _committedHeadline;
  }

  Iterable<String> get _committedTexts sync* {
    for (final entry in _journal.entries.reversed) {
      switch (entry) {
        case MessageEntry(:final entry):
          yield* _spokenBy(entry);
        case AgentMessageEntry(:final messages):
          for (final message in messages.reversed) {
            if (message.body case TextBody(:final text)) yield text;
          }
        case _:
          break;
      }
    }
  }

  static Iterable<String> _spokenBy(TranscriptEntry entry) sync* {
    if (entry.role != Role.assistant) return;
    for (final block in entry.blocks.reversed) {
      switch (block) {
        case TranscriptReasoningBlock(:final text) ||
            TranscriptParagraphBlock(:final text):
          yield text;
        case _:
          break;
      }
    }
  }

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
    );
    emitState();
    _admitTurn();
  }

  void updateWorkers(List<RunningSubagent> running) {
    _phase.driver?.runningSubagents = List.unmodifiable(running);
  }

  /// Lets the attached agent go, committing whatever turn it had in flight as
  /// cancelled. The conversation stays; turns are refused until the next
  /// [attach]. No-op without an agent.
  Future<void> detach({bool awaitCancellation = false}) async {
    if (_phase is _Detached) return;
    cancel();
    final before = _phase;
    _phase = const _Detached();
    _activity.add(null);
    if (before is _Settling) await before.cancelling;
    if (before is _Admitting) await before.done.future;
    await _session.settled;
    _failure = null;
    _refreshCommitted();
    emitState();
  }

  /// A one-line preview of the latest lexed reasoning block for the chat stub.
  String? _reasoningSnippet() {
    for (final block in currentTurnReasoning.reversed) {
      if (_snippetOf(block) case final snippet?) return snippet;
    }
    return null;
  }

  /// The opening of [block] on one line, read only as far as the snippet
  /// shows, so a long block costs no more than a short one.
  static String? _snippetOf(String block) {
    final line = StringBuffer();
    for (final word in _word.allMatches(block)) {
      if (line.isNotEmpty) line.write(' ');
      line.write(word[0]);
      if (line.length > _reasoningSnippetMaxChars) {
        return '${line.toString().substring(0, _reasoningSnippetMaxChars)}…';
      }
    }
    return line.isEmpty ? null : line.toString();
  }

  // ── Turns ─────────────────────────────────────────────

  /// What the attached agent's turns run under; null without an agent.
  TurnOptions? get options => _phase.driver?.options;

  /// Ignored without an agent.
  set options(TurnOptions options) {
    _phase.driver?.options = options;
  }

  /// Defer queued input at idle and at tool breakpoints without interrupting
  /// an active turn. The hold belongs to the current attachment.
  void holdUpdates({required bool hold}) {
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

  PromptResult prompt(String text, TurnOptions options) {
    final ready = _phase;
    if (ready is! _Ready ||
        !isAtRest ||
        !_session.canDispatch ||
        text.trim().isEmpty ||
        _session.selected.value.draft != null) {
      return const PromptRejected();
    }
    ready.driver.options = options;
    return _reserve(ready, text);
  }

  void cancelPrompt(int sequence) {
    if (sequence == _turnSequence) cancel();
  }

  PromptReserved _reserve(_Ready ready, String text, {String? draftId}) {
    final admitted = Completer<bool>();
    unawaited(
      _start(
        ready,
        FollowUpQueueState(
          waiting: followUps.drain().waiting,
          drafts: [UserDraft(text)],
        ),
        TurnGoal.respond,
        admitted: admitted,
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
    if (phase.driver == null ||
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
    if (_phase.driver == null ||
        !_session.canDispatch ||
        text.trim().isEmpty ||
        id == _session.primaryId && _session.selected.value.draft != null) {
      return false;
    }
    followUps.appendDraft(text, origin: origin);
    _admitTurn();
    return true;
  }

  void deliver(FollowUp followUp, {String? producerId, bool wake = true}) {
    if (_disposed) return;
    if (followUp is WatchFollowUp) {
      if (followUps.add(followUp) && wake) _admitTurn();
      return;
    }
    final write = switch (followUp) {
      AgentMessageFollowUp(:final message) => _session.deliver(
        id,
        message: message,
        producerId: producerId,
      ),
      JobReportFollowUp(:final report) => _session.deliver(
        id,
        report: report,
        producerId: producerId,
      ),
    };
    unawaited(_record(write, wake: wake));
  }

  Future<void> _record(Future<CommitResult> write, {bool wake = true}) async {
    _pending++;
    _activity.add(null);
    final result = await _session.receipt(id, write);
    _pending--;
    if (_disposed) return;
    if (result is Committed) {
      _projectWaiting();
      if (_phase is! _InTurn) _refreshCommitted();
      if (wake) _admitTurn();
    } else {
      _failure = const TurnFailure(
        reason: AgentRunFailureReason.loopFailed,
        message: 'Could not save conversation.',
      );
    }
    emitState();
    _activity.add(null);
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
    final batch = ready.take(followUps);
    if (batch != null) unawaited(_start(ready, batch, TurnGoal.respond));
  }

  Future<bool> _start(
    _Ready ready,
    FollowUpQueueState batch,
    TurnGoal goal, {
    Completer<bool>? admitted,
    String? draftId,
  }) async {
    final sequence = ++_turnSequence;
    final opening = _Admitting(ready);
    _phase = opening;
    _activity.add(null);
    emitState();
    final held = id == _session.primaryId
        ? _session.selected.value.draft
        : null;
    final now = clock.now();
    final original = held?.original.entries
        .map((entry) => _session.selected.value.entries[entry.id])
        .whereType<MessageEntry>()
        .toList();
    final messages = original != null && originalText(original) == batch.draft
        ? original
        : [for (final draft in batch.drafts) _userMessage(draft, now, 0)];
    final result = await _session.beginTurn(
      agentId: id,
      messages: messages,
      notices: batch.notices,
      draftId: draftId,
      assignmentId: id == _session.primaryId ? null : id,
      compact: goal == TurnGoal.compact,
    );
    try {
      if (result is! TurnAdmitted) {
        if (!_disposed) {
          if (admitted == null) followUps.restoreDrafts(batch.drafts);
          batch.waiting.whereType<WatchFollowUp>().forEach(followUps.add);
          _projectWaiting();
        }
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
      if (turn.retry) {
        batch.waiting.whereType<WatchFollowUp>().forEach(followUps.add);
      }
      _projectWaiting();
      _refreshCommitted();
      final journal = _journal;
      return await _runTurn(
        opening.next,
        turn,
        sequence,
        base: journal.transcript,
        responseId: journal.group(turn.responseId),
        goal: goal,
        senders: turn.lastEntries
            .whereType<AgentMessageEntry>()
            .expand((row) => row.messages)
            .map((message) => message.from),
      );
    } finally {
      if (admitted != null && !admitted.isCompleted) admitted.complete(false);
      opening.done.complete();
    }
  }

  static String originalText(Iterable<MessageEntry> entries) => entries
      .map(
        (entry) => entry.entry.blocks
            .whereType<TranscriptParagraphBlock>()
            .map((block) => block.text)
            .join(),
      )
      .join('\n');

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
        startedAt: clock.now(),
        projector: TurnProjector(
          responseId: responseId,
          committedLength: base.entries.length,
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
      context: phase,
    );
    if (_disposed || !identical(_phase, phase)) return false;
    if (result is RunRejected) {
      _rejectTurn(phase, result.reason.name);
      return false;
    }

    emitState();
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
      turn.resumes.add(_ResumeMarker(turn.projector.turnEntries.length, entry));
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
    _tools.dispose();
    _notifications.clear();
    await followUps.dispose();
    await _turnEvents.close();
    await _activity.close();
    await _stateController.close();
    await _session.settled;
  }

  // ── Shared helpers ────────────────────────────────────

  String _nextEntryId() => const Uuid().v7();

  void _refreshCommitted() {
    _committedTimeline = foldTimeline(_notices, prefix: _journal.timeline);
    _committedHeadline = _committedTexts.map(_snippetOf).nonNulls.firstOrNull;
  }

  ConversationTimeline _currentTimeline() => switch (_phase) {
    final _InTurn phase => _turnTimeline(phase),
    _ => _committedTimeline.withSuffix([?_liveModelStatus]),
  };

  ConversationIdle _buildIdleState() => ConversationIdle(
    timeline: _currentTimeline(),
    conversationPhase: ConversationPhase.idle,
    failure: failure,
  );

  /// Recomputes and publishes the current state.
  void emitState() {
    if (_disposed) return;
    _lastState = _buildState();
    _stateController.add(_lastState);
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
          if (output is TurnReply) observer?.replied(id, output.response);
          emitState();
        case TurnToolCallEmitted(:final toolCall):
          observer?.invoked(id, toolCall);
          _emitTurn(phase.turn, TurnCall(toolCall));
          emitState();
        case TurnAtBreakpoint(:final toolCalls):
          phase.turn.dispatch = _submitTools(phase, toolCalls);
        case TurnNeedsCompactionPrompt():
          unawaited(
            phase.driver.agent.submitCompactionPrompt(
              phase.driver.compactionPromptContentBuilder.build(
                runningJobs: [
                  ..._journal.entries.runningJobs,
                  ...phase.turn.jobs,
                ],
                runningSubagents: phase.driver.runningSubagents,
              ),
            ),
          );
        case CompactionCommitted(:final summary, :final tokensBefore):
          phase.turn.compactions.add(
            _CompactionRecord(
              id: _nextEntryId(),
              summary: summary,
              tokensBefore: tokensBefore,
            ),
          );
          emitState();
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

  Future<void> _submitTools(_InTurn phase, List<ToolCall> toolCalls) async {
    final turn = phase.turn;
    final attempt = turn.attempt;
    final step = _remaining(phase);
    final sealed = await _session.receipt(id, attempt.seal(step));
    if (!identical(phase, _phase)) return;
    if (sealed is! Committed || !attempt.pendingCalls) {
      _failTurn(
        phase,
        AgentRunFailureReason.loopFailed,
        'Unable to save tool calls.',
      );
      return;
    }
    for (final toolCall in toolCalls) {
      if (!attempt.dispatch(toolCall)) {
        _failTurn(
          phase,
          AgentRunFailureReason.loopFailed,
          'The tool call is no longer authorized.',
        );
        return;
      }
      _tools.start(
        toolCall,
        responseId: attempt.responseId,
        definitions: phase.driver.toolDefinitions,
        onProgress: (update) {
          if (!identical(_phase, phase) || _disposed) return;
          phase.turn.projector.toolProgress[toolCall.id] = update;
          _emitTurn(phase.turn, TurnToolProgress(toolCall.id, update));
          emitState();
        },
        maxOutputChars: maxOutputChars,
      );
    }
    final writes = [
      for (final call in toolCalls) _acknowledge(attempt, call.id),
    ];
    await _tools.join(toolCalls);
    final receipts = await Future.wait(writes);
    if (!identical(_phase, phase)) return;
    if (receipts.any((result) => result is! Committed) ||
        await _session.receipt(id, attempt.join()) is! Committed) {
      if (identical(_phase, phase)) {
        _failTurn(
          phase,
          AgentRunFailureReason.loopFailed,
          'Unable to save tool replies.',
        );
      }
      return;
    }
    if (!identical(_phase, phase)) return;
    final replies = [
      for (final row in attempt.lastEntries.whereType<MessageEntry>())
        for (final block in row.entry.toolResponseBlocks)
          ToolReply(
            entryId: row.entry.id,
            blockId: block.id,
            response: block.response,
          ),
    ];
    await phase.driver.agent.submitToolResults(replies);
  }

  Future<CommitResult> _acknowledge(Turn attempt, String callId) async {
    final result = await _tools.answer(callId);
    final artifact = _tools.artifact(callId);
    return _session.receipt(
      id,
      attempt.acknowledge(
        result,
        artifact: artifact?.outputPath,
        readableBytes: artifact?.readableBytes,
      ),
    );
  }

  Future<StepAdmission> _admitStep(_InTurn phase) async {
    final turn = phase.turn;
    final batch = phase.next.take(followUps);
    if (batch == null) return StepAdmitted(const []);
    final attempt = turn.attempt;
    final previous = attempt.stepId;
    final result = await attempt.admit([
      for (final item in batch.drafts) _userMessage(item, clock.now(), 0),
    ], notices: batch.notices);
    if (result is! Committed && !_disposed) {
      followUps.restoreDrafts(batch.drafts);
    }
    if (!_disposed) {
      if (attempt.retry || result is! Committed) {
        batch.waiting.whereType<WatchFollowUp>().forEach(followUps.add);
      }
      _projectWaiting();
    }
    if (result is! Committed || !identical(_phase, phase)) {
      return const StepRefused('Could not admit the queued messages.');
    }
    if (attempt.stepId == previous) return StepAdmitted(const []);
    final admitted = attempt.lastEntries;
    observer?.received(
      id,
      admitted
          .whereType<AgentMessageEntry>()
          .expand((row) => row.messages)
          .map((m) => m.from),
    );
    for (final row in admitted) {
      turn.deliveries[row.id] = row;
    }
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
    await turn.dispatch;
    await stopping;
    await _session.settled;
    if (attempt.current && !attempt.pendingCalls) {
      final remaining = _remaining(phase);
      if (remaining.whereType<MessageEntry>().any(
        (m) => m.entry.toolCallBlocks.isNotEmpty,
      )) {
        await _session.receipt(id, attempt.seal(remaining));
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
      final saved = await _session.receipt(
        id,
        attempt.finish(
          outcome,
          entries: _remaining(
            phase,
            complete: outcome == HistoryOutcome.completed,
          ),
        ),
      );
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
    observer?.ended(id, result);
    _emitTurn(turn, result);
  }

  void _failTurn(_InTurn phase, AgentRunFailureReason reason, String? message) {
    _tools.abortTurn();
    final failure = TurnFailure(reason: reason, message: message);
    phase.turn.projector.addAlert('Turn failed: ${failure.summary}');
    _failure = failure;
    _finishTurn(phase);
  }

  List<ConversationEntry> _remaining(_InTurn phase, {bool complete = false}) {
    final turn = phase.turn;
    final existing = _session.selected.value.entries;
    final rows = <ConversationEntry>[];
    for (final marker in turn.resumes) {
      if (!existing.containsKey(marker.entry.id)) rows.add(marker.entry);
    }
    final answered = {
      for (final entry in existing.values.whereType<MessageEntry>())
        for (final block in entry.entry.toolResponseBlocks)
          block.response.callId,
    };
    for (final job in turn.jobs) {
      if (!existing.containsKey(job.callId) && answered.contains(job.callId)) {
        rows.add(_liveJobEntry(job, clock.now()));
      }
    }
    for (final entry in labelTurnEntries(
      turn.projector.turnEntries,
      phase.driver.toolDefinitions.definitionFor,
    )) {
      final key = entry.id.value.uuid;
      if (existing.containsKey(key)) continue;
      if (_isSummaryCheckpoint(entry)) {
        final summary = entry.blocks.whereType<TranscriptSummaryBlock>().single;
        rows.add(
          CompactionEntry(
            id: key,
            timestamp: clock.now(),
            summary: summary.text,
            retainedEntries: summary.retainedEntries,
            tokensBefore:
                turn.compactions
                    .where((c) => c.summary == summary.text)
                    .lastOrNull
                    ?.tokensBefore ??
                0,
          ),
        );
      } else if (entry.role == Role.assistant) {
        rows.add(
          MessageEntry(
            id: key,
            timestamp: clock.now(),
            responseId: turn.projector.responseId,
            entry: _lexer.lexEntry(entry),
          ),
        );
      }
    }
    if (complete) {
      final anchored = turn.projector.turnEntries
          .where(_isSummaryCheckpoint)
          .length;
      for (final fold in turn.compactions.skip(anchored)) {
        if (!existing.containsKey(fold.id)) {
          rows.add(_liveCompactionEntry(fold, clock.now(), 0));
        }
      }
    }
    for (final job in turn.jobs) {
      if (!existing.containsKey(job.callId) && !answered.contains(job.callId)) {
        rows.add(_liveJobEntry(job, clock.now()));
      }
    }
    return rows;
  }

  bool _isSummaryCheckpoint(TranscriptEntry te) =>
      te.role == Role.system &&
      te.blocks.any((b) => b is TranscriptSummaryBlock);

  /// Appends the UI-only row for a call whose work carried on past it, or
  /// holds it until the turn it belongs to ends.
  void noteRunningInBackground(JobRunningInBackground job) {
    if (_phase case _InTurn(:final turn)) {
      turn.jobs.add(job);
      emitState();
      return;
    }
    unawaited(_record(_session.annotate(id, _liveJobEntry(job, clock.now()))));
  }

  /// The turn's rows in the order they belong, as slots for the caller to
  /// materialize.
  List<_TurnSlot> _projectTurn(
    _InTurn phase,
    List<TranscriptEntry> entries, {
    required bool trailingCompactions,
  }) {
    final turn = phase.turn;
    final slots = <_TurnSlot>[];
    final pending = [...turn.jobs];
    final undelivered = {...turn.deliveries};
    final labelled = labelTurnEntries(
      entries,
      phase.driver.toolDefinitions.definitionFor,
    );
    // Each summary checkpoint anchors its completed compaction inline, so a
    // locked marker never floats past the messages that came after its fold.
    var compaction = 0;
    final resumes = turn.resumes.iterator;
    var hasResume = resumes.moveNext();
    final awaiting = <String>{};
    var index = 0;
    for (final entry in labelled) {
      while (hasResume && resumes.current.offset <= index && awaiting.isEmpty) {
        slots.add(_EntrySlot(resumes.current.entry));
        hasResume = resumes.moveNext();
      }
      index++;
      if (hasResume) {
        for (final call in entry.toolCallBlocks) {
          awaiting.add(call.toolCall.id);
        }
        for (final result in entry.toolResponseBlocks) {
          awaiting.remove(result.response.callId);
        }
      }
      if (_isSummaryCheckpoint(entry)) {
        if (compaction < turn.compactions.length) {
          slots.add(
            _CompactionSlot(
              compaction++,
              entry.blocks
                  .whereType<TranscriptSummaryBlock>()
                  .first
                  .retainedEntries,
            ),
          );
        }
        continue;
      }
      if (undelivered.remove(entry.id.value.uuid) case final delivery?) {
        slots.add(_EntrySlot(delivery));
        continue;
      }
      slots.add(_MessageSlot(entry));
      for (final job in _takeJobsAnsweredBy(entry, pending)) {
        slots.add(_JobSlot(job));
      }
    }
    while (hasResume) {
      slots.add(_EntrySlot(resumes.current.entry));
      hasResume = resumes.moveNext();
    }
    if (trailingCompactions) {
      for (; compaction < turn.compactions.length; compaction++) {
        slots.add(_CompactionSlot(compaction));
      }
    }
    // A job whose answer the mirror has not caught up to yet trails likewise,
    // and is still filed — the work is running either way.
    for (final job in pending) {
      slots.add(_JobSlot(job));
    }

    for (final delivery in undelivered.values) {
      slots.add(_EntrySlot(delivery));
    }
    return slots;
  }

  /// Removes from [pending] every job whose call [entry] answers, in order.
  List<JobRunningInBackground> _takeJobsAnsweredBy(
    TranscriptEntry entry,
    List<JobRunningInBackground> pending,
  ) {
    final answered = {
      for (final block in entry.blocks)
        if (block is TranscriptToolCallResponseBlock) block.response.callId,
    };
    if (answered.isEmpty) return const [];
    final taken = [
      for (final job in pending)
        if (answered.contains(job.callId)) job,
    ];
    pending.removeWhere((job) => answered.contains(job.callId));
    return taken;
  }

  ConversationTimeline _turnTimeline(_InTurn phase) {
    final turn = phase.turn;
    final timestamp = turn.startedAt;
    final projector = turn.projector;

    final live = <ConversationEntry>[
      for (final slot in _projectTurn(
        phase,
        projector.turnEntries,
        trailingCompactions: true,
      ))
        switch (slot) {
          _MessageSlot(:final entry) => MessageEntry(
            id: entry.id.value.uuid,
            timestamp: timestamp,
            entry: entry,
            responseId: projector.responseId,
          ),
          _CompactionSlot(:final index, :final retainedEntries) =>
            _liveCompactionEntry(
              turn.compactions[index],
              timestamp,
              retainedEntries,
            ),
          _JobSlot(:final job) => _liveJobEntry(job, timestamp),
          _EntrySlot(:final entry) => entry,
        },
    ];
    return foldTimeline(
      live,
      prefix: _committedTimeline,
      trailing: [..._frontierRow(projector, timestamp), ?_liveModelStatus],
      live: true,
      toolProgress: projector.toolProgress,
      tailOpen: projector.activity != TurnActivity.draftingToolCall,
    );
  }

  JobRunningInBackgroundEntry _liveJobEntry(
    JobRunningInBackground job,
    DateTime timestamp,
  ) => JobRunningInBackgroundEntry(
    id: job.callId,
    timestamp: timestamp,
    job: job,
  );

  CompactionEntry _liveCompactionEntry(
    _CompactionRecord record,
    DateTime timestamp,
    int retainedEntries,
  ) => CompactionEntry(
    id: record.id,
    timestamp: timestamp,
    summary: record.summary,
    retainedEntries: retainedEntries,
    tokensBefore: record.tokensBefore,
  );

  /// The single row past the last streamed block: an in-flight compaction
  /// marker while folding (summary streaming, context reprocessing), the
  /// tool call being drafted, or a neutral pending-response stub while the
  /// main prompt reprocesses.
  List<TimelineItem> _frontierRow(
    TurnProjector projector,
    DateTime timestamp,
  ) => switch (projector.activity) {
    TurnActivity.compacting => [
      CompactionMarkerTimelineItem(
        id: 'live-compaction-active',
        timestamp: timestamp,
        summary: projector.liveSummary ?? '',
        summaryReasoning: projector.liveSummaryReasoning ?? '',
        tokensBefore: projector.compactionTokensBefore ?? 0,
        running: true,
      ),
    ],
    TurnActivity.draftingToolCall => [
      ToolCallDraftTimelineItem(
        id: 'live-tool-draft',
        timestamp: timestamp,
        responseId: projector.responseId,
      ),
    ],
    TurnActivity.thinking when _stepHasNothingYet(projector) => [
      ReasoningStubTimelineItem(
        id: 'live-thinking',
        timestamp: timestamp,
        text: '',
        responseId: projector.responseId,
        running: true,
        prefillFraction: projector.prefillFraction,
        imageStage: projector.imageStage,
      ),
    ],
    TurnActivity.thinking ||
    TurnActivity.responding ||
    TurnActivity.executingTools => const [],
  };

  /// True until the step in flight streams its first block.
  bool _stepHasNothingYet(TurnProjector projector) {
    TranscriptBlock? last;
    for (final te in projector.turnEntries) {
      if (te.role == Role.user) continue;
      for (final block in te.blocks) {
        last = block;
      }
    }
    return last == null || last is TranscriptToolCallResponseBlock;
  }

  ConversationState _buildState() => switch (_phase) {
    _InTurn(:final turn) => TurnInProgress(
      timeline: _currentTimeline(),
      conversationPhase: ConversationPhase.turnInFlight,
      activity: turn.projector.activity,
      reasoningSnippet: _reasoningSnippet(),
    ),
    _Admitting() => TurnInProgress(
      timeline: _currentTimeline(),
      conversationPhase: ConversationPhase.turnInFlight,
      activity: TurnActivity.thinking,
    ),
    _ => _buildIdleState(),
  };
}

/// Where a session is between an agent attaching and letting go.
sealed class _Phase {
  const _Phase();

  /// The agent driving the session, while one is.
  _AttachedAgent? get driver;
}

/// No agent; the conversation stays and turns are refused.
final class _Detached extends _Phase {
  const _Detached();

  @override
  _AttachedAgent? get driver => null;
}

/// Where the session rests between turns. The same admission state decides
/// whether a running turn can consume waiting messages at a breakpoint.
sealed class _AtRest extends _Phase {
  const _AtRest(this.driver);

  @override
  final _AttachedAgent driver;

  _AtRest withHold({required bool hold}) => switch (this) {
    _Ready() when hold => _Holding(driver),
    _Holding() when !hold => _Ready(driver),
    _ => this,
  };

  FollowUpQueueState? take(FollowUpQueue queue);
}

final class _Ready extends _AtRest {
  const _Ready(super.driver);

  @override
  FollowUpQueueState? take(FollowUpQueue queue) =>
      queue.isEmpty ? null : queue.drain();
}

final class _Holding extends _AtRest {
  const _Holding(super.driver);

  @override
  FollowUpQueueState? take(FollowUpQueue queue) => null;
}

/// Changing admission leaves the current operation's identity intact.
sealed class _Busy extends _Phase {
  _Busy(this.next);
  _AtRest next;

  @override
  _AttachedAgent get driver => next.driver;
}

final class _Admitting extends _Busy {
  _Admitting(super.next);
  final done = Completer<void>();
  bool cancelled = false;
}

/// A turn was just cancelled and the runtime has yet to finish stopping it;
/// the next turn waits for that.
final class _Settling extends _Busy {
  _Settling(super.next, this.cancelling);

  final Future<void> cancelling;
}

/// A turn is in flight.
final class _InTurn extends _Busy implements SubmissionContext {
  _InTurn(super.next, this._owner, this.turn);

  AgentSession? _owner;
  final _OpenTurn turn;
  final _admissions = <TranscriptEntryId, Future<StepAdmission>>{};

  void revoke() {
    _owner?._notifications.withdrawOffer();
    _owner = null;
    _admissions.clear();
  }

  @override
  Future<StepAdmission> admit(TranscriptEntryId stepId) {
    final owner = _owner;
    if (owner == null) return Future.value(const StepRefused('Turn closed.'));
    return _admissions.putIfAbsent(stepId, () => owner._admitStep(this));
  }

  @override
  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds) =>
      _owner?._notifications.pending(activeIds) ?? const [];

  @override
  bool launch(List<TranscriptEntry> entries) =>
      turn.attempt.current &&
      (_owner?._notifications.isCurrent(entries) ?? false);

  @override
  Future<bool> accept(List<TranscriptEntry> entries) async {
    final owner = _owner;
    if (owner == null || !turn.attempt.current) return false;
    return owner._notifications.accept(entries).length == entries.length;
  }
}

/// What a session holds for one turn, from its start until it is committed.
final class _OpenTurn {
  _OpenTurn({
    required this.attempt,
    required this.sequence,
    required this.events,
    required this.startedAt,
    required this.projector,
  });

  final Turn attempt;
  Future<void>? dispatch;
  final int sequence;
  final StreamSubscription<AgentRuntimeEvent> events;

  final DateTime startedAt;
  final TurnProjector projector;

  final compactions = <_CompactionRecord>[];

  /// Jobs backgrounded while the turn is open, held until it ends.
  final jobs = <JobRunningInBackground>[];
  final resumes = <_ResumeMarker>[];

  /// Original journal entries for follow-ups admitted during this turn.
  final deliveries = <String, ConversationEntry>{};
}

/// What a session holds while an agent is attached to it.
final class _AttachedAgent {
  _AttachedAgent({
    required this.agent,
    required this.options,
    required this.toolDefinitions,
    required this.compactionPromptContentBuilder,
    required this.runningSubagents,
  });

  final Agent agent;
  final ToolDefinitions toolDefinitions;

  /// Resolves the compaction summarizer's prompt content fresh each time the
  /// agent pauses for it.
  final CompactionPromptContentBuilder compactionPromptContentBuilder;

  /// The subagents this agent started that are still at work, read when a
  /// compaction needs them.
  List<RunningSubagent> runningSubagents;

  /// What turns run under, remembered from the last submission so a turn
  /// started by a report alone runs the same way.
  TurnOptions options;
}

/// Max characters shown in the live reasoning snippet before eliding.
const _reasoningSnippetMaxChars = 120;

final _word = RegExp(r'\S+');

final class _ResumeMarker {
  const _ResumeMarker(this.offset, this.entry);
  final int offset;
  final ModelChangeEntry entry;
}

/// One row of a projected turn, in the order it belongs.
sealed class _TurnSlot {
  const _TurnSlot();
}

/// A transcript entry of the turn itself.
final class _MessageSlot extends _TurnSlot {
  const _MessageSlot(this.entry);

  final TranscriptEntry entry;
}

/// The compaction record at [index], anchored to its summary checkpoint.
final class _CompactionSlot extends _TurnSlot {
  const _CompactionSlot(this.index, [this.retainedEntries = 0]);
  final int retainedEntries;

  final int index;
}

/// A job left running by the answer immediately above it.
final class _JobSlot extends _TurnSlot {
  const _JobSlot(this.job);

  final JobRunningInBackground job;
}

/// A display entry delivered mid-turn.
final class _EntrySlot extends _TurnSlot {
  const _EntrySlot(this.entry);

  final ConversationEntry entry;
}

/// One completed compaction pass this turn: its rolling summary and the
/// pre-fold token cost, captured from `AgentCompactionStarted`/`Completed`.
@immutable
class _CompactionRecord {
  const _CompactionRecord({
    required this.id,
    required this.summary,
    required this.tokensBefore,
  });

  final String id;
  final String summary;
  final int tokensBefore;
}
