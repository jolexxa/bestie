import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/row_fact.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// An interpolated activity label, its literal text in [literal] and its
/// argument values in [value].
@view
class ActivityLabel extends StatelessComponent {
  const ActivityLabel(
    this.spans, {
    required this.literal,
    required this.value,
    this.bold = false,
    super.key,
  });

  final List<LabelSpan> spans;
  final Color literal;
  final Color value;
  final bool bold;

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final span in fitLabel(spans, constraints.maxWidth.floor()))
          Text(
            span.text,
            style: TextStyle(
              color: span.role == SpanRole.literal ? literal : value,
              fontWeight: bold ? FontWeight.bold : null,
            ),
          ),
      ],
    ),
  );
}

/// Shared one-line layout for an activity stub.
@view
class ActivityStubRow extends StatelessComponent {
  const ActivityStubRow({
    required this.accent,
    required this.glyph,
    required this.label,
    this.spinning = false,
    this.trailing,
    this.secondLine,
    super.key,
  });

  /// Color of the leading glyph / spinner — the call's status color.
  final Color accent;

  /// Whether the glyph slot spins in place of [glyph].
  final bool spinning;

  /// Glyph shown when not [spinning].
  final String glyph;

  final Component label;

  /// Right-aligned at the row's end.
  final Component? trailing;

  /// Optional line rendered under [label].
  final Component? secondLine;

  @override
  Component build(BuildContext context) {
    final trailing = this.trailing;
    final line = trailing == null
        ? label
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: label),
              SizedBox(width: labelGap.toDouble()),
              trailing,
            ],
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 1,
          child: spinning
              ? InlineSpinner(color: accent)
              : Text(
                  glyph,
                  style: TextStyle(color: accent, fontWeight: FontWeight.bold),
                ),
        ),
        const SizedBox(width: 1),
        Expanded(
          child: secondLine == null
              ? line
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [line, secondLine!],
                ),
        ),
      ],
    );
  }
}

/// A [RowFact] in its own ink.
@view
class RowFactView extends StatelessComponent {
  const RowFactView(this.fact, {super.key});

  final RowFact fact;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return switch (fact) {
      ExitFact(:final status) => Text(
        status.text,
        style: bold.copyWith(color: theme.danger.text),
      ),
      ChangeFact(:final added, :final removed) => SpanLine(
        TextSpan(
          style: bold,
          children: [
            TextSpan(
              text: '+$added',
              style: TextStyle(color: theme.diffAddedSign),
            ),
            if (removed != null)
              TextSpan(
                text: ' −$removed',
                style: TextStyle(color: theme.diffRemovedSign),
              ),
          ],
        ),
      ),
    };
  }
}

/// `Esc Stop` on a running row: the key stops the turn, and so does a click.
@view
class StopButton extends StatelessComponent {
  const StopButton({required this.onStop, super.key});

  static const KeyHint hint = KeyHint('Esc', 'Stop');

  final VoidCallback onStop;

  @override
  Component build(BuildContext context) =>
      KeyHintButton(hint: hint, onTap: onStop);
}
