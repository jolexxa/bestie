import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:shell_repository/shell_repository.dart';

/// The card above a user shell: its title in a pill, where it runs, its
/// process, and the key that hands it the keyboard.
@view
class ShellHeader extends StatelessComponent {
  const ShellHeader({required this.summary, required this.lit, super.key});

  final ShellSessionSummary summary;

  /// Whether the workspace has the keys.
  final bool lit;

  /// The key that gives the shell its keyboard, or takes it back.
  static const String toggleKey = 'ctrl+]';

  /// What follows [toggleKey] in the facts row.
  static const String toggleHint = ' or click to toggle focus';

  /// Rows the card takes on a [short] screen or otherwise.
  static int rows({required bool short}) => short ? 1 : 2 + 2 * cardPaddingRows;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final short = SizeClass.of(context).height == HeightClass.short;
    final padding = ' ' * pillPadding;
    final muted = TextStyle(color: theme.textMuted);
    return Container(
      color: lit ? theme.surfaceCardFocus : theme.surfaceCard,
      padding: EdgeInsets.only(
        left: insetPadding.toDouble(),
        right: hintGap.toDouble(),
        top: short ? 0 : cardPaddingRows.toDouble(),
        bottom: short ? 0 : cardPaddingRows.toDouble(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                color: theme.surfaceSelected,
                child: Text(
                  '$padding${summary.title}$padding',
                  style: TextStyle(
                    color: theme.textSecondary,
                    backgroundColor: theme.surfaceSelected,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 1),
              Expanded(
                child: Text(
                  summary.workingDirectory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.text,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (!short)
            Row(
              children: [
                if (summary.pid case final pid?) Text('pid $pid', style: muted),
                Expanded(
                  child: RichText(
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: toggleKey,
                          style: muted.copyWith(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(text: toggleHint, style: muted),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
