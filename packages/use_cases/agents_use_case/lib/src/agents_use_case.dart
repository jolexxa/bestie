import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        AgentRuntime,
        AgentRuntimeRejectionReason,
        DisposeRuntimeFailed,
        DisposeRuntimeResult,
        DisposeRuntimeSucceeded,
        InterruptionRejected,
        InterruptionResult,
        SamplingOptions;
import 'package:agents_use_case/src/agent_tools.dart';
import 'package:agents_use_case/src/chat_config_keys.dart';
import 'package:agents_use_case/src/chat_strings.dart';
import 'package:agents_use_case/src/conversation_picker.dart';
import 'package:agents_use_case/src/reasoning_change.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:cancellation/cancellation.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:path_plus/path_plus.dart';
import 'package:provider_protocol/provider_protocol.dart'
    show ProviderModelLoading, ProviderModelMeasuring;
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:spoken_text/spoken_text.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show Job, ToolCallInvocation, ToolDefinitions, ToolDispatch, ToolResponder;
import 'package:tool_worker_pool/tool_worker_pool.dart';

part 'runtime_logic.dart';
part 'session_lifecycle.dart';
part 'voice_audio.dart';
part 'voice_call.dart';
part 'voice_commands.dart';
part 'voice_cues.dart';
part 'voice_replies.dart';
part 'voice_selection.dart';
part 'voice_support.dart';

/// Replaces the interactive session if the request still owns it.
abstract interface class SessionReplacement {
  Future<LoadConversationResult> load(String openId, String savedId);
  Future<LoadConversationResult> clear(String openId);
}

/// Feature-aggregate use case for the chat surface.
@useCase
class AgentsUseCase implements ToolResponder, CommandContribution {
  AgentsUseCase({
    required ToolWorkerPool workers,
    required WorkspacePaths workspacePaths,
    required SandboxRepository sandboxes,
    required ProviderRepository providerRepository,
    required AgentRepository agentRepository,
    required ConfigRepository config,
    required ChatConfigKeys configKeys,
    required String dynamicSystemPrompt,
    required UserPaths paths,
    required VoiceSupport voice,
    this.replacement,
    ValueStream<ApprovalRequest?>? approvals,
    Stream<ModelResume> resumes = const Stream.empty(),
  }) : _workers = workers,
       _workspacePaths = workspacePaths,
       _sandboxes = sandboxes,
       _providers = providerRepository,
       _agents = agentRepository,
       _config = config,
       _configKeys = configKeys,
       _dynamicSystemPrompt = dynamicSystemPrompt,
       _paths = paths {
    final selection = VoiceSelection(
      config,
      voice: configKeys.voice.global,
      speed: configKeys.speechSpeed.global,
    );
    _voice = voice.attach(agentRepository, providerRepository, selection);
    _primarySnapshot = _agents.observe(primaryAgentSessionId);
    _viewed = BehaviorSubject.seeded(_primarySnapshot.value, sync: true);
    _observeSelection(_primarySnapshot);
    _navigation = _voice?.navigation.listen((request) {
      if (!request.appliesTo(viewedSessionId)) return;
      final id = request.target;
      if (id == viewedSessionId && _viewed.value is AgentAvailable) {
        _viewed.add(_viewed.value);
      } else {
        viewSession(id);
      }
    });
    _voiceCommands = switch (_voice) {
      final call? => VoiceCommands(call, providerRepository, selection),
      null => null,
    };
    _approvalSub = approvals?.listen((request) {
      if (approvals.value != request) return;
      _agents.approvalChanged(
        request == null ? null : _LiveApproval(approvals, request),
      );
    });
    _resumeSub = resumes.listen(_onResume);
    _lifecycle = _SessionLifecycle(
      _agents,
      _providers,
      _voice,
      _reasoningMode.sink,
    );
    _attachIfReady(_providers.status);
    _providerStatusSub = _providers.statusStream.listen(_onProviderStatus);
    // The repository is told what to run under rather than reading it; a
    // change to one field still sends the whole composite.
    _agents.configuration = _agentConfiguration;
    _compactionSub = _config
        .watch(_configKeys.memoryCompactionRatio.global)
        .listen((_) => _agents.configuration = _agentConfiguration);
    _toolCharsSub = _config
        .watch(_configKeys.maxToolCallCharacters.global)
        .listen((_) => _agents.configuration = _agentConfiguration);
    commands = List.unmodifiable([
      if (_voiceCommands case final voice?) ...voice.commands,
      Command(
        id: 'chat.stop',
        title: 'Stop generation',
        glyph: '■',
        shortcut: 'Esc',
        description: 'Cancel the turn in progress',
        group: 'Chat',
        availability: _turnInFlightAvailability(),
        body: CommandFlow(invoke: _stopInvoke),
      ),
      Command(
        id: 'chat.clear',
        title: 'Clear chat',
        glyph: '⌫',
        shortcut: 'Ctrl+R',
        description: 'Start a fresh conversation',
        group: 'Chat',
        availability: _modelReadyAvailability(),
        body: CommandFlow(next: _clearFlow, invoke: _clearInvoke),
      ),
      Command(
        id: 'chat.reasoning_effort',
        title: 'Reasoning effort',
        glyph: '◔',
        shortcut: reasoningEffortShortcut,
        keywords: 'think thinking reasoning',
        description: 'Set how hard the model thinks on the next turn',
        group: 'Chat',
        availability: _effortAvailability(),
        body: CommandFlow(next: _effortFlow, invoke: _effortInvoke),
      ),
      Command(
        id: 'chat.load',
        title: 'Load conversation',
        glyph: '⟲',
        description: 'Continue a saved conversation',
        group: 'Chat',
        availability: _historySwapAvailability(),
        body: CommandFlow(next: _loadFlow, invoke: _loadInvoke),
      ),
      Command(
        id: 'chat.clear_all',
        title: 'Clear all conversations',
        glyph: '⌫',
        description: 'Delete all saved conversations except this one',
        keywords: 'delete history images free space',
        group: 'Chat',
        availability: alwaysAvailable(),
        body: CommandFlow(
          next: _clearAllFlow,
          invoke: _clearAllInvoke,
          running: 'Clearing saved conversations…',
        ),
      ),
      Command(
        id: 'chat.rewind',
        title: 'Rewind conversation',
        glyph: '⟲',
        shortcut: 'Esc Esc',
        description: 'Pick an earlier message of yours to edit and resend',
        group: 'Chat',
        availability: viewedSessionStream.switchMap(
          (_) => _historySwapAvailability(rewind: true),
        ),
        body: CommandFlow(invoke: _rewindInvoke),
      ),
      Command(
        id: 'chat.discard_draft',
        title: 'Discard rewind draft',
        description: 'Stay here and release queued messages',
        group: 'Chat',
        glyph: '⌫',
        availability: drafts.map(
          (draft) => draft == null
              ? const Unavailable('no rewound draft')
              : const Available(),
        ),
        body: CommandFlow(invoke: _discardInvoke),
      ),
      Command(
        id: 'chat.retry_save',
        title: 'Retry save',
        description: 'Finish saving the pending conversation changes',
        group: 'Chat',
        glyph: '⟳',
        availability: _agents.needsSave.map(
          (needed) =>
              needed ? const Available() : const Unavailable('nothing to save'),
        ),
        body: CommandFlow(invoke: _retrySaveInvoke),
      ),
      Command(
        id: 'chat.compact',
        title: 'Compact context',
        glyph: '⧉',
        description: 'Fold the conversation so far into a summary',
        group: 'Chat',
        availability: _compactAvailability(),
        body: CommandFlow(invoke: _compactInvoke),
      ),
      Command(
        id: 'chat.debugView',
        title: 'Toggle debug view',
        glyph: '◧',
        shortcut: 'Ctrl+F',
        description:
            "Show the model's own input in the inspector, or the whole record",
        group: 'Chat',
        availability: alwaysAvailable(),
        status: _debugViewStatus(),
        body: CommandFlow(invoke: _debugViewInvoke),
      ),
    ]);
  }

