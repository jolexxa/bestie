import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/routing/job_stop_result.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

/// One unsettled job, the call that created it, and the tool it was made of.
@model
final class JobEntry {
  const JobEntry({
    required this.call,
    required this.definition,
    required this.identity,
    required this.job,
    required this.registration,
  });

  final ToolCall call;
  final ToolDefinition definition;
  final ToolCallIdentity identity;
  String get agentId => identity.agentId;
  final Job job;
  final ToolRegistration registration;

  bool recordsOutput(Contribution? contribution) =>
      contribution is RecordContribution ||
      ToolOutputKind.fromTool(call.name) == ToolOutputKind.shell;

  /// The notice that this job has left its call behind, labeled as its row
  /// reads.
  JobRunningInBackground get runningInBackground =>
      JobRunningInBackground.stamped(
        identity: identity,
        toolName: call.name,
        arguments: call.arguments,
        definition: definition,
      );
}

/// Router-private ownership of every unsettled tool job.
@PartOf(ToolsUseCase)
final class JobManager {
  final Map<ToolCallIdentity, JobEntry> _entries = {};
  final _unknown = <ToolCallIdentity>{};
  Set<ToolCallIdentity> get unknown => Set.unmodifiable(_unknown);
  final _changes = StreamController<List<JobEntry>>.broadcast();

  Stream<List<JobEntry>> get jobs => _changes.stream;

  bool add(JobEntry entry) {
    if (_entries.containsKey(entry.identity) ||
        _unknown.contains(entry.identity)) {
      return false;
    }
    _entries[entry.identity] = entry;
    _emit();
    unawaited(
      entry.job.settled.whenComplete(() {
        final key = entry.identity;
        if (entry.job.outcome is JobReleaseUnknown) _unknown.add(key);
        if (identical(_entries[key], entry)) {
          _entries.remove(key);
          _emit();
        }
      }),
    );
    return true;
  }

  List<JobEntry> get entries => List.unmodifiable(_entries.values);

  /// Stops every held job. Settled jobs no-op.
  void stopAll() {
    for (final entry in _entries.values.toList()) {
      entry.job.stop();
    }
  }

  /// Stops the jobs of the abandoned calls still held.
  void stop(ToolCallsAbandoned abandoned) {
    abandoned.calls.forEach(stopCall);
  }

  JobStopResult stopCall(ToolCallIdentity identity) {
    final entry = _entries[identity];
    if (entry == null) return const NoJobsRunning();
    entry.job.stop();
    return const JobsStopping();
  }

  Future<void> dispose() => _changes.close();

  void _emit() {
    if (!_changes.isClosed) _changes.add(entries);
  }
}
