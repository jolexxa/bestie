import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_readings.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_row.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// An agent in the Agents tray: its status, its name and what it is up to,
/// and how many jobs it has running.
@view
class AgentRow extends StatelessComponent {
  const AgentRow({
    required this.agent,
    required this.look,
    required this.jobs,
    required this.onTap,
    this.onDismiss,
    super.key,
  });

  /// The primary's glyph.
  static const String heart = '♥';

  final ZoneAgent agent;
  final ZoneRowLook look;
  final int jobs;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final nameStyle = TextStyle(
      color: look.lit ? theme.text : theme.textSecondary,
      fontWeight: FontWeight.bold,
    );
    final summary = agent.summary;
    final status = summary?.status;
    final headline = summary?.headline;
    final callState = switch (status) {
      VoiceStatus.ending => ' · Ending',
      VoiceStatus.ended => ' · Ended',
      _ => null,
    };
    return ZoneRow(
      look: look,
      onTap: onTap,
      onDismiss: onDismiss,
      child: ActivityStubRow(
        accent: switch (status) {
          null => theme.accent.text,
          WorkerStatus.running || VoiceStatus.active => theme.info.text,
          VoiceStatus.ending || VoiceStatus.ended => theme.textMuted,
          WorkerStatus.completed => theme.success.text,
          WorkerStatus.failed => theme.danger.text,
        },
        glyph: switch (status) {
          null => heart,
          VoiceStatus.active => '●',
          VoiceStatus.ending => '…',
          VoiceStatus.ended => '○',
          WorkerStatus.running => '',
          WorkerStatus.completed => '✓',
          WorkerStatus.failed => '✗',
        },
        spinning: status == WorkerStatus.running,
        label: Row(
          children: [
            Text(agent.label, style: nameStyle),
            if (callState != null)
              Text(callState, style: TextStyle(color: theme.textMuted)),
            if (headline != null) ...[
              const SizedBox(width: 1),
              Expanded(
                child: ActivityLabel(
                  [LabelSpan(headline, SpanRole.value)],
                  literal: theme.textMuted,
                  value: theme.textMuted,
                ),
              ),
            ],
          ],
        ),
        trailing: jobs == 0
            ? null
            : Text(
                jobs.jobCountReading,
                style: TextStyle(color: theme.textFaint),
              ),
      ),
    );
  }
}
