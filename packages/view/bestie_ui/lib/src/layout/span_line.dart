import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One clipped line of styled text.
@view
class SpanLine extends StatelessComponent {
  const SpanLine(this.text, {super.key});

  final InlineSpan text;

  @override
  Component build(BuildContext context) => SizedBox(
    height: 1,
    child: ClipRect(
      child: RichText(text: text, softWrap: false, maxLines: 1),
    ),
  );
}
