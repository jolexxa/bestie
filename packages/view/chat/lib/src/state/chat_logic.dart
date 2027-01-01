import 'dart:async';

import 'package:agent_repository/agent_repository.dart'
    show RewindConfirmation, RewindTarget, Rewound;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_data.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart';
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_chat_view/src/state/models/chat_phase.dart';
import 'package:bestie_chat_view/src/state/models/escape_stop.dart';
import 'package:bestie_chat_view/src/state/selection/selection.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart' hide useCase;
import 'package:logic_blocks/logic_blocks.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

/// How quickly a second Escape has to follow the first to complete a chord.
const Duration escapeChordWindow = Duration(milliseconds: 500);

/// Base state for the chat logic block.
///
/// Exposes blackboard data via getters so the UI can consume these states
/// directly. Provider state is delegated to [ProviderUseCase], conversation
/// state is delegated to the current agent session.
@model
sealed class ChatState extends StateLogic<ChatState> {
  ChatState() {
    on<SelectTimelineItem>(_onSelectTimelineItem);
    on<RevealTimelineItem>(_onRevealTimelineItem);
    on<PageTimeline>(_onPageTimeline);
    on<SelectionPositionChanged>(_onSelectionPositionChanged);
    on<MoveInspectorCursor>((input) => _drive(MoveCursor(input.delta)));
    on<PlaceInspectorCursor>((input) => _drive(PlaceCursor(input.card)));
    on<ActivateInspectorCard>((_) => _drive(const Activate()));
    on<ClimbInspector>((_) => _drive(const Back()));
    on<ResumeInspectorFollowing>((_) => _drive(const ResumeFollowing()));
    on<FollowLiveTurn>((_) => _drive(const GoLive()));
    on<EnterAgentsZone>((_) => _driveZone(const EnterZone()));
    on<ZoneUp>((_) => _driveZone(const ZoneMoveUp()));
    on<ZoneDown>((_) => _driveZone(const ZoneMoveDown()));
    on<ZoneIntoJobs>((_) => _driveZone(const ZoneOpenJobs()));
    on<ZoneBackToAgents>((_) => _driveZone(const ZoneCloseJobs()));
    on<SelectZoneAgent>((input) => _driveZone(ZoneSelectAgent(input.index)));
    on<SelectZoneJob>((input) => _driveZone(ZoneSelectJob(input.index)));
    on<SubagentsChanged>((input) {
      _zone.input(ZoneRosterChanged(input.subagents));
      output(
        DraftsRetained({
          primaryAgentSessionId,
          for (final participant in input.subagents)
            if (participant.status == VoiceStatus.active) participant.id,
        }),
      );
      return _syncViewedSession();
    });
    on<ViewedSessionChanged>(_onViewedSessionChanged);
    on<DraftChanged>((input) {
      if (input.draft?.id == data.draft?.id) return toSelf();
      final revision = data.submittedDraftRevision;
      data
        ..draft = input.draft
        ..submittedDraftRevision = null;
      output(DraftSelected(input.draft, submittedRevision: revision));
      output(const StateUpdated());
      return toSelf();
    });
    on<SubmissionResolved>(_onSubmissionResolved);
    on<ZoneJobsUpdated>((input) => _driveZone(ZoneJobsChanged(input.jobs)));
    on<ZoneStop>(_onZoneStop);
    on<DismissVoice>((input) {
      if (zone.agents.any(
        (agent) => agent.id == input.id && agent.dismissible,
      )) {
        async(useCase.dismissVoice(input.id));
      }
      return toSelf();
    });
    on<ZoneAgentHighlighted>((input) => _switchViewTo(input.id));
    on<ZoneJobHighlighted>((input) => _drive(ShowJob(input.job.callId)));
    on<ZoneJobReleased>(_onZoneJobReleased);
    on<SourceChanged>(_onSourceChanged);
    on<ToggleDebugView>(_onToggleDebugView);
    on<ApprovalRequestChanged>(_onApprovalRequestChanged);
    on<AnswerApproval>(_onAnswerApproval);
    on<ToggleApprovalChoice>(_onToggleApprovalChoice);
    on<ConfirmApproval>(_onConfirmApproval);
    on<ConversationStateChanged>(_onConversationStateChanged);
    on<RecallDraft>(_onRecallDraft);
  }

  ChatData get data => get<ChatData>();
  AgentsUseCase get useCase => get<AgentsUseCase>();
  ProviderUseCase get provider => get<ProviderUseCase>();
  ToolsUseCase get tools => get<ToolsUseCase>();
  SandboxUseCase get sandboxUseCase => get<SandboxUseCase>();

