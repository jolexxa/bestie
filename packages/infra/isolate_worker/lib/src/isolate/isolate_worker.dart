import 'dart:async';
import 'dart:isolate';

import 'package:cancellation/cancellation.dart';
import 'package:isolate_worker/src/isolate/isolate_protocol.dart';
import 'package:isolate_worker/src/isolate/isolate_request_context.dart';
import 'package:isolate_worker/src/isolate/isolate_result.dart';

/// Handles a command received by the remote isolate.
typedef IsolateCommandHandler<Request, Response> =
    FutureOr<Response> Function(
      Request request,
      IsolateRequestContext context,
    );

/// A handle to a spawned isolate: detects termination and can force-kill.
abstract interface class SpawnedIsolate {
  /// Completes when the isolate terminates — gracefully or via [kill].
  Future<void> get onExit;

  /// Force-terminates the isolate immediately.
  void kill();

  /// Releases the exit listener. Call once [onExit] has completed.
  void cleanup();
}

/// Spawns isolates for [IsolateWorker].
// Injectable seam for tests.
abstract interface class IsolateSpawner {
  /// Spawns an isolate with [entryPoint] and [message].
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  });
}

/// Default isolate spawner backed by [Isolate.spawn].
final class DartIsolateSpawner implements IsolateSpawner {
  /// Creates a Dart isolate spawner.
  const DartIsolateSpawner();

  @override
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  }) async {
    final exit = Completer<void>();
    final port = RawReceivePort((_) => exit.complete());
    try {
      final isolate = await Isolate.spawn(
        entryPoint,
        message,
        debugName: debugName,
        onExit: port.sendPort,
      );
      return _DartSpawnedIsolate(isolate, port, exit.future);
    } on Object {
      port.close();
      rethrow;
    }
  }
}

/// [SpawnedIsolate] backed by a real [Isolate].
final class _DartSpawnedIsolate implements SpawnedIsolate {
  const _DartSpawnedIsolate(this._isolate, this._exitPort, this.onExit);

  final Isolate _isolate;
  final RawReceivePort _exitPort;

  @override
  final Future<void> onExit;

  @override
  void kill() => _isolate.kill(priority: Isolate.immediate);

  @override
  void cleanup() => _exitPort.close();
}

/// The result of spawning an isolate worker.
sealed class IsolateSpawnResult<Request, Response> {
  /// Creates an isolate spawn result.
  const IsolateSpawnResult();
}

/// A successful isolate spawn.
final class IsolateSpawnSucceeded<Request, Response>
    extends IsolateSpawnResult<Request, Response> {
  /// Creates a successful isolate spawn result containing [worker].
  const IsolateSpawnSucceeded(this.worker);

  /// The spawned isolate worker.
  final IsolateWorker<Request, Response> worker;
}

/// A failed isolate spawn.
final class IsolateSpawnFailed<Request, Response>
    extends IsolateSpawnResult<Request, Response> {
  /// Creates a failed isolate spawn result.
  const IsolateSpawnFailed({
    required this.message,
    required this.stackTrace,
  });

  /// The failure message.
  final String message;

  /// The failure stack trace.
  final String stackTrace;
}

sealed class _WorkerState {
  const _WorkerState();
}

final class _Starting extends _WorkerState {
  final ready = Completer<void>();
}

final class _Running extends _WorkerState {
  const _Running(this.commands);
  final SendPort commands;
}

final class _Closing extends _WorkerState {
  const _Closing();
}

final class _Exited extends _WorkerState {
  const _Exited();
}

/// Sends typed requests to a remote isolate and receives typed responses.
class IsolateWorker<Request, Response> {
  IsolateWorker._(this._responses, this._isolate, this._state) {
    _responses.listen(_handleResponse);
    unawaited(_isolate.onExit.then((_) => _exited()));
  }

  final ReceivePort _responses;
  final SpawnedIsolate _isolate;
  final Map<int, Completer<IsolateResult<Response>>> _activeRequests = {};
  final _events = StreamController<Object?>.broadcast();
  final _closed = Completer<void>();
  _WorkerState _state;
  var _idCounter = 0;

  /// Unsolicited events pushed by the remote isolate's command handlers.
  ///
  /// These ride the response port as uncorrelated frames, so the payload is
  /// whatever the handler emitted. Subscribe before issuing commands — the
  /// stream is broadcast and does not buffer.
  Stream<Object?> get events => _events.stream;

  /// Spawns an isolate worker.
  ///
  /// Requests and responses are sent object-mode — deep-copied by the VM.
  static Future<IsolateSpawnResult<Request, Response>>
  spawn<Request, Response>({
    required IsolateCommandHandler<Request, Response> commandHandler,
    IsolateSpawner isolateSpawner = const DartIsolateSpawner(),
    String? debugName,
  }) async {
    final responses = ReceivePort();
    final SpawnedIsolate isolate;
    try {
      isolate = await isolateSpawner.spawn(
        _startRemoteIsolate<Request, Response>,
        IsolateStartMessage(responses.sendPort, commandHandler),
        debugName: debugName,
      );
    } on Object catch (error, stackTrace) {
      responses.close();
      return IsolateSpawnFailed(
        message: error.toString(),
        stackTrace: stackTrace.toString(),
      );
    }

    final starting = _Starting();
    final worker = IsolateWorker<Request, Response>._(
      responses,
      isolate,
      starting,
    );
    await starting.ready.future;
    if (worker._state is _Exited) {
      return const IsolateSpawnFailed(
        message: 'Worker isolate exited before the handshake completed.',
        stackTrace: '',
      );
    }
    return IsolateSpawnSucceeded(worker);
  }

