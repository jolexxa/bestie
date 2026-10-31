import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_row.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// A job in the Jobs tray, spinning while it runs.
@view
class JobRow extends StatelessComponent {
  const JobRow({
    required this.job,
    required this.look,
    required this.onTap,
    super.key,
  });

  final JobRunningInBackground job;
  final ZoneRowLook look;
  final VoidCallback onTap;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return ZoneRow(
      look: look,
      onTap: onTap,
      child: ActivityStubRow(
        accent: theme.info.text,
        glyph: '',
        spinning: true,
        label: ActivityLabel(
          job.labelSpans,
          literal: look.lit ? theme.text : theme.textSecondary,
          value: look.lit ? theme.textSecondary : theme.textMuted,
          bold: look == ZoneRowLook.focused,
        ),
      ),
    );
  }
}
