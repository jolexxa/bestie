import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/activity_badge.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A tool call, a job outliving the call that started it, or that job's
/// settled report, as a one-line chat stub: a status badge and a label
/// interpolated from the template stamped on it.
///
/// One view for the three because they are one row — the same badge, the same
/// label, the same layout, and only the field the spans are read from telling
/// them apart. Splitting them was three copies of a row that has to stay
/// identical to read as a list.
@view
class ActivityStubItemView extends StatelessComponent {
  const ActivityStubItemView(this.item, {super.key});

  /// The row to draw. A kind that carries no label draws nothing.
  final TimelineItem item;

  @override
  Component build(BuildContext context) {
    final spans = item.stubLabel;
    if (spans == null) return const SizedBox.shrink();
    final theme = AppTheme.of(context);
    final badge =
        ActivityBadge.fromTimelineItem(item) ??
        const ActivityBadge(glyph: '·', accent: DetailAccent.muted);
    final accent = badge.accent.resolve(theme);
    return ActivityStubRow(
      running: item.live,
      accent: accent,
      glyph: badge.glyph,
      label: ActivityLabel(spans, accent: accent, muted: theme.textMuted),
    );
  }
}
