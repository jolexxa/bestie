import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A rule across the chat column with an inset label, marking a point in the
/// transcript rather than a message.
@view
class TimelineMarker extends StatelessComponent {
  const TimelineMarker({
    required this.label,
    required this.selected,
    this.body,
    super.key,
  });

  final TextSpan label;
  final bool selected;
  final Component? body;

  @override
  Component build(BuildContext context) {
    final ruleColor = AppTheme.of(context).borderSubtle;
    final labelStyle = selected
        ? const TextStyle(fontWeight: FontWeight.bold)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Container(height: 1, color: ruleColor)),
            const SizedBox(width: 1),
            RichText(
              text: TextSpan(style: labelStyle, children: [label]),
            ),
            const SizedBox(width: 1),
            Expanded(child: Container(height: 1, color: ruleColor)),
          ],
        ),
        if (body case final Component body) body,
      ],
    );
  }
}
