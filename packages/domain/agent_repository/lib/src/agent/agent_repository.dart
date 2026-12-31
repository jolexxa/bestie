import 'dart:async';

import 'package:agent_repository/src/agent/agent_configuration.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:agent_repository/src/agent/runtime_binding.dart';
import 'package:agent_repository/src/agent/send_result.dart';
import 'package:agent_repository/src/agent/subagent_read.dart';
import 'package:agent_repository/src/agent/subagent_roster.dart';
import 'package:agent_repository/src/agent/subagent_start_result.dart';
import 'package:agent_repository/src/conversation/agent_journal.dart';
import 'package:agent_repository/src/conversation/clear_conversations_result.dart';
import 'package:agent_repository/src/conversation/conversation_store.dart';
import 'package:agent_repository/src/conversation/load_conversation_result.dart';
import 'package:agent_repository/src/conversation/rewind_result.dart';
import 'package:agent_repository/src/turn/pending_tool_calls.dart';
import 'package:agent_repository/src/turn/turn_options.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

/// Domain-layer repository that owns the lifecycle of [AgentSession]s.
@repository
class AgentRepository implements ToolRequester {
  AgentRepository({
    required ToolDefinitions toolDefinitions,
    required ToolDefinitions subagentToolDefinitions,
    required ConversationStore conversationStore,
    required ConversationLayout layout,
    required SubagentSystemPromptBuilder subagentSystemPromptBuilder,
    required CompactionPromptContentBuilder compactionPromptContentBuilder,
    required AgentConfiguration configuration,
    required Map<String, String Function()> notificationSources,
    required this.workingDirectory,
    AgentSessionData? history,
  }) : _configuration = configuration,
       _notificationSources = Map.unmodifiable(notificationSources),
       _primaryCatalog = toolDefinitions,
       _helperCatalog = subagentToolDefinitions,
       _conversationStore = conversationStore,
       _layout = layout,
       _subagentSystemPromptBuilder = subagentSystemPromptBuilder,
       _compactionPromptContentBuilder = compactionPromptContentBuilder {
    _setCapabilities(false);
    final journal = history == null
        ? _freshPrimaryJournal()
        : AgentJournal.fromSessionData(history, store: conversationStore);
    _primarySession = _session(journal);
  }

  final Map<String, String Function()> _notificationSources;

  AgentSession _session(AgentJournal journal) => AgentSession(
    id: journal.agentId,
    compactionRatio: _configuration.compactionRatio,
    maxOutputChars: _configuration.maxToolCallCharacters,
    journal: journal,
    tools: _pendingToolCallsFor(journal),
    notificationSources: journal.agentId.startsWith(_voicePrefix)
        ? const {}
        : _notificationSources,
    observer: _watches,
  );

  final ToolDefinitions _primaryCatalog;
  late ToolDefinitions _toolDefinitions;

  /// Where the app is running; stamped onto every conversation started here.
  final String workingDirectory;

  /// What a subagent is told it may call.
  final ToolDefinitions _helperCatalog;
  late ToolDefinitions _subagentToolDefinitions;

  final ConversationStore _conversationStore;

  /// Where every session's files land.
  final ConversationLayout _layout;

  ToolDefinitions get availableTools => _toolDefinitions;

  /// Mints the pending-call holder for a session, filing
  /// its output where [journal] lives.
  PendingToolCalls _pendingToolCallsFor(
    AgentJournal journal,
  ) => PendingToolCalls(
    requests: _requests.sink,
    layout: _layout,
    conversationId: journal.conversationId,
    agentId: journal.agentId,
  );

  /// Single-subscription rather than broadcast: it takes one listener, and
  /// holds anything emitted before that listener arrives instead of dropping
  /// it.
  final _requests = StreamController<ToolCallRequest>();

  /// The tool calls this repository's agents have made. Answered above, since
  /// what runs a call is a composition decision.
  @override
  Stream<ToolCallRequest> get toolRequests => _requests.stream;

  final _abandoned = StreamController<ToolCallsAbandoned>();

  /// Calls a rewind cut from the primary's history.
  @override
  Stream<ToolCallsAbandoned> get abandonedCalls => _abandoned.stream;

  /// Supplies the generic subagent system prompt, resolved fresh per turn.
  final SubagentSystemPromptBuilder _subagentSystemPromptBuilder;

  /// Supplies the compaction summarizer's prompt content.
  final CompactionPromptContentBuilder _compactionPromptContentBuilder;

  /// The create-only baseline system prompt for minting the primary agent,
  /// pushed in with each [bindRuntime].
  String _systemPrompt = '';
  String _modelIdentity = '';

  late final AgentSession _primarySession;

  final _roster = SubagentRoster();
  final _watches = WatchRegistry();

  AgentRuntime? _runtime;
  int? _runtimeContextSize;
  bool _disposed = false;

