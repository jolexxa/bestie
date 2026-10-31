import 'package:bestie_chat_view/src/state/inspector/inspector_data.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector_input.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector_output.dart';
import 'package:bestie_chat_view/src/state/inspector/thread_card.dart';
import 'package:bestie_chat_view/src/state/inspector/turn_face.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// The cards a turn shows from [face]: the face's excerpt with the steps
/// after or before it, or the other face's when that one has nothing.
List<ThreadCard> cardsOf(ConversationTurn turn, TurnFace face) {
  final cards = _cardsOf(turn, face);
  return cards.isNotEmpty ? cards : _cardsOf(turn, face.other);
}

List<ThreadCard> _cardsOf(ConversationTurn turn, TurnFace face) =>
    switch (face) {
      TurnFace.prompt => [
        if (turn.promptIndex case final prompt?) PromptExcerptCard(prompt),
        for (final step in turn.stepIndices) StepCard(step),
      ],
      TurnFace.response => [
        for (final step in turn.stepIndices) StepCard(step),
        if (turn.replyIndex case final reply?) ReplyExcerptCard(reply),
      ],
    };

extension on TurnFace {
  TurnFace get other => switch (this) {
    TurnFace.prompt => TurnFace.response,
    TurnFace.response => TurnFace.prompt,
  };
}

// ── Base state ──────────────────────────────────────────────

/// What the inspector shows: nothing, a turn's thread, or one row.
@model
sealed class InspectorState extends StateLogic<InspectorState> {
  InspectorState() {
    on<TimelineReshaped>(_onReshaped);
    on<ShowSelection>((input) => _show(input.itemIndex));
    on<ShowJob>((input) => _showJob(input.callId));
    on<ShowSubmittedTurn>((_) => _showLastTurn());
    on<GoLive>(_onGoLive);
    on<ResetInspector>(_onReset);
  }

  InspectorData get data => get<InspectorData>();

  ConversationTimeline get timeline => data.timeline;

  /// Whether there is a thread to climb back out to.
  bool get canClimb => false;

  /// The row whose inputs the `{ }` tab shows, or null for a thread.
  TimelineItem? get propertiesSource => null;

  /// The row the details pane reads: the item shown, or the message a
  /// thread is read from.
  TimelineItem? get subjectItem => null;

  /// Whether a click on row [itemIndex] would open exactly this.
  bool isOpenedBy(int itemIndex) => false;

  /// Whether a turn is in flight that this is not the thread of.
  bool get offersLiveJump {
    final live = timeline.live;
    return live != null && !showsTurn(live);
  }

  bool showsTurn(ConversationTurn turn) => false;

  /// Whether this is the job view of call [callId].
  bool showsJob(String callId) => false;

  Transition _onReshaped(TimelineReshaped input) {
    data.timeline = input.timeline;
    return _showTail();
  }

  Transition _onGoLive(GoLive _) {
    final live = timeline.live;
    if (live == null) return toSelf();
    return _showTurn(timeline.turns.indexOf(live), TurnFace.prompt);
  }

  Transition _onReset(ResetInspector _) {
    data.reset();
    return _enter<EmptyState>();
  }

  /// Entering the type already shown is an internal transition.
  Transition _enter<T extends InspectorState>() =>
      this is T ? toSelf() : to<T>();

  /// Row [itemIndex] as a subject: a prompt or reply opens its turn from
  /// that face, the last row of a running turn follows that turn, and
  /// anything else is read on its own.
  Transition _show(int itemIndex) {
    if (itemIndex < 0 || itemIndex >= timeline.length) return toSelf();
    final turn = timeline.turnOf(itemIndex);
    final face = switch (turn) {
      ConversationTurn(:final promptIndex) when promptIndex == itemIndex =>
        TurnFace.prompt,
      ConversationTurn(:final replyIndex) when replyIndex == itemIndex =>
        TurnFace.response,
      ConversationTurn(:final running, :final lastIndex)
          when running && lastIndex == itemIndex =>
        TurnFace.prompt,
      _ => null,
    };
    if (turn != null && face != null) {
      return _showTurn(timeline.turns.indexOf(turn), face);
    }
    data.itemIndex = itemIndex;
    return _enter<ItemFromTimelineState>();
  }

