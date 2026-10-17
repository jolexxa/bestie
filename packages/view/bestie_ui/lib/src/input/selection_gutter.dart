import 'package:bestie_ui/src/layout/guttered.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Left gutter that paints the selection bar across every visual row
/// of its child when [selected] is true, and the hover bar while [hovered].
@view
class SelectionGutter extends StatelessComponent {
  const SelectionGutter({
    required this.selected,
    required this.child,
    this.hovered = false,
    super.key,
  });

  final bool selected;
  final bool hovered;
  final Component child;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Guttered(
      glyph: selected || hovered ? '┃' : ' ',
      color: selected ? theme.borderFocus : theme.borderSubtle,
      child: child,
    );
  }
}
