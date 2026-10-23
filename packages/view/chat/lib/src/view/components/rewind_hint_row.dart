import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Stands in for the text field while the user picks a message to rewind to.
/// The page gives it the text field's room, so the chat list holds still.
@view
class RewindHintRow extends StatelessComponent {
  const RewindHintRow({super.key});

  static const List<KeyHint> hints = [
    KeyHint('↑↓', 'Pick'),
    KeyHint('Enter', 'Rewind'),
    KeyHint('Esc', 'Cancel'),
  ];

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('⟲ ', style: TextStyle(color: theme.danger.text)),
        Text(
          'Rewind',
          style: TextStyle(
            color: theme.danger.text,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: 2),
        Expanded(child: const KeyHintLine(hints)),
      ],
    );
  }
}
