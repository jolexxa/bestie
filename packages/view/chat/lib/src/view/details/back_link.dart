import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The way back from a drilled step to its thread: a `‹` that lights under
/// the mouse or the cursor, with its key beside it while cursored.
@view
class BackLink extends StatelessComponent {
  const BackLink({required this.cursored, required this.onTap, super.key});

  /// Whether the inspector's cursor rests here.
  final bool cursored;

  final VoidCallback onTap;

  static const String glyph = '‹';

  /// The key that climbs, shown while cursored.
  static const String hint = 'enter';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) => Container(
        color: theme.surfaceInspector,
        padding: EdgeInsets.only(left: insetPadding.toDouble()),
        child: Row(
          children: [
            Text(
              glyph,
              style: TextStyle(
                color: hovered || cursored
                    ? theme.accent.text
                    : theme.textMuted,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (cursored)
              Text(
                ' $hint',
                style: TextStyle(
                  color: theme.textMuted,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
