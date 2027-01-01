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
  });

  final ToolCall call;
  final ToolDefinition definition;
  final ToolCallIdentity identity;
  String get conversationId => identity.conversationId;
  String get agentId => identity.agentId;
  final Job job;

  /// The notice that this job has left its call behind, labeled as its row
  /// reads.
  JobRunningInBackground get runningInBackground =>
      JobRunningInBackground.stamped(
        conversationId: conversationId,
        agentId: agentId,
        callId: call.id,
        toolName: call.name,
        arguments: call.arguments,
        definition: definition,
      );
}

/// Router-private ownership of every unsettled tool job.
@PartOf(ToolsUseCase)
final class JobManager {
  final Map<String, JobEntry> _entries = {};
  final _changes = StreamController<List<JobEntry>>.broadcast();

  Stream<List<JobEntry>> get jobs => _changes.stream;

  void add(JobEntry entry) {
    _entries[_key(entry)] = entry;
    _emit();
    unawaited(
      entry.job.settled.whenComplete(() {
        final key = _key(entry);
        if (identical(_entries[key], entry)) {
          _entries.remove(key);
          _emit();
        }
      }),
    );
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
    for (final callId in abandoned.callIds) {
      stopCall(
        conversationId: abandoned.conversationId,
        agentId: abandoned.agentId,
        callId: callId,
      );
    }
  }

  /// Stops the job of one call, if it is still held.
  JobStopResult stopCall({
    required String conversationId,
    required String agentId,
    required String callId,
  }) {
    final entry = _entries[_keyOf(conversationId, agentId, callId)];
    if (entry == null) return const NoJobsRunning();
    entry.job.stop();
    return const JobsStopping();
  }

  Future<void> dispose() => _changes.close();

  void _emit() {
    if (!_changes.isClosed) _changes.add(entries);
  }

  String _key(JobEntry entry) =>
      _keyOf(entry.conversationId, entry.agentId, entry.call.id);

  static String _keyOf(String conversationId, String agentId, String callId) =>
      '$conversationId/$agentId/$callId';
}