  /// Turn [turnIndex] from [face], the cursor on the face's excerpt, or on
  /// the last card while the turn is still going.
  Transition _showTurn(int turnIndex, TurnFace face) {
    final turn = timeline.turns[turnIndex];
    final shown = _cardsOf(turn, face).isEmpty ? face.other : face;
    final cards = cardsOf(turn, shown);
    data
      ..turnIndex = turnIndex
      ..face = shown
      ..cursor = turn.running || shown == TurnFace.response
          ? cards.length - 1
          : 0;
    return _enter<TurnViewState>();
  }

  /// The row of call [callId]'s background job, staying put while the
  /// timeline has none.
  Transition _showJob(String callId) {
    final index = _jobIndexOf(callId);
    if (index == null) return toSelf();
    data
      ..itemIndex = index
      ..jobCallId = callId;
    return _enter<JobSubjectState>();
  }

  Transition _showLastTurn() {
    if (timeline.turns.isEmpty) return toSelf();
    return _showTurn(timeline.turns.length - 1, TurnFace.prompt);
  }

  /// The newest thing to read: the last turn from its reply, or the last
  /// row when no turn has opened.
  Transition _showTail() {
    if (timeline.isEmpty) return _enter<EmptyState>();
    final turns = timeline.turns;
    if (turns.isEmpty) {
      data.itemIndex = timeline.length - 1;
      return _enter<ItemFromTimelineState>();
    }
    final face = turns.last.replyIndex == null
        ? TurnFace.prompt
        : TurnFace.response;
    return _showTurn(turns.length - 1, face);
  }

  /// Where the turn keyed [responseId] now sits, if anywhere.
  int? _turnIndexOf(int responseId) {
    final index = timeline.turns.indexWhere(
      (turn) => turn.responseId == responseId,
    );
    return index < 0 ? null : index;
  }

  /// Where the row of call [callId]'s background job sits, if anywhere.
  int? _jobIndexOf(String callId) {
    final index = timeline.items.indexWhere(
      (item) => item is BackgroundJobTimelineItem && item.job.callId == callId,
    );
    return index < 0 ? null : index;
  }

  /// Where the row [id] now sits, if anywhere.
  int? _itemIndexOf(String id) {
    final index = timeline.items.indexWhere((item) => item.id == id);
    return index < 0 ? null : index;
  }
}

/// A thread the inspector is in: the turn on screen, or the one a drilled
/// item was opened from and climbs back to.
base mixin ThreadState on InspectorState {
  ConversationTurn get turn => timeline.turns[data.turnIndex];

  TurnFace get face => data.face;

  List<ThreadCard> get cards => cardsOf(turn, face);

  int get cursor => data.cursor;

  /// Whether the cursor rides the end of a turn still going.
  bool get following => turn.running && cursor == cards.length - 1;

  /// The row of the face's message, while the turn has one.
  int? get faceMessage => switch (face) {
    TurnFace.prompt => turn.promptIndex,
    TurnFace.response => turn.replyIndex,
  };
}

// ── States ──────────────────────────────────────────────────

/// Nothing to read yet.
@model
final class EmptyState extends InspectorState {}

/// A turn's thread of cards under one of its faces.
@model
final class TurnViewState extends InspectorState with ThreadState {
  TurnViewState() {
    on<MoveCursor>((input) => _placeCursor(data.cursor + input.delta));
    on<PlaceCursor>((input) => _placeCursor(input.card));
    on<ResumeFollowing>((_) => _placeCursor(cards.length - 1));
    on<Activate>(_onActivate);
  }

  /// The face's message, or the last card's row while it has none.
  @override
  TimelineItem get subjectItem =>
      timeline.items[faceMessage ?? cards.last.itemIndex];

  @override
  bool isOpenedBy(int itemIndex) =>
      faceMessage == itemIndex || (following && itemIndex == turn.lastIndex);

  @override
  bool showsTurn(ConversationTurn turn) =>
      turn.responseId == this.turn.responseId;

  Transition _placeCursor(int card) {
    data.cursor = card.clamp(0, cards.length - 1);
    return toSelf();
  }

