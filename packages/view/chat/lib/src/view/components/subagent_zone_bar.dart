import 'dart:math' as math;

import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// The agents zone: a Primary row for the main conversation, then one row
/// per subagent; with the jobs in focus, the highlighted agent's jobs.
@view
class SubagentZoneBar extends StatefulComponent {
  const SubagentZoneBar({required this.state, required this.rows, super.key});

  final ChatState state;

  /// Most rows the bar shows; the screen's drop order decides.
  final int rows;

  @override
  State<SubagentZoneBar> createState() => _SubagentZoneBarState();
}

class _SubagentZoneBarState extends State<SubagentZoneBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  AgentsZoneState get zone => component.state.zone;

  @override
  Component build(BuildContext context) {
    if (!zone.shown) return const SizedBox();

    final cubit = BlocProvider.of<ChatCubit>(context, listen: false);
    final theme = AppTheme.of(context);

    final rows = switch (zone) {
      BrowsingJobs(:final highlightedJobs) => [
        for (var i = 0; i < highlightedJobs.length; i++)
          _jobRow(cubit, theme, i, highlightedJobs[i]),
      ],
      _ => [
        for (var i = 0; i < zone.agents.length; i++)
          _agentRow(cubit, theme, i, zone.agents[i]),
      ],
    };
    final visibleRows = math.min(rows.length, component.rows);
    final overflowing = rows.length > visibleRows;

    final Component body;
    if (overflowing) {
      _keepHighlightVisible();
      body = AppScrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          child: Padding(
            padding: const EdgeInsets.only(right: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      );
    }

    return SelectableHandler(
      selected: zone is ZoneFocused,
      onKey: (event) => _handleKey(event, cubit),
      child: Container(
        height: visibleRows.toDouble(),
        color: theme.surfaceRaised,
        child: body,
      ),
    );
  }

  void _keepHighlightVisible() {
    final row = switch (zone) {
      BrowsingJobs(:final data) => data.jobIndex,
      _ => zone.agentIndex,
    }.toDouble();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollController.ensureVisible(itemOffset: row, itemExtent: 1);
    });
  }

  bool _handleKey(KeyboardEvent event, ChatCubit cubit) {
    // Plain arrows browse the zone; Shift+arrows belong to chat-row selection.
    if (event.matches(LogicalKey.arrowUp, shift: false)) {
      cubit.zoneUp();
      return true;
    }
    if (event.matches(LogicalKey.arrowDown, shift: false)) {
      cubit.zoneDown();
      return true;
    }
    if (event.matches(LogicalKey.arrowRight, shift: false)) {
      cubit.zoneIntoJobs();
      return true;
    }
    if (event.matches(LogicalKey.arrowLeft, shift: false)) {
      cubit.zoneBackToAgents();
      return true;
    }
    if (event.matches(LogicalKey.escape) && zone.escape is! NothingToStop) {
      cubit.zoneStop();
      return true;
    }
    return false;
  }

  Component _agentRow(
    ChatCubit cubit,
    AppThemeData theme,
    int index,
    ZoneAgent agent,
  ) {
    return _row(
      theme,
      look: zone.agentLook(index),
      onTap: () => cubit.selectZoneAgent(index),
      leading: switch (agent) {
        PrimaryAgent() => Text(' ◆ ', style: TextStyle(color: theme.primary)),
        SubagentAgent(:final summary) => _statusGlyph(theme, summary.status),
      },
      label: switch (agent) {
        PrimaryAgent() => 'Primary',
        SubagentAgent(:final summary) => summary.name,
      },
      jobs: zone.jobsOf(agent.id).length,
    );
  }

  Component _jobRow(
    ChatCubit cubit,
    AppThemeData theme,
    int index,
    JobRunningInBackground job,
  ) => _row(
    theme,
    look: zone.jobLook(index),
    onTap: () => cubit.selectZoneJob(index),
    leading: const Text('   '),
    label: job.labelText,
    jobs: 0,
  );

  Component _statusGlyph(AppThemeData theme, SubagentStatus status) =>
      switch (status) {
        // A live subagent uses the same inline spinner as the rest of the
        // app.
        SubagentStatus.running => Row(
          children: [
            const Text(' '),
            InlineSpinner(color: theme.primary),
            const Text(' '),
          ],
        ),
        SubagentStatus.completed => Text(
          ' ✓ ',
          style: TextStyle(color: theme.success.text),
        ),
        SubagentStatus.failed => Text(
          ' ✗ ',
          style: TextStyle(color: theme.error),
        ),
      };

  Component _row(
    AppThemeData theme, {
    required ZoneRowLook look,
    required VoidCallback onTap,
    required Component leading,
    required String label,
    required int jobs,
  }) {
    final highlighted = look != ZoneRowLook.rest;
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) {
        final background = highlighted
            ? theme.surfaceSelected
            : hovered
            ? theme.surfaceRaisedHover
            : null;
        return Container(
          color: background,
          child: Row(
            children: [
              leading,
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: highlighted ? theme.onBackground : theme.onSurface,
                    fontWeight: highlighted
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
              if (jobs > 0)
                Text(
                  ' ${jobCountReading(jobs)} ',
                  style: TextStyle(color: theme.textFaint),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// How many jobs a zone row has running, as its trailing count reads.
String jobCountReading(int jobs) => jobs == 1 ? '1 job' : '$jobs jobs';
