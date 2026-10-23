import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/view/components/message_details_pane.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/inspector/turn_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// What the inspector shows: a placeholder, a turn's thread, or one row,
/// and the live turn while one runs elsewhere. A drilled row covers its
/// thread, which stays mounted so the way back finds it as it was left.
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
    final inspector = this.inspector;
    return Stack(
      children: [
        if (inspector is ThreadState)
          Positioned.fill(
            key: const ValueKey('thread'),
            child: Covered(
              covered: inspector is! TurnViewState,
              child: TurnView(
                state: inspector,
                agentId: agentId,
                focused: focused && inspector is TurnViewState,
                controller: threadController,
                onCardCursor: onCardCursor,
                onActivateCard: onActivateCard,
                onFollowChanged: onFollowChanged,
              ),
            ),
          ),
        if (inspector is ItemViewState)
          Positioned.fill(
            key: const ValueKey('item'),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              child: MessageDetailsPane(
                selected: inspector.item,
                agentId: agentId,
                tab: tab,
                view: view,
                focused: focused,
                controller: detailsController,
                back: inspector.canClimb ? onBack : null,
                onToggleDebug: onToggleDebug,
              ),
            ),
          ),
        if (inspector is EmptyState)
          Positioned.fill(
            key: const ValueKey('empty'),
            child: Container(
              color: theme.surfaceInspector,
              child: Center(
                child: Text(
                  placeholder,
                  style: TextStyle(color: theme.textMuted),
                ),
              ),
            ),
          ),
        if (inspector.offersLiveJump)
          Positioned(
            key: const ValueKey('live'),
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
