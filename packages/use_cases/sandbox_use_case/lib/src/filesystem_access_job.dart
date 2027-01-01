import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/src/sandbox_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Stopping withdraws the request. Settlement waits for any rollback.
@PartOf(SandboxUseCase)
final class FilesystemAccessJob implements Job {
  FilesystemAccessJob(this._approvals, this.id);

  final ApprovalRepository _approvals;
  final String id;
  final Completer<JobOutcome> _settled = Completer<JobOutcome>();
  JobOutcome? _outcome;

  @override
  JobOutcome? get outcome => _outcome;

  @override
  Future<JobOutcome> get settled => _settled.future;

  /// Access decisions stay in the foreground.
  @override
  Future<String> get inBackground => Completer<String>().future;

  void complete(JobOutcome outcome) {
    if (_settled.isCompleted) return;
    _outcome = outcome;
    _settled.complete(outcome);
  }

  @override
  void stop() {
    if (_settled.isCompleted) return;
    _approvals.withdraw(id);
  }
}
