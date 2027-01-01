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
  Future<DisposeRuntimeResult>? _active;
  DisposeRuntimeFailed? _failure;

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
    if (_failure == null) return;
    _failure = null;
    _start();
  }

  void _start() {
    if (_failure != null || _active != null) return;
    final active = Completer<DisposeRuntimeResult>();
    _active = active.future;
    active.complete(_drain());
  }

  Future<DisposeRuntimeResult> get settled =>
      _active ?? Future.value(_failure ?? const DisposeRuntimeSucceeded());

  Future<DisposeRuntimeResult> _detach() async {
    final notice = RuntimeRelease();
    _notifications.add(notice);
    final drains = await Future.wait(notice._pending);
    return drains.whereType<DisposeRuntimeFailed>().firstOrNull ??
        const DisposeRuntimeSucceeded();
  }

  Future<DisposeRuntimeResult> _drain() async {
    try {
      while (_pending.isNotEmpty) {
        final result = await _pending.first();
        if (result is DisposeRuntimeFailed) return _failure = result;
        _pending.removeFirst();
      }
      return const DisposeRuntimeSucceeded();
    } finally {
      _active = null;
    }
  }

  Future<void> close() => _notifications.close();
}