  @override
  late final List<Command> commands;

  /// The key that steps the reasoning effort.
  static const String reasoningEffortShortcut = 'Ctrl+E';

  static const _clearConfirmKey = ParamKey<bool>('clearConfirm');
  static const _conversationKey = ParamKey<String>('conversation');
  static const _effortKey = ParamKey<String>('effort');

  /// What the repository's agents should run under, as configured right now.
  AgentConfiguration get _agentConfiguration => AgentConfiguration(
    compactionRatio: _config.resolve(_configKeys.memoryCompactionRatio.global),
    maxToolCallCharacters: _config.resolve(
      _configKeys.maxToolCallCharacters.global,
    ),
  );

  final ProviderRepository _providers;
  final SessionReplacement? replacement;
  final AgentRepository _agents;
  final ConfigRepository _config;

  final ChatConfigKeys _configKeys;

  /// The date/cwd suffix appended to every resolved system prompt.
  final String _dynamicSystemPrompt;

  /// Shown as `~` when listing where conversations started.
  final UserPaths _paths;
  late final StreamSubscription<ModelResume> _resumeSub;
  StreamSubscription<ApprovalRequest?>? _approvalSub;
  late final _SessionLifecycle _lifecycle;
  late final StreamSubscription<ProviderStatus> _providerStatusSub;
  late final StreamSubscription<double> _compactionSub;
  late final StreamSubscription<int> _toolCharsSub;
  late final ValueStream<AgentSnapshot> _primarySnapshot;
  late final BehaviorSubject<AgentSnapshot> _viewed;
  StreamSubscription<AgentSnapshot>? _observation;

  /// Fires when the palette asks for a rewind, so the surface can start the
  /// pick.
  final _rewindRequestController = StreamController<void>.broadcast();

  /// How hard the model thinks on the next turn, as the user has it set.
  final _reasoningMode = BehaviorSubject<String>.seeded(
    ProviderStatusReady.reasoningAuto,
  );

  /// Whether the inspector shows the literal input the model received for a
  /// row rather than the whole record of it.
  final _debugView = BehaviorSubject<bool>.seeded(false);

  /// The session driving turns and mutations — always the primary.
  AgentSession get _primary => _agents.primary;

  late final VoiceCallCoordinator? _voice;
  late final VoiceCommands? _voiceCommands;
  late final StreamSubscription<VoiceNavigation>? _navigation;

  VoiceCallState get voiceState => _voice?.state ?? const VoiceCallState();
  Stream<String> get voiceNotices =>
      _voiceCommands?.notices ?? const Stream.empty();
  Stream<VoiceCallState> get voiceChanges =>
      _voice?.changes ?? const Stream.empty();
  Future<void> closeVoice() async => _voice?.close();