  /// Whether this Escape completes a chord with the one armed before it,
  /// arming a new chord otherwise.
  bool _escapeChordCompletes() {
    final now = clock.now();
    final armedAt = data.escapeArmedAt;
    final completes =
        armedAt != null && now.difference(armedAt) <= escapeChordWindow;
    data.escapeArmedAt = completes ? null : now;
    return completes;
  }

  Transition _onRecallDraft(RecallDraft _) {
    final id = viewedSessionId;
    if (readonly) return toSelf();
    if (useCase.takeDraft(id) case final text?) {
      output(DraftRecalled(id, text));
    }
    return toSelf();
  }

  Transition _submit(Submit request) {
    final id = viewedSessionId;
    if (request.message.trim().isEmpty || readonly || !useCase.canSubmit) {
      return toSelf();
    }
    if (request.draftId != null) {
      if (data.draft?.id != request.draftId ||
          data.submittedDraftRevision != null) {
        return toSelf();
      }
      data.submittedDraftRevision = request.revision;
    }
    async(
      useCase.submit(
        message: request.message,
        to: id,
        draftId: request.draftId,
      ),
    ).input(
      (accepted) => SubmissionResolved(
        id,
        request.revision,
        accepted: accepted,
        draftId: request.draftId,
      ),
    );
    return toSelf();
  }

  Transition _onSubmissionResolved(SubmissionResolved result) {
    if (!result.accepted) {
      if (result.draftId != null && result.draftId == data.draft?.id) {
        data.submittedDraftRevision = null;
      }
      return toSelf();
    }
    // The committed selection retires a rewind draft in either event order.
    if (result.draftId == null) {
      output(MessageAccepted(result.id, result.revision));
    }
    if (result.id != viewedSessionId || rewinding) return toSelf();
    if (result.id == primaryAgentSessionId && this is ReadyState) {
      useCase.clearSettledSubagents();
    }
    _observeTimelineShape();
    _followTail();
    _inspector.input(const ShowSubmittedTurn());
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return toSelf();
  }

  Transition _cancelViewed(Cancel _) {
    final id = viewedSessionId;
    if (!capabilities.canInterrupt) return toSelf();
    if (!followUps.isEmpty && !_escapeChordCompletes()) {
      async(useCase.interruptTurn(id));
    } else {
      data.escapeArmedAt = null;
      useCase.cancelTurn(id);
    }
    return toSelf();
  }

  /// Whose timeline is on screen: the primary, or a selected subagent.
  AgentSessionId get viewedSessionId => data.viewed.agentId;

  /// What the viewed agent is called, which its own rows are labelled with.
  AgentName get viewedName =>
      useCase.nameOf(viewedSessionId) ?? primaryAgentName;

  /// The viewed session's conversation, which rendering follows.
  ConversationState get viewed =>
      data.viewed.conversation ??
      const ConversationIdle(
        timeline: ConversationTimeline.empty,
        conversationPhase: ConversationPhase.idle,
      );

  /// The viewed rows with their turns and runs.
  ConversationTimeline get timeline => viewed.timeline;

  List<TimelineItem> get timelineItems => timeline.items;

  /// One-line snippet of the in-flight turn's latest reasoning block, if any.
  String? get reasoningSnippet => switch (viewed) {
    TurnInProgress(:final reasoningSnippet) => reasoningSnippet,
    ConversationIdle() => null,
  };

  /// What the viewed session has waiting for the model.
  FollowUpQueueState get followUps =>
      data.viewed.followUps ?? FollowUpQueueState.empty;

  // ── Agents zone ───────────────────────────────────

  AgentsZoneLogic get _zone => get<AgentsZoneLogic>();

  /// The agents and their jobs above the input, and where focus is in them.
  AgentsZoneState get zone => _zone.value;

  SessionCapabilities get capabilities => data.viewed is AgentUnavailable
      ? SessionCapabilities.observer
      : useCase.capabilitiesOf(viewedSessionId);

  bool get readonly => !capabilities.canSubmit;

  String get placeholder {
    if (capabilities == SessionCapabilities.primary) return 'Message bestie…';
    final voice = useCase.voiceState;
    if (voice.id == viewedSessionId && voice.partial.isNotEmpty) {
      return voice.partial;
    }
    return 'Message $viewedName…';
  }

  /// Session setup is shown only alongside the primary conversation.
  SandboxReadiness? get sandboxSetup => !capabilities.showsSandbox || rewinding
      ? null
      : sandboxUseCase.readiness.value;

