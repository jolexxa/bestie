import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

/// Stands in for the text field until the sandbox is initialized; the page
/// gives it the text field's room.
@view
class SandboxGateRow extends StatelessComponent {
  const SandboxGateRow({required this.readiness, super.key});

  final SandboxReadiness readiness;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final failed = readiness is SandboxInitializationFailed;
    final accent = failed ? theme.error : theme.accent.border;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('⛨ ', style: TextStyle(color: accent)),
        Text(
          'Sandbox',
          style: TextStyle(color: accent, fontWeight: FontWeight.bold),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: Text(
            readiness.gateHint,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.muted),
          ),
        ),
      ],
    );
  }
}

extension on SandboxReadiness {
  /// What the gate says while the sandbox stands here.
  String get gateHint => switch (this) {
    SandboxAwaitingInitialization() =>
      'Press Enter to initialize the sandbox (one-time administrator '
          'privileges required). This can take a few minutes on Windows.',
    SandboxPreparingHost() =>
      'Initializing the sandbox… this can take a few minutes on Windows.',
    SandboxProvisioning() => 'Provisioning the sandbox…',
    SandboxInitializationFailed(:final reason) =>
      'Sandbox initialization failed: $reason. Press Enter to try again.',
    SandboxReady() => '',
  };
}
