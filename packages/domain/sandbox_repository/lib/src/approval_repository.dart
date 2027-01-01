import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Identity is local to the owning application session.
@model
sealed class ApprovalRequest {
  const ApprovalRequest({
    required this.id,
    required this.reason,
    required this.identity,
  });
  final String id;
  final String reason;
  final ToolCallIdentity identity;
  String get agentId => identity.agentId;
  String get callId => identity.callId;
}

@model
final class FilesystemApproval extends ApprovalRequest {
  const FilesystemApproval({
    required super.id,
    required super.identity,
    required super.reason,
    required this.path,
    required this.shownPath,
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
    required super.identity,
    required super.reason,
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
  final _authorized = <String, _Pending>{};

  /// A file approval remains revocable until policy publication.
  ToolDispatch? authorization(String id) => _authorized[id];

  final BehaviorSubject<ApprovalRequest?> _head = BehaviorSubject.seeded(
    null,
  );

  /// The ask in front of the user, or null when there is none, as it moves.
  ValueStream<ApprovalRequest?> get head => _head.stream;

  /// Puts [request] in line and answers with how it left.
  Future<ApprovalAnswer> enqueue(
    ApprovalRequest request, {
    ToolDispatch? dispatch,
  }) {
    if (_head.isClosed ||
        _authorized.containsKey(request.id) ||
        _pending.any((p) => p.request.id == request.id)) {
      return Future.value(ApprovalAnswer.withdrawn);
    }
    final pending = _Pending(request, dispatch);
    _pending.add(pending);
    _publish();
    return pending.answer.future;
  }

  /// Resolve only the prompt still visible and owned by the same call.
  ApprovalRequest? answer(String id, {required bool allow}) {
    final pending = _pending.firstOrNull;
    if (pending == null || pending.request.id != id) return null;
    if (!pending.current) {
      withdraw(id);
      return null;
    }
    final request = _pending.removeAt(0).request;
    if (request is FilesystemApproval) {
      if (allow) {
        _authorized[id] = pending;
      } else {
        _pending.removeWhere((other) {
          final ask = other.request;
          if (ask is! FilesystemApproval ||
              ask.mode != request.mode ||
              ask.path != request.path) {
            return false;
          }
          other.answer.complete(ApprovalAnswer.withdrawn);
          return true;
        });
      }
    }
    pending.answer.complete(
      allow ? ApprovalAnswer.allowed : ApprovalAnswer.declined,
    );
    _publish();
    return request;
  }

  /// Takes the ask [id] back before the user answers.
  void unavailable(String id) => _settle(id, ApprovalAnswer.unavailable);

  void withdraw(String id) {
    _authorized.remove(id)?.withdrawn.complete();
    _settle(id, ApprovalAnswer.withdrawn);
  }

  void withdrawCommands() {
    _pending.removeWhere((pending) {
      if (pending.request is! CommandApproval) return false;
      pending.answer.complete(ApprovalAnswer.withdrawn);
      return true;
    });
    _publish();
  }

  void withdrawAll() {
    for (final authorization in _authorized.values) {
      authorization.withdrawn.complete();
    }
    _authorized.clear();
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

final class _Pending implements ToolDispatch {
  _Pending(this.request, this.dispatch);

  final ToolDispatch? dispatch;
  final withdrawn = Completer<void>();

  @override
  Future<void> get resumed => switch (dispatch) {
    final gate? => Future.any([gate.resumed, withdrawn.future]),
    null => Future.value(),
  };

  @override
  bool get current => !withdrawn.isCompleted && (dispatch?.current ?? true);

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
