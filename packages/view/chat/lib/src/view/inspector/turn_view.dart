import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/state/inspector/thread_card.dart';
import 'package:bestie_chat_view/src/state/inspector/turn_face.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/details/summary_card.dart';
import 'package:bestie_chat_view/src/view/inspector/excerpt_card_view.dart';
import 'package:bestie_chat_view/src/view/inspector/step_card_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One turn as a thread: a header saying which face it is read from and how
/// it is going, then its cards, the cursor riding the end while it runs.
@view
class TurnView extends StatefulComponent {
  const TurnView({
    required this.state,
    required this.agentId,
    required this.focused,
    required this.controller,
    required this.onCardCursor,
    required this.onActivateCard,
    required this.onFollowChanged,
    super.key,
  });

  final TurnViewState state;

  /// Whose timeline the turn is on.
  final String agentId;

  /// Whether the pane has the keys: the header lights and the cursor bars.
  final bool focused;

  final ViewportListScrollController controller;

  /// The mouse put the cursor on a card, given by its index in the thread.
  final void Function(int card) onCardCursor;

  /// The mouse opened the cursored card.
  final VoidCallback onActivateCard;

  /// The mouse left the end of a running thread, or came back to it.
  final void Function({required bool following}) onFollowChanged;

  static const String promptTitle = 'PROMPT';
  static const String responseTitle = 'RESPONSE';
  static const String doneLabel = 'DONE';

  @override
  State<TurnView> createState() => _TurnViewState();
}

class _TurnViewState extends State<TurnView> with RunningClock {
  /// The state is one object reading live data, so the view remembers what
  /// it last revealed and whether it last followed.
  late int _revealedCursor;
  late bool _wasFollowing;

  @override
  void initState() {
    super.initState();
    component.controller.addListener(_onScrolled);
    _wasFollowing = component.state.following;
    _syncFollowing();
    _revealedCursor = component.state.cursor;
    _revealCursor();
    syncRunningClock(running: component.state.turn.running);
  }

  @override
  void didUpdateComponent(TurnView oldComponent) {
    super.didUpdateComponent(oldComponent);
    final following = component.state.following;
    if (following != _wasFollowing) {
      _wasFollowing = following;
      _syncFollowing();
    }
    final cursor = component.state.cursor;
    if (cursor != _revealedCursor) {
      _revealedCursor = cursor;
      _revealCursor();
    }
    syncRunningClock(running: component.state.turn.running);
  }

  @override
  void dispose() {
    component.controller.removeListener(_onScrolled);
    super.dispose();
  }

  void _syncFollowing() {
    if (component.state.following) {
      component.controller.enableAutoScroll();
    } else {
      component.controller.disableAutoScroll();
    }
  }

  /// A wheel off the tail while following hands the cursor to the view.
  void _onScrolled() {
    if (!component.state.following) return;
    if (component.controller.isAutoScrollEnabled) return;
    component.onFollowChanged(following: false);
  }

  void _revealCursor() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      component.controller.ensureIndexVisible(index: component.state.cursor);
    });
  }

  ItemDetails _header(TurnViewState state) {
    final turn = state.turn;
    final items = state.timeline.items;
    final prompt = turn.promptIndex;
    final reply = turn.replyIndex;
    return ItemDetails(
      title: switch (state.face) {
        TurnFace.prompt => TurnView.promptTitle,
        TurnFace.response => TurnView.responseTitle,
      },
      accent: turn.running ? DetailAccent.running : DetailAccent.emphasis,
      pill: turn.running
          ? const RunningPill()
          : const ToolPill(glyph: '✓', name: TurnView.doneLabel),
      measurements: [
        if (turn.running) ...[
          if (prompt != null)
            Measurement.running(
              (items[prompt] as MessageTimelineItem).timestamp,
              label: 'took',
            ),
          Measurement(value: '${turn.stepIndices.length}', unit: 'steps'),
        ] else if (reply != null)
          ...items[reply].details.measurements,
      ],
    );
  }

  Component _card(TurnViewState state, int index) {
    final card = state.cards[index];
    final item = state.timeline.items[card.itemIndex];
    final cursored = state.cursor == index;
    void tap() => component.onCardCursor(index);
    void activate() {
      component.onCardCursor(index);
      component.onActivateCard();
    }

    return switch (card) {
      StepCard() => StepCardView(
        key: ValueKey(item.id),
        item: item,
        agentId: component.agentId,
        cursored: cursored,
        barred: component.focused,
        onTap: tap,
        onActivate: activate,
      ),
      PromptExcerptCard() || ReplyExcerptCard() => ExcerptCardView(
        key: ValueKey(item.id),
        message: item as MessageTimelineItem,
        cursored: cursored,
        barred: component.focused,
        onTap: tap,
        onActivate: activate,
      ),
    };
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final state = component.state;
    final role = switch (state.face) {
      TurnFace.prompt => theme.info,
      TurnFace.response => theme.accent,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SummaryCard(
          details: _header(state),
          debug: false,
          now: clock.now(),
          showsDebugSwitch: false,
          fill: component.focused ? role.subtleStrong : role.subtle,
          pillAccent: state.turn.running ? null : ThemeRole.success,
        ),
        Expanded(
          child: ScrollableListShell(
            controller: component.controller,
            background: theme.surfaceInspectorWell,
            itemCount: state.cards.length,
            cacheExtent: 20,
            showRailWhenEmpty: false,
            itemBuilder: (context, index) => _card(state, index),
          ),
        ),
      ],
    );
  }
}
