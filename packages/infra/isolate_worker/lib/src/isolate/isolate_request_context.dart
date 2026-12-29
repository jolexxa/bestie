import 'package:cancellation/cancellation.dart';

/// Pushes unsolicited events from the remote isolate back to the host.
///
/// The sink is worker-scoped, not request-scoped: a handler may retain it and
/// emit at any time — including from a background loop, long after the request
/// that handed it over has returned.
abstract interface class IsolateEventSink {
  void emit(Object? event);
}

final class _NoopEventSink implements IsolateEventSink {
  const _NoopEventSink();

  @override
  void emit(Object? event) {}
}

final class IsolateRequestContext {
  const IsolateRequestContext({
    required this.cancellationToken,
    this.events = const _NoopEventSink(),
  });

  static const none = IsolateRequestContext(
    cancellationToken: CancellationToken.none,
  );

  final CancellationToken cancellationToken;

  /// Pushes events from the remote isolate onto the host's event stream.
  final IsolateEventSink events;
}
