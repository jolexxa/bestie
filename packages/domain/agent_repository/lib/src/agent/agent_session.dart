import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:agent_repository/src/agent/model_notification_queue.dart';
import 'package:agent_repository/src/conversation/agent_journal.dart';
import 'package:agent_repository/src/conversation/rewind_result.dart';
import 'package:agent_repository/src/turn/interrupted_tool_reconciler.dart';
import 'package:agent_repository/src/turn/pending_tool_calls.dart';
import 'package:agent_repository/src/turn/tool_label_denormalizer.dart';
import 'package:agent_repository/src/turn/turn_options.dart';
import 'package:agent_repository/src/turn/turn_projector.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:prompt_builder/prompt_builder.dart'
    show CompactionPromptContentBuilder, RunningSubagent;
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

/// A session-local sequence survives rewind and failed or cancelled turns.
/// Consumers can drop already queued output without guessing from its text.
@model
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
@model
@PartOf(AgentRepository)
class AgentSession {
  AgentSession({
    required this.id,
    required this.compactionRatio,
    required this.maxOutputChars,
    required AgentJournal journal,
    required PendingToolCalls tools,
    this.observer,
  }) : _journal = journal,
       _tools = tools {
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
  PendingToolCalls _tools;

  bool ownsRequest(ToolCallRequest request) =>
      !_disposed && _phase is _InTurn && _tools.owns(request);

  AgentJournal _journal;
  ConversationTimeline _committedTimeline = ConversationTimeline.empty;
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

  final TranscriptBlockLexer _lexer = const TranscriptBlockLexer();

  TurnFailure? _failure;

  // ── Reactive surface ──────────────────────────────────

  /// Broadcast stream of conversation state changes.
  Stream<ConversationState> get stream => _stateController.stream;

  /// Current state.
  ConversationState get state => _lastState;

  /// This session's history, to read.
  AgentTranscript get transcript => _journal;

  /// This session's history, to change. The repository swaps and drains it;
  /// nothing above that layer can name the type.
  AgentJournal get journal => _journal;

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
  bool get isAtRest => _phase is! _InTurn && followUps.isEmpty;

  /// Current lifecycle phase.
  ConversationPhase get conversationPhase => _phase is _InTurn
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
    for (final text in _latestTexts) {
      if (_snippetOf(text) case final snippet?) return snippet;
    }
    return null;
  }

