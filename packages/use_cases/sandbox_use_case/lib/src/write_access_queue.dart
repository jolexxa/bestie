import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_use_case/src/sandbox_use_case.dart';
import 'package:sandbox_use_case/src/write_access_request.dart';

/// How an ask left the queue.
enum WriteAccessAnswer {
  /// The user said yes.
  allowed,

  /// The user said no.
  declined,

  /// The ask was taken back before the user answered.
  withdrawn,
}

/// The asks awaiting the user, put to them one at a time in the order they
/// came.
@PartOf(SandboxUseCase)
final class WriteAccessQueue {
  final List<_Pending> _pending = [];
  int _generation = 0;
  int get generation => _generation;
  final BehaviorSubject<WriteAccessRequest?> _head = BehaviorSubject.seeded(
    null,
  );

  /// The ask in front of the user, or null when there is none, as it moves.
  ValueStream<WriteAccessRequest?> get head => _head.stream;

  /// Puts [request] in line and answers with how it left.
  Future<WriteAccessAnswer> enqueue(WriteAccessRequest request) {
    if (_head.isClosed) return Future.value(WriteAccessAnswer.withdrawn);
    final pending = _Pending(request);
    _pending.add(pending);
    _publish();
    return pending.answer.future;
  }

  /// The user's answer to the ask [id]; ignored for an ask no longer waiting.
  void answer(String id, {required bool allow}) => _settle(
    id,
    allow ? WriteAccessAnswer.allowed : WriteAccessAnswer.declined,
  );

  /// Takes the ask [id] back before the user answers.
  void withdraw(String id) => _settle(id, WriteAccessAnswer.withdrawn);

  void withdrawAll() {
    _generation++;
    for (final pending in _pending) {
      pending.answer.complete(WriteAccessAnswer.withdrawn);
    }
    _pending.clear();
    _publish();
  }

  Future<void> dispose() {
    withdrawAll();
    return _head.close();
  }

  void _settle(String id, WriteAccessAnswer answer) {
    final index = _pending.indexWhere((pending) => pending.request.id == id);
    if (index < 0 || (index != 0 && answer != WriteAccessAnswer.withdrawn)) {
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

  final WriteAccessRequest request;
  final Completer<WriteAccessAnswer> answer = Completer<WriteAccessAnswer>();
}
