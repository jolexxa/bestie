import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';

/// Identity is local to the owning application session.
@model
sealed class ApprovalRequest {
  const ApprovalRequest({
    required this.id,
    required this.reason,
    required this.agentId,
    this.callId,
  });
  final String id;
  final String reason;
  final String agentId;
  final String? callId;
}

@model
final class FilesystemApproval extends ApprovalRequest {
  const FilesystemApproval({
    required super.id,
    required super.agentId,
    required super.reason,
    required this.path,
    required this.shownPath,
    super.callId,
    this.create = false,
    this.mode = AccessMode.write,
    this.kind = TargetKind.directory,
    this.scope = GrantScope.persistent,
  });
  final String path;
  final String shownPath;
  final bool create;
  final AccessMode mode;
  final TargetKind kind;

  String get rights => switch (mode) {
    AccessMode.write => 'read, execute and write under',
    AccessMode.read =>
      kind == TargetKind.file
          ? 'read and execute only the file'
          : 'read and execute under',
  };
  final GrantScope scope;
}

@model
final class CommandApproval extends ApprovalRequest {
  const CommandApproval({
    required super.id,
    required super.agentId,
    required super.reason,
    required super.callId,
    required this.command,
    required this.directory,
    required this.exclusiveGpu,
  });
  final String command;
  final String directory;
  final bool exclusiveGpu;

  String get prompt =>
      'Run outside the sandbox in $directory?\n'
      '$command\n'
      'This command and its children get your file and network access. '
      'Scripts and dependencies can change. '
      '$_duration';

  String get _duration => exclusiveGpu
      ? 'Uses the GPU exclusively and waits for exit.'
      : 'May continue in the background.';
}

/// How an ask left the queue.
enum ApprovalAnswer {
  /// The user said yes.
  allowed,

  /// The user said no.
  declined,

  /// The ask was taken back before the user answered.
  withdrawn,
  unavailable,
}

/// The asks awaiting the user, put to them one at a time in the order they
/// came.
@repository
final class ApprovalRepository {
  static int _sessions = 0;
  final int _session = ++_sessions;
  int _issued = 0;
  String nextId() => 'approval-$_session-${++_issued}';

  final List<_Pending> _pending = [];
  int _generation = 0;
  int get generation => _generation;
  final BehaviorSubject<ApprovalRequest?> _head = BehaviorSubject.seeded(
    null,
  );

  /// The ask in front of the user, or null when there is none, as it moves.
  ValueStream<ApprovalRequest?> get head => _head.stream;

  /// Puts [request] in line and answers with how it left.
  Future<ApprovalAnswer> enqueue(ApprovalRequest request) {
    if (_head.isClosed || _pending.any((p) => p.request.id == request.id)) {
      return Future.value(ApprovalAnswer.withdrawn);
    }
    final pending = _Pending(request);
    _pending.add(pending);
    _publish();
    return pending.answer.future;
  }

  /// The user's answer to the ask [id]; ignored for an ask no longer waiting.
  void answer(String id, {required bool allow}) => _settle(
    id,
    allow ? ApprovalAnswer.allowed : ApprovalAnswer.declined,
  );

  /// Takes the ask [id] back before the user answers.
  void unavailable(String id) => _settle(id, ApprovalAnswer.unavailable);

  void withdraw(String id) => _settle(id, ApprovalAnswer.withdrawn);

  void withdrawCommands() {
    _pending.removeWhere((pending) {
      if (pending.request is! CommandApproval) return false;
      pending.answer.complete(ApprovalAnswer.withdrawn);
      return true;
    });
    _publish();
  }

  void withdrawAll() {
    _generation++;
    for (final pending in _pending) {
      pending.answer.complete(ApprovalAnswer.withdrawn);
    }
    _pending.clear();
    _publish();
  }

  Future<void> dispose() {
    withdrawAll();
    return _head.close();
  }

  void _settle(String id, ApprovalAnswer answer) {
    final index = _pending.indexWhere((pending) => pending.request.id == id);
    if (index < 0 || (index != 0 && answer != ApprovalAnswer.withdrawn)) {
      return;
    }
    _pending.removeAt(index).answer.complete(answer);
    _publish();
  }

  void _publish() {
    final head = _pending.firstOrNull?.request;
    if (_head.isClosed || _head.value == head) return;
    _head.add(head);
  }
}

final class _Pending {
  _Pending(this.request);

  final ApprovalRequest request;
  final Completer<ApprovalAnswer> answer = Completer<ApprovalAnswer>();
}

/// Preserve line breaks while making control and direction changes visible.
String approvalText(String input) => input.replaceAllMapped(
  RegExp(
    r'[\x00-\x09\x0b-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069]',
  ),
  (match) => '\\u${match[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
);
