import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// A live system row outside the conversation's selectable history.
@view
class SandboxSetupRow extends StatelessComponent {
  const SandboxSetupRow({
    required this.column,
    required this.readiness,
    required this.onAnswer,
    super.key,
  });

  final ChatColumn column;
  final SandboxReadiness readiness;
  final void Function(SandboxSetupAction) onAnswer;

  @override
  Component build(BuildContext context) {
    final message = switch (readiness) {
      SandboxAwaitingInitialization() =>
        'Allow Bestie to set up the sandbox? '
            'Without admin setup, some common commands and runtimes may fail. '
            'Admin setup grants lasting read access to parent folder '
            'attributes. Sandboxed tools stay unavailable until setup.',
      SandboxPreparingHost() =>
        'Preparing the sandbox… This can take a few minutes on Windows.',
      SandboxProvisioning() => 'Starting the sandbox for this session…',
      SandboxInitializationFailed(:final reason) =>
        'Sandbox setup failed. $reason',
      SandboxDisabled() ||
      SandboxReady() ||
      SandboxInitializationSkipped() => null,
    };
    if (message == null) return const SizedBox.shrink();
    final theme = AppTheme.of(context);
    final actions = readiness.setupActions;
    final failed = readiness is SandboxInitializationFailed;
    return TimelineRow(
      column: column,
      role: TimelineRole.system,
      running: readiness is! SandboxSettled,
      highlight: RowHighlight.none,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            maxLines: failed ? 3 : null,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: failed ? theme.danger.text : theme.textMuted,
            ),
          ),
          if (actions.isNotEmpty)
            Row(
              children: [
                for (final action in actions)
                  AppButton(
                    dense: true,
                    label: switch (action) {
                      SandboxSetupAction.initialize =>
                        failed ? 'Retry' : 'Standard',
                      SandboxSetupAction.initializeWithParentAccess =>
                        'Admin (UAC)',
                      SandboxSetupAction.skip => 'Skip',
                    },
                    onPressed: () => onAnswer(action),
                  ),
                Expanded(
                  child: Text(
                    'Ctrl+P',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.textMuted),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
