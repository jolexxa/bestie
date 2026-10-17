import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/span_line.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// A key and the word for what it does: `Esc Stop`, `Ctrl+P Palette`.
@model
@immutable
final class KeyHint {
  const KeyHint(this.key, this.label);

  final String key;
  final String label;

  /// Cells the hint takes: the key, a space and the label.
  int get width => UnicodeWidth.stringWidth('$key $label');

  @override
  bool operator ==(Object other) =>
      other is KeyHint && other.key == key && other.label == label;

  @override
  int get hashCode => Object.hash(key, label);
}

/// [hints] as spans: each key bold in the muted text, its word fainter,
/// [readingGap] cells between one hint and the next.
TextSpan keyHintSpans(List<KeyHint> hints, AppThemeData theme) => TextSpan(
  children: [
    for (var index = 0; index < hints.length; index++) ...[
      if (index > 0) TextSpan(text: ' ' * readingGap),
      TextSpan(
        text: hints[index].key,
        style: TextStyle(color: theme.textMuted, fontWeight: FontWeight.bold),
      ),
      TextSpan(
        text: ' ${hints[index].label}',
        style: TextStyle(color: theme.textFaint),
      ),
    ],
  ],
);

/// Cells [hints] take on one line with [readingGap] between them.
int keyHintsWidth(List<KeyHint> hints) {
  if (hints.isEmpty) return 0;
  return hints.fold(0, (sum, hint) => sum + hint.width) +
      readingGap * (hints.length - 1);
}

/// One line of [hints].
@view
class KeyHintLine extends StatelessComponent {
  const KeyHintLine(this.hints, {super.key});

  final List<KeyHint> hints;

  @override
  Component build(BuildContext context) =>
      SpanLine(keyHintSpans(hints, AppTheme.of(context)));
}
