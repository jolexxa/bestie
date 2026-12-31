part of 'agents_use_case.dart';

@model
enum SessionAvailability { available, suspended, closing }

/// Coordinates conversation access while the provider replaces its runtime
/// or the user replaces history. The repository owns the runtime leases.
@PartOf(AgentsUseCase)
final class _SessionLifecycle {
  _SessionLifecycle(
    this._agents,
    this._providers,
    this._voice,
    this._reasoning,
  ) {
    _events = _logic.bind()
      ..onOutput<_Selection>((target) => _binding = _apply(target))
      ..onOutput<_Drain>((drain) => _binding = _release(drain))
      ..onOutput<ProviderStatusReady>(_publish);
    _logic.start();
    _releases = _providers.reloadsStarting.listen(_logic.input);
  }

  final AgentRepository _agents;
  final ProviderRepository _providers;
  final VoiceCallCoordinator? _voice;
  final Sink<String> _reasoning;
  late final StreamSubscription<RuntimeRelease> _releases;
  final _barriers = <Completer<void>>{};
  final _logic = _RuntimeLogic();
  late final LogicBlockBinding<_Connection> _events;
  Future<RuntimeBinding> _binding = Future.value(const RuntimeDetached());

  SessionAvailability get _access => switch (_logic.value) {
    _ShutDown() => SessionAvailability.closing,
    _Live() when _barriers.isNotEmpty => SessionAvailability.suspended,
    _Live() => SessionAvailability.available,
  };

  bool get available => _access == SessionAvailability.available;
  Future<RuntimeBinding> get binding => _binding;

  Future<void> beginShutdown() {
    _logic.input(const _Shutdown());
    return _voice?.sessionChanged(_access) ?? Future.value();
  }

  Future<T> suspend<T>(FutureOr<T> Function() operation) async {
    final barrier = Completer<void>();
    _barriers.add(barrier);
    try {
      await _voice?.sessionChanged(_access);
      return await operation();
    } finally {
      _barriers.remove(barrier);
      barrier.complete();
      if (available) await _voice?.sessionChanged(_access);
    }
  }

  void select(ProviderStatusReady ready, String prompt) {
    final selection = _Selection(ready, prompt);
    if (selection.matches(_providers.status.runtime)) _logic.input(selection);
  }

  Future<RuntimeBinding> _apply(_Selection selection) async {
    final ready = selection.ready;
    final result = await _agents.bindRuntime(
      ready.runtime,
      contextSize: ready.contextWindow,
      systemPrompt: selection.prompt,
      modelIdentity: ready.identity,
    );
    return _logic.settle(selection, result, _providers.status.runtime);
  }

  void _publish(ProviderStatusReady ready) {
    _agents.primary.recordModelChange(ready.card);
    _reasoning.add(ready.defaultReasoningMode);
  }

  /// Provider disposal waits only for the old lease. A caller awaiting
  /// [binding] also waits for a queued replacement.
  Future<RuntimeBinding> _release(_Drain drain) async {
    drain.done.complete(suspend(() => _agents.bindRuntime(null)));
    final result = await drain.done.future;
    final runtime = result is RuntimeBindingFailed
        ? null
        : _providers.status.runtime;
    final next = _logic.input(_Drained(runtime));
    return next is _Binding ? binding : result;
  }

  Future<void> dispose() async {
    await Future.wait<void>([
      _binding,
      for (final barrier in _barriers) barrier.future,
    ]);
    await _releases.cancel();
    _events.dispose();
    _logic.dispose();
  }
}

extension on ProviderStatusReady {
  String get identity =>
      '\n\nYour model is ${jsonEncode(this.model.ref.qualified)}.';

  ModelSnapshot get card => ModelSnapshot.remote(
    modelId: this.model.id,
    displayName: this.model.name,
    contextSize: contextWindow,
    provider: providerName,
  );
}
