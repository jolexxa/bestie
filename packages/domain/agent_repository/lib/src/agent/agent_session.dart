import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_session_id.dart';
import 'package:agent_repository/src/agent/conversation_state.dart';
import 'package:agent_repository/src/conversation/agent_journal.dart';
import 'package:agent_repository/src/conversation/agent_transcript.dart';
import 'package:agent_repository/src/conversation/conversation_entry.dart';
import 'package:agent_repository/src/conversation/job_in_background.dart';
import 'package:agent_repository/src/conversation/job_report.dart';
import 'package:agent_repository/src/message/model_snapshot.dart';
import 'package:agent_repository/src/message/timeline_fold.dart';
import 'package:agent_repository/src/message/timeline_item.dart';
import 'package:agent_repository/src/turn/interrupted_tool_reconciler.dart';
import 'package:agent_repository/src/turn/pending_tool_calls.dart';
import 'package:agent_repository/src/turn/tool_label_denormalizer.dart';
import 'package:agent_repository/src/turn/turn_activity.dart';
import 'package:agent_repository/src/turn/turn_failure.dart';
import 'package:agent_repository/src/turn/turn_options.dart';
import 'package:agent_repository/src/turn/turn_projector.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:prompt_builder/prompt_builder.dart'
    show CompactionPromptContentBuilder;
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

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
  }) : _journal = journal,
       _tools = tools {
    _refreshCommitted();
    _lastState = _buildIdleState();
  }

  /// This session's id within the repository.
  final AgentSessionId id;

  /// Holds this session's outstanding tool calls, filing spilled output under
  /// the conversation currently loaded. Replaced whenever that conversation is.
  PendingToolCalls _tools;

  AgentJournal _journal;
  List<TimelineItem> _committedTimeline = const [];
  ModelCardTimelineItem? _liveModelStatus;
  bool _disposed = false;

  final _stateController = StreamController<ConversationState>.broadcast();
  late ConversationState _lastState;

  /// The agent driving this session, while one is.
  _AttachedAgent? _attached;

  final TurnProjector _projector = TurnProjector();
  final TranscriptBlockLexer _lexer = const TranscriptBlockLexer();

  Completer<void>? _turnCancelled;

  /// The in-flight runtime cancellation, if a turn was just cancelled.
  Future<void>? _pendingCancel;
  TurnFailure? _failure;
  DateTime? _turnStartedAt;
  final List<_CompactionRecord> _turnCompactions = [];

  /// Jobs backgrounded while a turn is open, held until it ends.
  final List<JobInBackground> _turnJobs = [];

  bool get _turnLive => _projector.active && _turnStartedAt != null;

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
  List<TimelineItem> get timelineItems => _currentTimeline();

  // ── The agent ─────────────────────────────────────────

  /// Whether an agent is attached to run turns.
  bool get canRunTurns => _attached != null;

  /// Current lifecycle phase.
  ConversationPhase get conversationPhase => _projector.active
      ? ConversationPhase.turnInFlight
      : ConversationPhase.idle;

  /// The attached agent's handle, used to look up its slice of the
  /// shared-pool snapshot. Null while no agent is attached.
  AgentHandle? get agentHandle => _attached?.agent.handle;

  /// Last turn failure, if any.
  TurnFailure? get failure => _failure;

  /// The current turn's reasoning blocks, in order. Empty without a turn.
  List<String> get currentTurnReasoning => [
    for (final entry in _projector.turnEntries)
      if (entry.role == Role.assistant)
        for (final block in entry.blocks)
          if (block is TranscriptReasoningBlock) block.text,
  ];

  /// Puts [agent] in the driver's seat, starting out under [options].
  void attach(
    Agent agent, {
    required TurnOptions options,
    required ToolDefinitions toolDefinitions,
    required CompactionPromptContentBuilder compactionPromptContentBuilder,
  }) {
    assert(_attached == null, 'detach the current agent first');
    _attached = _AttachedAgent(
      agent: agent,
      options: options,
      toolDefinitions: toolDefinitions,
      compactionPromptContentBuilder: compactionPromptContentBuilder,
      events: agent.events.listen(_onEvent),
    );
    emitState();
  }

  /// Lets the attached agent go, committing whatever turn it had in flight as
  /// cancelled. The conversation stays; turns are refused until the next
  /// [attach]. No-op without an agent.
  Future<void> detach() async {
    final attached = _attached;
    if (attached == null) return;
    _settleTurn(attached.agent);
    _attached = null;
    await attached.events.cancel();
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

  /// Begin a new turn under [options], seeded by the user's [message].
  /// Commits the message to history before the turn it seeds runs, so what
  /// was asked outlives however the turn ends. Refused without an agent.
  Future<bool> beginTurn({
    required String message,
    required TurnOptions options,
  }) async {
    final attached = _attached;
    if (attached == null || _projector.active) return false;
    attached.options = options;
    final responseId = _nextResponseId();
    final seed = _lexer.lexEntry(
      TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.user,
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: message),
        ],
      ),
    );
    _journal.append(
      MessageEntry(
        id: seed.id.value.uuid,
        timestamp: DateTime.now(),
        entry: seed,
        responseId: responseId,
      ),
    );
    _refreshCommitted();
    emitState();
    return _runTurn(
      attached,
      base: _journal.transcript,
      responseId: responseId,
      goal: TurnGoal.respond,
    );
  }

  /// Deliver a batch of settled job [reports] as an unsolicited follow-up
  /// turn, returning whether the turn started.
  Future<bool> beginDeliveryTurn(List<DeliveredJobReport> reports) async {
    final attached = _attached;
    if (attached == null || _projector.active) return false;
    final responseId = _nextResponseId();
    _journal.append(
      JobReportEntry(
        id: _nextEntryId(),
        timestamp: DateTime.now(),
        responseId: responseId,
        reports: reports,
      ),
    );
    _refreshCommitted();
    emitState();
    return _runTurn(
      attached,
      base: _journal.transcript,
      responseId: responseId,
      goal: TurnGoal.respond,
    );
  }

  /// Fold everything since the last compaction into a summary checkpoint,
  /// without generating a reply. Returns whether the turn started; there must
  /// be an agent, foldable history and no turn in flight.
  Future<bool> beginCompactionTurn(TurnOptions options) async {
    final attached = _attached;
    if (attached == null || _projector.active || !_journal.hasFoldableHistory) {
      return false;
    }
    attached.options = options;
    return _runTurn(
      attached,
      base: _journal.transcript,
      responseId: _nextResponseId(),
      goal: TurnGoal.compact,
    );
  }

  /// The shared turn body: seeds the projector from [base] — which already
  /// holds everything this turn answers — runs the agent toward [goal], and
  /// returns whether the turn started.
  Future<bool> _runTurn(
    _AttachedAgent attached, {
    required Transcript base,
    required int responseId,
    required TurnGoal goal,
  }) async {
    // Wait for any just-issued cancellation to fully settle in the runtime.
    final pendingCancel = _pendingCancel;
    if (pendingCancel != null) {
      _pendingCancel = null;
      await pendingCancel;
      if (_disposed || !identical(_attached, attached)) return false;
    }

    _failure = null;
    _turnCompactions.clear();
    _tools.reset();

    _turnStartedAt = DateTime.now();
    _turnCancelled = Completer<void>();
    _projector.begin(responseId: responseId, base: base.entries);

    emitState();

    final config = attached.options.toAgentConfig(
      compactionRatio: compactionRatio,
      tools: attached.toolDefinitions.definitions,
    );

    final result = await attached.agent.run(base, config: config, goal: goal);
    if (_disposed || !identical(_attached, attached)) return false;
    if (result is RunRejected) {
      _rejectTurn(result.reason.name);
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
    final attached = _attached;
    if (attached == null || !_projector.active) return;
    _projector.endNow();
    _pendingCancel = attached.agent.cancel();
    _finishTurn(cancelled: true);
  }

  /// Commits whatever the turn in flight has produced, so an agent that goes
  /// mid-turn still leaves its work in history.
  void _settleTurn(Agent agent) {
    if (_projector.active) {
      _projector.endNow();
      // The result is of no use to an agent that is going away, but the
      // runtime still has to hear that its stream should stop.
      unawaited(agent.cancel());
      _tools.abortTurn();
      _commit(cancelled: true);
    }
    // Drop the pending cancellation without awaiting — the transport may be
    // torn down.
    _pendingCancel = null;
    _endTurnBookkeeping();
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

  /// Swaps in a different journal (resume / clear), along with [tools] scoped
  /// to it.
  void loadJournal(
    AgentJournal journal,
    PendingToolCalls tools,
  ) {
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
    await _stateController.close();
    await _journal.flush();
  }

  // ── Shared helpers ────────────────────────────────────

  String _nextEntryId() => const Uuid().v7();

  void _refreshCommitted() {
    _committedTimeline = _journal.timeline;
  }

  /// Committed history, any in-flight turn rows, then the live model card.
  List<TimelineItem> _currentTimeline() {
    final items = <TimelineItem>[..._committedTimeline, ..._liveTurnRows()];
    final live = _liveModelStatus;
    if (live != null) items.add(live);
    return items;
  }

  ConversationIdle _buildIdleState() => ConversationIdle(
    timelineItems: _currentTimeline(),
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

  void _rejectTurn(String reasonName) {
    _failure = TurnFailure(
      reason: AgentRunFailureReason.loopFailed,
      message: 'submission rejected: $reasonName',
    );
    _projector.endNow();
    _endTurnBookkeeping();
    _clearTurnScratch();
    emitState();
  }

  void _onEvent(AgentRuntimeEvent event) {
    final attached = _attached;
    if (_disposed || attached == null) return;
    switch (_projector.apply(event)) {
      case TurnProgressed():
        emitState();
      case TurnToolCallEmitted(:final toolCall):
        _tools.start(toolCall, maxOutputChars: maxOutputChars);
        emitState();
      case TurnNeedsTools(:final toolCalls):
        unawaited(_submitTools(toolCalls));
      case TurnNeedsCompactionPrompt():
        unawaited(
          attached.agent.submitCompactionPrompt(
            attached.compactionPromptContentBuilder.build(),
          ),
        );
      case CompactionCommitted(:final summary, :final tokensBefore):
        _onCompactionCommitted(summary, tokensBefore);
      case TurnCompletedProjection():
        _finishTurn();
      case TurnCancelledProjection():
        _finishTurn(cancelled: true);
      case TurnFailedProjection(:final reason, :final message):
        _failTurn(reason, message);
      case TurnProjectionIgnored():
        break;
    }
  }

  Future<void> _submitTools(List<ToolCall> toolCalls) async {
    final results = await _tools.join(
      toolCalls,
      aborted: _turnCancelled?.future,
    );
    final attached = _attached;
    if (_disposed || attached == null || !_projector.active) return;
    await attached.agent.submitToolResults(results);
  }

  /// Ends the turn. A cancelled one settles every still-pending tool call as
  /// canceled, which the router observes to stop each call's job. A call that
  /// already settled in the background is inert to this and its job runs on.
  void _finishTurn({bool cancelled = false}) {
    if (cancelled) _tools.abortTurn();
    _commit(cancelled: cancelled);
    _endTurnBookkeeping();
    _refreshCommitted();
    emitState();
  }

  void _failTurn(AgentRunFailureReason reason, String? message) {
    final failure = TurnFailure(reason: reason, message: message);
    _projector.addAlert('Turn failed: ${failure.summary}');
    _failure = failure;
    _finishTurn();
  }

  void _onCompactionCommitted(String summary, int tokensBefore) {
    _turnCompactions.add(
      _CompactionRecord(
        id: _nextEntryId(),
        summary: summary,
        tokensBefore: tokensBefore,
      ),
    );
    emitState();
  }

  void _endTurnBookkeeping() {
    final cancelled = _turnCancelled;
    _turnCancelled = null;
    if (cancelled != null && !cancelled.isCompleted) cancelled.complete();
  }

  void _clearTurnScratch() {
    _turnStartedAt = null;
    for (final job in _turnJobs) {
      _journal.append(
        JobBackgroundedEntry(
          id: job.callId,
          timestamp: DateTime.now(),
          job: job,
        ),
      );
    }
    _turnJobs.clear();
  }

  void _commit({required bool cancelled}) {
    final responseId = _projector.responseId;

    // Pair any tool call left unanswered by a cancel/fail with a synthetic
    // interrupted result so the committed transcript stays well-formed.
    final entries = reconcileInterruptedToolCalls(
      _projector.turnEntries,
      nextEntryId: TranscriptEntryId.v7,
      nextBlockId: TranscriptBlockId.v7,
    );

    // Any completed compactions whose checkpoint didn't survive the final fold
    // still persist, so nothing is silently dropped — except on cancel, where
    // the runtime reverts a fold it never adopted, so a trailing un-anchored
    // record would be a phantom marker for a fold that didn't happen.
    for (final slot in _projectTurn(entries, trailingCompactions: !cancelled)) {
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
        case _CompactionSlot(:final index):
          _appendCompaction(_turnCompactions[index]);
        case _JobSlot(:final job):
          _journal.append(
            JobBackgroundedEntry(
              id: job.callId,
              timestamp: DateTime.now(),
              job: job,
            ),
          );
      }
    }

    _turnJobs.clear();
    _appendAlerts();
    _clearTurnScratch();
  }

  void _appendAlerts() {
    for (final alert in _projector.alerts) {
      _journal.append(
        NoticeEntry(
          id: _nextEntryId(),
          timestamp: DateTime.now(),
          text: alert,
        ),
      );
    }
  }

  void _appendCompaction(_CompactionRecord record) {
    _journal.append(
      CompactionEntry(
        id: record.id,
        timestamp: DateTime.now(),
        summary: record.summary,
        tokensBefore: record.tokensBefore,
      ),
    );
  }

  List<TranscriptEntry> _labelTurnEntries(List<TranscriptEntry> entries) =>
      labelTurnEntries(entries, _attached!.toolDefinitions.definitionFor);

  bool _isSummaryCheckpoint(TranscriptEntry te) =>
      te.role == Role.system &&
      te.blocks.any((b) => b is TranscriptSummaryBlock);

  /// Appends the UI-only row for a call whose work carried on past it, or
  /// holds it until the turn it belongs to ends.
  void noteBackgrounded(JobInBackground job) {
    if (_turnLive) {
      _turnJobs.add(job);
      emitState();
      return;
    }
    _journal.append(
      JobBackgroundedEntry(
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
    List<TranscriptEntry> entries, {
    required bool trailingCompactions,
  }) {
    final slots = <_TurnSlot>[];
    final pending = [..._turnJobs];
    // Each summary checkpoint anchors its completed compaction inline, so a
    // locked marker never floats past the messages that came after its fold.
    var compaction = 0;
    for (final entry in _labelTurnEntries(entries)) {
      if (_isSummaryCheckpoint(entry)) {
        if (compaction < _turnCompactions.length) {
          slots.add(_CompactionSlot(compaction++));
        }
        continue;
      }
      slots.add(_MessageSlot(entry));
      for (final job in _takeJobsAnsweredBy(entry, pending)) {
        slots.add(_JobSlot(job));
      }
    }
    if (trailingCompactions) {
      for (; compaction < _turnCompactions.length; compaction++) {
        slots.add(_CompactionSlot(compaction));
      }
    }
    // A job whose answer the mirror has not caught up to yet trails likewise,
    // and is still filed — the work is running either way.
    for (final job in pending) {
      slots.add(_JobSlot(job));
    }
    return slots;
  }

  /// Removes from [pending] every job whose call [entry] answers, in order.
  List<JobInBackground> _takeJobsAnsweredBy(
    TranscriptEntry entry,
    List<JobInBackground> pending,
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
  List<TimelineItem> _liveTurnRows() {
    if (!_turnLive) return const [];
    final timestamp = _turnStartedAt!;
    final responseId = _projector.responseId;

    final live = <ConversationEntry>[
      for (final slot in _projectTurn(
        _projector.turnEntries,
        trailingCompactions: true,
      ))
        switch (slot) {
          _MessageSlot(:final entry) => MessageEntry(
            id: entry.id.value.uuid,
            timestamp: timestamp,
            entry: entry,
            responseId: responseId,
          ),
          _CompactionSlot(:final index) => _liveCompactionEntry(
            index,
            timestamp,
          ),
          _JobSlot(:final job) => _liveJobEntry(job, timestamp),
        },
    ];
    final activity = _projector.activity;
    return [
      ...foldTimeline(
        live,
        live: true,
        tailOpen: activity != TurnActivity.draftingToolCall,
      ),
      ..._frontierRow(activity, timestamp),
    ];
  }

  JobBackgroundedEntry _liveJobEntry(JobInBackground job, DateTime timestamp) =>
      JobBackgroundedEntry(
        id: job.callId,
        timestamp: timestamp,
        job: job,
      );

  CompactionEntry _liveCompactionEntry(int index, DateTime timestamp) {
    final record = _turnCompactions[index];
    return CompactionEntry(
      id: record.id,
      timestamp: timestamp,
      summary: record.summary,
      tokensBefore: record.tokensBefore,
    );
  }

  /// The single row past the last streamed block: an in-flight compaction
  /// marker while folding (summary streaming, context reprocessing), the
  /// tool call being drafted, or a neutral pending-response stub while the
  /// main prompt reprocesses.
  List<TimelineItem> _frontierRow(TurnActivity activity, DateTime timestamp) =>
      switch (activity) {
        TurnActivity.compacting => [
          CompactionMarkerTimelineItem(
            id: 'live-compaction-active',
            timestamp: timestamp,
            summary: _projector.liveSummary ?? '',
            summaryReasoning: _projector.liveSummaryReasoning ?? '',
            tokensBefore: _projector.compactionTokensBefore ?? 0,
            running: true,
            prefillFraction: _projector.prefillFraction,
          ),
        ],
        TurnActivity.draftingToolCall => [
          ToolCallDraftTimelineItem(
            id: 'live-tool-draft',
            timestamp: timestamp,
          ),
        ],
        TurnActivity.thinking when _stepHasNothingYet() => [
          ReasoningStubTimelineItem(
            id: 'live-thinking',
            timestamp: timestamp,
            text: '',
            running: true,
            prefillFraction: _projector.prefillFraction,
          ),
        ],
        TurnActivity.thinking ||
        TurnActivity.responding ||
        TurnActivity.executingTools => const [],
      };

  /// True until the step in flight streams its first block.
  bool _stepHasNothingYet() {
    TranscriptBlock? last;
    for (final te in _projector.turnEntries) {
      if (te.role == Role.user) continue;
      for (final block in te.blocks) {
        last = block;
      }
    }
    return last == null || last is TranscriptToolCallResponseBlock;
  }

  ConversationState _buildState() {
    if (_projector.active && _turnStartedAt != null) {
      return TurnInProgress(
        timelineItems: _currentTimeline(),
        conversationPhase: ConversationPhase.turnInFlight,
        activity: _projector.activity,
        reasoningSnippet: _reasoningSnippet(),
      );
    }
    return _buildIdleState();
  }
}

/// What a session holds while an agent is attached to it.
final class _AttachedAgent {
  _AttachedAgent({
    required this.agent,
    required this.options,
    required this.toolDefinitions,
    required this.compactionPromptContentBuilder,
    required this.events,
  });

  final Agent agent;
  final ToolDefinitions toolDefinitions;

  /// Resolves the compaction summarizer's prompt content fresh each time the
  /// agent pauses for it.
  final CompactionPromptContentBuilder compactionPromptContentBuilder;

  /// What turns run under, remembered from the last externally-started turn
  /// so an internally-started delivery turn runs the same way.
  TurnOptions options;

  final StreamSubscription<AgentRuntimeEvent> events;
}

/// Max characters shown in the live reasoning snippet before eliding.
const _reasoningSnippetMaxChars = 120;

final _word = RegExp(r'\S+');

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
  const _CompactionSlot(this.index);

  final int index;
}

/// A job left running by the answer immediately above it.
final class _JobSlot extends _TurnSlot {
  const _JobSlot(this.job);

  final JobInBackground job;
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
