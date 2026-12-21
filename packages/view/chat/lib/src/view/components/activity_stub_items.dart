import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/activity_badge.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/row_fact.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A tool call, a job outliving the call that started it, or that job's
/// settled report, as a one-line chat stub.
@view
class ActivityStubItemView extends StatelessComponent {
  const ActivityStubItemView(
    this.item, {
    this.selected = false,
    this.onStop,
    super.key,
  });

  /// The row to draw. A kind that carries no label draws nothing.
  final TimelineItem item;

  /// Whether the row is selected, which brightens and bolds its label.
  final bool selected;

  /// Stops the turn this row runs in, or null when it cannot be stopped.
  final VoidCallback? onStop;

  @override
  Component build(BuildContext context) {
    final spans = item.stubLabel;
    if (spans == null) return const SizedBox.shrink();
    final theme = AppTheme.of(context);
    final badge =
        ActivityBadge.fromTimelineItem(item) ??
        const ActivityBadge(glyph: '·', accent: DetailAccent.muted);
    final fact = RowFact.fromTimelineItem(item);
    final stop = onStop;
    final progress = switch (item) {
      ToolActivityTimelineItem(running: true, :final progress) => progress,
      _ => null,
    };
    return ActivityStubRow(
      accent: badge.accent.resolve(theme),
      glyph: badge.glyph,
      spinning: item.live,
      label: ActivityLabel(
        [
          ...spans,
          if (progress != null)
            LabelSpan(' · ${progress.label}', SpanRole.value),
        ],
        literal: selected ? theme.text : theme.textMuted,
        value: theme.textSecondary,
        bold: selected,
      ),
      secondLine: switch (progress?.fraction) {
        final fraction? => BlockProgressBar(
          fraction: fraction,
          color: theme.progressIndicator,
          track: theme.progressTrack,
        ),
        null => null,
      },
      trailing: switch (item) {
        ActivityStubTimelineItem(running: true) when stop != null => StopButton(
          onStop: stop,
        ),
        _ when fact != null => RowFactView(fact),
        _ => null,
      },
    );
  }
}