  /// The agent's permission request awaiting the user.
  ApprovalRequest? get pendingApproval => data.pendingApproval;

  /// Which answer to [pendingApproval] keyboard focus rests on.
  ApprovalChoice get approvalChoice => data.approvalChoice;

  /// What the composer slot shows.
  ComposerMode get composer {
    final asked = pendingApproval;
    if (asked != null) return ApprovalPrompt(asked);
    if (readonly) return const ReadOnlyComposer();
    return const Composing();
  }

  // ── Rewind ────────────────────────────────────────────

  /// True while the user is picking an earlier message to cut back to.
  bool get rewinding => false;

  /// True when the history could be cut back right now.
  bool get canRewind => capabilities.canRewind && useCase.canRewind;

  /// Timeline indices of the messages a rewind may cut back to: the prompt
  /// that opened each turn.
  ComposerDraft? get draft => data.draft;

  List<int> get rewindTargetIndices {
    final ids = {for (final target in useCase.rewindTargets) target.entryId};
    return [
      for (final turn in timeline.turns)
        if (turn.promptIndex case final index?)
          if (ids.contains(timeline.items[index].id)) index,
    ];
  }

  // ── Local state ───────────────────────────────────────

  /// True while the next turn is set to think at an explicit effort.
  bool get isReasoningActive => switch (useCase.reasoningMode.value) {
    ProviderStatusReady.reasoningAuto ||
    ProviderStatusReady.reasoningOff => false,
    _ => true,
  };

  /// What a bare Escape stops for the viewed agent.
  EscapeStop get escapeStop {
    if (zone.jobsOf(viewedSessionId).isNotEmpty) return const StopsJobs();
    if (useCase.hasRunningSubagents(viewedSessionId)) {
      return const StopsSubagents();
    }
    return const PassesEscape();
  }

  void _stopForEscape() => switch (escapeStop) {
    StopsJobs() => tools.stopJobsOf(viewedSessionId),
    StopsSubagents() => unawaited(useCase.endSubagentsOf(viewedSessionId)),
    PassesEscape() => null,
  };

  /// True while the details pane shows the model's own input rather than the
  /// whole record.
  bool get debugView => useCase.debugView.value;

  bool get loading => false;
  String? get error => null;

  /// True while the agent at hand is mid-turn.
  bool get generating => viewed is TurnInProgress;

  /// True while the primary's turn lifecycle is active.
  bool get isPrimaryTurnActive => false;

  /// The phase the agent at hand presents as.
  ChatPhase get phase => _phaseOf(viewed);

  SelectionLogic get _selection => get<SelectionLogic>();

  /// Concrete position of the selection cursor. Always real, never a
  /// sentinel — `SelectionLogic`'s state machine guarantees it via
  /// `TimelineShapeChanged` initialization in the `Unobserved` state.
  SelectionPosition get selectionPosition => _selection.value.position;

  /// Item-level index of the selected slot.
  int get effectiveSelectedIndex => selectionPosition.itemIndex;

  List<int> get _childCounts => [
    for (final i in timelineItems) i.childSelectionCount,
  ];

  /// The currently-selected timeline item (message row OR compaction
  /// marker). Null when the timeline is empty.
  TimelineItem? get selectedTimelineItem {
    final items = timelineItems;
    if (items.isEmpty) return null;
    return items[effectiveSelectedIndex];
  }

  InspectorLogic get _inspector => get<InspectorLogic>();

  /// What the inspector shows: a turn's thread, one row, or nothing.
  InspectorState get inspector => _inspector.value;

  // ── Shared handlers ───────────────────────────────────

