import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/job_row.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_tray.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The Jobs tray: the highlighted agent's jobs under [header], in [height]
/// rows.
@view
class JobsTray extends StatelessComponent {
  const JobsTray({
    required this.zone,
    required this.header,
    required this.height,
    required this.controller,
    super.key,
  });

  final AgentsZoneState zone;
  final Component header;
  final int height;
  final ScrollController controller;

  @override
  Component build(BuildContext context) {
    final cubit = BlocProvider.of<ChatCubit>(context, listen: false);
    final jobs = zone.highlightedJobs;
    return ZoneTray(
      header: header,
      height: height,
      controller: controller,
      highlight: zone.jobIndex,
      empty: 'No jobs',
      rows: [
        for (var index = 0; index < jobs.length; index++)
          JobRow(
            job: jobs[index],
            look: zone.jobLook(index),
            onTap: () => cubit.selectZoneJob(index),
          ),
      ],
    );
  }
}
