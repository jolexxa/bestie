/// Conversation policy for one ACP session.
library;

import 'dart:async';

import 'package:acp_repository/acp_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

export 'package:sandbox_repository/sandbox_repository.dart' show ApprovalAnswer;

/// Replays public history, orders live output and scopes each approval to
/// the session and request that originated it.
@useCase
class AcpUseCase {
  AcpUseCase(this._peer, {required bool allowUnsandboxedRequests})
    : _allowUnsandboxedRequests = allowUnsandboxedRequests;

  final AcpRepository _peer;
  final bool _allowUnsandboxedRequests;
  _Permission? _permission;
  Future<void> _writes = Future.value();
  StreamSubscription<TurnEvent>? _subscription;
  Stream<TurnEnded>? _endings;
  StreamIterator<TurnEnded>? _turn;

  Future<void> replay(Iterable<TranscriptEntry> history) async {
    for (final entry in history) {
      for (final block in entry.blocks) {
        switch (block) {
          case TranscriptParagraphBlock(:final text)
              when entry.role == Role.user:
            await _peer.userMessage(text);
          case TranscriptParagraphBlock(:final text)
              when entry.role == Role.assistant:
            await _peer.publish(TurnText(text));
          case TranscriptToolCallBlock(:final toolCall):
            await _peer.publish(TurnCall(toolCall));
          case TranscriptToolCallResponseBlock(:final response):
            await _peer.publish(TurnReply(response));
          default:
            continue;
        }
      }
    }
  }

  void listen(Stream<TurnEvent> events) {
    _endings = events.where((event) => event is TurnEnded).cast<TurnEnded>();
    _subscription = events.listen((event) {
      if (event is TurnEnded) return;
      _writes = _writes
          .then((_) => _peer.publish(event))
          .catchError(_peer.abort);
    });
  }

  /// A fresh subscription excludes queued endings from earlier turns.
  Future<TurnEnded?> expectTurn() async {
    final endings = _endings;
    if (endings == null || _turn != null) return null;
    final turn = _turn = StreamIterator(endings);
    try {
      if (!await turn.moveNext()) return null;
      final result = turn.current;
      await _writes;
      return result;
    } finally {
      _turn = null;
      await turn.cancel();
    }
  }

  Future<void> abandonTurn() async => _turn?.cancel();

  Future<ApprovalAnswer> ask(ApprovalRequest request) async {
    withdraw();
    if (request is CommandApproval && !_allowUnsandboxedRequests) {
      return ApprovalAnswer.unavailable;
    }
    final pending = _permission = _Permission(request.id);
    try {
      final answer = await Future.any([
        _peer.requestPermission(request, cancelled: pending.cancelled.future),
        pending.cancelled.future.then((_) => ApprovalAnswer.unavailable),
      ]);
      if (_permission != pending) return ApprovalAnswer.withdrawn;
      return pending.cancelled.isCompleted
          ? ApprovalAnswer.unavailable
          : answer;
    } finally {
      pending.timer.cancel();
      if (_permission == pending) _permission = null;
    }
  }

  String? withdraw() {
    final pending = _permission;
    _permission = null;
    pending?.cancel();
    return pending?.id;
  }

  Future<void> dispose() async {
    withdraw();
    _endings = null;
    final stopping = _subscription?.cancel();
    _subscription = null;
    await abandonTurn();
    await stopping;
    await _writes;
  }
}

@PartOf(AcpUseCase)
final class _Permission {
  _Permission(this.id) {
    timer = Timer(const Duration(minutes: 2), cancel);
  }
  final String id;
  final cancelled = Completer<void>();
  late final Timer timer;

  void cancel() {
    if (!cancelled.isCompleted) cancelled.complete();
  }
}
