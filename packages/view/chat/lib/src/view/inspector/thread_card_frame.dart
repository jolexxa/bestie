import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The chrome every thread card shares: lifts under the mouse, selected
/// under the cursor. A click opens it.
@view
class ThreadCardFrame extends StatelessComponent {
  const ThreadCardFrame({
    required this.cursored,
    required this.child,
    this.onTap,
    super.key,
  });

  /// Whether the inspector's cursor rests on this card.
  final bool cursored;

  final VoidCallback? onTap;

  final Component child;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final columns = SizeClass.of(context).width.cardPaddingColumns.toDouble();
    return Padding(
      padding: EdgeInsets.only(left: threadCardInset.toDouble(), bottom: 1),
      child: Hoverable(
        onTap: onTap,
        builder: (context, {required hovered}) => Container(
          color: cursored
              ? theme.surfaceSelected
              : hovered
              ? theme.surfaceCardFocus
              : theme.surfaceCard,
          padding: EdgeInsets.symmetric(
            horizontal: columns,
            vertical: cardPaddingRows.toDouble(),
          ),
          child: child,
        ),
      ),
    );
  }
}
