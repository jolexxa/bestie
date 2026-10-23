import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/inspector/card_preview.dart';
import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One step of a thread: its tag and title, how long it took, and a window
/// onto what it produced.
@view
class StepCardView extends StatelessComponent {
  const StepCardView({
    required this.item,
    required this.agentId,
    required this.cursored,
    required this.barred,
    this.onTap,
    this.onActivate,
    super.key,
  });

  final TimelineItem item;

  /// Whose timeline [item] is on.
  final String agentId;

  final bool cursored;
  final bool barred;
  final VoidCallback? onTap;
  final VoidCallback? onActivate;

  /// Says the card opens.
  static const String opens = '›';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final details = item.details;
    final muted = TextStyle(color: theme.textMuted);
    final took = details.measurements
        .where((measurement) => measurement.label == 'took')
        .firstOrNull;
    return ThreadCardFrame(
      cursored: cursored,
      barred: barred,
      onTap: onTap,
      onActivate: onActivate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ..._tag(details, theme),
              Expanded(
                child: Text(
                  details.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.textSecondary),
                ),
              ),
              if (took != null) ...[
                const SizedBox(width: 1),
                Text(took.displayAt(clock.now()), style: muted),
              ],
              const SizedBox(width: 1),
              Text(opens, style: TextStyle(color: theme.textFaint)),
            ],
          ),
          CardPreview(details: details, agentId: agentId),
        ],
      ),
    );
  }

  /// The step's status and tool: a glyph and name, or a spinner while it
  /// is still going.
  List<Component> _tag(ItemDetails details, AppThemeData theme) =>
      switch (details.pill) {
        ToolPill(:final glyph, :final name) => [
          Text(
            '$glyph $name',
            style: TextStyle(
              color: details.accent == DetailAccent.running
                  ? theme.info.text
                  : theme.textMuted,
            ),
          ),
          const SizedBox(width: 1),
        ],
        RunningPill() => [
          InlineSpinner(color: theme.info.text),
          const SizedBox(width: 1),
        ],
        null => const [],
      };
}
