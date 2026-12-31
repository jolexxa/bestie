import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One row of a tray in its [look]: filled once highlighted, with the bar
/// once focused, lifted under the mouse at rest.
@view
class ZoneRow extends StatelessComponent {
  const ZoneRow({
    required this.look,
    required this.onTap,
    required this.child,
    this.onDismiss,
    super.key,
  });

  final ZoneRowLook look;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;
  final Component child;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final content = Guttered(
      glyph: look == ZoneRowLook.focused ? '┃' : ' ',
      color: theme.borderFocus,
      bold: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: barInset.toDouble()),
        child: child,
      ),
    );
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) => Container(
        color: switch (look) {
          ZoneRowLook.rest => hovered ? theme.surfaceRaisedHover : null,
          ZoneRowLook.highlighted ||
          ZoneRowLook.focused => theme.surfaceSelected,
        },
        child: switch (onDismiss) {
          final dismiss? when hovered => Row(
            children: [
              Expanded(child: content),
              Hoverable(
                onTap: dismiss,
                builder: (context, {required hovered}) => Text(
                  ' × ',
                  style: TextStyle(
                    color: hovered ? theme.text : theme.textSecondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          _ => content,
        },
      ),
    );
  }
}

/// Whether a row in this look reads in the full text ink.
extension ZoneRowLit on ZoneRowLook {
  bool get lit => this != ZoneRowLook.rest;
}