  Future<void> dismissVoice(AgentSessionId id) async {
    final result = await _agents.dismissVoice(id);
    if (result == VoiceDismissal.unavailable || _viewed.isClosed) return;
    if (viewedSessionId == id) viewSession(primaryAgentSessionId);
  }

  Future<void> toggleMicrophone() async => _voice?.toggleMicrophone();
  Future<void> stopVoiceReply() async => _voice?.interrupt();
  void showVoice() => _voice?.show();

  void _onResume(ModelResume event) {
    final status = _providers.status;
    if (status is! ProviderStatusReady ||
        status.model.ref.providerId != 'local') {
      return;
    }
    switch (event) {
      case ModelResumeStarted():
        _primary.setLiveModelStatus(
          ModelSnapshot(
            modelId: status.model.id,
            displayName: status.model.name,
            contextSize: status.contextWindow,
            provider: status.providerName,
            phase: ModelCardPhase.loading,
          ),
        );
      case ModelResumeFinished(result: GpuReleased()):
        _primary.recordModelResume(_readyModelCard()!);
      case ModelResumeFinished(result: GpuReleaseFailed(:final message)):
        _primary
          ..setLiveModelStatus(null)
          ..addNotice('Could not resume local inference. $message');
    }
  }

  void _onProviderStatus(ProviderStatus status) {
    _showLoading(status);
    _attachIfReady(status);
  }

  /// Shows the model coming up while its provider loads it, and nothing
  /// once it is up or will not come up.
  void _showLoading(ProviderStatus status) => _primary.setLiveModelStatus(
    switch (status) {
      ProviderStatusConnecting(:final model, loading: final loading?) =>
        ModelSnapshot(
          modelId: model.modelId,
          displayName: loading.name,
          contextSize: loading.contextWindow,
          provider: loading.providerName,
          phase: ModelCardPhase.loading,
          progress: switch (loading.progress) {
            ProviderModelMeasuring() => null,
            ProviderModelLoading(:final fraction) => fraction,
          },
        ),
      _ => null,
    },
  );

  // ── Viewed session ────────────────────────────────────────

  AgentSessionId get viewedSessionId => _viewed.value.agentId;
  Stream<AgentSessionId> get viewedSessionStream =>
      viewedSnapshot.map((snapshot) => snapshot.agentId).distinct();

  ValueStream<AgentSnapshot> get viewedSnapshot => _viewed.stream;
  Stream<ConversationState?> get viewedConversation =>
      viewedSnapshot.map((snapshot) => snapshot.conversation).distinct();
  Stream<FollowUpQueueState?> get viewedFollowUps =>
      viewedSnapshot.map((snapshot) => snapshot.followUps).distinct();

  void viewSession(AgentSessionId id) {
    if (_viewed.isClosed ||
        id == viewedSessionId && _viewed.value is AgentAvailable) {
      return;
    }
    _observeSelection(
      id == primaryAgentSessionId ? _primarySnapshot : _agents.observe(id),
    );
  }

  void _observeSelection(ValueStream<AgentSnapshot> source) {
    unawaited(_observation?.cancel());
    final initial = source.value;
    final openId = _primarySnapshot.value.openId;
    final id = initial.agentId;
    if (initial.openId != openId) {
      _viewed.add(AgentUnavailable(openId: openId, agentId: id));
      return;
    }
    if (!identical(initial, _viewed.value)) _viewed.add(initial);
    if (initial is AgentUnavailable) return;
    _observation = source
        .skip(1)
        .where((value) => value.openId == openId && value.agentId == id)
        .takeWhileInclusive((value) => value is AgentAvailable)
        .listen(_viewed.add);
  }

  Stream<ChatContextStats?> get viewedStats =>
      viewedSessionStream.switchMap(_agents.contextStats);

  ChatContextStats? statsFor(AgentSessionId id) => _agents.statsFor(id);

  Stream<ConversationState> get conversationStream => _primarySnapshot
      .map((value) => value.conversation)
      .whereNotNull()
      .distinct();

  Stream<ComposerDraft?> get drafts => _primarySnapshot
      .map((value) => value.draft)
      .distinct((previous, next) => previous?.id == next?.id);
  ComposerDraft? get draft => _primarySnapshot.value.draft;
  List<RewindTarget> get rewindTargets => _agents.rewindTargets;
  Future<bool> discardDraft(String id) => _agents.discardDraft(id);

  /// Fires once per palette request to rewind; the surface takes the pick
  /// from there.
  Stream<void> get rewindRequests => _rewindRequestController.stream;

  /// How hard the model thinks on the next turn, as it changes: one of
  /// [reasoningModes], reset to the model's own default whenever a fresh
  /// runtime takes over.
  ValueStream<String> get reasoningMode => _reasoningMode.stream;

  /// The reasoning modes the connected model offers, `auto` first.
  List<String> get reasoningModes => switch (_providers.status) {
    ProviderStatusReady(:final reasoningModes) => reasoningModes,
    _ => const [ProviderStatusReady.reasoningAuto],
  };

  /// Whether the model offers more than one way to think.
  bool get canCycleReasoning => reasoningModes.length > 1;

