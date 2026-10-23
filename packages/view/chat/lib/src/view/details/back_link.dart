import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The way back from a drilled step to its thread: a `‹` that lights under
/// the mouse.
@view
class BackLink extends StatelessComponent {
  const BackLink({required this.onTap, super.key});

  final VoidCallback onTap;

  static const String glyph = '‹';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) => Container(
        color: theme.surfaceInspector,
        padding: EdgeInsets.only(left: insetPadding.toDouble()),
        child: Text(
          glyph,
          style: TextStyle(
            color: hovered ? theme.accent.text : theme.textMuted,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
