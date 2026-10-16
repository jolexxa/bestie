import 'package:bestie_chat_view/src/view/components/timeline_marker.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The model in play from a point in the transcript on, drawn as a one-line
/// marker: a phase glyph, the provider, and the model's name. A loading
/// model reads as loading, with its progress when known.
@view
class ModelCardItem extends StatelessComponent {
  const ModelCardItem({
    required this.card,
    required this.selected,
    this.hovered = false,
    super.key,
  });

  final ModelSnapshot card;
  final bool selected;
  final bool hovered;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final mark = _PhaseMark.of(card.phase, theme);

    return TimelineMarker(
      selected: selected,
      hovered: hovered,
      label: TextSpan(
        children: [
          TextSpan(
            text: '${mark.glyph} ',
            style: TextStyle(color: mark.color),
          ),
          ..._lead(card, theme),
          TextSpan(text: card.displayName),
          if (card.progress case final progress?)
            TextSpan(
              text: ' ${(progress * 100).round()}%',
              style: TextStyle(color: theme.loading),
            ),
          if (card.error case final error?)
            TextSpan(
              text: ' · $error',
              style: TextStyle(color: theme.error),
            ),
        ],
      ),
    );
  }
}

/// What precedes the model's name: what is happening to a loading model,
/// else who serves it.
List<TextSpan> _lead(ModelSnapshot card, AppThemeData theme) =>
    switch (card.phase) {
      ModelCardPhase.loading => [
        TextSpan(
          text: 'Loading ',
          style: TextStyle(color: theme.loading),
        ),
      ],
      ModelCardPhase.ready || ModelCardPhase.failed => [
        TextSpan(
          text: card.provider,
          style: TextStyle(color: theme.primary),
        ),
        TextSpan(
          text: ' ◆ ',
          style: TextStyle(color: theme.muted),
        ),
      ],
    };

/// The glyph that leads the marker, colored for the model's phase.
@model
final class _PhaseMark {
  const _PhaseMark({required this.glyph, required this.color});

  factory _PhaseMark.of(ModelCardPhase phase, AppThemeData theme) =>
      switch (phase) {
        ModelCardPhase.loading => _PhaseMark(glyph: '◑', color: theme.loading),
        ModelCardPhase.ready => _PhaseMark(
          glyph: '●',
          color: theme.success.text,
        ),
        ModelCardPhase.failed => _PhaseMark(glyph: '✕', color: theme.error),
      };

  final String glyph;
  final Color color;
}
