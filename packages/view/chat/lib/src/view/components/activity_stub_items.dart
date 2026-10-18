import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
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
    this.stoppable = false,
    super.key,
  });

  /// The row to draw. A kind that carries no label draws nothing.
  final TimelineItem item;

  /// Whether the row is selected, which brightens and bolds its label.
  final bool selected;

  /// Whether Esc stops the turn this row runs in.
  final bool stoppable;

  @override
  Component build(BuildContext context) {
    final spans = item.stubLabel;
    if (spans == null) return const SizedBox.shrink();
    final theme = AppTheme.of(context);
    final badge =
        ActivityBadge.fromTimelineItem(item) ??
        const ActivityBadge(glyph: '·', accent: DetailAccent.muted);
    final fact = RowFact.fromTimelineItem(item, stoppable: stoppable);
    return ActivityStubRow(
      accent: badge.accent.resolve(theme),
      glyph: badge.glyph,
      spinning: item.live,
      label: ActivityLabel(
        spans,
        literal: selected ? theme.text : theme.textMuted,
        value: theme.textSecondary,
        bold: selected,
      ),
      trailing: fact == null ? null : RowFactView(fact),
    );
  }
}