  Transition _onActivate(Activate _) {
    switch (cards[cursor]) {
      case StepCard(:final itemIndex):
        data.itemIndex = itemIndex;
        return to<DrilledItemState>();
      case PromptExcerptCard(:final itemIndex) ||
          ReplyExcerptCard(:final itemIndex):
        output(JumpRequested(itemIndex));
        return toSelf();
    }
  }

  /// The thread rides along: a cursor on the last card stays last, any
  /// other keeps its place. A turn that opens after the last one, as a
  /// queued message starts it, takes over a view that showed the last.
  @override
  Transition _onReshaped(TimelineReshaped input) {
    final anchor = turn.responseId;
    final wasLast = data.turnIndex == timeline.turns.length - 1;
    final rodeTheEnd = cursor == cards.length - 1;
    data.timeline = input.timeline;
    final index = _turnIndexOf(anchor);
    if (index == null) return _showTail();
    if (wasLast && index < timeline.turns.length - 1) return _showLastTurn();
    data.turnIndex = index;
    return _placeCursor(rodeTheEnd ? cards.length - 1 : cursor);
  }
}

/// One row, read on its own.
@model
sealed class ItemViewState extends InspectorState {
  int get itemIndex => data.itemIndex;

  TimelineItem get item => timeline.items[itemIndex];

  @override
  TimelineItem get propertiesSource => item;

  @override
  TimelineItem get subjectItem => item;

  @override
  bool isOpenedBy(int itemIndex) => itemIndex == this.itemIndex;
}

/// A row picked straight from the chat; nothing to climb back to.
@model
final class ItemFromTimelineState extends ItemViewState {
  @override
  Transition _onReshaped(TimelineReshaped input) {
    final anchor = item.id;
    data.timeline = input.timeline;
    final index = _itemIndexOf(anchor);
    if (index == null) return _showTail();
    data.itemIndex = index;
    return toSelf();
  }
}

/// A background job highlighted in the agents zone, read by its row.
@model
final class JobSubjectState extends ItemViewState {
  String get callId => data.jobCallId!;

  @override
  bool showsJob(String callId) => callId == this.callId;

  @override
  Transition _onReshaped(TimelineReshaped input) {
    data.timeline = input.timeline;
    final index = _jobIndexOf(callId);
    if (index == null) return _showTail();
    data.itemIndex = index;
    return toSelf();
  }
}

/// A step opened from a thread, which stays mounted beneath it as the way
/// back.
@model
final class DrilledItemState extends ItemViewState with ThreadState {
  DrilledItemState() {
    on<Back>((_) => _climb());
  }

  @override
  bool get canClimb => true;

  /// The step, or the row that opened the thread it was drilled from.
  @override
  bool isOpenedBy(int itemIndex) =>
      super.isOpenedBy(itemIndex) || itemIndex == faceMessage;

  /// Back to the thread, the cursor on this step's card.
  Transition _climb() {
    final at = cards.indexWhere((card) => card.itemIndex == itemIndex);
    data.cursor = at < 0 ? cards.length - 1 : at;
    return to<TurnViewState>();
  }

  /// The item re-anchors by id and the thread by turn; a thread gone
  /// leaves the item on its own.
  @override
  Transition _onReshaped(TimelineReshaped input) {
    final itemAnchor = item.id;
    final turnAnchor = turn.responseId;
    data.timeline = input.timeline;
    final index = _itemIndexOf(itemAnchor);
    if (index == null) return _showTail();
    data.itemIndex = index;
    final turnIndex = _turnIndexOf(turnAnchor);
    if (turnIndex == null) return to<ItemFromTimelineState>();
    data.turnIndex = turnIndex;
    return toSelf();
  }
}

// ── Logic block ─────────────────────────────────────────────

@model
final class InspectorLogic extends LogicBlock<InspectorState> {
  InspectorLogic() {
    set(InspectorData());
    set(EmptyState());
    set(TurnViewState());
    set(ItemFromTimelineState());
    set(DrilledItemState());
    set(JobSubjectState());
  }

  @override
  Transition getInitialState() => to<EmptyState>();
}