  /// The texts [headline] reads, newest first, the live turn before the
  /// journal so a streaming turn never walks the history.
  Iterable<String> get _latestTexts sync* {
    if (_phase case _InTurn(:final turn)) {
      for (final entry in turn.projector.turnEntries.reversed) {
        yield* _spokenBy(entry);
      }
    }
    for (final entry in _journal.newestFirst) {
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
    required List<RunningSubagent> Function() runningSubagents,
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

  /// Lets the attached agent go, committing whatever turn it had in flight as
  /// cancelled. The conversation stays; turns are refused until the next
  /// [attach]. No-op without an agent.
  Future<void> detach({bool awaitCancellation = false}) async {
    Future<void>? stopping;
    Future<void>? unsubscribed;
    if (_phase case _Settling(:final cancelling)) stopping = cancelling;
    final driver = _phase.driver;
    if (driver == null) return;
    if (_phase case final _InTurn phase) {
      // The result is of no use to an agent that is going away, but the
      // runtime still has to hear that its stream should stop.
      phase.revoke();
      stopping = driver.agent.cancel();
      _tools.abortTurn();
      _commit(phase, cancelled: true);
      unsubscribed = _closeTurn(phase.turn, const TurnStopped());
    }
    _phase = const _Detached();
    await unsubscribed;
    if (awaitCancellation) await stopping;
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

  /// Queues the user's [text] for the model.
  bool submit(String text, {MessageOrigin origin = MessageOrigin.written}) {
    if (_phase.driver == null) return false;
    followUps.appendDraft(text, origin: origin);
    _admitTurn();
    return true;
  }

  /// Queues [followUp] the same way.
  void deliver(FollowUp followUp) {
    if (followUps.add(followUp)) _admitTurn();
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
    return _runTurn(
      ready,
      base: _journal.transcript,
      responseId: _nextResponseId(),
      goal: TurnGoal.compact,
    );
  }

  /// Only a ready session may commit a queued batch and start a turn.
  void _admitTurn() {
    final ready = _phase;
    if (ready is! _Ready) return;
    final batch = ready.take(followUps);
    if (batch == null) return;
    final responseId = _nextResponseId();
    for (final followUp in _followUpsOf(batch, responseId)) {
      _journal.append(followUp.entry);
    }
    _refreshCommitted();
    emitState();
    unawaited(
      _runTurn(
        ready,
        base: _journal.transcript,
        responseId: responseId,
        goal: TurnGoal.respond,
        senders: batch.senders,
      ),
    );
  }

  /// The rows a drained [batch] becomes under [responseId]: one per run of
  /// follow-ups of a kind, then each run of user input.
  List<_Delivery> _followUpsOf(FollowUpQueueState batch, int responseId) {
    final now = DateTime.now();
    return [
      for (final run in batch.waiting.runs)
        switch (run.first) {
          JobReportFollowUp() => _Delivery.jobReports(
            JobReportEntry(
              id: _nextEntryId(),
              timestamp: now,
              responseId: responseId,
              reports: [
                for (final followUp in run.cast<JobReportFollowUp>())
                  followUp.report,
              ],
            ),
          ),
          AgentMessageFollowUp() => _Delivery.agentMessages(
            AgentMessageEntry(
              id: _nextEntryId(),
              timestamp: now,
              responseId: responseId,
              messages: [
                for (final followUp in run.cast<AgentMessageFollowUp>())
                  followUp.message,
              ],
            ),
          ),
        },
      for (final draft in batch.drafts)
        _Delivery.message(_userMessage(draft, now, responseId)),
    ];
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
    _Ready ready, {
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
        sequence: ++_turnSequence,
        events: driver.agent.events.listen(_onEvent),
        startedAt: DateTime.now(),
        projector: TurnProjector(responseId: responseId, base: base.entries),
      ),
    );
    _phase = phase;
    observer?.started(id, senders);
    emitState();

    final config = driver.options.toAgentConfig(
      compactionRatio: compactionRatio,
      tools: driver.toolDefinitions.definitions,
    );

    final result = await driver.agent.run(
      base,
      config: config,
      goal: goal,
      snapshots: _journal,
      context: goal == TurnGoal.respond ? phase : null,
    );
    if (_disposed || !identical(_phase, phase)) return false;
    if (result is RunRejected) {
      _rejectTurn(phase, result.reason.name);
      return false;
    }

    emitState();
    return true;
  }

  /// The next response id: one past the max already in the conversation, so a
  /// delivered turn groups its generations under a fresh id.
  int _nextResponseId() {
    var maxId = -1;
    for (final entry in _journal.entries) {
      final rid = switch (entry) {
        MessageEntry(:final responseId) => responseId,
        JobReportEntry(:final responseId) => responseId,
        _ => -1,
      };
      if (rid > maxId) maxId = rid;
    }
    return maxId + 1;
  }

  /// Cancel the active turn. No-op without a live turn.
  void cancel() {
    if (_phase case final _InTurn phase) {
      phase.revoke();
      final cancelling = phase.driver.agent.cancel();
      _tools.abortTurn();
      _commit(phase, cancelled: true);
      final unsubscribed = _closeTurn(phase.turn, const TurnStopped());
      final settling = _Settling(
        phase.next,
        Future.wait<void>([cancelling, unsubscribed]),
      );
      _phase = settling;
      _refreshCommitted();
      emitState();
      unawaited(_settle(settling));
    }
  }

  /// One cancellation acknowledgement admits at most one waiting batch.
  Future<void> _settle(_Settling settling) async {
    await settling.cancelling;
    if (!identical(_phase, settling)) return;
    _phase = settling.next;
    _admitTurn();
  }

  // ── Conversation content ──────────────────────────────

  /// Appends a UI-only system notice (welcome / reset lines).
  void addNotice(String text) {
    _journal.append(
      NoticeEntry(id: _nextEntryId(), timestamp: DateTime.now(), text: text),
    );
    _refreshCommitted();
    emitState();
  }

  /// Records a durable model-change entry and clears any live status.
  void recordModelChange(ModelSnapshot loaded) {
    _liveModelStatus = null;
    _journal.recordModelChange(
      ModelChangeEntry(
        id: _nextEntryId(),
        timestamp: DateTime.now(),
        modelId: loaded.modelId,
        displayName: loaded.displayName,
        contextSize: loaded.contextSize,
        provider: loaded.provider,
      ),
    );
    _refreshCommitted();
    emitState();
  }

  /// File the reload after any pending tool results without adding content
  /// to the model's prompt.
  void recordModelResume(ModelSnapshot loaded) {
    _liveModelStatus = null;
    final entry = ModelChangeEntry(
      id: _nextEntryId(),
      timestamp: DateTime.now(),
      modelId: loaded.modelId,
      displayName: loaded.displayName,
      contextSize: loaded.contextSize,
      provider: loaded.provider,
      resumed: true,
    );
    if (_phase case _InTurn(:final turn)) {
      turn.resumes.add(_ResumeMarker(turn.projector.turnEntries.length, entry));
    } else {
      _journal.append(entry);
      _refreshCommitted();
    }
    emitState();
  }

  /// Sets (or clears) the transient live model-status overlay row.
  void setLiveModelStatus(ModelSnapshot? card) {
    _liveModelStatus = card == null
        ? null
        : ModelCardTimelineItem(
            id: 'live-model-status',
            timestamp: DateTime.now(),
            card: card,
          );
    emitState();
  }

  /// Refresh history and pending calls, keeping uncut deliveries on rewind.
  void loadJournal(
    AgentJournal journal,
    PendingToolCalls tools, {
    RewindPreview? cut,
  }) {
    if (cut == null) {
      followUps.clear();
    } else {
      followUps.rewind(cut.toolCallIds, cut.followUps);
    }
    _notifications.clear();
    cancel();
    _journal = journal;
    _liveModelStatus = null;
    _tools.dispose();
    _tools = tools;
    _failure = null;
    _refreshCommitted();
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
    await _stateController.close();
    await _journal.flush();
  }

  // ── Shared helpers ────────────────────────────────────

  String _nextEntryId() => const Uuid().v7();

  void _refreshCommitted() {
    _committedTimeline = _journal.timeline;
  }

  /// Committed history, any in-flight turn rows, then the live model card,
  /// regrouped only when there is something past the committed rows.
  ConversationTimeline _currentTimeline() {
    final live = _liveTurnRows();
    final status = _liveModelStatus;
    if (live.isEmpty && status == null) return _committedTimeline;
    return ConversationTimeline.of([
      ..._committedTimeline.items,
      ...live,
      ?status,
    ]);
  }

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
    phase.revoke();
    _returnToRest(phase, TurnErrored(_failure!));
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
          unawaited(_submitTools(phase, toolCalls));
        case TurnNeedsCompactionPrompt():
          unawaited(
            phase.driver.agent.submitCompactionPrompt(
              phase.driver.compactionPromptContentBuilder.build(
                runningJobs: [
                  ..._journal.entries.runningJobs,
                  ...phase.turn.jobs,
                ],
                runningSubagents: phase.driver.runningSubagents(),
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
    for (final toolCall in toolCalls) {
      _tools.start(
        toolCall,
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
    final results = await _tools.join(
      toolCalls,
      aborted: phase.turn.cancelled.future,
    );
    if (_disposed || !identical(_phase, phase)) return;
    await phase.driver.agent.submitToolResults([
      for (final result in results)
        ToolReply(
          entryId: TranscriptEntryId.v7(),
          blockId: TranscriptBlockId.v7(),
          response: result,
        ),
    ]);
  }

  /// Admits queued messages at the active turn's breakpoint.
  Future<StepAdmission> _admitStep(_InTurn phase) async {
    final batch = phase.next.take(followUps);
    if (batch == null) return StepAdmitted(const []);
    final turn = phase.turn;
    final delivered = _followUpsOf(batch, turn.projector.responseId);
    for (final followUp in delivered) {
      turn.deliveries[followUp.entry.id] = followUp.entry;
    }
    observer?.received(id, batch.senders);
    return StepAdmitted([
      for (final followUp in delivered) followUp.transcriptEntry,
    ]);
  }

  /// Ends the turn. A cancelled one settles every still-pending tool call as
  /// canceled, which the router observes to stop each call's job. A call that
  /// already settled in the background is inert to this and its job runs on.
  void _finishTurn(_InTurn phase, {bool cancelled = false}) {
    phase.revoke();
    if (cancelled) _tools.abortTurn();
    _commit(phase, cancelled: cancelled);
    _returnToRest(phase, switch (_failure) {
      final failure? => TurnErrored(failure),
      null => cancelled ? const TurnStopped() : const TurnFinished(),
    });
  }

  void _returnToRest(_InTurn phase, TurnEnded result) {
    unawaited(_closeTurn(phase.turn, result));
    _phase = phase.next;
    _refreshCommitted();
    emitState();
    _admitTurn();
  }

  void _failTurn(_InTurn phase, AgentRunFailureReason reason, String? message) {
    _tools.abortTurn();
    final failure = TurnFailure(reason: reason, message: message);
    phase.turn.projector.addAlert('Turn failed: ${failure.summary}');
    _failure = failure;
    _finishTurn(phase);
  }

  /// Frees whoever waits on [turn]'s cancellation and files the jobs its
  /// commit did not get to, so the turn can be let go of.
  Future<void> _closeTurn(_OpenTurn turn, TurnEnded result) {
    // Cancelling the broadcast subscription drops its buffered events before
    // the next turn can receive a stale delta or terminal event.
    final unsubscribed = turn.events.cancel();
    observer?.ended(id, result);
    _emitTurn(turn, result);
    if (!turn.cancelled.isCompleted) turn.cancelled.complete();
    for (final job in turn.jobs) {
      _journal.append(
        JobRunningInBackgroundEntry(
          id: job.callId,
          timestamp: DateTime.now(),
          job: job,
        ),
      );
    }
    turn.jobs.clear();
    return unsubscribed;
  }

  void _commit(_InTurn phase, {required bool cancelled}) {
    final turn = phase.turn;
    final responseId = turn.projector.responseId;

    // Pair any tool call left unanswered by a cancel/fail with a synthetic
    // interrupted result so the committed transcript stays well-formed.
    final streamed = turn.projector.turnEntries;
    final entries = reconcileInterruptedToolCalls(
      streamed,
      nextEntryId: TranscriptEntryId.v7,
      nextBlockId: TranscriptBlockId.v7,
    );

    for (final entry in entries.skip(streamed.length)) {
      for (final block in entry.toolResponseBlocks) {
        _emitTurn(turn, TurnReply(block.response));
      }
    }

    // Any completed compactions whose checkpoint didn't survive the final fold
    // still persist, so nothing is silently dropped — except on cancel, where
    // the runtime reverts a fold it never adopted, so a trailing un-anchored
    // record would be a phantom marker for a fold that didn't happen.
    for (final slot in _projectTurn(
      phase,
      entries,
      trailingCompactions: !cancelled,
    )) {
      switch (slot) {
        case _MessageSlot(:final entry):
          _journal.append(
            MessageEntry(
              id: entry.id.value.uuid,
              timestamp: DateTime.now(),
              entry: _lexer.lexEntry(entry),
              responseId: responseId,
            ),
          );
        case _CompactionSlot(:final index, :final retainedEntries):
          _appendCompaction(turn.compactions[index], retainedEntries);
        case _JobSlot(:final job):
          _journal.append(
            JobRunningInBackgroundEntry(
              id: job.callId,
              timestamp: DateTime.now(),
              job: job,
            ),
          );
        case _EntrySlot(:final entry):
          _journal.append(entry);
      }
    }

    turn.jobs.clear();
    _appendAlerts(turn.projector.alerts);
  }

  void _appendAlerts(List<String> alerts) {
    for (final alert in alerts) {
      _journal.append(
        NoticeEntry(
          id: _nextEntryId(),
          timestamp: DateTime.now(),
          text: alert,
        ),
      );
    }
  }

  void _appendCompaction(_CompactionRecord record, int retainedEntries) {
    _journal.append(
      CompactionEntry(
        id: record.id,
        timestamp: DateTime.now(),
        summary: record.summary,
        retainedEntries: retainedEntries,
        tokensBefore: record.tokensBefore,
      ),
    );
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
    _journal.append(
      JobRunningInBackgroundEntry(
        id: job.callId,
        timestamp: DateTime.now(),
        job: job,
      ),
    );
    _refreshCommitted();
    emitState();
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

  /// In-flight turn rows; empty unless a live turn is streaming.
  List<TimelineItem> _liveTurnRows() => switch (_phase) {
    final _InTurn phase => _turnRows(phase),
    _ => const [],
  };

  List<TimelineItem> _turnRows(_InTurn phase) {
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
    final activity = projector.activity;
    return [
      ...foldTimeline(
        live,
        live: true,
        toolProgress: projector.toolProgress,
        tailOpen: activity != TurnActivity.draftingToolCall,
      ).items,
      ..._frontierRow(projector, timestamp),
    ];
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
  void accept(List<TranscriptEntry> entries) {
    final owner = _owner;
    if (owner == null) return;
    for (final accepted in owner._notifications.accept(entries)) {
      turn.deliveries[accepted.id] = accepted;
    }
  }
}

/// What a session holds for one turn, from its start until it is committed.
final class _OpenTurn {
  _OpenTurn({
    required this.sequence,
    required this.events,
    required this.startedAt,
    required this.projector,
  });

  final int sequence;
  final StreamSubscription<AgentRuntimeEvent> events;

  final DateTime startedAt;
  final TurnProjector projector;

  /// Completes when the turn ends, however it ends.
  final cancelled = Completer<void>();

  final compactions = <_CompactionRecord>[];

  /// Jobs backgrounded while the turn is open, held until it ends.
  final jobs = <JobRunningInBackground>[];
  final resumes = <_ResumeMarker>[];

  /// Original journal entries for follow-ups and accepted model updates.
  final deliveries = <String, ConversationEntry>{};
}

/// A follow-up as the conversation keeps it and as the model reads it.
final class _Delivery {
  _Delivery.jobReports(JobReportEntry reports)
    : entry = reports,
      transcriptEntry = reports.transcriptEntry;

  _Delivery.agentMessages(AgentMessageEntry messages)
    : entry = messages,
      transcriptEntry = messages.transcriptEntry;

  _Delivery.message(MessageEntry message)
    : entry = message,
      transcriptEntry = message.transcriptEntry;

  final ConversationEntry entry;
  final TranscriptEntry transcriptEntry;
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
  final List<RunningSubagent> Function() runningSubagents;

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

extension on List<FollowUp> {
  /// Consecutive follow-ups of one kind, in order.
  List<List<FollowUp>> get runs {
    final runs = <List<FollowUp>>[];
    for (final followUp in this) {
      final run = runs.lastOrNull;
      if (run != null && run.first.runtimeType == followUp.runtimeType) {
        run.add(followUp);
      } else {
        runs.add([followUp]);
      }
    }
    return runs;
  }
}