  /// Sets the reasoning mode to [mode] when the model offers it.
  ReasoningChange setReasoning(String mode) {
    if (!reasoningModes.contains(mode)) return ReasoningNotOffered(mode);
    _reasoningMode.add(mode);
    return ReasoningSet(mode);
  }

  /// Steps the reasoning mode to the next one the model offers, wrapping.
  void cycleReasoning() {
    final modes = reasoningModes;
    if (modes.length <= 1) return;
    final current = modes.indexOf(_reasoningMode.value);
    setReasoning(modes[(current + 1) % modes.length]);
  }

  /// The subagent roster for the zone bar. Replays the current roster to the
  /// subscriber before live updates so a late subscriber isn't left empty.
  Stream<List<SubagentSummary>> get subagentSummariesStream async* {
    yield _agents.subagents;
    yield* _agents.subagentsStream;
  }

  List<SubagentSummary> get subagents => _agents.subagents;

  // ── State ─────────────────────────────────────────────────

  /// Whether the inspector shows the literal input the model received for a
  /// row rather than the whole record of it, as it flips.
  ValueStream<bool> get debugView => _debugView.stream;

  /// True while the primary has follow-ups waiting, which an interrupt would
  /// deliver now.
  bool get hasQueuedFollowUps => !_primary.followUps.isEmpty;

  /// The PRIMARY's conversation state — drives turn-lifecycle transitions.
  ConversationState get conversationState =>
      _primarySnapshot.value.conversation!;

  /// The PRIMARY's turn failure (drives `FailedState`).
  TurnFailure? get failure => _primary.failure;

  /// True when a message can be queued right now.
  bool get canSubmit => _runnable;

  /// True when the conversation can be compacted right now.
  bool get canCompact =>
      _runnable &&
      _primary.conversationPhase == ConversationPhase.idle &&
      _primary.transcript.hasFoldableHistory;

  bool get _runnable =>
      _lifecycle.available && _modelReady && _primary.canRunTurns;

  /// True when the history may be cut back to an earlier user message right
  /// now.
  bool get canRewind =>
      _lifecycle.available && _historySwapGate(rewind: true) is Available;

  // ── Commands: lifecycle ──────────────────────────────────

  /// Every saved conversation, as the picker sees them.
  Future<List<ConversationSummary>> conversations() => _agents.conversations();

  Future<void> beginShutdown() => _lifecycle.beginShutdown();

  Future<LoadConversationResult> load(String id) async =>
      await replacement?.load(_agents.openId, id) ??
      const ConversationSuperseded();

  /// Re-seeds the loaded model card, says what happened, and flags a change
  /// of working directory so the history and the tools are not silently at
  /// odds.
  void announceLoaded() {
    final card = _readyModelCard();
    if (card != null) _primary.recordModelChange(card);
    _primary.addNotice(ChatStrings.conversationLoaded);
    final from = _primary.transcript.workingDirectory;
    final to = _agents.workingDirectory;
    if (from != to) {
      _primary.addNotice(ChatStrings.workingDirectoryChanged(from, to));
    }
  }

  Future<RewindResult> rewindTo(
    RewindTarget target, {
    RewindConfirmation? confirmed,
  }) async {
    if (!canRewind) return const RewindUnavailable();
    return _agents.rewindTo(target, confirmed: confirmed);
  }

  Future<RuntimeBinding> get binding => _lifecycle.binding;

  void _attachIfReady(ProviderStatus status) {
    if (status is ProviderStatusReady) {
      _lifecycle.select(status, _resolveSystemPrompt(status));
    }
  }

  String _resolveSystemPrompt(ProviderStatusReady status) =>
      _config.resolve(_configKeys.systemPrompt.global) +
      _dynamicSystemPrompt +
      status.identity;

  ValueStream<ToolDefinitions> get availableTools => _agents.availableTools;

  @override
  ToolDefinitions get definitions => primaryAgentToolDefinitions;

  @override
  Future<Job> respond(
    ToolCallInvocation invocation,
    ToolDispatch dispatch,
  ) async {
    if (!_agents.allowsTool(invocation)) {
      return Job.failed('Agent tool unavailable.');
    }
    return switch (invocation.toolName) {
      viewImageName => _viewImage(invocation, dispatch),
      agentEndName => _endAgent(invocation),
      agentReadName => _readAgent(invocation),
      agentMessageName => _messageAgent(invocation),
      agentWatchName => _watch(invocation),
      agentStartName => _startAgent(invocation),
      _ => Job.failed('Unknown agent tool.'),
    };
  }

  Job _watch(ToolCallInvocation invocation) {
    final cancel = invocation.text('cancel');
    final key = invocation.text('event');
    final target = invocation.text('target');
    final event = WatchEvent.values.where((e) => e.key == key).firstOrNull;
    final WatchResult result;
    if (cancel.isNotEmpty && key.isEmpty && target.isEmpty) {
      result = _agents.cancelWatch(from: invocation.agentId, id: cancel);
    } else if (cancel.isEmpty && target.isNotEmpty && event != null) {
      result = _agents.watch(
        from: invocation.agentId,
        caller: invocation.identity,
        target: target,
        event: event,
      );
    } else {
      return Job.failed('Supply event and target, or cancel with a watch ID.');
    }
    return switch (result) {
      WatchRegistered(:final id) => Job.done('Watching. ID $id'),
      WatchSatisfied(:final summary) => Job.done(summary),
      WatchCancelled() => Job.done('Watch cancelled. The work continues.'),
      WatchUnknown() when cancel.isNotEmpty => Job.failed(
        'Unknown or expired watch ID.',
      ),
      WatchUnknown() => Job.failed(
        'Unknown or expired reference. Use agent_read and copy the ID '
        'inside brackets for the target.',
      ),
      WatchStale() => Job.failed('Stale reference. Read again.'),
      WatchDenied() => Job.failed('Watch unavailable for this agent or event.'),
    };
  }

