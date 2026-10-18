import 'package:bestie_chat_view/src/view/components/timeline_marker.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The model in play from a point in the transcript on: who serves it and
/// how much context it has, or, while it loads, how far it has come.
@view
class ModelCardItem extends StatelessComponent {
  const ModelCardItem({required this.card, required this.selected, super.key});

  /// The glyph a model change wears.
  static const String glyph = '↪';

  final ModelSnapshot card;
  final bool selected;

  @override
  Component build(BuildContext context) {
    final glyphColor = AppTheme.of(context).info.text;
    final name = LabelSpan(card.displayName, SpanRole.value);
    return switch (card.phase) {
      ModelCardPhase.loading => TimelineMarker(
        glyph: glyph,
        glyphColor: glyphColor,
        spinning: true,
        selected: selected,
        label: [const LabelSpan('Loading ', SpanRole.literal), name],
        progress: card.progress,
        fact: switch (card.progress) {
          final progress? => MarkerFact('${(progress * 100).round()}%'),
          null => null,
        },
      ),
      ModelCardPhase.ready => TimelineMarker(
        glyph: glyph,
        glyphColor: glyphColor,
        selected: selected,
        label: [
          name,
          const LabelSpan(' on ', SpanRole.literal),
          LabelSpan(card.provider, SpanRole.value),
        ],
        fact: MarkerFact(
          '${card.contextSize.asCompactTokens} context',
          short: card.contextSize.asCompactTokens,
        ),
      ),
    };
  }
}
