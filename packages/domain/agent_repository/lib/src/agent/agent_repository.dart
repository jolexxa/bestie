import 'dart:async';

import 'package:agent_repository/src/agent/agent_configuration.dart';
import 'package:agent_repository/src/agent/agent_references.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_repository/src/agent/runtime_binding.dart';
import 'package:agent_repository/src/agent/send_result.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/subagent_read.dart';
import 'package:agent_repository/src/agent/subagent_roster.dart';
import 'package:agent_repository/src/agent/subagent_start_result.dart';
import 'package:agent_repository/src/conversation/clear_conversations_result.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

export 'package:agent_repository/src/agent/session_role.dart'
    show SessionCapabilities;

@model
enum VoiceDismissal { dismissed, unavailable }

/// One device connection hears only turns started after its boundary.
@model
final class VoiceTurnFeed {
  const VoiceTurnFeed(this.sequence, this.events, {required this.inTurn});

  final int sequence;
  final Stream<SessionTurnEvent> events;
  final bool inTurn;
}

/// Domain-layer repository that owns the lifecycle of [AgentSession]s.
@repository
class AgentRepository implements ToolRequester {
  AgentRepository({
    required ToolDefinitions toolDefinitions,
    required ToolDefinitions subagentToolDefinitions,
    required AgenticSession session,
    required ConversationImages images,
    required ConversationCatalog catalog,
    required ConversationLayout layout,
    required SubagentSystemPromptBuilder subagentSystemPromptBuilder,
    required CompactionPromptContentBuilder compactionPromptContentBuilder,
    required AgentConfiguration configuration,
    required this.workingDirectory,
  }) : _configuration = configuration,
       _primaryCatalog = toolDefinitions,
       _helperCatalog = subagentToolDefinitions,
       _history = session,
       _images = images,
       _catalog = catalog,
       _layout = layout,
       _subagentSystemPromptBuilder = subagentSystemPromptBuilder,
       _compactionPromptContentBuilder = compactionPromptContentBuilder {
    _setCapabilities(false);
    _primary = PrimaryMember(_session(session.primaryId));
    _primaryActivity = primary.activityChanges.listen(
      (_) => _refreshModelSwitch(),
    );
    _rewinds = _history.rewinds.listen(_onRewound);
    _workerActivity = _roster.workChanges.listen((_) {
      primary.updateWorkers(_roster.runningOf(primary.id));
      _refreshModelSwitch();
    });
  }

  final _required = <LiveContext>{};

