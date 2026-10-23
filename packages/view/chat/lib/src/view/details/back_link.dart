import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The way back from a drilled step to its thread: `Esc` and a `‹` chip
/// leading the header.
@view
class BackLink extends StatelessComponent {
  const BackLink({required this.onTap, super.key});

  final VoidCallback onTap;

  static const KeyHint hint = KeyHint('Esc', '‹', icon: true);

  @override
  Component build(BuildContext context) =>
      KeyHintButton(hint: hint, onTap: onTap, chip: true);
}
