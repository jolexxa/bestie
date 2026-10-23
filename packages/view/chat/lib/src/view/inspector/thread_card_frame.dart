import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The chrome every thread card shares: lifts under the mouse, selected
/// under the cursor, barred while the pane has the keys.
@view
class ThreadCardFrame extends StatelessComponent {
  const ThreadCardFrame({
    required this.cursored,
    required this.barred,
    required this.child,
    this.onTap,
    this.onActivate,
    super.key,
  });

  /// Whether the inspector's cursor rests on this card.
  final bool cursored;

  /// Whether the cursor is drawn as a bar: the pane has the keys.
  final bool barred;

  final VoidCallback? onTap;

  final VoidCallback? onActivate;

  final Component child;

  static const String bar = '┃';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final columns = SizeClass.of(context).width.cardPaddingColumns.toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Hoverable(
        onTap: onTap,
        onActivate: onActivate,
        builder: (context, {required hovered}) => Guttered(
          glyph: barred && cursored ? bar : ' ',
          color: theme.accent.text,
          child: Container(
            color: cursored
                ? theme.surfaceSelected
                : hovered
                ? theme.surfaceHover
                : theme.surfaceCard,
            padding: EdgeInsets.symmetric(
              horizontal: columns,
              vertical: cardPaddingRows.toDouble(),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
