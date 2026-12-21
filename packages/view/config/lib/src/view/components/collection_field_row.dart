import 'package:best_text/best_text.dart';
import 'package:bestie_config_view/src/view/components/selectable_block.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One editable string in a collection draft, with secrets masked at rest.
@view
class CollectionFieldRow extends StatelessComponent {
  const CollectionFieldRow({
    required this.label,
    required this.description,
    required this.value,
    required this.selected,
    required this.editing,
    this.secret = false,
    this.hovered = false,
    this.controller,
    this.error,
    this.onConfirm,
    super.key,
  });

  final String label;
  final String description;
  final String value;
  final bool selected;
  final bool editing;
  final bool secret;
  final bool hovered;
  final EditorController? controller;
  final String? error;
  final ValueChanged<String>? onConfirm;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return SelectableBlock(
      selected: selected,
      hovered: hovered,
      rows: [
        SizedBox(
          height: 1,
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: selected ? theme.onBackground : theme.onSurface,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              const SizedBox(width: 2),
              if (editing)
                SizedBox(
                  width: 28,
                  child: Editor(
                    controller: controller,
                    focused: true,
                    obscureText: secret,
                    style: TextStyle(color: theme.info.text),
                    onSubmitted: onConfirm,
                  ),
                )
              else
                Expanded(
                  child: Text(
                    secret && value.isNotEmpty ? '••••••••' : value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.onSurface),
                  ),
                ),
              const SizedBox(width: 2),
            ],
          ),
        ),
        SizedBox(
          height: 1,
          child: Text(
            editing ? '' : description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.muted),
          ),
        ),
        SizedBox(
          height: 1,
          child: error == null
              ? const SizedBox()
              : Text(
                  '⚠ $error',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.error),
                ),
        ),
      ],
    );
  }
}