  /// The latest shared-pool occupancy snapshot, mirrored from the bound
  /// runtime. The single source of truth for every session's context stats —
  /// there is one KV pool across all agents.
  ContextPoolSnapshot? _poolSnapshot;
  StreamSubscription<ContextPoolSnapshot>? _poolSub;
  final _poolController = StreamController<ContextPoolSnapshot>.broadcast();
  StreamSubscription<double>? _spendSub;
  final _spendController = StreamController<double>.broadcast();

  // ── Access ────────────────────────────────────────────

  /// The app's main session. Always the same one: an agent attaches to it
  /// while a runtime is bound and detaches when that runtime goes.
  AgentSession get primary => _primarySession;

  final _startingSubagents = <AgentSessionId, AgentName>{};

  bool get hasOutstandingWork =>
      _startingSubagents.isNotEmpty || _roster.hasRunning;

  bool get canSwitchModels =>
      primary.conversationPhase == ConversationPhase.idle &&
      !hasOutstandingWork;

  SessionCapabilities capabilitiesOf(AgentSessionId id) {
    if (id == primaryAgentSessionId) return SessionCapabilities.primary;
    if (id == voiceSessionId) return SessionCapabilities.participant;
    return SessionCapabilities.observer;
  }

  bool allowsTool(ToolCallInvocation invocation) {
    final id = invocation.agentId;
    if (invocation.conversationId != primary.transcript.conversationId ||
        _roster[id]?.acceptsMessages == false ||
        id.startsWith(_voicePrefix) && id != voiceSessionId) {
      return false;
    }
    return sessionFor(id)?.acceptsTool(invocation.toolName) ?? false;
  }

  bool submitTo(AgentSessionId id, String message) =>
      capabilitiesOf(id).canSubmit &&
      message.trim().isNotEmpty &&
      (sessionFor(id)?.submit(message) ?? false);

  void cancelTurn(AgentSessionId id) {
    if (capabilitiesOf(id).canInterrupt) sessionFor(id)?.cancel();
  }

  void holdVoiceUpdates(AgentSessionId id, {required bool hold}) {
    if (id == voiceSessionId) sessionFor(id)?.holdUpdates(hold: hold);
  }

  /// The primary's conversation state, the current one first.
  Stream<ConversationState> get primaryConversationStream =>
      Stream<ConversationState>.multi((controller) {
        controller.add(_primarySession.state);
        final sub = _primarySession.stream.listen(controller.add);
        controller.onCancel = sub.cancel;
      });

  /// The session registered under [id] — the primary or any subagent.
  AgentSession? sessionFor(AgentSessionId id) =>
      id == primaryAgentSessionId ? _primarySession : _roster[id]?.session;

  /// Accepts word that a call's work carried on past its answer.
  @override
  void noteRunningInBackground(JobRunningInBackground job) {
    final session = sessionFor(job.agentId);
    if (session == null ||
        primary.transcript.conversationId != job.conversationId ||
        session.transcript.conversationId != job.conversationId) {
      return;
    }
    _watches.background(job);
    session.noteRunningInBackground(job);
  }

  /// Accepts a settled background report from the tool system, stamping it
  /// with the label its tool gives a settled job.
  @override
  void deliverReport(JobReport report) {
    final session = sessionFor(report.agentId);
    if (primary.transcript.conversationId != report.conversationId) return;
    _watches.report(report);
    if (session == null ||
        session.transcript.conversationId != report.conversationId) {
      return;
    }
    final definitions = report.agentId == primaryAgentSessionId
        ? _toolDefinitions
        : _subagentToolDefinitions;
    final delivery = JobReportFollowUp(
      DeliveredJobReport.fromJobReport(
        report,
        definition: definitions.definitionFor(report.toolName),
      ),
    );
    final worker = _roster[report.agentId];
    if (worker != null && !worker.acceptsMessages) {
      // The report still belongs to this worker, but cannot restart it.
      session.followUps.add(delivery);
      return;
    }
    session.deliver(delivery);
  }

  /// Hands [body] from the agent [from] to the agent [to], which reads it at
  /// its next breakpoint or, at rest, starts a turn to answer it.
  SendResult send({
    required AgentSessionId from,
    required AgentSessionId to,
    required MessageBody body,
  }) {
    final name = nameOf(from);
    if (name == null ||
        from == to ||
        _roster[from]?.acceptsMessages == false ||
        from.startsWith(_voicePrefix) &&
            (from != voiceSessionId || to != primaryAgentSessionId) ||
        to.startsWith(_voicePrefix) &&
            (to != voiceSessionId || from != primaryAgentSessionId)) {
      return const NoSuchAgent();
    }
    return _send(
      AgentMessage(from: from, name: name, body: body),
      to: to,
    );
  }