  final ToolWorkerPool _workers;
  final _imageSlots = ResultSlots(2);
  final WorkspacePaths _workspacePaths;
  final SandboxRepository _sandboxes;

  Future<Job> _viewImage(
    ToolCallInvocation invocation,
    ToolDispatch dispatch,
  ) async {
    final path = invocation.arguments['path'];
    if (path is! String || path.isEmpty || path.contains('\x00')) {
      return Job.failed('Expected a local image path.');
    }
    final target = _workspacePaths.targetOf(path);
    final call = invocation.withPath(target);
    return _workers.run(
      Future.value(ToolWorkReady(ToolWorkRequest(call))),
      beforeRun: () => _prepareRead(call),
      dispatch: dispatch,
      lane: target,
      staging: _imageSlots,
    );
  }

  Future<ToolWorkStart> _prepareRead(ToolCallInvocation call) async =>
      switch (await _sandboxes.confine()) {
        Confined(:final sandbox) => ToolWorkReady(
          ToolWorkRequest(call, sandbox: sandbox),
        ),
        Unconfined() => ToolWorkReady(ToolWorkRequest(call)),
        ConfinementRefused(:final reason) => ToolWorkRefused(reason),
      };

  Future<Job> _startAgent(ToolCallInvocation invocation) async {
    final prompt = invocation.text('prompt');
    if (prompt.isEmpty) {
      return Job.failed('$agentStartName requires a non-empty "prompt".');
    }
    return switch (AgentName.parse(invocation.text('name'))) {
      AgentNameRejected(:final reason) => Job.failed(reason),
      AgentNameAccepted(:final name) => switch (await _agents.startSubagent(
        parent: invocation.agentId,
        id: invocation.callId,
        name: name,
        prompt: prompt,
      )) {
        SubagentStarted(:final assignmentId) => Job.done(
          'Started agent $name. Target $assignmentId. '
          'A message arrives when it finishes. '
          'Read the result with $agentReadName using this target.',
        ),
        SubagentRejected(:final reason) => Job.failed(reason),
      },
    };
  }

  AgentAddress? _target(ToolCallInvocation invocation) =>
      _agents.resolveAgent(invocation.identity, invocation.text('target'));

  static const _expired =
      'Unknown or expired target. Use agent_message lookup again.';

  Future<Job> _endAgent(ToolCallInvocation invocation) async {
    final address = _target(invocation);
    if (address == null) return Job.failed(_expired);
    return switch (await _agents.endSubagent(
      address.target,
      caller: invocation.identity,
    )) {
      AgentStopping() => Job.done(
        'Ending agent ${address.name}. A message follows once it has stopped.',
      ),
      AgentNotRunning() => Job.failed('Agent ${address.name} is not running.'),
    };
  }

  Future<Job> _messageAgent(ToolCallInvocation invocation) async {
    final action = invocation.text('action');
    if (action == 'lookup') {
      final parsed = AgentName.parse(invocation.text('name'));
      if (parsed case AgentNameRejected(:final reason)) {
        return Job.failed(reason);
      }
      final name = (parsed as AgentNameAccepted).name;
      final address = _agents.lookupAgent(invocation.identity, name);
      if (address == null) return Job.failed('No permitted agent named $name.');
      final wake = address.wake;
      return Job.done(
        wake == null
            ? '$name target ${address.target}'
            : '$name assignment ${address.target}. Wake target $wake.',
      );
    }
    final text = invocation.text('text');
    if (text.isEmpty) {
      return Job.failed('$agentMessageName requires a non-empty "text".');
    }
    if (action == 'wake') {
      final result = await _agents.wakeSubagent(
        caller: invocation.identity,
        target: invocation.text('target'),
        prompt: text,
      );
      return switch (result) {
        SubagentStarted(:final assignmentId) => Job.done(
          'Started assignment. Target $assignmentId.',
        ),
        SubagentRejected(:final reason) => Job.failed(reason),
      };
    }
    if (action != 'send') return Job.failed('Choose lookup, send or wake.');
    final address = _target(invocation);
    if (address == null) return Job.failed(_expired);
    final name = address.name;
    if (address.target == invocation.agentId) {
      return Job.failed('An agent cannot message itself.');
    }
    return switch (await _agents.send(
      from: invocation.agentId,
      to: address.target,
      body: TextBody(text),
    )) {
      Sent(notice: ReplyNotice.turnEnded) => Job.done(
        'Sent to $name. You will be notified when the turn handling '
        'this message ends. No separate watch needed.',
      ),
      Sent() => Job.done('Sent to $name.'),
      NoSuchAgent() => Job.failed(_expired),
      AgentSettled() => Job.failed('Agent $name is no longer running.'),
    };
  }