  /// Bind an authority before the session admits input.
  void bindContext(LiveContext source) {
    _required.add(source);
    primary.bindContext(source);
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

  AgentSession _session(String agentId, {String? assignmentId}) => AgentSession(
    assignmentId: assignmentId,
    id: agentId,
    compactionRatio: _configuration.compactionRatio,
    maxOutputChars: _configuration.maxToolCallCharacters,
    session: _history,
    snapshots: _images.reader(conversationId),
    tools: _pendingToolCallsFor(agentId),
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

  final AgenticSession _history;
  final ConversationImages _images;
  final ConversationCatalog _catalog;
  ToolOutputAccess get outputs => _history.outputs;
  String get conversationId => _history.id;
  String get openId => _history.openId;

  /// Where every session's files land.
  final ConversationLayout _layout;

  ValueStream<ToolDefinitions> get availableTools => _availableTools.stream;

  PendingToolCalls _pendingToolCallsFor(
    String agentId,
  ) => PendingToolCalls(
    requests: _requests.sink,
    layout: _layout,
    conversationId: conversationId,
    agentId: agentId,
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
  late final StreamSubscription<Rewound> _rewinds;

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

  ValueStream<AgentSnapshot> observe(AgentSessionId id) {
    final session = _member(id)?.session;
    if (session != null) return session.snapshot;
    final missing = BehaviorSubject<AgentSnapshot>.seeded(
      AgentUnavailable(openId: openId, agentId: id),
    );
    unawaited(missing.close());
    return missing.stream;
  }

  Stream<ConversationState> get primaryConversationStream => observe(
    primaryAgentSessionId,
  ).map((value) => value.conversation).whereNotNull().distinct();

  /// The session registered under [id] — the primary or any subagent.
  AgentSession? sessionFor(AgentSessionId id) => _member(id)?.session;

  /// Only the primary and task workers own background jobs.
  AgentSession? _jobOwner(AgentSessionId id) => switch (_member(id)) {
    VoiceParticipant() || null => null,
    final member => member.session,
  };

  @override
  ToolRegistration? claim(ToolCallRequest request) {
    if (_disposed ||
        sessionFor(request.agentId)?.ownsRequest(request) != true) {
      return null;
    }
    return _history.claim(request.identity);
  }

  @override
  void noteRunningInBackground(JobRunningInBackground job) {
    final session = _jobOwner(job.agentId);
    if (session == null || !_history.background(job)) return;
    session.updateJobs(_history.runningJobs(job.agentId));
    _watches.background(job);
    session.noteRunningInBackground(job);
  }

  @override
  void jobEnded(ToolCallIdentity identity) {
    if (!_history.jobEnded(identity)) return;
    _jobOwner(
      identity.agentId,
    )?.updateJobs(_history.runningJobs(identity.agentId));
  }

  final _reports = <ToolCallIdentity, Future<JobAcknowledgement>>{};

  @override
  Future<JobAcknowledgement> deliverReport(JobReport report) =>
      _reports.putIfAbsent(
        report.identity,
        () => _deliverReport(report).whenComplete(() {
          unawaited(_reports.remove(report.identity));
        }),
      );

  Future<JobAcknowledgement> _deliverReport(JobReport report) async {
    jobEnded(report.identity);
    if (!await _history.settledJob(report.identity, report.toolName)) {
      return const JobDisplaced();
    }
    final delivery = _delivery(report);
    final session = _jobOwner(report.agentId);
    final result = session == null
        ? await _history.saveReport(delivery).settledWrite()
        : await session.acceptReport(
            delivery,
            wake: _roster[report.agentId]?.acceptsMessages ?? true,
          );
    if (result is! Committed) return const JobSaveFailed();
    _watches.report(report, originId: _history.reportOrigin(report.identity));
    return const JobRecorded();
  }

  DeliveredJobReport _delivery(JobReport report) {
    final definitions = report.agentId == primaryAgentSessionId
        ? _toolDefinitions
        : _subagentToolDefinitions;
    return DeliveredJobReport.fromJobReport(
      report,
      definition: definitions.definitionFor(report.toolName),
    );
  }

  DeliveredJobReport? settledReport(ToolCallIdentity identity) =>
      _history.report(identity)?.report;

  /// Accept a backend-verified outcome for a previously recorded handoff.
  /// Recovery updates unread status without initiating another turn.
  Future<JobAcknowledgement> recoverReport(
    JobReport report, {
    required String handoffId,
  }) async {
    final previous = _history.report(report.identity);
    if (_disposed ||
        previous?.producerId != handoffId ||
        report.outcome is JobOutcomeUnknown) {
      return const JobDisplaced();
    }
    final result = await _history.saveReport(_delivery(report)).settledWrite();
    if (result is WriteConflict) return const JobDisplaced();
    if (result is! Committed) return const JobSaveFailed();
    _jobOwner(report.agentId)?.refreshWaiting();
    return const JobRecorded();
  }

  /// Hands [body] from the agent [from] to the agent [to], which reads it at
  /// its next breakpoint or, at rest, starts a turn to answer it.
  Future<SendResult> send({
    required AgentSessionId from,
    required AgentSessionId to,
    required MessageBody body,
  }) async {
    final sender = _live(from);
    final id = _revision.assignments[to]?.recipientId ?? to;
    final receiver = _member(id);
    if (sender == null ||
        receiver == null ||
        from == id ||
        !sender.role.canMessage(receiver.role) ||
        receiver is TaskWorker && receiver.leaving) {
      return const NoSuchAgent();
    }
    if (!receiver.acceptsMessages ||
        receiver is TaskWorker && receiver.assignmentId != to) {
      return const AgentSettled();
    }
    final receipt = switch (sender) {
      VoiceParticipant() => const Sent(notice: ReplyNotice.turnEnded),
      PrimaryMember() || TaskWorker() => const Sent(),
    };
    final result = await receiver.session.acceptMessage(
      AgentMessage(
        from: from,
        name: sender.name,
        body: body,
        assignmentId: sender.session.assignmentId,
      ),
    );
    return result is Committed ? receipt : const NoSuchAgent();
  }

  /// What the agent [id] is called, or null when no agent here has that id.
  AgentName? nameOf(AgentSessionId id) => _member(id)?.name;

  /// The agent called [name]: the primary, one on the roster, or one from an
  /// earlier run that told the primary how it ended.
  AgentSessionId? agentNamed(AgentName name) {
    if (name == primaryAgentName) return primaryAgentSessionId;
    if (name == voiceAgentName) return voiceSessionId;
    return _roster.named(name)?.id ??
        _revision.workers.values
            .where((entry) => entry.opens!.name == name)
            .firstOrNull
            ?.recipientId;
  }

  /// Emits the current subagent roster each time it changes. The zone bar
  /// binds to this; the full renderable session for a row is fetched via
  /// [sessionFor].
  Stream<List<SubagentSummary>> get subagentsStream => _roster.stream;

  /// Current subagent roster snapshot.
  List<SubagentSummary> get subagents => _roster.summaries;

  Stream<ContextPoolSnapshot> get poolStream => _poolController.stream;

  Stream<ChatContextStats?> contextStats(AgentSessionId id) => poolStream
      .map((snapshot) => _stats(id, snapshot))
      .startWith(statsFor(id));

  /// Every charge the bound runtime reports for a completion, as it lands.
  Stream<double> get spendStream => _spendController.stream;

  /// Context stats for the session [id], projected from the latest pool
  /// snapshot. The primary reads its availability after full reserved claims; a
  /// subagent reads its own resident/claim ratio. Null before the first
  /// snapshot, or for a session with no live agent in the current pool.
  ChatContextStats? statsFor(AgentSessionId id) => _stats(id, _poolSnapshot);

  ChatContextStats? _stats(AgentSessionId id, ContextPoolSnapshot? snapshot) {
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
    await primary.detach();
  }

  Future<List<ConversationSummary>> conversations() async {
    final listing = await _catalog.list();
    return [
      _history.selected.value.summary,
      ...listing.summaries.where((row) => row.id != conversationId),
    ];
  }

  bool _ownsRequest(ToolCallRequest request) =>
      !_disposed &&
      request.conversationId == primary.transcript.conversationId &&
      (sessionFor(request.agentId)?.ownsRequest(request) ?? false);

  @override
  Future<AcceptImageResult> acceptImage(
    ToolCallRequest request,
    PromptImage image,
  ) async {
    if (!_ownsRequest(request)) return const ImageRequestExpired();
    final result = await _images.saveImage(
      request.conversationId,
      image,
    );
    return _ownsRequest(request) ? result : const ImageRequestExpired();
  }

  Future<ClearConversationsResult> clearOtherConversations() async {
    final result = await _catalog.clearAll(activeId: conversationId);
    if (result.failure != null || result.issues.isNotEmpty) {
      return const ClearConversationsFailed(
        'Some conversations are in use or unavailable.',
      );
    }
    return const ConversationsCleared();
  }

  PromptResult prompt(String message, TurnOptions options) =>
      primary.prompt(message, options);
  Future<bool> submit(String message, TurnOptions options, {String? draftId}) =>
      primary.submitInput(message, options, draftId: draftId);
  String? takeDraft(AgentSessionId id) => sessionFor(id)?.followUps.takeDraft();
  void cancelPrompt(int sequence) => primary.cancelPrompt(sequence);
  Stream<SessionTurnEvent> get sequencedEvents => primary.sequencedEvents;

  ValueStream<bool> get needsSave => _history.needsSave;
  Future<bool> retrySave() => _history.retryPending();

  List<RewindTarget> get rewindTargets => _history.targets.toList();
  Stream<ComposerDraft?> get drafts => observe(primaryAgentSessionId)
      .map((snapshot) => snapshot.draft)
      .distinct((previous, next) => previous?.id == next?.id);
  ComposerDraft? get draft => primary.snapshot.value.draft;

  Future<bool> discardDraft(String id) async {
    if (await _history.discardDraft(id).settledWrite() is! Committed) {
      return false;
    }
    primary.selectionChanged();
    return true;
  }

  Future<RewindResult> rewindTo(
    RewindTarget target, {
    RewindConfirmation? confirmed,
  }) async {
    if (_disposed || primary.busy) return const RewindUnavailable();
    return _history.rewindTo(target, confirmed: confirmed);
  }

  void _onRewound(Rewound result) {
    final callId = voiceReservationId;
    if (callId != null && result.revoked.contains(callId)) {
      _revokedVoice.add(callId);
      unawaited(closeVoice());
    } else if (_call case _Connected(:final participant)) {
      participant.session.refreshWaiting();
    }
    _wakes.clear();
    final removed = <String>{
      ...result.removedCalls,
      ...result.removedParticipants,
    };
    for (final worker in _roster.tasks) {
      final id = worker.id;
      final assignment = _revision.workers[id]?.opens?.id;
      if (assignment != worker.assignmentId ||
          _revision.positions[id]?.outcome == HistoryOutcome.interrupted) {
        removed.add(id);
      } else if (!removed.contains(id)) {
        worker.session.refreshWaiting();
      }
    }
    final abandoned = _history.displacedCalls(result.revoked);
    for (final agentId in abandoned.map((call) => call.agentId).toSet()) {
      _jobOwner(agentId)?.updateJobs(_history.runningJobs(agentId));
    }
    _watches.rewind(removed, _revision);
    _roster.forgetWhenSettled(removed);
    primary.selectionChanged();
    if (abandoned.isNotEmpty) {
      _abandoned.add(ToolCallsAbandoned(calls: abandoned));
    }
  }

  // ── Persistent participant ─────────────────────────────

  _Call _call = const _Disconnected();
  final _revokedVoice = StreamController<AgentSessionId>.broadcast(sync: true);
  Stream<AgentSessionId> get revokedVoice => _revokedVoice.stream;

  AgentSessionId? get voiceReservationId => switch (_call) {
    _Opening(:final id) => id,
    _ => voiceSessionId,
  };

  Future<bool> voiceReady(AgentSessionId id) async {
    await _history.resumed;
    return id == voiceSessionId && _history.authorized(id);
  }

  VoiceTurnFeed? voiceFeed(AgentSessionId id) {
    if (voiceSessionId != id || !_history.authorized(id)) return null;
    final session = (_call as _Connected).participant.session;
    return VoiceTurnFeed(
      session.turnSequence,
      session.sequencedEvents,
      inTurn: session.conversationPhase == ConversationPhase.turnInFlight,
    );
  }

  void addVoiceNotice(AgentSessionId id, String text) {
    if (voiceSessionId == id && _history.authorized(id)) {
      (_call as _Connected).participant.session.addNotice(text);
    }
  }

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
        final id = VoiceParticipant.newId();
        final origin = _history.selected.value.revision.positions[primary.id];
        final reservation = LiveReservation(
          id: id,
          participantId: id,
          dependencies: {?origin?.id},
        );
        if (!_history.register(reservation)) {
          return Future.value(const SubagentRejected('Conversation busy.'));
        }
        final opening = _Opening(id);
        _setCall(opening);
        opening.result.complete(
          _openVoice(opening, systemPrompt, tools, reasoningMode).whenComplete(
            () {
              if (identical(_call, opening)) {
                _history.release(id);
                _setCall(const _Disconnected());
              }
            },
          ),
        );
        return opening.result.future;
    }
  }

  Future<SubagentStartResult> _openVoice(
    _Opening opening,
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
        await _history.resumed;
        final id = opening.id;
        if (_isStale(runtime) ||
            !identical(_call, opening) ||
            !_history.authorized(id)) {
          return _discardLateStart(runtime, agent);
        }
        final participant = _roster.joinVoice(
          _subagentSession(
            id,
            agent,
            options: options,
            tools: tools,
          ),
        );
        _watches.voice = participant.session;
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
      await Future.wait<void>([result.future.then<void>((_) {}), ?releasing]);
    }),
    final _Connected active => _beginClose(
      () => _disconnect(active, releasing),
    ),
  };

  Future<void> _beginClose(Future<void> Function() drain) {
    final id = voiceReservationId!;
    final closing = _Closing();
    _setCall(closing);
    closing.done.complete(
      drain().whenComplete(() {
        _history.release(id);
        _setCall(const _Disconnected());
      }),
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
      await _history.settled;
    } finally {
      _roster.ended(participant);
    }
  }

  Future<void> _releaseParticipant(_Connected active) async {
    final session = active.participant.session;
    await session.detach();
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

  void approvalChanged([LiveApproval? request]) {
    if (request != null && request.identity.conversationId != conversationId) {
      return;
    }
    _watches.approvalChanged(request);
  }

  WatchResult watch({
    required AgentSessionId from,
    required String target,
    required WatchEvent event,
    ToolCallIdentity? caller,
  }) {
    final watcher = _live(from);
    if (watcher == null || watcher is TaskWorker) return const WatchDenied();
    if (caller != null) {
      _history.observe(caller, {?_watches.origin(target)});
    }
    return _watches.register(
      watcher.session,
      watcher.role,
      target,
      event,
      registrationId: _revision.positions[from]?.id,
      callId: caller?.callId,
    );
  }

  WatchResult cancelWatch({required AgentSessionId from, required String id}) =>
      _watches.cancel(from, id);

  // ── Subagents ─────────────────────────────────────────

  SessionRevision get _revision => _history.selected.value.revision;
  final _wakes = <String, String>{};

  AgentAddress? resolveAgent(ToolCallIdentity caller, String target) {
    final sender = _live(caller.agentId);
    if (sender == null) return null;
    final start = _revision.assignments[target];
    if (start == null) {
      final participant = switch (target) {
        _ when target == openId => _primary,
        _ when target == voiceSessionId => _live(target),
        _ => null,
      };
      if (participant == null || !sender.role.canMessage(participant.role)) {
        return null;
      }
      _history.observe(caller, {?_revision.positions[participant.id]?.id});
      return AgentAddress(name: participant.name, target: participant.id);
    }
    if (!sender.role.canMessage(SessionRole.worker)) return null;
    final position = _revision.operations
        .whereType<PositionChanged>()
        .where((step) => step.assignmentId == target)
        .lastOrNull;
    _history.observe(caller, {start.id, ?position?.id});
    return AgentAddress(name: start.opens!.name, target: target);
  }

  AgentAddress? lookupAgent(ToolCallIdentity caller, AgentName name) {
    final sender = _live(caller.agentId);
    if (sender == null || sender.name == name) return null;
    final id = agentNamed(name);
    if (id == null) {
      _history.observe(
        caller,
        _revision.workers.values.map((start) => start.id),
      );
      return null;
    }
    final receiver = _live(id);
    if (!sender.role.canMessage(receiver?.role ?? SessionRole.worker)) {
      return null;
    }
    final start = _revision.workers[id];
    _history.observe(caller, {?start?.id, ?_revision.positions[id]?.id});
    final address = switch (receiver) {
      PrimaryMember() => AgentAddress(name: name, target: openId),
      VoiceParticipant() => AgentAddress(name: name, target: id),
      TaskWorker(:final assignmentId) => AgentAddress(
        name: name,
        target: assignmentId,
      ),
      null when sender is PrimaryMember && start != null => AgentAddress(
        name: name,
        target: start.opens!.id,
        wake: _roster.canWake(id)
            ? _wakes.putIfAbsent(id, () => const Uuid().v7())
            : null,
      ),
      _ => null,
    };
    if (address != null) {
      sender.session.bindContext(
        LookupContext(
          caller.callId,
          address,
          id,
          _roster,
          _wakes,
          voice: receiver is VoiceParticipant,
        ),
      );
    }
    return address;
  }

  Future<SubagentStartResult> wakeSubagent({
    required ToolCallIdentity caller,
    required String target,
    required String prompt,
  }) {
    final id = _wakes.entries
        .where((item) => item.value == target)
        .firstOrNull
        ?.key;
    final start = _revision.workers[id];
    if (id == null ||
        start == null ||
        _live(caller.agentId) is! PrimaryMember ||
        !_roster.canWake(id) ||
        _revision.assignments.containsKey(caller.callId)) {
      return Future.value(const SubagentRejected('Expired wake reference.'));
    }
    _history.observe(caller, {start.id, ?_revision.positions[id]?.id});
    _wakes.remove(id);
    return _delegate(
      parent: caller.agentId,
      id: id,
      name: AgentName(start.opens!.name),
      assignmentId: caller.callId,
      prompt: prompt,
    );
  }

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
        _revision.workers.containsKey(id) ||
        _revision.assignments.containsKey(id) ||
        _watches.workerJobs(id) != null ||
        _roster.owns(id)) {
      return const SubagentRejected('Agent ID is reserved or already in use.');
    }
    if (agentNamed(name) != null || _roster.reserves(name)) {
      return SubagentRejected('$name is taken; pick another name.');
    }
    return _delegate(
      parent: parent,
      id: id,
      name: name,
      assignmentId: id,
      prompt: prompt,
    );
  }

  Future<SubagentStartResult> _delegate({
    required String parent,
    required String id,
    required AgentName name,
    required String assignmentId,
    required String prompt,
  }) async {
    final origin = _revision.positions[parent]?.id;
    final runtime = _runtime;
    if (runtime == null) {
      return const SubagentRejected(
        'No model is loaded; cannot start an agent.',
      );
    }
    final reservation = const Uuid().v7();
    final work = LiveReservation(
      id: reservation,
      participantId: id,
      assignmentId: assignmentId,
      dependencies: {?origin},
    );
    if (!_history.register(work)) {
      return const SubagentRejected('Session is changing.');
    }
    final start = _roster.reserve(id, parent, name, assignmentId: assignmentId);
    try {
      if (_roster[id] != null) await _roster.retirePrevious(id);
      if (start.stopped || _isStale(runtime)) {
        return const SubagentRejected('The session ended.');
      }
      final result = await runtime.startSubagent(
        config: _subagentConfig(),
        label: name,
      );
      if (result is StartSubagentRejected) return _failedStart(runtime, result);
      final agent = (result as StartSubagentStarted).agent;
      await _history.resumed;
      if (start.stopped ||
          !_history.authorized(reservation) ||
          _isStale(runtime)) {
        return await _discardLateStart(runtime, agent);
      }
      final saved = await _history
          .deliver(
            id,
            message: AgentMessage(
              from: parent,
              name: primaryAgentName,
              body: TextBody(prompt),
            ),
            producerId: origin,
            targetAssignmentId: assignmentId,
            opens: WorkerAssignment(id: assignmentId, name: name),
          )
          .settledWrite();
      if (saved is! Committed ||
          start.stopped ||
          !_history.authorized(reservation) ||
          _isStale(runtime)) {
        return await _discardLateStart(runtime, agent);
      }
      final worker = TaskWorker(
        _subagentSession(
          id,
          agent,
          options: _subagentOptions(),
          tools: _subagentToolDefinitions,
          assignmentId: assignmentId,
        ),
        name,
        parent,
        task: prompt,
      );
      return _enrol(
        worker,
        agent: agent,
        runtime: runtime,
        reservation: reservation,
      );
    } finally {
      _roster.finishStart(start);
      if (_roster[id] == null) _history.release(reservation);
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
    String? assignmentId,
  }) {
    return _session(id, assignmentId: assignmentId)
      ..updateJobs(_history.runningJobs(id))
      ..attach(
        agent,
        options: options,
        toolDefinitions: tools,
        compactionPromptContentBuilder: _compactionPromptContentBuilder,
        runningSubagents: _roster.runningOf(id),
      );
  }

  /// Puts [sub] on the roster and sets its run going.
  SubagentStarted _enrol(
    TaskWorker sub, {
    required String reservation,
    required Agent agent,
    required AgentRuntime runtime,
  }) {
    _required.forEach(sub.session.bindContext);
    _context.values.forEach(sub.session.updateContext);

    _roster.add(sub);
    _watches.workerStarted(
      sub.id,
      sub.name,
      originId: _revision.assignments[sub.assignmentId]!.id,
    );
    unawaited(
      _runDetached(
        sub: sub,
        agent: agent,
        runtime: runtime,
      ).whenComplete(() {
        _history.release(reservation);
        _roster.released(sub);
      }),
    );
    return SubagentStarted(sub.id, assignmentId: sub.assignmentId);
  }

  /// One page of subagent [id]'s output, up to [maxChars] of block text.
  Future<SubagentRead> readSubagent({
    required String id,
    required bool wholeTranscript,
    required int maxChars,
    AgentSessionId from = primaryAgentSessionId,
    String? after,
    ToolCallIdentity? reader,
  }) async {
    final caller = _live(from);
    final assignment = _revision.assignments[id];
    final workerId = assignment?.recipientId ?? id;
    final role = _member(workerId)?.role ?? SessionRole.worker;
    if (caller == null || !caller.role.canRead(role)) {
      return const SubagentReadUnknown();
    }
    final page = role == SessionRole.primary
        ? _primaryPage(
            from,
            reader: reader,
            maxChars: maxChars,
            after: after,
          )
        : _workerPage(
            id,
            assignment: assignment,
            wholeTranscript: wholeTranscript,
            maxChars: maxChars,
            after: after,
          );
    if (reader != null &&
        reader.agentId == from &&
        reader.conversationId == conversationId &&
        (page is SubagentReadPage || page is SubagentReadBusy)) {
      final result = page is SubagentReadPage ? page : null;
      caller.session.bindContext(
        ReadContext(
          callId: reader.callId,
          target: role == SessionRole.primary ? openId : id,
          recipient: workerId,
          watches: _watches,
          roster: _roster,
          primary: primary.snapshot,
          selected: _history.selected,
          observed: page is SubagentReadBusy ? page.activity : result?.activity,
          wholeTranscript: wholeTranscript,
          cursor: result?.next,
          remaining: result?.remaining ?? 0,
        ),
      );
    }
    return page;
  }

  SubagentRead _primaryPage(
    String from, {
    required ToolCallIdentity? reader,
    required int maxChars,
    required String? after,
  }) {
    final entries = primary.transcript.entries;
    final verified = <ToolCallIdentity, DeliveredJobReport>{
      for (final report in entries.reportsByCall.values)
        if (report.unknown) report.identity: ?settledReport(report.identity),
    };
    if (reader != null) {
      _history.observe(reader, {
        ?_revision.positions[primaryAgentSessionId]?.id,
        ..._watches.workerOrigins,
        for (final key in verified.keys) ?_history.reportOrigin(key),
      });
    }
    return SubagentReadView.visible(
      entries,
      scope: '$openId.${_watches.generation}.$from',
      verified: verified,
    ).recent(
      maxChars: maxChars,
      after: after,
      activity: _watches.activity(primaryAgentSessionId, primary.state),
    );
  }

  SubagentRead _workerPage(
    String id, {
    required MessageDelivery? assignment,
    required bool wholeTranscript,
    required int maxChars,
    required String? after,
  }) {
    final workerId = assignment?.recipientId ?? id;
    final current =
        assignment == null || _revision.workers[workerId] == assignment;
    final worker = _roster.workerView(workerId);
    if (current && worker is WorkerUnavailable) {
      return const SubagentReadUnknown();
    }
    if (current && worker is WorkerActive) {
      return SubagentReadBusy(
        activity: _watches.activity(workerId, worker.state),
      );
    }
    final history = _history.history(workerId);
    final jobs = current ? _watches.workerJobs(workerId) : null;
    if (history == null && jobs == null) return const SubagentReadUnknown();
    final entries = assignment == null
        ? history?.entries ?? const <ConversationEntry>[]
        : history!.assignmentEntries(id, answer: !wholeTranscript);
    final view = wholeTranscript
        ? SubagentReadView.transcript(entries)
        : SubagentReadView.answer(entries);
    return view.page(
      maxChars: maxChars,
      after: after,
      activity: jobs,
    );
  }

  /// Drives a started subagent to settlement off its parent's turn, then
  /// tells its parent how the run ended.
  Future<void> _runDetached({
    required TaskWorker sub,
    required Agent agent,
    required AgentRuntime runtime,
  }) async {
    final outcome = await _driveToSettle(sub);
    await sub.session.detach();
    await _disposeLease(runtime, agent);
    await _history.resumed;
    if (_disposed || sub.leaving) return;
    final saved = await _live(sub.parent)?.session.acceptMessage(
      AgentMessage(
        from: sub.id,
        name: sub.name,
        assignmentId: sub.assignmentId,
        body: SettledBody(outcome),
      ),
    );
    if (saved is Committed && !sub.leaving) {
      final settlement = _revision.operations
          .whereType<MessageDelivery>()
          .where(
            (delivery) =>
                delivery.agentId == sub.id &&
                delivery.message.assignmentId == sub.assignmentId &&
                delivery.message.body is SettledBody,
          )
          .lastOrNull;
      _watches.workerEnded(sub.id, outcome, originId: settlement?.id);
    }
  }

  /// Ends a running subagent: cancels its turn so its run settles as stopped,
  /// which its parent hears by message.
  Future<AgentStopResult> endSubagent(
    String assignmentId, {
    ToolCallIdentity? caller,
  }) => _roster.stop(assignmentId, caller: caller);

  /// Ends every subagent [parent] started that is still running.
  Future<AgentStopResult> endSubagentsOf(AgentSessionId parent) =>
      _roster.stopStartedBy(parent);

  /// Whether [parent] has a subagent still at work.
  bool hasRunningSubagents(AgentSessionId parent) => _roster.hasWorkFor(parent);

  /// Drops every subagent from the roster once none are still running. A
  /// no-op while any subagent is in flight.
  Future<void> clearSettledSubagents() => _roster.clearSettled();

  Future<RunOutcome> _driveToSettle(TaskWorker worker) {
    final session = worker.session;
    final settled = session.activityChanges
        .map((_) => _roster.advance(worker, session.conversationPhase))
        .whereNotNull()
        .first;
    session.selectionChanged(wake: true);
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

  // Cancellation can require another durable write. A blocked write leaves the
  // release in progress, so a retry must wait for the same leases to settle.
  Future<RuntimeBinding>? _releasing;
  Future<RuntimeBinding> _releaseOnClose() async {
    try {
      await _binding;
      return await _release();
    } finally {
      _releasing = null;
    }
  }

  /// Stop admission and new dispatch, keeping storage and report intake alive.
  void freeze() {
    if (_disposed) return;
    _disposed = true;
    _refreshModelSwitch();
    primary.freeze();
    for (final id in _roster.ids.toList()) {
      sessionFor(id)?.freeze();
    }
  }

  Future<RuntimeBinding> _dispose() async {
    freeze();
    await _history.settled;
    if (_history.hasOutstandingWrites && !await retrySave()) {
      _closing = null;
      return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
    }
    final release = _releasing ??= _releaseOnClose();
    final result = await Rx.merge<RuntimeBinding>([
      release.asStream(),
      needsSave
          .where((blocked) => blocked)
          .map(
            (_) => const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy),
          ),
    ]).first;
    if (result is RuntimeBindingFailed) {
      _closing = null;
      return result;
    }
    if (!await _history.close()) {
      _closing = null;
      return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
    }
    await _primaryActivity.cancel();
    await _workerActivity.cancel();
    await _rewinds.cancel();
    await _revokedVoice.close();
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
          runningSubagents: _roster.runningOf(primaryAgentSessionId),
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

sealed class _Call {
  const _Call();
}

final class _Disconnected extends _Call {
  const _Disconnected();
}

final class _Opening extends _Call {
  _Opening(this.id);
  final AgentSessionId id;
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
