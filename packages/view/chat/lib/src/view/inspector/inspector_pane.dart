import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/view/components/message_details_pane.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/inspector/turn_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// What the inspector shows: a placeholder, a turn's thread, or one row
/// with its way back, and the live turn while one runs elsewhere.
@view
class InspectorPane extends StatelessComponent {
  const InspectorPane({
    required this.inspector,
    required this.agentId,
    required this.focused,
    required this.threadController,
    required this.detailsController,
    required this.onCardCursor,
    required this.onActivateCard,
    required this.onFollowChanged,
    required this.onBack,
    required this.onGoLive,
    this.tab = DetailsTab.details,
    this.view = DetailsView.normal,
    this.onToggleDebug,
    super.key,
  });

  final InspectorState inspector;

  /// Whose timeline the inspector reads.
  final String agentId;

  /// Whether the workspace has the keys.
  final bool focused;

  /// The thread's scroll.
  final ViewportListScrollController threadController;

  /// The item view's scroll.
  final AutoScrollController detailsController;

  final void Function(int card) onCardCursor;
  final VoidCallback onActivateCard;
  final void Function({required bool following}) onFollowChanged;
  final VoidCallback onBack;
  final VoidCallback onGoLive;

  /// Which face of a row the item view draws.
  final DetailsTab tab;

  final DetailsView view;
  final VoidCallback? onToggleDebug;

  static const String placeholder = 'Pick a message to read it here.';
  static const String liveJump = '↓ live turn';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final body = switch (inspector) {
      EmptyState() => Container(
        color: theme.surfaceInspector,
        child: Center(
          child: Text(placeholder, style: TextStyle(color: theme.textMuted)),
        ),
      ),
      final TurnViewState state => TurnView(
        state: state,
        agentId: agentId,
        focused: focused,
        controller: threadController,
        onCardCursor: onCardCursor,
        onActivateCard: onActivateCard,
        onFollowChanged: onFollowChanged,
      ),
      final ItemViewState state => MessageDetailsPane(
        selected: state.item,
        agentId: agentId,
        tab: tab,
        view: view,
        focused: focused,
        controller: detailsController,
        back: state.canClimb ? onBack : null,
        backCursored: state is DrilledBackLinkState,
        onToggleDebug: onToggleDebug,
      ),
    };
    if (!inspector.offersLiveJump) return body;
    return Stack(
      children: [
        Positioned.fill(child: body),
        Positioned(
          right: ScrollableShell.railInset.toDouble(),
          bottom: 0,
          child: Hoverable(
            onTap: onGoLive,
            builder: (context, {required hovered}) => Container(
              color: theme.accent.solid,
              child: Text(
                ' $liveJump ',
                style: TextStyle(
                  color: theme.accent.onSolid,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