  /// Sends [request] to the remote isolate.
  Future<IsolateResult<Response>> send(Request request) {
    return sendCancellable(request).result;
  }

  /// Sends [request] to the remote isolate and returns a cancellable run.
  IsolateRequestRun<Response> sendCancellable(Request request) {
    final state = _state;
    if (state is! _Running) return IsolateRequestRun._closed();
    final commands = state.commands;

    final id = _idCounter++;
    final completer = Completer<IsolateResult<Response>>.sync();

    _activeRequests[id] = completer;
    commands.send(
      IsolateCommandRequest(
        id: id,
        payload: request,
      ),
    );

    return IsolateRequestRun._(
      result: completer.future,
      cancel: () {
        if (_activeRequests.containsKey(id)) {
          commands.send(IsolateCommandCancelRequest(id: id));
        }
      },
    );
  }

  /// Cooperatively shuts down, then force-kills the isolate if it has not
  /// exited within [timeout]. Idempotent.
  Future<void> close({Duration timeout = const Duration(seconds: 5)}) {
    if (_state case _Running(:final commands)) {
      _state = const _Closing();
      commands.send(const IsolateCommandShutdown());
      unawaited(_closed.future.timeout(timeout, onTimeout: _isolate.kill));
    }
    return _closed.future;
  }

  void _exited() {
    final previous = _state;
    _state = const _Exited();
    _responses.close();
    _isolate.cleanup();
    unawaited(_events.close());

    if (previous case _Starting(:final ready)) ready.complete();
    final failure = previous is _Closing
        ? IsolateWorkerClosed<Response>()
        : IsolateRemoteFailed<Response>(
            message: 'Worker isolate exited before replying.',
            stackTrace: '',
          );
    final pending = _activeRequests.values.toList();
    _activeRequests.clear();
    for (final completer in pending) {
      completer.complete(failure);
    }
    _closed.complete();
  }

  void _handleResponse(Object? message) {
    if (_state case _Starting(:final ready)) {
      _state = _Running(message! as SendPort);
      ready.complete();
      return;
    }
    if (message is _IsolateEvent) {
      _events.add(message.payload);
      return;
    }

    final response = message! as IsolateResponse;
    final completer = _activeRequests.remove(response.id);

    if (completer == null) {
      return;
    }

    switch (response) {
      case IsolateResponseSuccess(:final payload):
        completer.complete(IsolateSucceeded(payload as Response));
      case IsolateResponseFailure(:final message, :final stackTrace):
        completer.complete(
          IsolateRemoteFailed(
            message: message,
            stackTrace: stackTrace,
          ),
        );
    }
  }
}

/// An active isolate request that can be cooperatively cancelled.
final class IsolateRequestRun<Response> {
  IsolateRequestRun._({
    required Future<IsolateResult<Response>> result,
    required void Function() cancel,
  }) : _result = result,
       _cancel = cancel;

  IsolateRequestRun._closed()
    : _result = Future.value(IsolateWorkerClosed<Response>()),
      _cancel = (() {});

  final Future<IsolateResult<Response>> _result;
  final void Function() _cancel;

  /// Completes when the remote handler settles.
  Future<IsolateResult<Response>> get result => _result;

  /// Requests cooperative cancellation without completing [result].
  void cancel() => _cancel();
}

final class _IsolateEvent {
  const _IsolateEvent(this.payload);

  final Object? payload;
}

final class _PortEventSink implements IsolateEventSink {
  const _PortEventSink(this._responses);

  final SendPort _responses;

  @override
  void emit(Object? event) => _responses.send(_IsolateEvent(event));
}

Future<void> _startRemoteIsolate<Request, Response>(
  IsolateStartMessage<IsolateCommandHandler<Request, Response>> start,
) {
  final responses = start.responses;
  final handleCommand = start.handler;
  final commands = ReceivePort();
  final cancellationTokens = <int, CancellationTokenSource>{};
  final eventSink = _PortEventSink(responses);

  responses.send(commands.sendPort);
  return commands.listen((message) async {
    final command = message! as IsolateCommand;

    switch (command) {
      case IsolateCommandShutdown():
        for (final source in cancellationTokens.values) {
          source.cancel();
        }
        commands.close();
      case IsolateCommandCancelRequest(:final id):
        cancellationTokens[id]?.cancel();
      case IsolateCommandRequest(:final id, :final payload):
        final cancellation = CancellationTokenSource();
        cancellationTokens[id] = cancellation;
        try {
          final value = await handleCommand(
            payload as Request,
            IsolateRequestContext(
              cancellationToken: cancellation.token,
              events: eventSink,
            ),
          );
          responses.send(
            IsolateResponseSuccess(
              id: id,
              payload: value,
            ),
          );
          cancellationTokens.remove(id);
        } on Object catch (error, stackTrace) {
          responses.send(
            IsolateResponseFailure(
              id: id,
              message: error.toString(),
              stackTrace: stackTrace.toString(),
            ),
          );
          cancellationTokens.remove(id);
        }
    }
  }).asFuture<void>();
}
