import 'dart:async';

import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';
import 'package:tools_use_case/src/records/tool_record_attachment.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/job_drain.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/routing/job_stop_result.dart';
import 'package:tools_use_case/src/routing/tool_router.dart';
import 'package:tools_use_case/src/tools_config_keys.dart';

/// Feature use case for the tool system: it takes the calls a [ToolRequester]
/// makes, hands each to the feature that owns that tool, and owns every job
/// those calls become until it settles.
///
/// A call whose job outlives the call it came from is reported back to the
/// requester rather than answered in place, so the tools a conversation
/// started keep running while the conversation moves on.
///
/// It also keeps what settled calls left on disk, so the newest text records
/// are warm when the inspector asks for them.
@useCase
class ToolsUseCase implements CommandContribution {
  ToolsUseCase({
    required BuiltInServerRepository server,
    required OSPlatformRepository platform,
    required ToolRequester agents,
    required ToolOutputAccess outputs,
    required ToolRecordRepository records,
    required ConversationLayout layout,
    required Map<String, ToolResponder> responders,
    required ConfigKeyResolver config,
    required ToolsConfigKeys configKeys,
  }) : _records = ToolRecordIndex(
         outputs: outputs,
         records: records,
         layout: layout,
         config: config,
         configKeys: configKeys,
       ) {
    _router = ToolRouter(
      gpu: GpuQueue(server, platform),
      requester: agents,
      responders: responders,
      records: _records,
    );
    _activeJobs = BehaviorSubject.seeded(_router.entries.length);
    _jobsSub = _router.jobs
        .map((entries) => entries.length)
        .listen(_activeJobs.add);
    _backgroundJobs = BehaviorSubject.seeded(_byAgent(_router.held.value));
    _heldSub = _router.held.skip(1).map(_byAgent).listen(_backgroundJobs.add);
    commands = List.unmodifiable([
      Command(
        id: 'tools.stopJobs',
        title: 'Stop all jobs',
        glyph: '▣',
        description: 'Cancel every background tool job',
        group: 'Tools',
        availability: activeJobs.map(_gateOnJobs),
        body: CommandFlow(invoke: _stopAllJobs),
      ),
    ]);
  }

  final ToolRecordIndex _records;
  late final ToolRouter _router;
  late final BehaviorSubject<int> _activeJobs;
  late final StreamSubscription<int> _jobsSub;
  late final BehaviorSubject<Map<AgentSessionId, List<JobRunningInBackground>>>
  _backgroundJobs;
  late final StreamSubscription<void> _heldSub;

  @override
  late final List<Command> commands;

  /// How many jobs are unsettled, as it changes.
  ValueStream<int> get activeJobs => _activeJobs.stream;

  /// The jobs running in the background, labeled as their rows are, by the
  /// agent whose calls they were.
  ValueStream<Map<AgentSessionId, List<JobRunningInBackground>>>
  get backgroundJobs => _backgroundJobs.stream;

  /// Stops every job, wherever it runs — pending-call and background alike.
  void stopJobs() => _router.stopAllJobs();

  /// Stops the one background [job], leaving the rest running.
  JobStopResult stopJob(JobRunningInBackground job) => _router.stopJob(job);

  /// Stops the background jobs of [agent], leaving every other agent's.
  JobStopResult stopJobsOf(AgentSessionId agent) => _router.stopJobsOf(agent);

  /// What the call [callId] of [agentId] has to show of the text it left on
  /// disk, as it is read back.
  Stream<ToolRecordAttachment> watchRecord(
    String callId, {
    required String agentId,
  }) => _records.watch(callId, agentId: agentId);

  void freeze() => _router.freeze();

  /// Freezes launches and retains failed receipts for another close attempt.
  Future<JobDrain> drain() => _router.drain();

  Set<ToolCallIdentity> get unresolved => _router.unresolved;

  Future<void> dispose() async {
    await _jobsSub.cancel();
    await _activeJobs.close();
    await _heldSub.cancel();
    await _backgroundJobs.close();
    await _records.dispose();
    await _router.dispose();
  }

  static Map<AgentSessionId, List<JobRunningInBackground>> _byAgent(
    Map<String, List<JobEntry>> held,
  ) => {
    for (final MapEntry(key: agentId, value: entries) in held.entries)
      agentId: [
        for (final entry in entries) entry.runningInBackground,
      ],
  };

  static Availability _gateOnJobs(int count) =>
      count > 0 ? const Available() : const Unavailable('no active jobs');

  Future<CommandResult> _stopAllJobs(Answers answers) async {
    if (activeJobs.value == 0) return const CommandRejected('no active jobs');
    stopJobs();
    return const CommandRan();
  }
}
