import 'dart:async';
import 'dart:collection';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// Session owners register detachment during synchronous notification.
@model
final class RuntimeRelease {
  final _pending = <Future<DisposeRuntimeResult>>[];

  void waitFor(Future<DisposeRuntimeResult> detached) => _pending.add(detached);
}

/// Keeps the runtime and its model reachable until each owner confirms release.
@model
final class ProviderReleases {
  final _notifications = StreamController<RuntimeRelease>.broadcast(sync: true);
  final _pending = Queue<Future<DisposeRuntimeResult> Function()>();
  Completer<DisposeRuntimeResult>? _attempt;

  Stream<RuntimeRelease> get starting => _notifications.stream;

  void detach(AgentRuntime runtime) {
    _pending
      ..add(_detach)
      ..add(runtime.dispose);
    _start();
  }

  void release(ProviderModel model, {required bool unload}) {
    _pending.add(unload ? model.release : model.runtime.dispose);
    _start();
  }

  void retry() {
    if (_attempt?.isCompleted != true) return;
    _attempt = null;
    _start();
  }

  void _start() {
    if (_attempt != null) return;
    final attempt = _attempt = Completer<DisposeRuntimeResult>();
    unawaited(_drain(attempt));
  }

  Future<DisposeRuntimeResult> get settled =>
      _attempt?.future ?? Future.value(const DisposeRuntimeSucceeded());

  Future<DisposeRuntimeResult> _detach() async {
    final notice = RuntimeRelease();
    _notifications.add(notice);
    final drains = await Future.wait(notice._pending);
    return drains.whereType<DisposeRuntimeFailed>().firstOrNull ??
        const DisposeRuntimeSucceeded();
  }

  /// Keep the head until its owner confirms release, including on retry.
  Future<void> _drain(Completer<DisposeRuntimeResult> attempt) async {
    try {
      while (_pending.isNotEmpty) {
        final result = await _pending.first();
        if (result is DisposeRuntimeFailed) {
          attempt.complete(result);
          return;
        }
        _pending.removeFirst();
      }
      _attempt = null;
      attempt.complete(const DisposeRuntimeSucceeded());
    } on Object {
      attempt.complete(
        const DisposeRuntimeFailed(
          message: 'Unable to confirm provider release.',
        ),
      );
    }
  }

  Future<void> close() => _notifications.close();
}
