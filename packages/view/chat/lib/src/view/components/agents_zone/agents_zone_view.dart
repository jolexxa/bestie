import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/agents_tray.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/jobs_tray.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_fit.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_readings.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_summary.dart';
import 'package:bestie_chat_view/src/view/components/agents_zone/zone_tray.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The agents & jobs zone: the Agents and Jobs trays side by side when
/// [fit] holds both, else one at a time; a summary row when [rows] is one.
@view
class AgentsZoneView extends StatefulComponent {
  const AgentsZoneView({
    required this.state,
    required this.fit,
    required this.rows,
    super.key,
  });

  final ChatState state;
  final ZoneFit fit;

  /// Rows the zone gets, its header's included.
  final int rows;

  @override
  State<AgentsZoneView> createState() => _AgentsZoneViewState();
}

class _AgentsZoneViewState extends State<AgentsZoneView> {
  final ScrollController _agentsScroll = ScrollController();
  final ScrollController _jobsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _agentsScroll.addListener(_onAgentsScrolled);
  }

  @override
  void dispose() {
    _agentsScroll
      ..removeListener(_onAgentsScrolled)
      ..dispose();
    _jobsScroll.dispose();
    super.dispose();
  }

  void _onAgentsScrolled() => setState(() {});

  AgentsZoneState get zone => component.state.zone;

  int get bodyRows => component.rows - 1;

  /// The agent row the bridge to the Jobs tray rides, as it scrolled.
  int get bridgeRow =>
      zone.agentIndex -
      (zone.agents.length > bodyRows ? _agentsScroll.offset.toInt() : 0);

  @override
  Component build(BuildContext context) {
    final cubit = BlocProvider.of<ChatCubit>(context, listen: false);
    return SelectableHandler(
      selected: zone is ZoneFocused,
      onKey: (event) => KeyAction.handleEvent(event, _keys(cubit)),
      child: bodyRows <= 0
          ? ZoneSummary(zone: zone)
          : switch (component.fit) {
              final TwoTrays trays => _twoTrays(AppTheme.of(context), trays),
              OneTray() when zone is BrowsingJobs => _jobsTray(
                ZoneTrayHeader(
                  title: '${zone.highlightedAgent.label} › Jobs',
                  hints: zone.hints,
                ),
              ),
              OneTray() => _agentsTray(),
            },
    );
  }

  /// Shift+arrows are left to chat-row selection.
  List<KeyAction> _keys(ChatCubit cubit) => [
    KeyAction(label: 'Up', key: LogicalKey.arrowUp, onActivate: cubit.zoneUp),
    KeyAction(
      label: 'Down',
      key: LogicalKey.arrowDown,
      onActivate: cubit.zoneDown,
    ),
    KeyAction(
      label: 'Jobs',
      key: LogicalKey.arrowRight,
      onActivate: cubit.zoneIntoJobs,
    ),
    KeyAction(
      label: 'Agents',
      key: LogicalKey.arrowLeft,
      onActivate: cubit.zoneBackToAgents,
    ),
    if (zone.dismissibleVoice case final id?)
      KeyAction(
        label: 'Dismiss',
        key: LogicalKey.delete,
        onActivate: () => cubit.dismissVoice(id),
      ),
    KeyAction(
      label: 'Stop',
      key: LogicalKey.escape,
      onActivate: cubit.zoneStop,
      enabled: zone.escape is! NothingToStop,
    ),
  ];

  Component _twoTrays(AppThemeData theme, TwoTrays trays) => Stack(
    children: [
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: trays.agentsWidth.toDouble(),
        child: _agentsTray(),
      ),
      if (bridgeRow >= 0 && bridgeRow < bodyRows)
        Positioned(
          left: trays.agentsWidth.toDouble(),
          top: 1 + bridgeRow.toDouble(),
          width: labelGap.toDouble(),
          height: 1,
          child: Container(color: theme.surfaceSelected),
        ),
      Positioned(
        left: trays.jobsLeft.toDouble(),
        top: 0,
        bottom: 0,
        width: trays.jobsWidth.toDouble(),
        child: _jobsTray(
          ZoneTrayHeader(title: 'Jobs', subtitle: zone.highlightedAgent.label),
        ),
      ),
    ],
  );

  Component _agentsTray() =>
      AgentsTray(zone: zone, height: bodyRows, controller: _agentsScroll);

  Component _jobsTray(ZoneTrayHeader header) => JobsTray(
    zone: zone,
    header: header,
    height: bodyRows,
    controller: _jobsScroll,
  );
}
