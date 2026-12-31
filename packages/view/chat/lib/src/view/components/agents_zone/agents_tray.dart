import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/agent_row.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_readings.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_tray.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The Agents tray: the primary, then each subagent, in [height] rows.
@view
class AgentsTray extends StatelessComponent {
  const AgentsTray({
    required this.zone,
    required this.height,
    required this.controller,
    super.key,
  });

  final AgentsZoneState zone;
  final int height;
  final ScrollController controller;

  @override
  Component build(BuildContext context) {
    final cubit = BlocProvider.of<ChatCubit>(context, listen: false);
    final agents = zone.agents;
    return ZoneTray(
      header: ZoneTrayHeader(title: 'Agents', hints: zone.hints),
      height: height,
      controller: controller,
      highlight: zone.agentIndex,
      rows: [
        for (var index = 0; index < agents.length; index++)
          AgentRow(
            key: ValueKey(agents[index].id),
            agent: agents[index],
            look: zone.agentLook(index),
            jobs: zone.jobsOf(agents[index].id).length,
            onTap: () => cubit.selectZoneAgent(index),
            onDismiss: agents[index].dismissible
                ? () => cubit.dismissVoice(agents[index].id)
                : null,
          ),
      ],
    );
  }
}
