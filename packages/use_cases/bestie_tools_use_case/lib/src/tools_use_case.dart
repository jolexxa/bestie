import 'dart:async';

import 'package:bestie_tools_use_case/src/routing/tool_router.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Feature use case for the tool system: it takes the calls a [ToolRequester]
/// makes, hands each to the feature that owns that tool, and owns every job
/// those calls become until it settles.
///
/// A call whose job outlives the call it came from is reported back to the
/// requester rather than answered in place, so the tools a conversation
/// started keep running while the conversation moves on.
@useCase
class ToolsUseCase implements CommandContribution {
  ToolsUseCase({
    required ToolRequester agents,
    required List<ToolResponder> responders,
  }) : _router = ToolRouter(requester: agents, responders: responders) {
    _activeJobs = BehaviorSubject.seeded(_router.entries.length);
    _jobsSub = _router.jobs
        .map((entries) => entries.length)
        .listen(_activeJobs.add);
    commands = List.unmodifiable([
      Command(
        id: 'tools.stopJobs',
        title: 'Stop all jobs',
        glyph: '▣',
        shortcut: 'Esc',
        description: 'Cancel every background tool job',
        group: 'Tools',
        availability: activeJobs.map(_gateOnJobs),
        body: CommandFlow(invoke: _stopAllJobs),
      ),
    ]);
  }

  final ToolRouter _router;
  late final BehaviorSubject<int> _activeJobs;
  late final StreamSubscription<int> _jobsSub;

  @override
  late final List<Command> commands;

  /// How many jobs are unsettled, as it changes.
  ValueStream<int> get activeJobs => _activeJobs.stream;

  /// Stops every job, wherever it runs — pending-call and background alike.
  void stopJobs() => _router.stopAllJobs();

  Future<void> dispose() async {
    await _jobsSub.cancel();
    await _activeJobs.close();
    await _router.dispose();
  }

  static Availability _gateOnJobs(int count) =>
      count > 0 ? const Available() : const Unavailable('no active jobs');

  Future<CommandResult> _stopAllJobs(Answers answers) async {
    if (activeJobs.value == 0) return const CommandRejected('no active jobs');
    stopJobs();
    return const CommandRan();
  }
}
