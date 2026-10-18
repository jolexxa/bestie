import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/size_class.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A sunken block of [color] that holds verbatim text, padded like a card.
@view
class Well extends StatelessComponent {
  const Well({required this.color, required this.child, super.key});

  final Color color;
  final Component child;

  @override
  Component build(BuildContext context) {
    final columns = SizeClass.of(context).width.cardPaddingColumns.toDouble();
    return Container(
      color: color,
      padding: EdgeInsets.symmetric(
        horizontal: columns,
        vertical: cardPaddingRows.toDouble(),
      ),
      child: child,
    );
  }
}
