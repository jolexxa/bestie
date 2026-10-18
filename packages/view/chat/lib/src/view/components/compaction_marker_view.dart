import 'package:bestie_chat_view/src/view/components/timeline_marker.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The compaction frontier between the compacted and the raw transcript:
/// spinning while it folds, then the tokens it folded and when.
///
/// Selecting it surfaces the rolling-memory text in the details pane.
@view
class CompactionMarkerView extends StatelessComponent {
  const CompactionMarkerView(
    this.marker, {
    this.selected = false,
    super.key,
  });

  /// The glyph a settled compaction wears.
  static const String glyph = '⧉';

  final CompactionMarkerTimelineItem marker;
  final bool selected;

  @override
  Component build(BuildContext context) {
    final running = marker.running;
    return TimelineMarker(
      glyph: glyph,
      glyphColor: AppTheme.of(context).accent.text,
      spinning: running,
      selected: selected,
      label: [
        LabelSpan(running ? 'Compacting ' : 'Compacted ', SpanRole.literal),
        LabelSpan('~${marker.tokensBefore.asCompactTokens}', SpanRole.value),
        LabelSpan(running ? ' tokens…' : ' tokens', SpanRole.literal),
      ],
      fact: running ? null : MarkerFact(marker.timestamp.as12HourTime),
    );
  }
}
