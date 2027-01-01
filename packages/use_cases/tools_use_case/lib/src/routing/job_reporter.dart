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
  final _receipts = <ToolCallIdentity, _Receipt>{};

  Set<ToolCallIdentity> get outstanding => _receipts.keys.toSet();

  Future<void> drain() async {
    await Future.wait([
      for (final receipt in _receipts.values.toList()) _deliver(receipt),
    ]);
  }

  /// The background jobs still running, by the agent whose calls they were.
  ValueStream<Map<String, List<JobEntry>>> get held => _held.stream;

  void watch(JobEntry entry, {ToolRegistration? registration}) {
    final held = _held.value[entry.agentId] ?? const [];
    _emit({
      ..._held.value,
      entry.agentId: [...held, entry],
    });

    _requester.noteRunningInBackground(entry.runningInBackground);
    final receipt = _Receipt(entry, registration);
    _receipts[entry.identity] = receipt;
    unawaited(_deliver(receipt));
  }

  Future<void> dispose() => _held.close();

  Future<void> _deliver(_Receipt receipt) => receipt.saving ??= _save(
    receipt,
  ).whenComplete(() => receipt.saving = null);

  Future<void> _save(_Receipt receipt) async {
    try {
      final report = receipt.report ??= await _report(receipt.entry);
      final result = await _requester.deliverReport(report);
      if (result is JobSaveFailed) return;
      _receipts.remove(report.identity);
      receipt.registration?.release();
    } on Object {
      // The same receipt remains owed after a failed handoff to storage.
    }
  }

  Future<JobReport> _report(JobEntry entry) async {
    final outcome = await entry.job.settled;
    _requester.jobEnded(entry.identity);
    final remaining = [
      for (final held in _held.value[entry.agentId] ?? const <JobEntry>[])
        if (!identical(held, entry)) held,
    ];
    final next = {..._held.value}..remove(entry.agentId);
    if (remaining.isNotEmpty) next[entry.agentId] = remaining;
    _emit(next);
    final bytes =
        entry.call.name == 'bash' || outcome.contribution is RecordContribution
        ? await _records.extent(entry.identity)
        : null;
    return JobReport(
      identity: entry.identity,
      toolName: entry.call.name,
      arguments: entry.call.arguments,
      outcome: outcome,
      readableBytes: bytes,
    );
  }

  void _emit(Map<String, List<JobEntry>> held) {
    if (!_held.isClosed) _held.add(held);
  }
}

final class _Receipt {
  _Receipt(this.entry, this.registration);
  final JobEntry entry;
  final ToolRegistration? registration;
  JobReport? report;
  Future<void>? saving;
}