  Future<Job> _readAgent(ToolCallInvocation invocation) async {
    final address = _target(invocation);
    if (address == null) return Job.failed(_expired);
    final name = address.name;
    final id = address.target;
    final target = invocation.text('target');
    final after = invocation.arguments['after'];
    if (after != null && after is! String) {
      return Job.failed('Expected a cursor string.');
    }
    final read = await _agents.readSubagent(
      from: invocation.agentId,
      id: id,
      wholeTranscript: invocation.arguments['include'] == agentTranscriptView,
      maxChars: invocation.maxOutputChars - _readTrailerChars,
      after: after as String?,
    );

    return switch (read) {
      SubagentReadBusy(activity: final activity?) =>
        activity.length <= invocation.maxOutputChars
            ? Job.done(activity)
            : Job.failed('Too much active work for this read.'),
      SubagentReadBusy() => Job.done(
        'Agent $name is still running; wait for its message.',
      ),
      SubagentReadUnknown() => Job.failed(
        'Agent $name left nothing to read.',
      ),
      SubagentReadPage(
        :final text,
        :final next,
        :final remaining,
        activity: final activity?,
      ) =>
        Job.done(
          next == null
              ? '$text\n\n$activity'
              : '$text\n\n$activity\n[$remaining more. Cursor: $next]',
        ),
      SubagentReadPage(:final text, :final next, :final remaining) => Job.done(
        next == null
            ? text
            : '$text\n\n[$remaining more — '
                  '$agentReadName(target: "$target", after: "$next")]',
      ),
      SubagentReadEnd() when after != null => Job.done('Fully read.'),
      SubagentReadEnd() => Job.done('Agent $name produced nothing.'),
      SubagentReadCursorLost() => Job.failed(
        'Unknown cursor. Read again without "after" to start over.',
      ),
      SubagentReadBlockTooWide(:final chars) => Job.failed(
        'The next block is $chars characters, over the '
        '${invocation.maxOutputChars} this call may return.',
      ),
    };
  }

  // ── Commands: conversation mutations ─────────────────────

  void addSystemMessage(String text) => _primary.addNotice(text);

  /// What the agent [id] is called, or null when no agent here has that id.
  AgentName? nameOf(AgentSessionId id) => _agents.nameOf(id);

  /// Stop a running subagent; its parent hears it stopped by message.
  Future<AgentStopResult> endSubagent(String assignmentId) =>
      _agents.endSubagent(assignmentId);

  /// Stop every subagent [parent] started that is still running.
  Future<AgentStopResult> endSubagentsOf(AgentSessionId parent) =>
      _agents.endSubagentsOf(parent);

  /// Whether [parent] has a subagent still at work.
  bool hasRunningSubagents(AgentSessionId parent) =>
      _agents.hasRunningSubagents(parent);

  /// Drop settled subagents from the roster to reclaim zone-bar space, once
  /// none are still running.
  void clearSettledSubagents() => unawaited(_agents.clearSettledSubagents());

  Future<LoadConversationResult> clear() async =>
      await replacement?.clear(_agents.openId) ??
      const ConversationSuperseded();

  ModelSnapshot? _readyModelCard() {
    final status = _providers.status;
    return status is ProviderStatusReady ? status.card : null;
  }

  // ── Commands: turn execution ─────────────────────────────

  Stream<TurnEvent> get turnEvents => _primary.turnEvents;

  String get conversationId => _primary.transcript.conversationId;

  Iterable<TranscriptEntry> get history => _primary.transcript.entries
      .whereType<MessageEntry>()
      .map((message) => message.entry);

  Stream<SessionTurnEvent> get sequencedEvents => _agents.sequencedEvents;

  Stream<void> get promptSaveFailures => _agents.pendingSaves
      .where((pending) => pending.affects(primaryAgentSessionId))
      .map((_) {});

  void cancelPrompt(int sequence) => _agents.cancelPrompt(sequence);

  PromptResult prompt(String message) {
    final status = _providers.status;
    if (status is! ProviderStatusReady || !_runnable) {
      return const PromptRejected();
    }
    return _agents.prompt(
      message,
      _turnOptions(status, reasoningMode: _reasoningMode.value),
    );
  }

  Future<bool> submit({
    required String message,
    required AgentSessionId to,
    String? draftId,
  }) {
    final status = _providers.status;
    if (status is! ProviderStatusReady || !_runnable) {
      return Future.value(false);
    }
    if (to != primaryAgentSessionId) {
      return Future.value(_agents.submitTo(to, message));
    }
    return _agents.submit(
      message,
      _turnOptions(status, reasoningMode: _reasoningMode.value),
      draftId: draftId,
    );
  }

  SessionCapabilities capabilitiesOf(AgentSessionId id) =>
      _agents.capabilitiesOf(id);

  bool canCompose(AgentSessionId id) =>
      _runnable && capabilitiesOf(id).canSubmit;

  bool hasQueuedFollowUpsFor(AgentSessionId id) =>
      !(_agents.observe(id).value.followUps?.isEmpty ?? true);

  void cancelTurn(AgentSessionId id) => _agents.cancelTurn(id);

