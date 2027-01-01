/// Conversation policy for one ACP session.
library;

import 'dart:async';

import 'package:acp_repository/acp_repository.dart';
import 'package:agent_repository/agent_repository.dart' show SessionTurnEvent;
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
  StreamSubscription<SessionTurnEvent>? _subscription;
  _Response? _response;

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

  void listen(Stream<SessionTurnEvent> events) {
    _subscription = events.listen((item) {
      final event = item.event;
      if (event is TurnEnded) {
        final response = _response;
        if (response != null && response.sequence == item.sequence) {
          _response = null;
          response.ending.complete(_writes.then((_) => event));
        }
        return;
      }
      _writes = _writes
          .then((_) => _peer.publish(event))
          .catchError(_peer.abort);
    }, onDone: _end);
  }

  /// Output for autonomous work remains public but only the reserved response
  /// can settle the waiting prompt.
  Future<TurnEnded?> expectTurn(int sequence) {
    if (_subscription == null || _response != null) return Future.value();
    final response = _response = _Response(sequence);
    return response.ending.future;
  }

  void abandonTurn(int sequence) {
    if (_response?.sequence == sequence) _release();
  }

  void _release() {
    _response?.ending.complete();
    _response = null;
  }

  void _end() {
    _subscription = null;
    _release();
  }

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
    final stopping = _subscription?.cancel();
    _end();
    await stopping;
    await _writes;
  }
}

@PartOf(AcpUseCase)
final class _Response {
  _Response(this.sequence);
  final int sequence;
  final ending = Completer<TurnEnded?>();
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
