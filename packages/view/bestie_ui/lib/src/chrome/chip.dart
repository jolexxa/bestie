import 'package:bestie_ui/src/input/hoverable.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:bestie_ui/src/theme/theme_seed.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A tab chip: the label inside [pillPadding], lit in its [role] when
/// [active]. A chip with [onClose] carries a `×` after its label, filled in
/// [ThemeRole.danger] while hovered, and [closeKey] before the `×` when a
/// key closes it too.
/// A chip that is not [enabled] ignores taps and draws inert.
@view
class Chip extends StatelessComponent {
  const Chip({
    required this.label,
    required this.active,
    this.onTap,
    this.onClose,
    this.closeKey,
    this.role = ThemeRole.accent,
    this.enabled = true,
    super.key,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback? onClose;
  final String? closeKey;
  final ThemeRole role;
  final bool enabled;

  /// Cells a chip for [label] takes, with or without its `×` and the
  /// [closeKey] before it.
  static int widthOf(
    String label, {
    required bool closable,
    String? closeKey,
  }) =>
      pillPadding * 2 +
      UnicodeWidth.stringWidth(label) +
      (closable ? _closeWidth : 0) +
      (closeKey == null ? 0 : UnicodeWidth.stringWidth(closeKey) + 1);

  /// The space and the `×`.
  static const int _closeWidth = 2;

  /// The cells a chip for [label] would take, left blank: a tab's slot while
  /// the tab is not on offer.
  static Component spacer(String label) =>
      SizedBox(width: widthOf(label, closable: false).toDouble());

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final roleColors = theme.roleOf(role);
    final lit = active && enabled;
    final fill = lit ? roleColors.solid : theme.surfaceChip;
    final ink = switch (enabled) {
      false => theme.textDisabled,
      true when lit => roleColors.onSolid,
      true => theme.text,
    };
    final padding = ' ' * pillPadding;
    return Hoverable(
      onTap: enabled ? onTap : null,
      builder: (context, {required hovered}) {
        final background = hovered && enabled && !lit
            ? theme.surfaceChipHover
            : fill;
        return Container(
          color: background,
          child: Row(
            children: [
              Text(
                '$padding$label${onClose == null ? padding : ''}',
                style: TextStyle(
                  color: ink,
                  backgroundColor: background,
                  fontWeight: lit ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              if (onClose != null)
                Hoverable(
                  onTap: onClose,
                  builder: (context, {required hovered}) {
                    final style = TextStyle(
                      color: hovered ? theme.danger.onSolid : ink,
                      backgroundColor: hovered
                          ? theme.danger.solid
                          : background,
                    );
                    return RichText(
                      text: TextSpan(
                        style: style,
                        children: [
                          TextSpan(
                            text: switch (closeKey) {
                              final key? => ' $key ',
                              null => ' ',
                            },
                          ),
                          TextSpan(
                            text: '×$padding',
                            style: TextStyle(
                              fontWeight: hovered ? FontWeight.bold : null,
                            ),
                          ),
                        ],
                      ),
                      softWrap: false,
                      maxLines: 1,
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
