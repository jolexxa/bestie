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
    super.key,
  });

  /// The primary's glyph.
  static const String heart = '♥';

  final ZoneAgent agent;
  final ZoneRowLook look;
  final int jobs;
  final VoidCallback onTap;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final nameStyle = TextStyle(
      color: look.lit ? theme.text : theme.textSecondary,
      fontWeight: FontWeight.bold,
    );
    final summary = switch (agent) {
      PrimaryAgent() => null,
      SubagentAgent(:final summary) => summary,
    };
    final status = summary?.status;
    final headline = summary?.headline;
    return ZoneRow(
      look: look,
      onTap: onTap,
      child: ActivityStubRow(
        accent: switch (status) {
          null => theme.accent.text,
          SubagentStatus.running => theme.info.text,
          SubagentStatus.completed => theme.success.text,
          SubagentStatus.failed => theme.danger.text,
        },
        glyph: switch (status) {
          null => heart,
          SubagentStatus.running => summary!.persistent ? '●' : '',
          SubagentStatus.completed => '✓',
          SubagentStatus.failed => '✗',
        },
        spinning: status == SubagentStatus.running && !summary!.persistent,
        label: Row(
          children: [
            Text('${agent.name}', style: nameStyle),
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