  SendResult _send(AgentMessage message, {required AgentSessionId to}) {
    if (to == primaryAgentSessionId) return _deliver(message, to: primary);
    return switch (_roster[to]) {
      null || Subagent(leaving: true) => const NoSuchAgent(),
      Subagent(acceptsMessages: false) => const AgentSettled(),
      Subagent(:final session) => _deliver(message, to: session),
    };
  }

  /// What the agent [id] is called, or null when no agent here has that id.
  AgentName? nameOf(AgentSessionId id) =>
      id == primaryAgentSessionId ? primaryAgentName : _roster[id]?.name;

  /// The agent called [name]: the primary, one on the roster, or one from an
  /// earlier run that told the primary how it ended.
  AgentSessionId? agentNamed(AgentName name) {
    if (name == primaryAgentName) return primaryAgentSessionId;
    if (name == voiceAgentName) return voiceSessionId;
    return _roster.named(name)?.id ??
        primary.transcript.entries.senderNamed(name);
  }

  SendResult _deliver(AgentMessage message, {required AgentSession to}) {
    to.deliver(AgentMessageFollowUp(message));
    return const Sent();
  }

  /// Emits the current subagent roster each time it changes. The zone bar
  /// binds to this; the full renderable session for a row is fetched via
  /// [sessionFor].
  Stream<List<SubagentSummary>> get subagentsStream => _roster.stream;

  /// Current subagent roster snapshot.
  List<SubagentSummary> get subagents => _roster.summaries;

  /// Emits each time the shared-pool occupancy snapshot changes. Consumers
  /// re-read [statsFor] on a tick.
  Stream<ContextPoolSnapshot> get poolStream => _poolController.stream;

  /// Every charge the bound runtime reports for a completion, as it lands.
  Stream<double> get spendStream => _spendController.stream;

  /// Context stats for the session [id], projected from the latest pool
  /// snapshot. The primary reads its availability after full reserved claims; a
  /// subagent reads its own resident/claim ratio. Null before the first
  /// snapshot, or for a session with no live agent in the current pool.
  ChatContextStats? statsFor(AgentSessionId id) {
    final snapshot = _poolSnapshot;
    final handle = sessionFor(id)?.agentHandle;
    if (snapshot == null || handle == null) return null;
    for (final lease in snapshot.leases) {
      if (lease.handle != handle) continue;
      final isPrimary = handle.kind == AgentKind.primary;
      return ChatContextStats(
        contextSize: snapshot.contextSize,
        budgetTokens: isPrimary ? snapshot.contextSize : lease.claimTokens,
        cachedTokens: isPrimary
            ? lease.residentTokens + snapshot.reservedClaims
            : lease.residentTokens,
        maxOutputTokens: 0,
        safetyMarginTokens: 0,
      );
    }
    return null;
  }

  // ── Lifecycle ─────────────────────────────────────────

  Agent? _primaryLease;
  Future<RuntimeBinding> _binding = Future.value(const RuntimeDetached());

  /// Serializes replacement so a new agent cannot race the previous lease.
  Future<RuntimeBinding> bindRuntime(
    AgentRuntime? runtime, {
    int? contextSize,
    String systemPrompt = '',
    String modelIdentity = '',
  }) => _binding = _binding.then((_) async {
    if (_disposed) return const RuntimeDetached();
    if (runtime != null &&
        identical(runtime, _runtime) &&
        primary.canRunTurns) {
      _runtimeContextSize = contextSize ?? _runtimeContextSize;
      return const RuntimeBound();
    }
    final released = await _release();
    if (runtime == null || _disposed || released is RuntimeBindingFailed) {
      return released;
    }
    _runtimeContextSize = contextSize;
    _systemPrompt = systemPrompt;
    _modelIdentity = modelIdentity;
    _runtime = runtime;
    _setCapabilities(runtime.supportsImages);
    _bindPool(runtime);
    _bindSpend(runtime);
    return _spawn(runtime);
  });

  void _setCapabilities(bool supportsImages) {
    _toolDefinitions = _primaryCatalog.availableTo(
      supportsImages: supportsImages,
    );
    _subagentToolDefinitions = _helperCatalog.availableTo(
      supportsImages: supportsImages,
    );
  }

