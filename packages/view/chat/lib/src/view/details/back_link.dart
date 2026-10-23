import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The way back from a drilled step to its thread: a `‹` chip leading the
/// header, lifting under the mouse like any other.
@view
class BackLink extends StatelessComponent {
  const BackLink({required this.onTap, super.key});

  final VoidCallback onTap;

  static const String glyph = '‹';

  @override
  Component build(BuildContext context) =>
      Chip(label: glyph, active: false, onTap: onTap);
}
