import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/src/sandbox_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// A filesystem access call as its job: open while the user is being asked,
/// settled by their answer, or canceled when the call is stopped first.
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

  /// Never: the user's answer is the call's answer.
  @override
  Future<String> get inBackground => Completer<String>().future;

  /// Settles with [outcome]; later outcomes are dropped.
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