  Future<InterruptionResult> interruptTurn(AgentSessionId id) {
    final session = _agents.sessionFor(id);
    if (capabilitiesOf(id).canInterrupt && session != null) {
      return session.interrupt();
    }
    return Future.value(
      const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.agentNotRunning,
      ),
    );
  }

  /// Cut the primary's running step short so what is queued goes in now.
  Future<InterruptionResult> interrupt() => _primary.interrupt();

  /// Hand session [id]'s queued draft back for editing.
  String? takeDraft(AgentSessionId id) => _agents.takeDraft(id);

  /// Fold the conversation so far into a summary checkpoint, as its own turn.
  Future<bool> compact() {
    final status = _providers.status;
    if (status is! ProviderStatusReady || !canCompact) {
      return Future.value(false);
    }
    return _primary.beginCompactionTurn(
      _turnOptions(status, reasoningMode: ProviderStatusReady.reasoningAuto),
    );
  }

  /// What the next turn runs under, as configured and provided right now.
  TurnOptions _turnOptions(
    ProviderStatusReady status, {
    required String reasoningMode,
  }) => TurnOptions(
    systemPrompt: _resolveSystemPrompt(status),
    sampling: _sampling,
    reasoningMode: reasoningMode,
    compactionReasoningMode: status.compactionReasoningMode,
  );

  /// The sampling every turn runs under, as configured right now. Anything
  /// left unset is omitted so the model's own defaults apply.
  SamplingOptions get _sampling {
    final keys = _configKeys.sampling;
    return SamplingOptions(
      seed: _config.resolve(keys.seed.global),
      temperature: _chosen(keys.temperature),
      topP: _chosen(keys.topP),
      penaltyFreq: _chosen(keys.frequencyPenalty),
      penaltyPresent: _chosen(keys.presencePenalty),
    );
  }

  double? _chosen(ConfigKey<double> key) {
    final resolved = _config.inspect(key.global);
    return resolved.isDefault ? null : resolved.value;
  }

  void cancel() => _primary.cancel();

  /// Flip the inspector between the model's own input and the whole record.
  void toggleDebugView() => _debugView.add(!_debugView.value);

  // ── Palette commands ─────────────────────────────────────

  bool _interruptible(AgentSnapshot value) =>
      value.conversation is TurnInProgress &&
      capabilitiesOf(value.agentId).canInterrupt;

  bool get _modelReady => _providers.status is ProviderStatusReady;

  Stream<Availability> _turnInFlightAvailability() => viewedSnapshot
      .map(_interruptible)
      .distinct()
      .map(
        (running) =>
            running ? const Available() : const Unavailable('no turn running'),
      );

  /// Availability that follows the provider's readiness.
  Stream<Availability> _modelReadyAvailability() => gatedAvailability<Object?>(
    () => null,
    _providers.statusStream,
    (_) =>
        _modelReady ? const Available() : const Unavailable('no model loaded'),
  );

  Stream<Availability> _compactAvailability() =>
      conversationStream.map((_) => _compactGate());

  Stream<Availability> _historySwapAvailability({bool rewind = false}) =>
      Rx.merge<Object?>([
        conversationStream,
        _agents.modelSwitchAvailability.skip(1),
      ]).map((_) => _historySwapGate(rewind: rewind));

  /// Whether the primary's history may be swapped out right now, for a saved
  /// conversation or for a prefix of itself.
  Availability _historySwapGate({bool rewind = false}) {
    if (rewind && !capabilitiesOf(viewedSessionId).canRewind) {
      return const Unavailable('select the primary conversation to rewind');
    }
    if (!_modelReady || !_primary.canRunTurns) {
      return const Unavailable('no model loaded');
    }
    if (_primary.conversationPhase != ConversationPhase.idle) {
      return const Unavailable('turn in progress');
    }
    if (rewind && draft != null) {
      return const Unavailable('submit or discard the current draft first');
    }
    if (!rewind && _agents.hasOutstandingWork) {
      return const Unavailable('subagents still running');
    }
    return const Available();
  }

  Availability _compactGate() {
    if (!_modelReady || !_primary.canRunTurns) {
      return const Unavailable('no model loaded');
    }
    if (_primary.conversationPhase != ConversationPhase.idle) {
      return const Unavailable('turn in progress');
    }
    if (!_primary.transcript.hasFoldableHistory) {
      return const Unavailable('nothing to compact');
    }
    return const Available();
  }

  Future<CommandResult> _stopInvoke(Answers answers) async {
    if (!_interruptible(_viewed.value)) {
      return const CommandRejected('no turn running');
    }
    cancelTurn(viewedSessionId);
    return const CommandRan();
  }

  ParamKey<bool> get _clearAllKey => ParamKey('clearAllExcept.$conversationId');

  Param? _clearAllFlow(Answers soFar) => soFar.maybe(_clearAllKey) == null
      ? ConfirmParam(
          key: _clearAllKey,
          label: 'Delete all other chats, images and tool output forever?',
          danger: true,
        )
      : null;

  Future<CommandResult> _clearAllInvoke(Answers answers) async {
    if (answers.maybe(_clearAllKey) != true) {
      return const CommandRejected(
        'Confirm before deleting other conversations.',
      );
    }
    return switch (await _agents.clearOtherConversations()) {
      ConversationsCleared() => const CommandRan(),
      ClearConversationsFailed(:final reason) => CommandRejected(
        'Could not clear all other conversations: $reason',
      ),
    };
  }

  Param? _clearFlow(Answers soFar) => soFar.maybe(_clearConfirmKey) == null
      ? const ConfirmParam(
          key: _clearConfirmKey,
          label: 'Clear the conversation?',
          danger: true,
        )
      : null;

  Future<CommandResult> _clearInvoke(Answers answers) async {
    if (!_modelReady) return const CommandRejected('no model loaded');
    return await clear() is ConversationLoaded
        ? const CommandRan()
        : const CommandRejected('could not start a new conversation');
  }

  Stream<Availability> _effortAvailability() => gatedAvailability<Object?>(
    () => null,
    _providers.statusStream,
    (_) {
      if (!_modelReady) return const Unavailable('no model loaded');
      if (!canCycleReasoning) {
        return const Unavailable('the model has one way to think');
      }
      return const Available();
    },
  );

  Param? _effortFlow(Answers soFar) => soFar.maybe(_effortKey) == null
      ? ChoiceParam<String>.fixed(
          key: _effortKey,
          label: 'Reasoning effort',
          options: [
            for (final mode in reasoningModes)
              Option(
                value: mode,
                label: mode,
                detail: _effortDetail(mode),
              ),
          ],
        )
      : null;

  /// What sets [mode] apart in the picker: the one in use, and what `auto`
  /// comes to when the provider says.
  String? _effortDetail(String mode) {
    final notes = [
      if (mode == _reasoningMode.value) 'current',
      if (mode == ProviderStatusReady.reasoningAuto)
        if (_providers.status case ProviderStatusReady(
          defaultEffortLabel: final effort?,
        ))
          'the provider picks $effort',
    ];
    return notes.isEmpty ? null : notes.join(' · ');
  }

  Future<CommandResult> _effortInvoke(Answers answers) async {
    return switch (setReasoning(answers.get(_effortKey))) {
      ReasoningSet() => const CommandRan(),
      ReasoningNotOffered(:final mode) => CommandRejected(
        'the model no longer offers $mode',
      ),
    };
  }

  Param? _loadFlow(Answers soFar) {
    if (soFar.maybe(_conversationKey) != null) return null;
    final picker = ConversationPicker(
      summaries: conversations(),
      paths: _paths,
      currentConversationId: _primary.transcript.conversationId,
    );
    return ChoiceParam<String>.searchable(
      key: _conversationKey,
      label: 'Conversation',
      search: picker.search,
    );
  }

  Future<CommandResult> _loadInvoke(Answers answers) async {
    if (_historySwapGate() case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    return switch (await load(answers.get(_conversationKey))) {
      ConversationLoaded() => const CommandRan(),
      ConversationSuperseded() => const CommandRejected(
        'the session changed before the conversation could load',
      ),
      ConversationBusy() => const CommandRejected('conversation is in use'),
      InvalidConversationId() || ConversationUnreadable() =>
        const CommandRejected('conversation could not be read'),
      ConversationNotFound() => const CommandRejected(
        'conversation no longer exists',
      ),
    };
  }

  Future<CommandResult> _rewindInvoke(Answers answers) async {
    if (_historySwapGate(rewind: true) case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    _rewindRequestController.add(null);
    return const CommandRan();
  }

  Future<CommandResult> _discardInvoke(Answers answers) async {
    final held = draft;
    if (held == null || !await discardDraft(held.id)) {
      return const CommandRejected('draft no longer available');
    }
    return const CommandRan();
  }

  Future<CommandResult> _retrySaveInvoke(Answers answers) async =>
      await _agents.retrySave()
      ? const CommandRan()
      : const CommandRejected('could not save changes');

  Future<CommandResult> _compactInvoke(Answers answers) async {
    if (_compactGate() case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    return await compact()
        ? const CommandRan()
        : const CommandRejected('compaction did not start');
  }

  /// The palette row says when the inspector is on the model's input.
  Stream<CommandStatus?> _debugViewStatus() =>
      debugView.map(_debugViewRowStatus);

  Future<CommandResult> _debugViewInvoke(Answers answers) async {
    toggleDebugView();
    return const CommandRan();
  }

  /// Releases resources owned by this use case. The upstream
  /// [ProviderRepository] and [AgentRepository] are owned by the
  /// bootstrap layer and are NOT disposed here.
  Future<void> dispose() async {
    await beginShutdown();
    await _navigation?.cancel();
    await _providerStatusSub.cancel();
    await _lifecycle.dispose();
    await _voice?.dispose();
    await _approvalSub?.cancel();
    await _resumeSub.cancel();
    await _compactionSub.cancel();
    await _toolCharsSub.cancel();
    await _observation?.cancel();
    await _viewed.close();
    await _rewindRequestController.close();
    await _reasoningMode.close();
    await _debugView.close();
  }
}

CommandStatus? _debugViewRowStatus(bool on) =>
    on ? const CommandStatus([PaneSpan('● debug view', PaneTone.info)]) : null;

/// Room a read page holds back for the trailer naming its next cursor.
const int _readTrailerChars = 128;

extension on ToolCallInvocation {
  /// The string argument [name], trimmed, or empty when absent.
  String text(String name) => switch (arguments[name]) {
    final String value => value.trim(),
    _ => '',
  };
}

@model
final class _LiveApproval implements LiveApproval {
  const _LiveApproval(this._approvals, this._request);
  final ValueStream<ApprovalRequest?> _approvals;
  final ApprovalRequest _request;

  @override
  String get id => _request.id;

  @override
  ToolCallIdentity get identity => _request.identity;

  @override
  bool get current => identical(_approvals.valueOrNull, _request);
}
