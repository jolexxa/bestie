import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_readings.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_tray.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The zone in one row: how many subagents are running, and its hints.
@view
class ZoneSummary extends StatelessComponent {
  const ZoneSummary({required this.zone, super.key});

  final AgentsZoneState zone;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final agent = zone.highlightedAgent;
    return Container(
      color: theme.surfaceRaised,
      child: ZoneTrayHeader(
        title: agent.isVoice ? agent.label : 'Agents',
        reading: zone.running == 0
            ? null
            : Row(
                children: [
                  InlineSpinner(color: theme.info.text),
                  Text(
                    ' ${zone.running} running',
                    style: TextStyle(color: theme.textSecondary),
                  ),
                ],
              ),
        hints: zone.hints,
      ),
    );
  }
}