  Future<RuntimeBinding> _release() async {
    final runtime = _runtime;
    if (runtime == null) return const RuntimeDetached();
    _runtime = null;
    _watches.reset();
    final queue = primary.followUps;
    final notices = queue.state.waiting.whereType<WatchFollowUp>();
    if (notices.isNotEmpty) {
      queue.discard(notices.map((notice) => notice.source));
    }
    await closeVoice();
    _setCapabilities(false);
    _runtimeContextSize = null;
    _bindPool(null);
    _bindSpend(null);
    await primary.detach(awaitCancellation: true);
    await _roster.drain();
    final agent = _primaryLease;
    if (agent != null) {
      final result = await runtime.disposeAgent(agent);
      if (result case DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.busy,
      )) {
        _runtime = runtime;
        return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
      }
      _primaryLease = null;
    }
    return const RuntimeDetached();
  }

  /// Every saved conversation, in no particular order.
  Future<List<ConversationSummary>> conversations() =>
      _conversationStore.summaries();

  /// Reads a primary history before replacing any session resources.
  static Future<RestoreConversationResult> restore(
    ConversationStore store,
    String id, {
    AgentRepository? active,
  }) async {
    if (!RegExp(r'^[0-9]{1,20}$').hasMatch(id)) {
      return const InvalidConversationId();
    }
    try {
      if (active != null && active.primary.transcript.conversationId == id) {
        await active.primary.journal.flush();
      }
      final data = await store.load(id, agentId: primaryAgentSessionId);
      if (data == null) return const ConversationNotFound();
      if (data.conversationId != id || data.agentId != primaryAgentSessionId) {
        return const ConversationUnreadable();
      }
      return ConversationRestored(data);
    } on Object {
      return const ConversationUnreadable();
    }
  }

  Future<void> _history = Future.value();

  Future<T> _withHistory<T>(Future<T> Function() operation) {
    final result = _history.then((_) => operation());
    _history = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  bool _ownsRequest(ToolCallRequest request) =>
      !_disposed &&
      request.conversationId == primary.transcript.conversationId &&
      (sessionFor(request.agentId)?.ownsRequest(request) ?? false);

  @override
  Future<AcceptImageResult> acceptImage(
    ToolCallRequest request,
    PromptImage image,
  ) => _withHistory(() async {
    if (!_ownsRequest(request)) return const ImageRequestExpired();
    final result = await _conversationStore.saveImage(
      request.conversationId,
      image,
    );
    return _ownsRequest(request) ? result : const ImageRequestExpired();
  });

  Future<ClearConversationsResult> clearOtherConversations() {
    final keep = primary.transcript.conversationId;
    return _withHistory(() async {
      if (primary.transcript.conversationId != keep) {
        return const ClearConversationsFailed(
          'The current conversation changed.',
        );
      }
      return _conversationStore.deleteOthers(keep: keep);
    });
  }

  /// Swaps the saved conversation [id] into the primary session.
  Future<LoadConversationResult> load(String id) =>
      _withHistory(() => _load(id));

  Future<LoadConversationResult> _load(String id) async {
    switch (await restore(_conversationStore, id, active: this)) {
      case final ConversationLoadFailure failure:
        return failure;
      case ConversationRestored(:final history):
        _loadIntoPrimary(
          AgentJournal.fromSessionData(history, store: _conversationStore),
        );
        return const ConversationLoaded();
    }
  }

  /// Reset the current session to a fresh, empty conversation.
  void clear() => _loadIntoPrimary(_freshPrimaryJournal());

  /// What cutting the primary's history back to just before the user message
  /// [entryId] would take with it right now; null unless it opened a turn.
  RewindPreview? previewRewind(String entryId) =>
      primary.journal.previewRewind(entryId);

  /// Cuts the primary's history back to just before the user message
  /// [entryId], handing its text back for editing.
  RewindResult rewindTo(String entryId) {
    final journal = primary.journal;
    final cut = journal.previewRewind(entryId);
    if (cut == null) return const RewindTargetNotFound();
    journal.truncateBefore(entryId);
    // A conversation rewound past its first message has no history left to
    // name, so it gives way to a fresh one and its file goes.
    if (journal.isEmpty) {
      _loadIntoPrimary(_freshPrimaryJournal());
      unawaited(_withHistory(() => _discard(journal)));
    } else {
      _loadIntoPrimary(journal);
    }
    primary.followUps.discard(cut.toolCallIds);
    cut.followUps.forEach(primary.followUps.add);
    _abandon(journal.conversationId, cut.toolCallIds);
    return Rewound(message: cut.message);
  }

  /// Gives up the primary's calls [callIds]: the tool system stops their jobs,
  /// and any subagent among them stops and leaves the roster once its run is
  /// over.
  void _abandon(String conversationId, List<String> callIds) {
    if (callIds.isEmpty) return;
    _abandoned.add(
      ToolCallsAbandoned(
        conversationId: conversationId,
        agentId: primaryAgentSessionId,
        callIds: callIds,
      ),
    );
    callIds.forEach(_roster.stop);
    _roster.forgetWhenSettled(callIds);
  }

  /// Drops [journal]'s conversation from disk once its own writes have
  /// settled, so a queued save cannot put the file back.
  Future<void> _discard(AgentJournal journal) async {
    await journal.flush();
    try {
      await _conversationStore.delete(journal.conversationId);
    } on Object catch (error) {
      Diagnostics.log(
        'agent',
        'could not remove ${journal.conversationId}: $error',
      );
    }
  }

  AgentJournal _freshPrimaryJournal() => AgentJournal.fresh(
    agentId: primaryAgentSessionId,
    workingDirectory: workingDirectory,
    store: _conversationStore,
  );

  void _loadIntoPrimary(AgentJournal journal) {
    _watches.reset();
    unawaited(closeVoice());
    final previous = primary.journal;
    if (!identical(previous, journal) && _roster.hasRunning) {
      _roster
        ..stopStartedBy(primaryAgentSessionId)
        ..forgetWhenSettled(_roster.ids);
    }
    primary.loadJournal(
      journal,
      _pendingToolCallsFor(journal),
    );
    final settled = _roster.clearSettled();
    _history = Future.wait([_history, previous.flush(), settled]).then((_) {});
  }

  // ── Persistent participant ─────────────────────────────

  // Reserved durable namespace. Historical worker lookup must never open a
  // participant's private journal, even after the live roster is gone.
  static const _voicePrefix = 'voice-';
  Future<SubagentStartResult>? _openingVoice;
  Future<void>? _closingVoice;

  AgentSessionId? get voiceSessionId =>
      _closingVoice == null ? _roster.named(voiceAgentName)?.id : null;

  Future<SubagentStartResult> openVoice({
    required String systemPrompt,
    required ToolDefinitions tools,
    String reasoningMode = 'off',
  }) {
    if (_closingVoice != null || _disposed) {
      return Future.value(const SubagentRejected('The session is closing.'));
    }
    if (voiceSessionId case final id?) return Future.value(SubagentStarted(id));
    return _openingVoice ??= _openVoice(
      systemPrompt,
      tools,
      reasoningMode,
    ).whenComplete(() => _openingVoice = null);
  }

  Future<SubagentStartResult> _openVoice(
    String prompt,
    ToolDefinitions tools,
    String reasoningMode,
  ) async {
    final runtime = _runtime;
    if (runtime == null || !primary.canRunTurns) {
      return const SubagentRejected('No model is loaded.');
    }
    final generation = _watches.generation;
    final options = TurnOptions(
      systemPrompt: prompt + _modelIdentity,
      sampling: const SamplingOptions(seed: 0),
      reasoningMode: reasoningMode,
      compactionReasoningMode: 'auto',
    );
    final result = await runtime.startSubagent(
      config: options.toAgentConfig(
        compactionRatio: _configuration.compactionRatio,
        tools: tools.definitions,
      ),
      label: voiceAgentName,
    );
    switch (result) {
      case StartSubagentRejected(:final reason):
        return SubagentRejected(_rejectionMessage(reason));
      case StartSubagentStarted(:final agent):
        if (_isStale(runtime) ||
            _closingVoice != null ||
            _watches.generation != generation) {
          return _discardLateStart(runtime, agent);
        }
        final id = '$_voicePrefix${const Uuid().v7()}';
        final session =
            _session(
              AgentJournal.fresh(
                conversationId: primary.transcript.conversationId,
                agentId: id,
                workingDirectory: primary.transcript.workingDirectory,
                store: _conversationStore,
              ),
            )..attach(
              agent,
              options: options,
              toolDefinitions: tools,
              compactionPromptContentBuilder: _compactionPromptContentBuilder,
              runningSubagents: () => const [],
            );
        final participant = Subagent(
          id: id,
          parent: primaryAgentSessionId,
          session: session,
          name: voiceAgentName,
          persistent: true,
        );
        _roster.add(participant);
        participant.run = _serve(participant, runtime, agent);
        return SubagentStarted(id);
    }
  }

  Future<void> _serve(
    Subagent participant,
    AgentRuntime runtime,
    Agent agent,
  ) async {
    await participant.disconnected;
    await participant.session.detach(awaitCancellation: true);
    await runtime.disposeAgent(agent);
  }

  Future<void> closeVoice() =>
      _closingVoice ??= _closeVoice().whenComplete(() => _closingVoice = null);

  Future<void> _closeVoice() async {
    if (_openingVoice case final opening?) await opening;
    final participant = _roster.named(voiceAgentName);
    if (participant == null) return;
    _watches.cancelAll(participant.id);
    participant.disconnect();
    await participant.run;
    await _roster.removeParticipant(participant);
  }

  String? visibleActivity(AgentSessionId id) {
    final sub = _roster[id];
    if (sub == null) return _watches.workerJobs(id);
    if (sub.persistent || sub.leaving) return null;
    if (!sub.isRunning) return _watches.workerJobs(id);
    return _watches.activity(id, sub.session.state);
  }

  void approvalChanged({AgentSessionId? agentId, String? requestId}) =>
      _watches.approvalChanged(agentId, requestId);

  WatchResult watch({
    required AgentSessionId from,
    required String target,
    required WatchEvent event,
  }) {
    if (from != primaryAgentSessionId && from != voiceSessionId) {
      return const WatchDenied();
    }
    return _watches.register(sessionFor(from)!, target, event);
  }

  WatchResult cancelWatch({required AgentSessionId from, required String id}) =>
      _watches.cancel(from, id);

  // ── Subagents ─────────────────────────────────────────

  /// Starts a subagent of [parent] called [name] on [prompt] under [id],
  /// leaving it running. [parent] hears how its run ended by message.
  Future<SubagentStartResult> startSubagent({
    required AgentSessionId parent,
    required AgentSessionId id,
    required AgentName name,
    required String prompt,
  }) async {
    if (parent != primaryAgentSessionId) {
      return const SubagentRejected('Subagents cannot start agents.');
    }
    if (reservedAgentNames.contains(name)) {
      return SubagentRejected('$name is reserved; pick another name.');
    }
    if (id == primaryAgentSessionId ||
        id.startsWith(_voicePrefix) ||
        _startingSubagents.containsKey(id) ||
        _roster[id]?.leaving == false ||
        _watches.workerJobs(id) != null) {
      return const SubagentRejected('Agent ID is reserved or already in use.');
    }
    if (agentNamed(name) != null || _startingSubagents.containsValue(name)) {
      return SubagentRejected('$name is taken; pick another name.');
    }
    final runtime = _runtime;
    if (runtime == null) {
      return const SubagentRejected(
        'No model is loaded; cannot start an agent.',
      );
    }
    final generation = _watches.generation;
    _startingSubagents[id] = name;
    try {
      return switch (await runtime.startSubagent(
        config: _subagentConfig(),
        label: name,
      )) {
        StartSubagentRejected(:final reason) => SubagentRejected(
          _rejectionMessage(reason),
        ),
        StartSubagentStarted(:final agent)
            when _isStale(runtime) || generation != _watches.generation =>
          await _discardLateStart(runtime, agent),
        StartSubagentStarted(:final agent) => _enrol(
          Subagent(
            id: id,
            parent: parent,
            session: _subagentSession(id, agent),
            name: name,
          ),
          agent: agent,
          runtime: runtime,
          prompt: prompt,
        ),
      };
    } finally {
      _startingSubagents.remove(id);
    }
  }

  Future<SubagentRejected> _discardLateStart(
    AgentRuntime runtime,
    Agent agent,
  ) async {
    await runtime.disposeAgent(agent);
    return const SubagentRejected('The session ended.');
  }

  /// A session for the subagent [id], filed beside the primary's conversation
  /// and driven by [agent].
  AgentSession _subagentSession(AgentSessionId id, Agent agent) {
    final journal = AgentJournal.fresh(
      conversationId: primary.transcript.conversationId,
      agentId: id,
      workingDirectory: primary.transcript.workingDirectory,
      store: _conversationStore,
    );
    return _session(journal)..attach(
      agent,
      options: _subagentOptions(),
      toolDefinitions: _subagentToolDefinitions,
      compactionPromptContentBuilder: _compactionPromptContentBuilder,
      runningSubagents: () => _roster.runningOf(id),
    );
  }

  /// Puts [sub] on the roster and sets its run going.
  SubagentStarted _enrol(
    Subagent sub, {
    required Agent agent,
    required AgentRuntime runtime,
    required String prompt,
  }) {
    _roster.add(sub);
    _watches.workerStarted(sub.id, sub.name);
    sub.run = _runDetached(
      sub: sub,
      agent: agent,
      runtime: runtime,
      prompt: prompt,
    );
    unawaited(sub.run);
    return SubagentStarted(sub.id);
  }

  /// One page of subagent [id]'s output, up to [maxChars] of block text.
  Future<SubagentRead> readSubagent({
    required String id,
    required bool wholeTranscript,
    required int maxChars,
    AgentSessionId from = primaryAgentSessionId,
    String? after,
  }) async {
    if (from == voiceSessionId && id == primaryAgentSessionId) {
      return SubagentReadView.visible(
        primary.transcript.entries,
        scope: '${primary.transcript.conversationId}.${_watches.generation}',
      ).recent(
        maxChars: maxChars,
        after: after,
        activity: _watches.activity(id, primary.state),
      );
    }
    if (from != primaryAgentSessionId ||
        id == primaryAgentSessionId ||
        id.startsWith(_voicePrefix)) {
      return const SubagentReadUnknown();
    }
    final subagent = _roster[id];
    if (subagent?.leaving ?? false) return const SubagentReadUnknown();
    if (subagent?.isRunning ?? false) {
      return SubagentReadBusy(activity: visibleActivity(id));
    }

    // A subagent still on the roster is read from what it holds; only one from
    // an earlier run has to come off disk.
    final List<ConversationEntry> entries;
    if (subagent != null) {
      entries = subagent.session.transcript.entries;
    } else {
      final conversation = primary.transcript.conversationId;
      final generation = _watches.generation;
      final history = await _conversationStore.load(conversation, agentId: id);
      if (_disposed ||
          generation != _watches.generation ||
          _roster[id] != null) {
        return const SubagentReadCursorLost();
      }
      if (history == null) {
        if (_watches.workerJobs(id) == null) return const SubagentReadUnknown();
        entries = const [];
      } else if (history.conversationId != conversation ||
          history.agentId != id) {
        return const SubagentReadUnknown();
      } else {
        entries = history.entries;
      }
    }

    final view = wholeTranscript
        ? SubagentReadView.transcript(entries)
        : SubagentReadView.answer(entries);
    return view.page(
      maxChars: maxChars,
      after: after,
      activity: _watches.workerJobs(id),
    );
  }

  /// Drives a started subagent to settlement off its parent's turn, then
  /// tells its parent how the run ended.
  Future<void> _runDetached({
    required Subagent sub,
    required Agent agent,
    required AgentRuntime runtime,
    required String prompt,
  }) async {
    final generation = _watches.generation;
    final outcome = await _driveToSettle(
      sub,
      AgentMessage(
        from: sub.parent,
        name: primaryAgentName,
        body: TextBody(prompt),
      ),
    );
    await sub.session.detach(awaitCancellation: true);
    await runtime.disposeAgent(agent);
    if (_disposed || sub.leaving || generation != _watches.generation) return;
    _send(
      AgentMessage(from: sub.id, name: sub.name, body: SettledBody(outcome)),
      to: sub.parent,
    );
  }

  /// Ends a running subagent: cancels its turn so its run settles as stopped,
  /// which its parent hears by message.
  AgentStopResult endSubagent(AgentSessionId id) => _roster.stop(id);

  /// Ends every subagent [parent] started that is still running.
  AgentStopResult endSubagentsOf(AgentSessionId parent) =>
      _roster.stopStartedBy(parent);

  /// Whether [parent] has a subagent still at work.
  bool hasRunningSubagents(AgentSessionId parent) =>
      _roster.runningOf(parent).isNotEmpty;

  /// Drops every subagent from the roster once none are still running. A
  /// no-op while any subagent is in flight.
  Future<void> clearSettledSubagents() => _roster.clearSettled();

  /// Drives [worker] from its [opening] message, under the options it was
  /// attached with, and completes when it settles back to rest.
  Future<RunOutcome> _driveToSettle(
    Subagent worker,
    AgentMessage opening,
  ) async {
    final session = worker.session;
    final settled = Completer<RunOutcome>();
    var sawActive = false;
    final subscription = session.stream.listen(
      (state) {
        switch (state.conversationPhase) {
          case ConversationPhase.turnInFlight:
            sawActive = true;
          case ConversationPhase.idle:
            if (!sawActive || settled.isCompleted) return;
            if (!session.isAtRest && !worker.stopped) return;
            // Close admission before another listener can enqueue a new turn.
            final outcome = _outcomeOf(worker);
            _roster.settle(worker, outcome.subagentStatus);
            if (identical(_roster[worker.id], worker) && !worker.leaving) {
              _watches.workerEnded(worker.id, outcome);
            }
            settled.complete(outcome);
        }
      },
    );

    session.deliver(AgentMessageFollowUp(opening));
    final result = await settled.future;
    await subscription.cancel();
    return result;
  }

  RunOutcome _outcomeOf(Subagent sub) => switch (sub) {
    Subagent(stopped: true) => const RunStopped(),
    Subagent(session: AgentSession(failure: final failure?)) => RunFailed(
      summary: failure.summary,
    ),
    _ => RunFinished(
      tokens: SubagentReadView.answer(sub.session.transcript.entries).tokens,
    ),
  };

  /// Maps a rejection into a message the model can act on: transient for
  /// compaction, capacity guidance for lease exhaustion, else generic.
  String _rejectionMessage(AgentRuntimeRejectionReason reason) =>
      switch (reason) {
        AgentRuntimeRejectionReason.primaryCompactionPending =>
          'The primary agent is compacting its context; try delegating again '
              'once it finishes.',
        AgentRuntimeRejectionReason.noSequenceCapacity ||
        AgentRuntimeRejectionReason.insufficientClaimSpace ||
        AgentRuntimeRejectionReason.agentCapacityReached =>
          'At subagent capacity right now — run fewer subagents at once, or '
              'delegate them sequentially.',
        AgentRuntimeRejectionReason.insufficientContextSpace =>
          'Not enough free context to loan to a subagent.',
        _ => 'Could not start a subagent (${reason.name}).',
      };

  /// Releases resources. Idempotent.
  Future<void>? _closing;
  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    await _history;
    await _binding;
    await _release();
    await _primarySession.dispose();
    await _roster.dispose();
    await _poolController.close();
    await _spendController.close();

    unawaited(_requests.close());
    unawaited(_abandoned.close());
  }

  /// (Re)binds the pool snapshot stream to [runtime]. Clearing the runtime
  /// drops the last snapshot so stale stats don't linger across a reload.
  void _bindPool(AgentRuntime? runtime) {
    unawaited(_poolSub?.cancel());
    _poolSub = null;
    _poolSnapshot = null;
    if (runtime == null) return;
    _poolSub = runtime.pool.listen((snapshot) {
      _poolSnapshot = snapshot;
      _pushConfiguration();
      if (!_poolController.isClosed) _poolController.add(snapshot);
    });
  }

  void _bindSpend(AgentRuntime? runtime) {
    unawaited(_spendSub?.cancel());
    _spendSub = null;
    if (runtime == null) return;
    _spendSub = runtime.spend.listen((cost) {
      if (!_spendController.isClosed) _spendController.add(cost);
    });
  }

  /// Hands every live session the current settings, and the room for a tool
  /// answer that the newest occupancy reading leaves it. A session the pool
  /// does not describe keeps the room it last knew rather than being told it
  /// has none.
  void _pushConfiguration() {
    for (final id in [primaryAgentSessionId, ..._roster.ids]) {
      final session = sessionFor(id);
      if (session == null) continue;
      session.compactionRatio = _configuration.compactionRatio;
      final stats = statsFor(id);
      if (stats == null) continue;
      session.maxOutputChars = maxOutputCharsFor(
        availableTokens: stats.budgetTokens - stats.cachedTokens,
        maxToolCallCharacters: _configuration.maxToolCallCharacters,
      );
    }
  }

  AgentConfiguration _configuration;

  /// What every agent here runs under, supplied from above since reading
  /// configuration is not this layer's to do.
  AgentConfiguration get configuration => _configuration;

  /// Revised whenever configuration changes. Reaches live sessions at once;
  /// a turn already running keeps what it started with.
  set configuration(AgentConfiguration configuration) {
    _configuration = configuration;
    _pushConfiguration();
  }

  /// True once the repo is disposed or [runtime] is no longer the bound one —
  /// the guard for detached work that outlived its runtime.
  bool _isStale(AgentRuntime runtime) =>
      _disposed || !identical(_runtime, runtime);

  // ── Attaching ─────────────────────────────────────────

  Future<RuntimeBinding> _spawn(AgentRuntime runtime) async {
    final result = await runtime.startPrimary(config: _spawnConfig());
    switch (result) {
      case StartPrimaryStarted(:final agent):
        _primaryLease = agent;
        if (_isStale(runtime)) return _release();
        primary.attach(
          agent,
          options: _primaryOptions(),
          toolDefinitions: _toolDefinitions,
          compactionPromptContentBuilder: _compactionPromptContentBuilder,
          runningSubagents: () => _roster.runningOf(primaryAgentSessionId),
        );
        return const RuntimeBound();
      case StartPrimaryRejected(:final reason):
        Diagnostics.log('agent', 'primary agent rejected: ${reason.name}');
        return RuntimeBindingFailed(reason);
    }
  }

  /// The baseline config used to mint the primary agent. `startPrimary` is
  /// create-only, so only the system prompt + tools matter here; per-turn
  /// sampling and reasoning travel with each `Agent.run`.
  AgentConfig _spawnConfig() => _primaryOptions().toAgentConfig(
    compactionRatio: _configuration.compactionRatio,
    tools: _toolDefinitions.definitions,
  );

  /// The baseline config for a subagent: the generic worker prompt and what a
  /// subagent may call.
  AgentConfig _subagentConfig() => _subagentOptions().toAgentConfig(
    compactionRatio: _configuration.compactionRatio,
    tools: _subagentToolDefinitions.definitions,
  );

  /// What the primary's turns run under before the chat surface says
  /// otherwise: the bound system prompt.
  TurnOptions _primaryOptions() => TurnOptions.baseline(_systemPrompt);

  /// What a subagent's turns run under: the generic worker prompt.
  TurnOptions _subagentOptions() => TurnOptions.baseline(
    _subagentSystemPromptBuilder.build() + _modelIdentity,
  );
}

extension on List<ConversationEntry> {
  /// The agent that sent the primary a message as [name], if any did.
  AgentSessionId? senderNamed(AgentName name) {
    for (final entry in whereType<AgentMessageEntry>()) {
      for (final message in entry.messages) {
        if (message.name == name) return message.from;
      }
    }
    return null;
  }
}

/// What the chat may offer for a participant, independently of its phase.
@model
enum SessionCapabilities {
  primary,
  participant,
  observer;

  bool get canSubmit => this != observer;
  bool get canInterrupt => this != observer;
  bool get canRewind => this == primary;
  bool get showsSandbox => this == primary;
}
