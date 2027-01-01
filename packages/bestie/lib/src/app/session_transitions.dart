part of 'app_context.dart';

/// A host finishes one handoff before beginning another. Shutdown interrupts
/// startup immediately and waits for any acquired resources to be returned.
@model
final class SessionTransitions {
  final _shutdown = Completer<void>();
  Future<void> _last = Future.value();

  bool get stopping => _shutdown.isCompleted;
  Future<void> get cancelled => _shutdown.future;
  Future<void> get settled => _last;

  void stop() {
    if (!stopping) _shutdown.complete();
  }

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _last.then((_) => operation());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
