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
    this.onTap,
    super.key,
  });

  final TimelineItem item;

  /// Whose timeline [item] is on.
  final String agentId;

  final bool cursored;
  final VoidCallback? onTap;

  /// Says the card opens.
  static const String opens = '›';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final details = item.details;
    final muted = TextStyle(color: theme.textMuted);
    final duration = details.measurements
        .where((measurement) => measurement.elapsed)
        .firstOrNull;
    return ThreadCardFrame(
      cursored: cursored,
      onTap: onTap,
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
              if (duration != null) ...[
                const SizedBox(width: 1),
                Text(duration.displayAt(clock.now()), style: muted),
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
        RunningPill(:final label) => [
          InlineSpinner(color: theme.info.text),
          Text(' $label', style: TextStyle(color: theme.info.text)),
          const SizedBox(width: 1),
        ],
        null => const [],
      };
}
