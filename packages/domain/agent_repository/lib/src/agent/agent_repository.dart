import 'dart:async';

import 'package:agent_repository/src/agent/agent_configuration.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:agent_repository/src/agent/model_notification_queue.dart';
import 'package:agent_repository/src/agent/runtime_binding.dart';
import 'package:agent_repository/src/agent/send_result.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/subagent_read.dart';
import 'package:agent_repository/src/agent/subagent_roster.dart';
import 'package:agent_repository/src/agent/subagent_start_result.dart';
import 'package:agent_repository/src/conversation/agent_journal.dart';
import 'package:agent_repository/src/conversation/clear_conversations_result.dart';
import 'package:agent_repository/src/conversation/conversation_id.dart';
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
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';

export 'package:agent_repository/src/agent/session_role.dart'
    show SessionCapabilities;

@model
enum VoiceDismissal { dismissed, unavailable }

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
    required this.workingDirectory,
    AgentSessionData? history,
  }) : _configuration = configuration,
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
    _primary = PrimaryMember(_session(journal));
    _primaryActivity = primary.activityChanges.listen(
      (_) => _refreshModelSwitch(),
    );
    _workerActivity = _roster.workChanges.listen((_) => _refreshModelSwitch());
  }

  final _context = <String, ModelContextUpdate>{};

  /// Latest host observations belong to the primary and its task workers.
  void updateContext(ModelContextUpdate update) {
    final previous = _context[update.source];
    if (_disposed || previous != null && previous.version >= update.version) {
      return;
    }
    _context[update.source] = update;
    primary.updateContext(update);
    for (final id in _roster.ids) {
      if (_roster[id] case TaskWorker(:final session)) {
        session.updateContext(update);
      }
    }
  }

  AgentSession _session(AgentJournal journal) => AgentSession(
    id: journal.agentId,
    compactionRatio: _configuration.compactionRatio,
    maxOutputChars: _configuration.maxToolCallCharacters,
    journal: journal,
    tools: _pendingToolCallsFor(journal),
    observer: _watches,
  );

  final ToolDefinitions _primaryCatalog;
  final _availableTools = BehaviorSubject<ToolDefinitions>();
  ToolDefinitions get _toolDefinitions => _availableTools.value;

  /// Where the app is running; stamped onto every conversation started here.
  final String workingDirectory;

  /// What a subagent is told it may call.
  final ToolDefinitions _helperCatalog;
  late ToolDefinitions _subagentToolDefinitions;

  final ConversationStore _conversationStore;

  /// Where every session's files land.
  final ConversationLayout _layout;

  ValueStream<ToolDefinitions> get availableTools => _availableTools.stream;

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

  late final PrimaryMember _primary;

  final _roster = SubagentRoster();
  final _watches = WatchRegistry();

  AgentRuntime? _runtime;
  final _unreleased = <Agent, AgentRuntime>{};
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
  AgentSession get primary => _primary.session;

  bool get hasOutstandingWork => _roster.hasOutstandingWork;

  final _modelSwitch = BehaviorSubject<bool>.seeded(true);
  late final StreamSubscription<void> _primaryActivity;
  late final StreamSubscription<void> _workerActivity;

  /// Switches must also wait for starts, cancelled turns and unreleased agents
  /// that have no activity left to show in chat.
  bool get canSwitchModels =>
      !_disposed &&
      _binding == null &&
      _unreleased.isEmpty &&
      !_voiceBusy &&
      !primary.busy &&
      !hasOutstandingWork;

  Stream<bool> get modelSwitchAvailability => _modelSwitch.stream;

  void _refreshModelSwitch() {
    final available = canSwitchModels;
    if (_modelSwitch.value != available) _modelSwitch.add(available);
  }

  SessionMember? _member(AgentSessionId id) =>
      id == primaryAgentSessionId ? _primary : _roster[id];

  /// Closing sessions can remain readable while the runtime drains them.
  /// Only a current, active member can initiate another operation.
  SessionMember? _live(AgentSessionId id) {
    final member = _member(id);
    if (_disposed || member == null || !member.acceptsMessages) return null;
    return member;
  }

  SessionCapabilities capabilitiesOf(AgentSessionId id) =>
      _live(id)?.role.capabilities ?? SessionCapabilities.observer;

  bool allowsTool(ToolCallInvocation invocation) {
    final session = _live(invocation.agentId)?.session;
    return session != null &&
        invocation.conversationId == primary.transcript.conversationId &&
        session.acceptsTool(invocation.toolName);
  }

  bool submitTo(
    AgentSessionId id,
    String message, {
    MessageOrigin origin = MessageOrigin.written,
  }) {
    final member = _live(id);
    if (origin == MessageOrigin.spoken && member is! VoiceParticipant) {
      return false;
    }
    return member != null &&
        member.role.capabilities.canSubmit &&
        message.trim().isNotEmpty &&
        member.session.submit(message, origin: origin);
  }

  void cancelTurn(AgentSessionId id) {
    final member = _live(id);
    if (member != null && member.role.capabilities.canInterrupt) {
      member.session.cancel();
    }
  }

  void holdVoiceUpdates(AgentSessionId id, {required bool hold}) {
    if (_live(id) case VoiceParticipant(:final session)) {
      session.holdUpdates(hold: hold);
    }
  }

  /// The primary's conversation state, the current one first.
  Stream<ConversationState> get primaryConversationStream =>
      Stream<ConversationState>.multi((controller) {
        controller.add(primary.state);
        final sub = primary.stream.listen(controller.add);
        controller.onCancel = sub.cancel;
      });

  /// The session registered under [id] — the primary or any subagent.
  AgentSession? sessionFor(AgentSessionId id) => _member(id)?.session;

  /// Only the primary and task workers own background jobs.
  AgentSession? _jobOwner(AgentSessionId id) => switch (_member(id)) {
    VoiceParticipant() || null => null,
    final member => member.session,
  };

  /// Accepts word that a call's work carried on past its answer.
  @override
  void noteRunningInBackground(JobRunningInBackground job) {
    final session = _jobOwner(job.agentId);
    if (session == null ||
        primary.transcript.conversationId != job.conversationId ||
        session.transcript.conversationId != job.conversationId) {
      return;
    }
    session.followUps.acceptSource(job.callId);
    _watches.background(job);
    session.noteRunningInBackground(job);
  }

  /// Accepts a settled background report from the tool system, stamping it
  /// with the label its tool gives a settled job.
  @override
  void deliverReport(JobReport report) {
    final session = _jobOwner(report.agentId);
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
    final sender = _live(from);
    final receiver = _member(to);
    if (sender == null ||
        receiver == null ||
        from == to ||
        !sender.role.canMessage(receiver.role) ||
        receiver is TaskWorker && receiver.leaving) {
      return const NoSuchAgent();
    }
    if (!receiver.acceptsMessages) return const AgentSettled();
    final receipt = switch (sender) {
      VoiceParticipant() => _watches.followReply(sender.session),
      PrimaryMember() || TaskWorker() => const Sent(),
    };
    receiver.session.deliver(
      AgentMessageFollowUp(
        AgentMessage(from: from, name: sender.name, body: body),
      ),
    );
    return receipt;
  }

  /// What the agent [id] is called, or null when no agent here has that id.
  AgentName? nameOf(AgentSessionId id) => _member(id)?.name;

  /// The agent called [name]: the primary, one on the roster, or one from an
  /// earlier run that told the primary how it ended.
  AgentSessionId? agentNamed(AgentName name) {
    if (name == primaryAgentName) return primaryAgentSessionId;
    if (name == voiceAgentName) return voiceSessionId;
    return _roster.named(name)?.id ??
        primary.transcript.entries.senderNamed(name);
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
  Future<RuntimeBinding>? _binding;

  /// Serializes replacement so a new agent cannot race the previous lease.
  Future<RuntimeBinding> bindRuntime(
    AgentRuntime? runtime, {
    int? contextSize,
    String systemPrompt = '',
    String modelIdentity = '',
  }) {
    final previous = _binding ?? Future.value(const RuntimeDetached());
    late final Future<RuntimeBinding> binding;
    binding = previous
        .then<RuntimeBinding>((_) async {
          if (_disposed) return const RuntimeDetached();
          if (runtime != null &&
              identical(runtime, _runtime) &&
              primary.canRunTurns) {
            _runtimeContextSize = contextSize ?? _runtimeContextSize;
            return const RuntimeBound();
          }
          final released = await _release();
          if (runtime == null ||
              _disposed ||
              released is RuntimeBindingFailed) {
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
        })
        .whenComplete(() {
          if (identical(_binding, binding)) {
            _binding = null;
            _refreshModelSwitch();
          }
        });
    _binding = binding;
    _refreshModelSwitch();
    return binding;
  }

  void _setCapabilities(bool supportsImages) {
    _availableTools.add(
      _primaryCatalog.availableTo(
        supportsImages: supportsImages,
      ),
    );
    _subagentToolDefinitions = _helperCatalog.availableTo(
      supportsImages: supportsImages,
    );
  }

  Future<RuntimeBinding> _release() async {
    final runtime = _runtime;
    if (runtime == null) return const RuntimeDetached();
    _runtime = null;
    final retry = _unreleased.entries.toList();
    _watches.releaseRuntime();
    final queue = primary.followUps;
    final notices = queue.state.waiting.whereType<WatchFollowUp>();
    if (notices.isNotEmpty) {
      queue.discard(notices.map((notice) => notice.source));
    }
    // Revoke worker access before any device or primary cancellation can wait.
    await Future.wait([_roster.drain(), _detachPrimary()]);
    final agent = _primaryLease;
    for (final entry in retry) {
      if (entry.key != agent && _unreleased.containsKey(entry.key)) {
        await _disposeLease(entry.value, entry.key);
      }
    }
    if (_unreleased.keys.any((held) => held != agent)) {
      _runtime = runtime;
      return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
    }
    if (agent != null) {
      final result = await _disposeLease(runtime, agent);
      if (result case DisposeAgentRejected(:final reason)) {
        _runtime = runtime;
        return RuntimeBindingFailed(reason);
      }
      _primaryLease = null;
    }
    return const RuntimeDetached();
  }

  void _holdLease(AgentRuntime runtime, Agent agent) {
    _unreleased[agent] = runtime;
    _refreshModelSwitch();
  }

  Future<DisposeAgentResult> _disposeLease(
    AgentRuntime runtime,
    Agent agent,
  ) async {
    _holdLease(runtime, agent);
    final result = await runtime.disposeAgent(agent);
    if (result is DisposeAgentDisposed) {
      _unreleased.remove(agent);
      _refreshModelSwitch();
    }
    return result;
  }

  Future<void> _detachPrimary() async {
    await closeVoice();
    _setCapabilities(false);
    _runtimeContextSize = null;
    _bindPool(null);
    _bindSpend(null);
    await primary.detach(awaitCancellation: true);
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
    if (!ConversationId.isValid(id)) {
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

  /// Loads run in request order. An immediate clear or rewind supersedes
  /// every load already queued, including one still reading from disk.
  int _historyRevision = 0;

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
  Future<LoadConversationResult> load(String id) {
    final revision = _historyRevision;
    return _withHistory(() => _load(id, revision));
  }

  Future<LoadConversationResult> _load(String id, int revision) async {
    if (_disposed || revision != _historyRevision) {
      return const ConversationSuperseded();
    }
    final restored = await restore(_conversationStore, id, active: this);
    if (_disposed || revision != _historyRevision) {
      return const ConversationSuperseded();
    }
    switch (restored) {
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
  void clear() {
    _historyRevision++;
    _loadIntoPrimary(_freshPrimaryJournal());
  }

  /// What cutting the primary's history back to just before the user message
  /// [entryId] would take with it right now; null unless it opened a turn.
  RewindPreview? previewRewind(String entryId) =>
      primary.journal.previewRewind(entryId);

  /// Check and cut in one step so new work always needs fresh consent.
  RewindResult rewindTo(String entryId, {RewindConfirmation? confirmed}) {
    if (_disposed || primary.conversationPhase != ConversationPhase.idle) {
      return const RewindUnavailable();
    }
    final cut = previewRewind(entryId);
    if (cut == null) return const RewindTargetNotFound();
    final journal = primary.journal;
    final removed = cut.toolCallIds.toSet();
    final impact = RewindConfirmation(
      entryId: entryId,
      conversationId: journal.conversationId,
      workers: _roster.activeWorkerIds.intersection(removed),
      jobs: _watches.jobsInCut(removed),
    );
    if (impact.stopsWork && !(confirmed?.covers(impact) ?? false)) {
      return impact;
    }

    _historyRevision++;
    journal.truncateBefore(entryId);
    _watches.rewind(removed);
    _roster.forgetWhenSettled(removed);
    primary.loadJournal(journal, _pendingToolCallsFor(journal), cut: cut);
    _history = Future.wait([
      _history,
      journal.flush(),
      _roster.clearSettled(),
    ]).then((_) {});

    final abandoned = {...impact.jobs, primaryAgentSessionId: removed};
    for (final owner in abandoned.entries) {
      if (owner.value.isEmpty) continue;
      _abandoned.add(
        ToolCallsAbandoned(
          conversationId: journal.conversationId,
          agentId: owner.key,
          callIds: owner.value.toList(),
        ),
      );
    }
    return Rewound(message: cut.message);
  }

  AgentJournal _freshPrimaryJournal() => AgentJournal.fresh(
    agentId: primaryAgentSessionId,
    workingDirectory: workingDirectory,
    store: _conversationStore,
  );

  void _loadIntoPrimary(AgentJournal journal) {
    _watches.reset();
    final calls = _roster.clearCalls(closeVoice());
    _roster.cancelStarts();
    final previous = primary.journal;
    final settled = _roster.abandonAll();
    primary.loadJournal(journal, _pendingToolCallsFor(journal));
    _history = Future.wait([
      _history,
      previous.flush(),
      settled,
      calls,
    ]).then((_) {});
  }

  // ── Persistent participant ─────────────────────────────

  _Call _call = const _Disconnected();

  StreamSubscription<void>? _voiceActivity;

  bool get _voiceBusy => switch (_call) {
    _Disconnected() => false,
    _Connected(:final participant) => participant.session.busy,
    _Opening() || _Closing() => true,
  };

  void _setCall(_Call call) {
    _call = call;
    unawaited(_voiceActivity?.cancel());
    _voiceActivity = call is _Connected
        ? call.participant.session.activityChanges.listen(
            (_) => _refreshModelSwitch(),
          )
        : null;
    _refreshModelSwitch();
  }

  AgentSessionId? get voiceSessionId => switch (_call) {
    _Connected(:final participant) => participant.id,
    _ => null,
  };

  Future<SubagentStartResult> openVoice({
    required String systemPrompt,
    required ToolDefinitions tools,
    String reasoningMode = 'off',
  }) {
    if (_disposed || _call is _Closing) {
      return Future.value(const SubagentRejected('The session is closing.'));
    }
    switch (_call) {
      case _Opening(:final result):
        return result.future;
      case _Connected(:final participant):
        return Future.value(SubagentStarted(participant.id));
      default:
        final opening = _Opening();
        _setCall(opening);
        opening.result.complete(
          _openVoice(systemPrompt, tools, reasoningMode).whenComplete(() {
            if (identical(_call, opening)) _setCall(const _Disconnected());
          }),
        );
        return opening.result.future;
    }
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
      case final StartSubagentRejected rejected:
        return _failedStart(runtime, rejected);
      case StartSubagentStarted(:final agent):
        if (_isStale(runtime) || _call is! _Opening) {
          return _discardLateStart(runtime, agent);
        }
        final id = VoiceParticipant.newId();
        final participant = _roster.joinVoice(
          _subagentSession(
            id,
            agent,
            options: options,
            tools: tools,
          ),
        );
        _setCall(_Connected(participant, runtime, agent));
        return SubagentStarted(id);
    }
  }

  /// Revoke access immediately. A call becomes dismissible when both the
  /// participant and any resources its owner is releasing have drained.
  Future<void> closeVoice({Future<void>? releasing}) => switch (_call) {
    _Disconnected() => Future.value(),
    _Closing(:final done) => done.future,
    _Opening(:final result) => _beginClose(() async {
      await result.future;
    }),
    final _Connected active => _beginClose(
      () => _disconnect(active, releasing),
    ),
  };

  Future<void> _beginClose(Future<void> Function() drain) {
    final closing = _Closing();
    _setCall(closing);
    closing.done.complete(
      drain().whenComplete(() => _setCall(const _Disconnected())),
    );
    return closing.done.future;
  }

  Future<void> _disconnect(_Connected active, Future<void>? releasing) async {
    final participant = active.participant;
    _roster.ending(participant);
    _watches.cancelAll(participant.id);
    participant.session.followUps.clear();
    try {
      await Future.wait<void>([?releasing, _releaseParticipant(active)]);
      participant.session.addNotice('Call ended.');
      await participant.session.journal.flush();
    } finally {
      _roster.ended(participant);
    }
  }

  Future<void> _releaseParticipant(_Connected active) async {
    final session = active.participant.session;
    await session.detach(awaitCancellation: true);
    await _disposeLease(active.runtime, active.agent);
  }

  /// Remove a finished call from the current chat, keeping its saved journal.
  Future<VoiceDismissal> dismissVoice(AgentSessionId id) =>
      _roster.dismissVoice(id);

  String? visibleActivity(AgentSessionId id) =>
      switch (_roster.workerView(id)) {
        WorkerActive(:final state) => _watches.activity(id, state),
        WorkerSettled() || WorkerArchived() => _watches.workerJobs(id),
        WorkerUnavailable() => null,
      };

  void approvalChanged({AgentSessionId? agentId, String? requestId}) =>
      _watches.approvalChanged(agentId, requestId);

  WatchResult watch({
    required AgentSessionId from,
    required String target,
    required WatchEvent event,
  }) {
    final watcher = _live(from);
    if (watcher == null || watcher is TaskWorker) return const WatchDenied();
    return _watches.register(watcher.session, watcher.role, target, event);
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
    if (_live(parent) is! PrimaryMember) {
      return const SubagentRejected('Subagents cannot start agents.');
    }
    if (reservedAgentNames.contains(name)) {
      return SubagentRejected('$name is reserved; pick another name.');
    }
    if (!TaskWorker.allowsId(id) ||
        _watches.workerJobs(id) != null ||
        _roster.owns(id)) {
      return const SubagentRejected('Agent ID is reserved or already in use.');
    }
    if (agentNamed(name) != null || _roster.reserves(name)) {
      return SubagentRejected('$name is taken; pick another name.');
    }
    final runtime = _runtime;
    if (runtime == null) {
      return const SubagentRejected(
        'No model is loaded; cannot start an agent.',
      );
    }
    final start = _roster.reserve(id, parent, name);
    try {
      return switch (await runtime.startSubagent(
        config: _subagentConfig(),
        label: name,
      )) {
        final StartSubagentRejected rejected => _failedStart(runtime, rejected),
        StartSubagentStarted(:final agent)
            when start.stopped || _isStale(runtime) =>
          await _discardLateStart(runtime, agent),
        StartSubagentStarted(:final agent) => _enrol(
          TaskWorker(
            _subagentSession(
              id,
              agent,
              options: _subagentOptions(),
              tools: _subagentToolDefinitions,
            ),
            name,
            parent,
          ),
          agent: agent,
          runtime: runtime,
          prompt: prompt,
        ),
      };
    } finally {
      _roster.finishStart(start);
    }
  }

  SubagentRejected _failedStart(
    AgentRuntime runtime,
    StartSubagentRejected rejected,
  ) {
    if (rejected.pendingRelease case final agent?) _holdLease(runtime, agent);
    return SubagentRejected(_rejectionMessage(rejected.reason));
  }

  Future<SubagentRejected> _discardLateStart(
    AgentRuntime runtime,
    Agent agent,
  ) async {
    await _disposeLease(runtime, agent);
    return const SubagentRejected('The session ended.');
  }

  /// A session for the subagent [id], filed beside the primary's conversation
  /// and driven by [agent].
  AgentSession _subagentSession(
    AgentSessionId id,
    Agent agent, {
    required TurnOptions options,
    required ToolDefinitions tools,
  }) {
    final journal = AgentJournal.fresh(
      conversationId: primary.transcript.conversationId,
      agentId: id,
      workingDirectory: primary.transcript.workingDirectory,
      store: _conversationStore,
    );
    return _session(journal)..attach(
      agent,
      options: options,
      toolDefinitions: tools,
      compactionPromptContentBuilder: _compactionPromptContentBuilder,
      runningSubagents: () => _roster.runningOf(id),
    );
  }

  /// Puts [sub] on the roster and sets its run going.
  SubagentStarted _enrol(
    TaskWorker sub, {
    required Agent agent,
    required AgentRuntime runtime,
    required String prompt,
  }) {
    _context.values.forEach(sub.session.updateContext);
    primary.followUps.acceptSource(sub.id);
    _roster.add(sub);
    _watches.workerStarted(sub.id, sub.name);
    unawaited(
      _runDetached(
        sub: sub,
        agent: agent,
        runtime: runtime,
        prompt: prompt,
      ).whenComplete(() => _roster.released(sub)),
    );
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
    final caller = _live(from);
    final role = _member(id)?.role ?? SessionRole.worker;
    if (caller == null || !caller.role.canRead(role)) {
      return const SubagentReadUnknown();
    }
    if (role == SessionRole.primary) {
      return SubagentReadView.visible(
        primary.transcript.entries,
        scope: '${primary.transcript.conversationId}.${_watches.generation}',
      ).recent(
        maxChars: maxChars,
        after: after,
        activity: _watches.activity(id, primary.state),
      );
    }

    final List<ConversationEntry> entries;
    switch (_roster.workerView(id)) {
      case WorkerUnavailable():
        return const SubagentReadUnknown();
      case WorkerActive(:final state):
        return SubagentReadBusy(activity: _watches.activity(id, state));
      case WorkerSettled(entries: final committed):
        entries = committed;
      case WorkerArchived():
        final conversation = primary.transcript.conversationId;
        final generation = _watches.generation;
        final history = await _conversationStore.load(
          conversation,
          agentId: id,
        );
        if (_disposed ||
            generation != _watches.generation ||
            _roster[id] != null) {
          return const SubagentReadCursorLost();
        }
        if (history == null) {
          if (_watches.workerJobs(id) == null) {
            return const SubagentReadUnknown();
          }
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
    required TaskWorker sub,
    required Agent agent,
    required AgentRuntime runtime,
    required String prompt,
  }) async {
    final outcome = await _driveToSettle(
      sub,
      AgentMessage(
        from: sub.parent,
        name: primaryAgentName,
        body: TextBody(prompt),
      ),
    );
    await sub.session.detach(awaitCancellation: true);
    await _disposeLease(runtime, agent);
    if (_disposed || sub.leaving) return;
    _live(sub.parent)?.session.deliver(
      AgentMessageFollowUp(
        AgentMessage(from: sub.id, name: sub.name, body: SettledBody(outcome)),
      ),
    );
  }

  /// Ends a running subagent: cancels its turn so its run settles as stopped,
  /// which its parent hears by message.
  AgentStopResult endSubagent(AgentSessionId id) => _roster.stop(id);

  /// Ends every subagent [parent] started that is still running.
  AgentStopResult endSubagentsOf(AgentSessionId parent) =>
      _roster.stopStartedBy(parent);

  /// Whether [parent] has a subagent still at work.
  bool hasRunningSubagents(AgentSessionId parent) => _roster.hasWorkFor(parent);

  /// Drops every subagent from the roster once none are still running. A
  /// no-op while any subagent is in flight.
  Future<void> clearSettledSubagents() => _roster.clearSettled();

  /// Drives [worker] from its [opening] message, under the options it was
  /// attached with, and completes when it settles back to rest.
  Future<RunOutcome> _driveToSettle(
    TaskWorker worker,
    AgentMessage opening,
  ) {
    final settled = worker.session.stream.expand<RunOutcome>((state) {
      final outcome = _roster.advance(worker, state.conversationPhase);
      if (outcome == null) return const [];
      if (identical(_roster[worker.id], worker) && !worker.leaving) {
        _watches.workerEnded(worker.id, outcome);
      }
      return [outcome];
    }).first;
    worker.session.deliver(AgentMessageFollowUp(opening));
    return settled;
  }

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
  Future<RuntimeBinding>? _closing;
  Future<RuntimeBinding> dispose() => _closing ??= _dispose();

  Future<RuntimeBinding> _dispose() async {
    _disposed = true;
    _refreshModelSwitch();
    await _history;
    await _binding;
    final result = await _release();
    if (result is RuntimeBindingFailed) {
      _closing = null;
      return result;
    }
    await _primaryActivity.cancel();
    await _workerActivity.cancel();
    await _modelSwitch.close();
    await primary.dispose();
    await _roster.dispose();
    await _poolController.close();
    await _spendController.close();
    await _availableTools.close();

    unawaited(_requests.close());
    unawaited(_abandoned.close());
    return result;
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
      case StartPrimaryRejected(:final reason, :final pendingRelease):
        if (pendingRelease != null) {
          _primaryLease = pendingRelease;
          _holdLease(runtime, pendingRelease);
        }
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

sealed class _Call {
  const _Call();
}

final class _Disconnected extends _Call {
  const _Disconnected();
}

final class _Opening extends _Call {
  final result = Completer<SubagentStartResult>();
}

final class _Connected extends _Call {
  const _Connected(this.participant, this.runtime, this.agent);
  final VoiceParticipant participant;
  final AgentRuntime runtime;
  final Agent agent;
}

final class _Closing extends _Call {
  final done = Completer<void>();
}
