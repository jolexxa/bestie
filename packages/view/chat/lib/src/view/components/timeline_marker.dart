import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// What a marker states at its row's end, and the shorter form it falls back
/// to when the row runs out of room.
@model
final class MarkerFact {
  const MarkerFact(this.text, {String? short}) : short = short ?? text;

  final String text;
  final String short;
}

/// The parts of a marker's first row, in layout order.
enum _MarkerPart { slot, label, leaderGap, leader, factGap, fact }

/// How a marker gives way as its row narrows: the fact shortens, the leader
/// goes, the label wraps, and only then does the fact go.
@model
final class MarkerFit {
  factory MarkerFit.of({
    required List<LabelSpan> label,
    required MarkerFact? fact,
    required int width,
  }) {
    final text = label.map((span) => span.text).join();
    final widestWord = text
        .split(' ')
        .map(UnicodeWidth.stringWidth)
        .fold(0, math.max);
    final layout = DropOrder<_MarkerPart>(
      parts: [
        const DropPart(_MarkerPart.slot, ideal: TimelineMarker.slot),
        DropPart(_MarkerPart.label, ideal: UnicodeWidth.stringWidth(text)),
        const DropPart(_MarkerPart.leaderGap, ideal: 1),
        const DropPart(_MarkerPart.leader, ideal: 1),
        if (fact != null) ...[
          const DropPart(_MarkerPart.factGap, ideal: 1),
          DropPart(
            _MarkerPart.fact,
            ideal: UnicodeWidth.stringWidth(fact.text),
          ),
        ],
      ],
      steps: [
        if (fact != null)
          DropStep.shrink(
            _MarkerPart.fact,
            to: UnicodeWidth.stringWidth(fact.short),
          ),
        const DropStep.remove(_MarkerPart.leader),
        const DropStep.remove(_MarkerPart.leaderGap),
        DropStep.shrink(_MarkerPart.label, to: widestWord),
        const DropStep.remove(_MarkerPart.fact),
        const DropStep.remove(_MarkerPart.factGap),
      ],
    ).fit(width);
    final factExtent = layout.extentOf(_MarkerPart.fact);
    return MarkerFit._(
      leader: layout.shows(_MarkerPart.leader),
      fact: switch (fact) {
        final fact? when factExtent != null =>
          factExtent == UnicodeWidth.stringWidth(fact.text)
              ? fact.text
              : fact.short,
        _ => null,
      },
    );
  }

  const MarkerFit._({required this.leader, required this.fact});

  /// Whether the leader, or the meter in its place, shows. Without it the
  /// label takes the rest of the row and wraps.
  final bool leader;

  /// The fact in the form that fits, or null once it has gone.
  final String? fact;
}

/// An important marker in the chat timeline transcript.
@view
class TimelineMarker extends StatelessComponent {
  const TimelineMarker({
    required this.glyph,
    required this.glyphColor,
    required this.label,
    required this.selected,
    this.spinning = false,
    this.progress,
    this.fact,
    super.key,
  });

  final String glyph;
  final Color glyphColor;
  final List<LabelSpan> label;
  final bool selected;

  /// Whether the glyph slot spins in place of [glyph].
  final bool spinning;

  /// How far along the marker's work is; the leader becomes its meter.
  final double? progress;

  /// Right-aligned at the row's end.
  final MarkerFact? fact;

  /// The leader's glyph.
  static const String leaderGlyph = '╌';

  /// The glyph slot: the glyph and the space after it.
  static const int slot = 2;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final progress = this.progress;
    final literal = selected ? theme.text : theme.textSecondary;
    final weight = selected ? FontWeight.bold : null;
    final labelView = RichText(
      text: TextSpan(
        children: [
          for (final span in label)
            TextSpan(
              text: span.text,
              style: TextStyle(
                color: span.role == SpanRole.literal ? literal : theme.text,
                fontWeight: weight,
              ),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final fit = MarkerFit.of(
          label: label,
          fact: fact,
          width: constraints.maxWidth.floor(),
        );
        final factText = fit.fact;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 1,
              child: spinning
                  ? InlineSpinner(color: theme.info.text)
                  : Text(
                      glyph,
                      style: TextStyle(
                        color: glyphColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
            SizedBox(width: (slot - 1).toDouble()),
            if (fit.leader) ...[
              labelView,
              const SizedBox(width: 1),
              Expanded(
                child: progress == null
                    ? _Leader(color: theme.textDisabled)
                    : BlockProgressBar(
                        fraction: progress,
                        color: theme.progressIndicator,
                        track: theme.progressTrack,
                      ),
              ),
            ] else
              Expanded(child: labelView),
            if (factText != null) ...[
              const SizedBox(width: 1),
              Text(factText, style: TextStyle(color: theme.textFaint)),
            ],
          ],
        );
      },
    );
  }
}

/// A run of [TimelineMarker.leaderGlyph] across its width.
class _Leader extends StatelessComponent {
  const _Leader({required this.color});

  final Color color;

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Text(
      TimelineMarker.leaderGlyph * constraints.maxWidth.floor(),
      style: TextStyle(color: color),
    ),
  );
}
