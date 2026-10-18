import 'package:bestie_ui/src/input/hoverable.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A tab chip: the label inside [pillPadding], lit when [active]. A chip
/// with [onClose] carries a `×` after its label.
@view
class Chip extends StatelessComponent {
  const Chip({
    required this.label,
    required this.active,
    this.onTap,
    this.onClose,
    super.key,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  /// Cells a chip for [label] takes, with or without its `×`.
  static int widthOf(String label, {required bool closable}) =>
      pillPadding * 2 +
      UnicodeWidth.stringWidth(label) +
      (closable ? _closeWidth : 0);

  /// The space and the `×`.
  static const int _closeWidth = 2;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final fill = active ? theme.accent.solid : theme.surfaceChip;
    final ink = active ? theme.accent.onSolid : theme.text;
    final padding = ' ' * pillPadding;
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) {
        final background = hovered && !active ? theme.surfaceChipHover : fill;
        return Container(
          color: background,
          child: Row(
            children: [
              Text(
                '$padding$label${onClose == null ? padding : ''}',
                style: TextStyle(
                  color: ink,
                  backgroundColor: background,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              if (onClose != null)
                Hoverable(
                  onTap: onClose,
                  builder: (context, {required hovered}) => Text(
                    ' ×$padding',
                    style: TextStyle(
                      color: hovered ? theme.danger.text : ink,
                      backgroundColor: background,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
