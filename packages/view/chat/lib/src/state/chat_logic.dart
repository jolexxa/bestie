import 'dart:async';

import 'package:agent_repository/agent_repository.dart' show FollowUpQueueState;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_data.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart';
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:bestie_chat_view/src/state/models/chat_phase.dart';
import 'package:bestie_chat_view/src/state/models/escape_stop.dart';
import 'package:bestie_chat_view/src/state/models/write_access_choice.dart';
import 'package:bestie_chat_view/src/state/selection/selection.dart';
import 'package:bestie_chat_view/src/state/subagent_zone/subagent_zone.dart';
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
    on<EnterSubagentZone>(_onEnterSubagentZone);
    on<ExitSubagentZone>(_onExitSubagentZone);
    on<MoveSubagentUp>(_onMoveSubagentUp);
    on<MoveSubagentDown>(_onMoveSubagentDown);
    on<StopHighlightedSubagent>(_onStopHighlightedSubagent);
    on<SelectSubagentRow>(_onSelectSubagentRow);
    on<SubagentsChanged>(_onSubagentsChanged);
    on<SourceChanged>(_onSourceChanged);
    on<ToggleDebugView>(_onToggleDebugView);
    on<InitializeSandbox>(_onInitializeSandbox);
    on<WriteAccessRequestChanged>(_onWriteAccessRequestChanged);
    on<AnswerWriteAccess>(_onAnswerWriteAccess);
    on<ToggleWriteAccessChoice>(_onToggleWriteAccessChoice);
    on<ConfirmWriteAccess>(_onConfirmWriteAccess);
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
    if (useCase.takeDraft(viewedSessionId) case final text?) {
      output(DraftRecalled(text));
    }
    return toSelf();
  }

  /// Whose timeline is on screen: the primary, or a selected subagent.
  AgentSessionId get viewedSessionId => useCase.viewedSessionId;

  /// What the viewed agent is called, which its own rows are labelled with.
  AgentName get viewedName =>
      useCase.nameOf(viewedSessionId) ?? primaryAgentName;

  /// The viewed session's conversation, which rendering follows.
  ConversationState get viewed =>
      useCase.conversationStateOf(viewedSessionId) ?? useCase.conversationState;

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
      useCase.followUpsStateOf(viewedSessionId) ?? FollowUpQueueState.empty;

  // ── Subagent zone (pseudo-focus) ──────────────────────

  SubagentZoneLogic get _zone => get<SubagentZoneLogic>();

  /// The subagent roster shown in the zone bar.
  List<SubagentSummary> get subagents => _zone.value.subagents;

  /// True while pseudo-focus is in the subagent zone.
  bool get zoneActive => _zone.value.active;

  /// Highlighted zone row: `0` is Primary, `1..N` address `subagents[i-1]`.
  int get highlightedSubagentIndex => _zone.value.highlightedIndex;

  /// True while the zone highlight sits on a subagent rather than Primary.
  bool get zoneHighlightsSubagent => _zone.value.selectedSubagentId != null;

  /// True while the agent at hand is read-only — any agent but the primary.
  /// The input is hidden/disabled as a read-only cue.
  bool get readonly => viewedSessionId != primaryAgentSessionId;

  /// Where the sandbox stands.
  SandboxReadiness get sandboxReadiness => sandboxUseCase.readiness.value;

  /// The agent's ask for write access awaiting the user.
  WriteAccessRequest? get pendingWriteAccess =>
      sandboxUseCase.pendingWriteAccess.value;

  /// Which answer to [pendingWriteAccess] keyboard focus rests on.
  WriteAccessChoice get writeAccessChoice => data.writeAccessChoice;

  /// What the composer slot shows.
  ComposerMode get composer {
    if (rewinding) return const RewindingComposer();
    final asked = pendingWriteAccess;
    if (asked != null) return WriteAccessPrompt(asked);
    if (readonly) return const ReadOnlyComposer();
    if (sandboxReadiness is! SandboxReady) return SandboxGate(sandboxReadiness);
    return const Composing();
  }

  // ── Rewind ────────────────────────────────────────────

  /// True while the user is picking an earlier message to cut back to.
  bool get rewinding => false;

  /// True when the history could be cut back right now.
  bool get canRewind => useCase.canRewind;

  /// Timeline indices of the messages a rewind may cut back to: the prompt
  /// that opened each turn.
  List<int> get rewindTargetIndices => [
    for (final turn in timeline.turns) ?turn.promptIndex,
  ];

  // ── Local state ───────────────────────────────────────

  /// True while the next turn is set to think at an explicit effort.
  bool get isReasoningActive => switch (useCase.reasoningMode.value) {
    ProviderStatusReady.reasoningAuto ||
    ProviderStatusReady.reasoningOff => false,
    _ => true,
  };

  /// The background jobs the agent [id] is running.
  List<JobRunningInBackground> backgroundJobsOf(AgentSessionId id) =>
      tools.backgroundJobs.value[id] ?? const [];

  /// What a bare Escape stops for the viewed agent.
  EscapeStop get escapeStop {
    if (backgroundJobsOf(viewedSessionId).isNotEmpty) return const StopsJobs();
    if (useCase.hasRunningSubagents(viewedSessionId)) {
      return const StopsSubagents();
    }
    return const PassesEscape();
  }

  void _stopForEscape() => switch (escapeStop) {
    StopsJobs() => tools.stopJobsOf(viewedSessionId),
    StopsSubagents() => useCase.endSubagentsOf(viewedSessionId),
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

  Transition _onInitializeSandbox(InitializeSandbox _) {
    unawaited(sandboxUseCase.initialize());
    return toSelf();
  }

  Transition _onWriteAccessRequestChanged(WriteAccessRequestChanged _) {
    data.writeAccessChoice = WriteAccessChoice.deny;
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onAnswerWriteAccess(AnswerWriteAccess input) {
    _answerWriteAccess(allow: input.allow);
    return toSelf();
  }

  Transition _onToggleWriteAccessChoice(ToggleWriteAccessChoice _) {
    data.writeAccessChoice = data.writeAccessChoice.other;
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onConfirmWriteAccess(ConfirmWriteAccess _) {
    _answerWriteAccess(allow: writeAccessChoice.allows);
    return toSelf();
  }

  void _answerWriteAccess({required bool allow}) {
    final asked = pendingWriteAccess;
    if (asked != null) {
      sandboxUseCase.answerWriteAccess(asked.id, allow: allow);
    }
  }

  /// A click on the selected row, with the inspector already showing what
  /// it opens, is a request to toggle the workspace instead.
  Transition _onSelectTimelineItem(SelectTimelineItem input) {
    final index = input.itemIndex;
    if (index == selectionPosition.itemIndex && inspector.isOpenedBy(index)) {
      output(const SelectionRepeated());
      return toSelf();
    }
    _select(index);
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

  // ── Subagent zone handlers ────────────────────────────

  /// Point the render surface at [id], re-clamp the timeline cursor to the new
  /// shape, and repaint.
  Transition _switchViewTo(AgentSessionId id) {
    useCase.viewSession(id);
    _inspector.input(const ResetInspector());
    _observeTimelineShape();
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onEnterSubagentZone(EnterSubagentZone _) {
    if (subagents.isEmpty) return toSelf();
    _zone.input(const EnterZone());
    return _switchViewTo(_zone.value.selectedSessionId);
  }

  Transition _onExitSubagentZone(ExitSubagentZone _) {
    _zone.input(const ExitZone());
    return _switchViewTo(primaryAgentSessionId);
  }

  Transition _onMoveSubagentUp(MoveSubagentUp _) {
    if (!zoneActive) return toSelf();
    _zone.input(const ZoneMoveUp());
    return _switchViewTo(_zone.value.selectedSessionId);
  }

  Transition _onMoveSubagentDown(MoveSubagentDown _) {
    if (!zoneActive) return toSelf();
    _zone.input(const ZoneMoveDown());
    return _switchViewTo(_zone.value.selectedSessionId);
  }

  Transition _onStopHighlightedSubagent(StopHighlightedSubagent _) {
    final id = _zone.value.selectedSubagentId;
    if (id != null) useCase.endSubagent(id);
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onSelectSubagentRow(SelectSubagentRow input) {
    _zone.input(ZoneSelectRow(input.index));
    return _switchViewTo(_zone.value.selectedSessionId);
  }

  /// Repaints for a roster tick, and switches the view only when the tick
  /// moved the highlight off the agent shown.
  Transition _onSubagentsChanged(SubagentsChanged input) {
    _zone.input(ZoneRosterChanged(input.subagents));
    final selected = _zone.value.selectedSessionId;
    if (selected != viewedSessionId) return _switchViewTo(selected);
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

/// Shared handling for states that let the whole conversation be swapped
/// out. Asking for a clear only reaches the use case; the view-side reset
/// waits for the use case to announce the replacement, so a swap started
/// elsewhere (the palette, say) resets the surface the same way.
base mixin ConversationSwitching on ChatState {
  Transition onClear(Clear _) {
    useCase.clear();
    return toSelf();
  }

  /// A replaced history is the primary's, so the view returns there.
  Transition onConversationReplaced(ConversationReplaced input) {
    _zone.input(const ExitZone());
    useCase.viewSession(primaryAgentSessionId);
    _selection.input(const ResetSelection());
    _inspector.input(const ResetInspector());
    output(const StateUpdated());
    output(ConversationSwitched(input.replacement));
    return to<ReadyState>();
  }

  /// A bare Escape stops what [escapeStop] says, and arms the rewind chord;
  /// a second one inside [escapeChordWindow] completes it.
  Transition onEscapePressed(EscapePressed _) {
    _stopForEscape();
    if (!_escapeChordCompletes()) return toSelf();
    return onEnterRewind(const EnterRewind());
  }

  /// Enter rewind on the primary with the cursor on the latest user message.
  /// Refused while a subagent is viewed, while the history can't be swapped,
  /// or with nothing to rewind to.
  Transition onEnterRewind(EnterRewind _) {
    if (readonly || !useCase.canRewind) return toSelf();
    final targets = rewindTargetIndices;
    if (targets.isEmpty) return toSelf();
    if (zoneActive) _zone.input(const ExitZone());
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
  Transition _onConversationStateChanged(ConversationStateChanged _) {
    _repaintConversation();
    return useCase.conversationState is TurnInProgress
        ? to<TurnActiveState>()
        : toSelf();
  }
}

@model
final class ReadyState extends InitializedChatState with ConversationSwitching {
  ReadyState() {
    on<Clear>(onClear);
    on<ConversationReplaced>(onConversationReplaced);
    on<EscapePressed>(onEscapePressed);
    on<EnterRewind>(onEnterRewind);

    on<Cancel>((_) {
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

    on<Submit>((submitInput) {
      if (submitInput.message.isEmpty) return toSelf();
      // Gate synchronously so we don't transition to an active turn that
      // never starts. The repo also rejects internally as a backstop.
      if (!useCase.canSubmit) return toSelf();

      async(useCase.submit(message: submitInput.message, to: viewedSessionId));

      // Sending is the natural moment to reclaim the zone bar: if every
      // subagent has settled, drop them (their reports live on as chat stubs).
      useCase.clearSettledSubagents();

      output(const MessageAccepted());
      _observeTimelineShape();
      _followTail();
      _inspector.input(const ShowSubmittedTurn());
      output(CursorMoved(_selection.value.position));
      return to<TurnActiveState>();
    });

    on<ProviderStatusChanged>(_stayWhileProviderReady);
  }
}

/// The user is picking an earlier message of their own to cut the history
/// back to. The cut itself lands as a replaced conversation, which is what
/// carries this state back to [ReadyState].
@model
final class RewindingState extends InitializedChatState
    with ConversationSwitching {
  RewindingState() {
    on<Clear>(onClear);
    on<ConversationReplaced>(onConversationReplaced);
    on<RewindMoveUp>((_) => _step(toward: -1));
    on<RewindMoveDown>((_) => _step(toward: 1));
    on<ConfirmRewind>((_) => _confirm(effectiveSelectedIndex));
    on<CancelRewind>(_onCancel);
    on<ProviderStatusChanged>(_stayWhileProviderReady);
    onExit(() => data.cursorBeforeRewind = null);
  }

  @override
  bool get rewinding => true;

  @override
  ChatPhase get phase => ChatPhase.rewinding;

  /// A click confirms the clicked message instead of merely selecting it.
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
    _select(next);
    output(CursorMoved(_selection.value.position));
    output(const StateUpdated());
    return toSelf();
  }

  Transition _confirm(int index) {
    final timeline = this.timeline;
    if (index < 0 || index >= timeline.length) return toSelf();
    if (!timeline.opensTurn(index)) return toSelf();
    useCase.rewindTo(timeline.items[index].id);
    return toSelf();
  }

  Transition _onCancel(CancelRewind _) {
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
    onEnter(() => _sawTurn = false);
    onExit(() => data.escapeArmedAt = null);

    on<Submit>((submitInput) {
      if (submitInput.message.isEmpty || !useCase.canSubmit) return toSelf();
      async(useCase.submit(message: submitInput.message, to: viewedSessionId));
      output(const MessageAccepted());
      _observeTimelineShape();
      _inspector.input(const ShowSubmittedTurn());
      output(const StateUpdated());
      return toSelf();
    });

    // With follow-ups waiting, the first Escape interrupts so they go in now
    // and a second one soon after cancels; with none waiting, one cancels.
    on<Cancel>((_) {
      if (useCase.hasQueuedFollowUps && !_escapeChordCompletes()) {
        async(useCase.interrupt());
      } else {
        data.escapeArmedAt = null;
        useCase.cancel();
      }
      return toSelf();
    });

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

  /// The conversation stream delivers asynchronously — an Idle emitted
  /// before the turn began can land after this state is entered. Judges by
  /// the repository's current state, and never settles before the turn has
  /// actually been observed in flight.
  @override
  Transition _onConversationStateChanged(ConversationStateChanged _) {
    _observeTimelineShape();
    final state = useCase.conversationState;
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

    on<Clear>(onClear);
    on<ConversationReplaced>(onConversationReplaced);
    on<EscapePressed>(onEscapePressed);
    on<EnterRewind>(onEnterRewind);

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
    set(chatData ?? ChatData());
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
    set(SubagentZoneLogic());
    set(InspectorLogic());
  }

  StreamSubscription<ProviderStatus>? _providerSub;
  StreamSubscription<ConversationState>? _conversationSub;
  StreamSubscription<ConversationReplacement>? _replacementSub;
  StreamSubscription<void>? _rewindRequestSub;
  StreamSubscription<String>? _reasoningModeSub;
  StreamSubscription<List<SubagentSummary>>? _subagentsSub;
  StreamSubscription<void>? _backgroundJobsSub;
  StreamSubscription<bool>? _debugViewSub;
  StreamSubscription<AgentSessionId>? _viewedSessionSub;
  StreamSubscription<ConversationState>? _viewedSub;
  StreamSubscription<FollowUpQueueState>? _followUpsSub;
  StreamSubscription<SandboxReadiness>? _sandboxSub;
  StreamSubscription<WriteAccessRequest?>? _writeAccessSub;
  LogicBlockBinding<SelectionState>? _selectionBinding;
  LogicBlockBinding<SubagentZoneState>? _zoneBinding;
  LogicBlockBinding<InspectorState>? _inspectorBinding;

  @override
  void onStart() {
    final selectionLogic = get<SelectionLogic>();
    _selectionBinding = selectionLogic.bind()
      ..onOutput<PositionChanged>(
        (output) => input(SelectionPositionChanged(output.position)),
      );
    selectionLogic.start();

    final zoneLogic = get<SubagentZoneLogic>();
    _zoneBinding = zoneLogic.bind();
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
    _conversationSub = useCase.conversationStream.listen(
      (state) => input(ConversationStateChanged(state)),
    );
    _replacementSub = useCase.conversationReplacements.listen(
      (replacement) => input(ConversationReplaced(replacement)),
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
    _viewedSessionSub = useCase.viewedSessionStream.listen(_watchViewed);
    final toolsUseCase = get<ToolsUseCase>();
    _backgroundJobsSub = toolsUseCase.backgroundJobs.listen(
      (_) => input(const SourceChanged()),
    );
    final sandboxUseCase = get<SandboxUseCase>();
    _sandboxSub = sandboxUseCase.readiness.listen(
      (_) => input(const SourceChanged()),
    );
    _writeAccessSub = sandboxUseCase.pendingWriteAccess.listen(
      (_) => input(const WriteAccessRequestChanged()),
    );
  }

  /// Follows session [id]'s conversation and queue.
  void _watchViewed(AgentSessionId id) {
    final useCase = get<AgentsUseCase>();
    unawaited(_viewedSub?.cancel());
    unawaited(_followUpsSub?.cancel());
    _viewedSub = useCase
        .conversationStreamOf(id)
        .listen((_) => input(const SourceChanged()));
    _followUpsSub = useCase
        .followUpsOf(id)
        .listen((_) => input(const SourceChanged()));
  }

  @override
  void onStop() {
    unawaited(_sandboxSub?.cancel());
    _sandboxSub = null;
    unawaited(_writeAccessSub?.cancel());
    _writeAccessSub = null;
    unawaited(_providerSub?.cancel());
    unawaited(_conversationSub?.cancel());
    unawaited(_replacementSub?.cancel());
    unawaited(_rewindRequestSub?.cancel());
    unawaited(_reasoningModeSub?.cancel());
    unawaited(_subagentsSub?.cancel());
    unawaited(_backgroundJobsSub?.cancel());
    _backgroundJobsSub = null;
    unawaited(_debugViewSub?.cancel());
    _debugViewSub = null;
    unawaited(_viewedSessionSub?.cancel());
    _viewedSessionSub = null;
    unawaited(_viewedSub?.cancel());
    _viewedSub = null;
    unawaited(_followUpsSub?.cancel());
    _followUpsSub = null;
    _providerSub = null;
    _conversationSub = null;
    _replacementSub = null;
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
    get<SubagentZoneLogic>().stop();
    get<InspectorLogic>().stop();
  }

  @override
  Transition getInitialState() => to<UninitializedState>();
}
