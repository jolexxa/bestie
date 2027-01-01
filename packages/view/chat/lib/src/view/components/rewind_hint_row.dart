import 'package:agent_repository/agent_repository.dart' show RewindConfirmation;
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

/// The work this rewind would stop, in the composer's existing space.
@view
class RewindWarning extends StatelessComponent {
  const RewindWarning({
    required this.impact,
    required this.onConfirm,
    required this.onCancel,
    super.key,
  });

  final RewindConfirmation impact;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    const confirm = KeyHint('Enter', 'Confirm');
    const cancel = KeyHint('Esc', 'Cancel');
    final agents = impact.workers.length;
    final jobs = impact.jobCount;
    final work = [
      if (agents == 1) '1 agent' else if (agents > 1) '$agents agents',
      if (jobs == 1) '1 job' else if (jobs > 1) '$jobs jobs',
    ].join(' and ');
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Stops $work',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: theme.danger.text,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (constraints.maxHeight >= 2)
            Row(
              children: [
                KeyHintButton(
                  hint: confirm,
                  onTap: onConfirm,
                ),
                if (constraints.maxWidth >=
                    confirm.width + hintGap + cancel.width) ...[
                  SizedBox(width: hintGap.toDouble()),
                  KeyHintButton(
                    hint: cancel,
                    onTap: onCancel,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