  Transition _onSourceChanged(SourceChanged _) {
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onApprovalRequestChanged(ApprovalRequestChanged input) {
    data
      ..pendingApproval = input.request
      ..approvalChoice = ApprovalChoice.deny;
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onAnswerApproval(AnswerApproval input) {
    _answerApproval(input.id, allow: input.allow);
    return toSelf();
  }

  Transition _onToggleApprovalChoice(ToggleApprovalChoice _) {
    data.approvalChoice = data.approvalChoice.other;
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onConfirmApproval(ConfirmApproval input) {
    _answerApproval(input.id, allow: approvalChoice.allows);
    return toSelf();
  }

  void _answerApproval(String id, {required bool allow}) {
    final asked = pendingApproval;
    if (asked != null && asked.id == id) {
      sandboxUseCase.answerApproval(asked.id, allow: allow);
    }
  }

  Transition _onSelectTimelineItem(SelectTimelineItem input) {
    final index = input.itemIndex;
    if (index != selectionPosition.itemIndex || !inspector.isOpenedBy(index)) {
      _select(index);
    }
    output(const ItemClicked());
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onRevealTimelineItem(RevealTimelineItem input) =>
      _reveal(input.itemIndex);

  /// Lands the cursor where the view offers, or scrolls a page when it
  /// offers nothing.
  Transition _onPageTimeline(PageTimeline input) => switch (input.landing) {
    final landing? => _reveal(landing),
    null => _scrollPage(up: input.up),
  };

  Transition _reveal(int itemIndex) {
    _select(itemIndex);
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return toSelf();
  }

  Transition _scrollPage({required bool up}) {
    output(TimelinePageScrolled(up: up));
    return toSelf();
  }

  /// A deliberate pick: the cursor lands on the row and the inspector shows
  /// what it opens.
  void _select(int itemIndex) {
    _selection.input(SelectItem(itemIndex));
    _inspector.input(ShowSelection(_selection.value.position.itemIndex));
  }

  /// The user drove the inspector; the key is the input's own type, so the
  /// inspector sees a concrete input, never the sealed base.
  Transition _drive<TInput extends InspectorInput>(TInput input) {
    _inspector.input(input);
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onSelectionPositionChanged(SelectionPositionChanged input) {
    output(CursorMoved(input.position));
    output(const StateUpdated());
    return toSelf();
  }

  // ── Agents zone handlers ──────────────────────────

  /// The zone takes [input]; the key is the input's own type, so the zone
  /// sees a concrete input, never the sealed base.
  Transition _driveZone<TInput extends AgentsZoneInput>(TInput input) {
    _zone.input(input);
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onViewedSessionChanged(ViewedSessionChanged input) {
    final previous = data.viewed;
    final snapshot = input.snapshot;
    if (snapshot.openId != previous.openId) return toSelf();
    data.viewed = snapshot;
    if (snapshot.agentId == previous.agentId &&
        snapshot is AgentAvailable &&
        !identical(previous, snapshot)) {
      if (snapshot.conversation != previous.conversation) {
        _observeTimelineShape();
      }
      output(const StateUpdated());
      return toSelf();
    }
    if (snapshot.agentId != previous.agentId || snapshot is AgentUnavailable) {
      _resetSelection();
    }
    if (capabilities == SessionCapabilities.participant) {
      output(const ComposerFocusRequested());
    }
    return _syncViewedSession();
  }

  Transition _syncViewedSession() {
    final id = viewedSessionId;
    if (zone.highlightedAgent.id != id &&
        zone.agents.any((agent) => agent.id == id)) {
      _zone.input(ZoneShowSession(id));
    }
    output(const StateUpdated());
    if (rewinding && !capabilities.canRewind) return to<ReadyState>();
    return toSelf();
  }

  void _resetSelection() {
    data.escapeArmedAt = null;
    _selection.input(const ResetSelection());
    _inspector.input(const ResetInspector());
    _observeTimelineShape();
  }

  /// A roster update can queue a fallback highlight before a newer selection
  /// takes effect. Only the current highlight may move the view.
  Transition _switchViewTo(AgentSessionId id) {
    if (id != zone.highlightedAgent.id) return toSelf();
    if (id != viewedSessionId) useCase.viewSession(id);
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onZoneStop(ZoneStop _) {
    switch (zone.escape) {
      case StopsSubagent(:final id):
        unawaited(useCase.endSubagent(id));
      case StopsJob(:final job):
        tools.stopJob(job);
      case NothingToStop():
        break;
    }
    output(const StateUpdated());
    return toSelf();
  }

  /// The job leaves the details pane to whatever the chat's cursor is on.
  Transition _onZoneJobReleased(ZoneJobReleased _) {
    if (inspector is JobSubjectState) {
      _inspector.input(ShowSelection(selectionPosition.itemIndex));
    }
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onToggleDebugView(ToggleDebugView _) {
    useCase.toggleDebugView();
    return toSelf();
  }

  /// Repaints the conversation, which changes even while no turn can run,
  /// as when a model loads.
  Transition _onConversationStateChanged(ConversationStateChanged _) {
    _repaintConversation();
    return toSelf();
  }

  void _repaintConversation() {
    _observeTimelineShape();
    output(const StateUpdated());
  }

  /// A ready provider changes nothing; anything else routes away.
  Transition _stayWhileProviderReady(ProviderStatusChanged input) {
    final status = input.status;
    if (status is ProviderStatusReady) return toSelf();
    return _routeStatus(status);
  }

  /// Notify the selection and the inspector that the timeline changed shape.
  void _observeTimelineShape() {
    _selection.input(TimelineShapeChanged(_childCounts));
    _inspector.input(TimelineReshaped(timeline));
  }

  /// Snap the selection cursor back onto the live tail.
  void _followTail() {
    _selection.input(const FollowTail());
  }

  // ── Shared provider status routing ────────────────────

  /// Common routing applied by chat states that don't specially handle the
  /// ready phase. `InitializingState` moves on to ready in its own handler.
  Transition _routeStatus(ProviderStatus status) {
    return switch (status) {
      ProviderStatusReady() => to<InitializingState>(),
      ProviderStatusConnecting() => to<ConnectingState>(),
      ProviderStatusUnconfigured() => _fail(ChatStrings.providerUnconfigured),
      ProviderStatusFailed(:final failure) => _fail(failure.message),
    };
  }

  /// Routes failure to the chat-level `FailedState`. Adds a system
  /// message so the user sees what went wrong.
  Transition _fail(String error) {
    useCase.addSystemMessage(error);
    return to<FailedState>();
  }
}

// ── States ────────────────────────────────────────────────

/// Initial state — waits for the provider to come up.
@model
final class UninitializedState extends ChatState {
  UninitializedState() {
    on<Start>((_) => _routeStatus(provider.status));

    on<ProviderStatusChanged>((input) => _routeStatus(input.status));
  }

  @override
  ChatPhase get phase => ChatPhase.idle;
}

@model
final class InitializingState extends ChatState {
  InitializingState() {
    // If the provider is already ready when we enter, re-inject its status so
    // the handler below moves on immediately.
    onEnter(() {
      final status = provider.status;
      if (status is ProviderStatusReady) {
        input(ProviderStatusChanged(status));
      }
    });

    on<ProviderStatusChanged>((input) {
      return switch (input.status) {
        ProviderStatusReady() => to<ReadyState>(),
        ProviderStatusConnecting() => _refreshAndStay(),
        ProviderStatusUnconfigured() => _fail(
          ChatStrings.providerUnconfigured,
        ),
        ProviderStatusFailed(:final failure) => _fail(failure.message),
      };
    });
  }

  Transition _refreshAndStay() {
    output(const StateUpdated());
    return toSelf();
  }

  @override
  bool get loading => true;

  @override
  ChatPhase get phase => ChatPhase.loading;
}

base mixin ConversationSwitching on ChatState {
  Transition onClear(Clear _) {
    async(useCase.clear());
    return toSelf();
  }

  Timer? _pendingStop;

  void listenForConversationSwitches() {
    on<Clear>(onClear);
    on<EscapePressed>(onEscapePressed);
    on<EnterRewind>(onEnterRewind);
    onExit(() {
      _pendingStop?.cancel();
      data.escapeArmedAt = null;
    });
  }

  /// Give a second Escape a chance to enter rewind before stopping work.
  Transition onEscapePressed(EscapePressed _) {
    if (!canRewind || rewindTargetIndices.isEmpty) {
      _stopForEscape();
      return toSelf();
    }
    _pendingStop?.cancel();
    if (_escapeChordCompletes()) return onEnterRewind(const EnterRewind());
    final stop = escapeStop;
    if (stop is! PassesEscape) {
      _pendingStop = Timer(escapeChordWindow, () {
        if (data.escapeArmedAt != null && escapeStop == stop) _stopForEscape();
      });
    }
    return toSelf();
  }

  /// Enter rewind on the primary with the cursor on the latest user message.
  /// Refused while a subagent is viewed, while the history can't be swapped,
  /// or with nothing to rewind to.
  Transition onEnterRewind(EnterRewind _) {
    if (!canRewind) return toSelf();
    final targets = rewindTargetIndices;
    if (targets.isEmpty) return toSelf();
    _zone.input(const ExitZone());
    data.cursorBeforeRewind = selectionPosition;
    _select(targets.last);
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return to<RewindingState>();
  }
}

/// Intermediate base for states where the primary session is guaranteed
/// attached.
@model
sealed class InitializedChatState extends ChatState {
  /// A turn can start unsolicited — a subagent report delivered back to the
  /// primary. Ride it to completion like a submitted turn.
  @override
  Transition _onConversationStateChanged(ConversationStateChanged input) {
    _repaintConversation();
    return input.conversationState is TurnInProgress
        ? to<TurnActiveState>()
        : toSelf();
  }
}

@model
final class ReadyState extends InitializedChatState with ConversationSwitching {
  ReadyState() {
    listenForConversationSwitches();

    on<Cancel>((input) {
      if (generating && capabilities.canInterrupt) return _cancelViewed(input);
      _stopForEscape();
      return toSelf();
    });

    onEnter(() {
      // First time chat becomes interactive — observe the current
      // timeline so the cursor lands on the tail (latest message)
      // instead of staying at the (0, 0) origin.
      _observeTimelineShape();
      output(const StateUpdated());
    });

    on<Submit>(_submit);

    on<ProviderStatusChanged>(_stayWhileProviderReady);
  }
}

@model
final class RewindingState extends InitializedChatState
    with ConversationSwitching {
  RewindingState() {
    on<Clear>(onClear);
    on<RewindMoveUp>((_) => _step(toward: -1));
    on<RewindMoveDown>((_) => _step(toward: 1));
    on<ConfirmRewind>(
      (_) => _confirm(effectiveSelectedIndex, composer.confirmation),
    );
    on<CancelRewind>(_onCancel);
    on<RewindResolved>(_resolved);
    on<ProviderStatusChanged>(_stayWhileProviderReady);
    onExit(() {
      _pending = null;
      data.cursorBeforeRewind = null;
      composer = const RewindingComposer();
    });
  }

  @override
  bool get rewinding => true;

  @override
  ChatPhase get phase => ChatPhase.rewinding;

  @override
  RewindingComposer composer = const RewindingComposer();

  @override
  Transition _onSelectTimelineItem(SelectTimelineItem input) =>
      _confirm(input.itemIndex);

  /// A page key hops between the messages a rewind can cut back to, as the
  /// arrows do.
  @override
  Transition _onPageTimeline(PageTimeline input) =>
      _step(toward: input.up ? -1 : 1);

  /// Hop to the nearest user message above (`-1`) or below (`1`) the cursor.
  Transition _step({required int toward}) {
    final current = effectiveSelectedIndex;
    final targets = rewindTargetIndices;
    final next = toward < 0
        ? targets.where((index) => index < current).lastOrNull
        : targets.where((index) => index > current).firstOrNull;
    if (next == null) return toSelf();
    return _pick(next);
  }

  Transition _pick(int index, [RewindConfirmation? warning]) {
    if (_pending != null) return toSelf();
    composer = RewindingComposer(warning);
    _select(index);
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return toSelf();
  }

  RewindTarget? _pending;

  Transition _confirm(int index, [RewindConfirmation? confirmed]) {
    if (_pending != null) return toSelf();
    if (!capabilities.canRewind) return to<ReadyState>();
    if (index < 0 || index >= timeline.length || !timeline.opensTurn(index)) {
      return toSelf();
    }
    final id = timeline.items[index].id;
    final target =
        confirmed?.target ??
        useCase.rewindTargets
            .where((target) => target.entryId == id)
            .firstOrNull;
    if (target == null) return to<ReadyState>();
    _pending = target;
    async(useCase.rewindTo(target, confirmed: confirmed)).input(
      (result) => RewindResolved(target, result),
    );
    return toSelf();
  }

  Transition _resolved(RewindResolved input) {
    if (!identical(input.target, _pending)) return toSelf();
    _pending = null;
    if (input.result case final RewindConfirmation warning) {
      final index = timeline.items.indexWhere(
        (item) => item.id == input.target.entryId,
      );
      return index < 0 ? to<ReadyState>() : _pick(index, warning);
    }
    if (input.result is Rewound) {
      _selection.input(const ResetSelection());
      _inspector.input(const ResetInspector());
      _followTail();
    } else {
      output(const TurnErrorLog('Could not rewind this message.'));
    }
    output(const StateUpdated());
    return to<ReadyState>();
  }

  Transition _onCancel(CancelRewind _) {
    if (_pending != null) return toSelf();
    final previous = data.cursorBeforeRewind;
    if (previous != null) _select(previous.itemIndex);
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return to<ReadyState>();
  }
}

/// The provider is connecting: loading its model, or coming back after its
/// configuration changed.
@model
final class ConnectingState extends ChatState {
  ConnectingState() {
    // If the provider already advanced past connecting before this state was
    // entered, route immediately.
    onEnter(() {
      final status = provider.status;
      if (status is! ProviderStatusConnecting) {
        input(ProviderStatusChanged(status));
      }
    });

    on<ProviderStatusChanged>((input) {
      final status = input.status;
      if (status is ProviderStatusConnecting) return toSelf();
      return _routeStatus(status);
    });
  }

  @override
  bool get loading => true;

  @override
  ChatPhase get phase => ChatPhase.reloading;
}

@model
final class TurnActiveState extends InitializedChatState {
  TurnActiveState() {
    onEnter(() => _sawTurn = true);
    onExit(() => data.escapeArmedAt = null);

    on<Submit>(_submit);
    on<Cancel>(_cancelViewed);

    on<Dispose>((_) {
      useCase.cancel();
      return toSelf();
    });

    on<ProviderStatusChanged>((input) {
      final status = input.status;
      if (status is ProviderStatusReady) return toSelf();
      useCase.cancel();
      return _routeStatus(status);
    });
  }

  var _sawTurn = false;

  @override
  Transition _onConversationStateChanged(ConversationStateChanged input) {
    _observeTimelineShape();
    final state = input.conversationState;
    if (state is TurnInProgress) {
      _sawTurn = true;
      return _updateAndStay();
    }
    if (state case ConversationIdle(:final failure?)) {
      return _onError(failure);
    }
    if (!_sawTurn) return _updateAndStay();
    return _onComplete();
  }

  Transition _updateAndStay() {
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onComplete() {
    output(const StateUpdated());
    return to<ReadyState>();
  }

  Transition _onError(TurnFailure failure) {
    output(TurnErrorLog(failure.summary));
    return to<FailedState>();
  }

  @override
  bool get isPrimaryTurnActive => true;
}

/// The phase a session's conversation state presents as.
ChatPhase _phaseOf(ConversationState state) => switch (state) {
  ConversationIdle() => ChatPhase.idle,
  TurnInProgress(:final activity) => switch (activity) {
    TurnActivity.thinking => ChatPhase.reasoning,
    TurnActivity.responding => ChatPhase.responding,
    TurnActivity.draftingToolCall => ChatPhase.draftingTool,
    TurnActivity.executingTools => ChatPhase.executingTool,
    TurnActivity.compacting => ChatPhase.compacting,
  },
};

@model
final class FailedState extends ChatState with ConversationSwitching {
  FailedState() {
    onEnter(_observeTimelineShape);

    listenForConversationSwitches();

    on<ProviderStatusChanged>((input) {
      final status = input.status;
      if (status is ProviderStatusFailed ||
          status is ProviderStatusUnconfigured) {
        output(const StateUpdated());
        return toSelf();
      }
      return _routeStatus(status);
    });

    on<Submit>((submitInput) {
      if (submitInput.message.isEmpty) return toSelf();
      if (provider.status is! ProviderStatusReady) return toSelf();
      // The provider is healthy — this was a turn-level error. Re-fire
      // Submit into ReadyState so the user can retry without losing
      // history.
      input(submitInput);
      return to<ReadyState>();
    });
  }

  @override
  String get error => useCase.failure?.summary ?? 'Unknown error';

  /// Typed turn failure.
  TurnFailure? get failure => useCase.failure;

  @override
  ChatPhase get phase => ChatPhase.error;
}

// ── Logic block ─────────────────────────────────────────

@PartOf(ChatCubit)
final class ChatLogic extends LogicBlock<ChatState> {
  /// [chatData] is injectable for tests. Whichever instance is used, its
  /// reasoning mode is seeded here from the connected model's default.
  ChatLogic({
    required AgentsUseCase useCase,
    required ProviderUseCase providerUseCase,
    required ToolsUseCase toolsUseCase,
    required SandboxUseCase sandboxUseCase,
    ChatData? chatData,
  }) {
    set(
      chatData ??
          ChatData(viewed: useCase.viewedSnapshot.value, draft: useCase.draft),
    );
    set(useCase);
    set(providerUseCase);
    set(toolsUseCase);
    set(sandboxUseCase);
    set(UninitializedState());
    set(InitializingState());
    set(ReadyState());
    set(ConnectingState());
    set(TurnActiveState());
    set(RewindingState());
    set(FailedState());
    set(SelectionLogic());
    set(AgentsZoneLogic());
    set(InspectorLogic());
  }

  StreamSubscription<String>? _voiceSub;
  StreamSubscription<ProviderStatus>? _providerSub;
  StreamSubscription<ConversationState>? _conversationSub;
  StreamSubscription<ComposerDraft?>? _draftSub;
  StreamSubscription<void>? _rewindRequestSub;
  StreamSubscription<String>? _reasoningModeSub;
  StreamSubscription<List<SubagentSummary>>? _subagentsSub;
  StreamSubscription<Map<AgentSessionId, List<JobRunningInBackground>>>?
  _backgroundJobsSub;
  StreamSubscription<bool>? _debugViewSub;
  StreamSubscription<AgentSnapshot>? _viewedSub;
  StreamSubscription<SandboxReadiness>? _sandboxSub;
  StreamSubscription<ApprovalRequest?>? _writeAccessSub;
  LogicBlockBinding<SelectionState>? _selectionBinding;
  LogicBlockBinding<AgentsZoneState>? _zoneBinding;
  LogicBlockBinding<InspectorState>? _inspectorBinding;

  @override
  void onStart() {
    final selectionLogic = get<SelectionLogic>();
    _selectionBinding = selectionLogic.bind()
      ..onOutput<PositionChanged>(
        (output) => input(SelectionPositionChanged(output.position)),
      );
    selectionLogic.start();

    final zoneLogic = get<AgentsZoneLogic>();
    _zoneBinding = zoneLogic.bind()
      ..onOutput<AgentHighlighted>(
        (output) => input(ZoneAgentHighlighted(output.id)),
      )
      ..onOutput<JobHighlighted>(
        (output) => input(ZoneJobHighlighted(output.job)),
      )
      ..onOutput<JobReleased>((_) => input(const ZoneJobReleased()));
    zoneLogic.start();

    final inspectorLogic = get<InspectorLogic>();
    _inspectorBinding = inspectorLogic.bind()
      ..onOutput<JumpRequested>(
        (output) => input(RevealTimelineItem(output.itemIndex)),
      );
    inspectorLogic.start();

    final providerUseCase = get<ProviderUseCase>();
    _providerSub = providerUseCase.statusStream.listen(
      (status) => input(ProviderStatusChanged(status)),
    );
    final useCase = get<AgentsUseCase>();
    _viewedSub = useCase.viewedSnapshot.listen(
      (snapshot) => input(ViewedSessionChanged(snapshot)),
    );
    _conversationSub = useCase.conversationStream
        .distinct((a, b) => a is TurnInProgress && b is TurnInProgress)
        .listen(
          (state) => input(ConversationStateChanged(state)),
        );
    _draftSub = useCase.drafts.listen(
      (draft) => input(DraftChanged(draft)),
    );
    _rewindRequestSub = useCase.rewindRequests.listen(
      (_) => input(const EnterRewind()),
    );
    _reasoningModeSub = useCase.reasoningMode.listen(
      (_) => input(const SourceChanged()),
    );
    _subagentsSub = useCase.subagentSummariesStream.listen(
      (roster) => input(SubagentsChanged(roster)),
    );
    _debugViewSub = useCase.debugView.listen(
      (_) => input(const SourceChanged()),
    );
    _voiceSub = useCase.voiceChanges
        .map((state) => state.partial)
        .distinct()
        .listen((_) => input(const SourceChanged()));
    final toolsUseCase = get<ToolsUseCase>();
    _backgroundJobsSub = toolsUseCase.backgroundJobs.listen(
      (jobs) => input(ZoneJobsUpdated(jobs)),
    );
    final sandboxUseCase = get<SandboxUseCase>();
    _sandboxSub = sandboxUseCase.readiness.listen(
      (_) => input(const SourceChanged()),
    );
    get<ChatData>().pendingApproval = sandboxUseCase.pendingApproval.value;
    _writeAccessSub = sandboxUseCase.pendingApproval.listen(
      (request) => input(ApprovalRequestChanged(request)),
    );
  }

  @override
  void onStop() {
    unawaited(_sandboxSub?.cancel());
    _sandboxSub = null;
    unawaited(_writeAccessSub?.cancel());
    _writeAccessSub = null;
    unawaited(_providerSub?.cancel());
    unawaited(_conversationSub?.cancel());
    unawaited(_draftSub?.cancel());
    unawaited(_rewindRequestSub?.cancel());
    unawaited(_reasoningModeSub?.cancel());
    unawaited(_subagentsSub?.cancel());
    unawaited(_backgroundJobsSub?.cancel());
    _backgroundJobsSub = null;
    unawaited(_debugViewSub?.cancel());
    _debugViewSub = null;
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    unawaited(_viewedSub?.cancel());
    _viewedSub = null;
    _providerSub = null;
    _conversationSub = null;
    _draftSub = null;
    _rewindRequestSub = null;
    _reasoningModeSub = null;
    _subagentsSub = null;
    _selectionBinding?.dispose();
    _selectionBinding = null;
    _zoneBinding?.dispose();
    _zoneBinding = null;
    _inspectorBinding?.dispose();
    _inspectorBinding = null;
    get<SelectionLogic>().stop();
    get<AgentsZoneLogic>().stop();
    get<InspectorLogic>().stop();
  }

  @override
  Transition getInitialState() => to<UninitializedState>();
}
