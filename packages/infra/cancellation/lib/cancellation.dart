/// Cooperative cancellation for asynchronous work.
library;

import 'dart:async';

/// Read-only cancellation state shared with the work being performed.
abstract interface class CancellationToken {
  /// A token for work that runs to completion.
  static const CancellationToken none = _NeverCancelledToken();

  /// Whether the owner has requested cancellation, visible immediately.
  bool get isCancellationRequested;

  /// Completes once when cancellation is requested.
  Future<void> get cancelled;
}

/// A token that never receives a cancellation request.
final class _NeverCancelledToken implements CancellationToken {
  const _NeverCancelledToken();

  @override
  bool get isCancellationRequested => false;

  @override
  Future<void> get cancelled => Completer<void>().future;
}

/// Owns the cancellation of one operation.
final class CancellationTokenSource {
  final _completer = Completer<void>.sync();

  /// The token to pass to participants in this operation.
  late final CancellationToken token = _CancellationToken(_completer);

  /// Signals cancellation once, even if several callers request it.
  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }
}

final class _CancellationToken implements CancellationToken {
  const _CancellationToken(this._completer);

  final Completer<void> _completer;

  @override
  bool get isCancellationRequested => _completer.isCompleted;

  @override
  Future<void> get cancelled => _completer.future;
}
