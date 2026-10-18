import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// An interpolated activity label, its literal text in [accent] and its
/// argument values in [muted].
@view
class ActivityLabel extends StatelessComponent {
  const ActivityLabel(
    this.spans, {
    required this.accent,
    required this.muted,
    super.key,
  });

  final List<LabelSpan> spans;
  final Color accent;
  final Color muted;

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final span in fitLabel(spans, constraints.maxWidth.floor()))
          Text(
            span.text,
            style: TextStyle(
              color: span.role == SpanRole.literal ? accent : muted,
            ),
          ),
      ],
    ),
  );
}

/// Shared one-line layout for an activity stub (a reasoning run or tool call)
/// in the chat column.
@view
class ActivityStubRow extends StatelessComponent {
  const ActivityStubRow({
    required this.running,
    required this.accent,
    required this.glyph,
    required this.label,
    this.secondLine,
    super.key,
  });

  final bool running;

  /// Color of the leading glyph / spinner — the call's status color.
  final Color accent;

  /// Glyph shown when not [running].
  final String glyph;

  final Component label;

  /// Optional line rendered under [label], indented to match.
  final Component? secondLine;

  @override
  Component build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 1,
          child: running
              ? InlineSpinner(color: accent)
              : Text(glyph, style: TextStyle(color: accent)),
        ),
        const SizedBox(width: 1),
        Expanded(
          child: secondLine == null
              ? label
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [label, secondLine!],
                ),
        ),
      ],
    );
  }
}
