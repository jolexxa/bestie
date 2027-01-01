import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

/// Produces reports for background jobs and nothing else.
///
/// A report is the deferred answer to a call the requester already stopped
/// waiting on, so it goes straight back to whoever made that call.
@PartOf(ToolsUseCase)
final class JobReporter {
  JobReporter({
    required ToolRequester requester,
    required ToolRecordIndex records,
  }) : _requester = requester,
       _records = records;

  final ToolRecordIndex _records;

  final ToolRequester _requester;
  final _held = BehaviorSubject<Map<String, List<JobEntry>>>.seeded(const {});
  bool _disposed = false;

  /// The background jobs still running, by the agent whose calls they were.
  ValueStream<Map<String, List<JobEntry>>> get held => _held.stream;

  void watch(JobEntry entry) {
    final held = _held.value[entry.agentId] ?? const [];
    _emit({
      ..._held.value,
      entry.agentId: [...held, entry],
    });

    _requester.noteRunningInBackground(entry.runningInBackground);
    unawaited(_reportWhenSettled(entry));
  }

  Future<void> dispose() {
    _disposed = true;
    return _held.close();
  }

  /// Delivers [entry]'s outcome once it settles.
  Future<void> _reportWhenSettled(JobEntry entry) async {
    final outcome = await entry.job.settled;
    final bytes =
        entry.call.name == 'bash' || outcome.contribution is RecordContribution
        ? await _records.extent(entry.identity)
        : null;
    final remaining = [
      for (final held in _held.value[entry.agentId] ?? const <JobEntry>[])
        if (!identical(held, entry)) held,
    ];
    final next = {..._held.value}..remove(entry.agentId);
    if (remaining.isNotEmpty) next[entry.agentId] = remaining;
    _emit(next);
    if (_disposed) return;
    _requester.deliverReport(
      JobReport(
        conversationId: entry.conversationId,
        agentId: entry.agentId,
        callId: entry.call.id,
        toolName: entry.call.name,
        arguments: entry.call.arguments,
        outcome: outcome,
        outstanding: remaining.length,
        readableBytes: bytes,
      ),
    );
  }

  void _emit(Map<String, List<JobEntry>> held) {
    if (!_held.isClosed) _held.add(held);
  }
}
