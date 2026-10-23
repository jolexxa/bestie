import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A reasoning run on one line: `Thinking…` (or the live [snippet]) while
/// [running].
@view
class ReasoningRow extends StatelessComponent {
  const ReasoningRow({
    required this.stat,
    required this.running,
    this.snippet,
    this.prefillFraction,
    this.onStop,
    super.key,
  });

  /// Timing of the run; null while nothing has been measured.
  final BlockStat? stat;

  final bool running;

  /// A one-line snippet of the latest reasoning block, shown while [running].
  final String? snippet;

  /// Prompt-prefill progress, or null when not reprocessing.
  final double? prefillFraction;

  /// Stops the turn this run is thinking in, or null when it cannot be
  /// stopped.
  final VoidCallback? onStop;

  /// The glyph a thought wears, running or not.
  static const String glyph = '▸';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final color = (running ? DetailAccent.running : DetailAccent.muted).resolve(
      theme,
    );
    final snippetText = snippet;
    final text = running
        ? (snippetText != null && snippetText.isNotEmpty
              ? snippetText
              : 'Thinking…')
        : (stat?.elapsedMs ?? 0).asReasoning;
    final fraction = prefillFraction;
    return ActivityStubRow(
      accent: color,
      glyph: glyph,
      label: ActivityLabel(
        [LabelSpan(text, SpanRole.literal)],
        literal: color,
        value: color,
      ),
      trailing: switch (onStop) {
        final stop? when running => StopButton(onStop: stop),
        _ => null,
      },
      secondLine: fraction == null
          ? null
          : BlockProgressBar(
              fraction: fraction,
              color: theme.progressIndicator,
              track: theme.progressTrack,
            ),
    );
  }
}
