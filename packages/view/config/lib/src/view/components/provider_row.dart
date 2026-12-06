import 'package:bestie_config_view/src/view/components/selectable_block.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One provider, creation preset, or provider action row.
@view
class ProviderRow extends StatelessComponent {
  const ProviderRow({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    this.hovered = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool isSelected;
  final bool hovered;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return SelectableBlock(
      selected: isSelected,
      hovered: hovered,
      rows: [
        SizedBox(
          height: 1,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected ? theme.onBackground : theme.onSurface,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(width: 2),
            ],
          ),
        ),
        SizedBox(
          height: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              subtitle,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.muted),
            ),
          ),
        ),
      ],
    );
  }
}
