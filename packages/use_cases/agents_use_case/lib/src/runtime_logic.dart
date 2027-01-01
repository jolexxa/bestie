part of 'agents_use_case.dart';

@model
final class _RuntimeLogic extends LogicBlock<_Connection> {
  _RuntimeLogic() {
    set(_Detached());
    set(_Binding());
    set(_Bound());
    set(_Releasing());
    set(_ShutDown());
  }

  RuntimeBinding settle(
    _Selection selection,
    RuntimeBinding result,
    AgentRuntime? current,
  ) {
    if (valueAsObject case _Binding(:final target) when target == selection) {
      final accepted = selection.matches(current)
          ? result
          : const RuntimeDetached();
      input(_BindingSettled(selection, accepted));
      return accepted;
    }
    return const RuntimeDetached();
  }

  @override
  Transition getInitialState() => to<_Detached>();
}

@model
final class _Selection {
  const _Selection(this.ready, this.prompt);
  final ProviderStatusReady ready;
  final String prompt;

  bool matches(AgentRuntime? current) => identical(current, ready.runtime);
}

@model
final class _BindingSettled {
  const _BindingSettled(this.selection, this.result);
  final _Selection selection;
  final RuntimeBinding result;
}

@model
final class _Drain {
  final done = Completer<RuntimeBinding>();

  Future<DisposeRuntimeResult> get release async => switch (await done.future) {
    RuntimeBindingFailed(:final reason) => DisposeRuntimeFailed(
      message: 'Could not detach this conversation (${reason.name}).',
    ),
    _ => const DisposeRuntimeSucceeded(),
  };
}

@model
final class _Drained {
  const _Drained(this.current);
  final AgentRuntime? current;
}

@model
final class _Shutdown {
  const _Shutdown();
}

@model
sealed class _Connection extends StateLogic<_Connection> {
  _Drain startDrain() {
    final drain = _Drain();
    output(drain);
    return drain;
  }
}

@model
sealed class _Live extends _Connection {
  _Live() {
    on<_Shutdown>((_) => to<_ShutDown>());
  }

  Transition bind(_Selection selection) {
    get<_Binding>().target = selection;
    output(selection);
    return to<_Binding>();
  }
}

/// Keep the previous model identity through an in-place context refresh.
@model
sealed class _Selectable extends _Live {
  _Selectable() {
    on<_Selection>(bind);
    on<RuntimeRelease>((release) {
      final drain = get<_Releasing>().drain = startDrain();
      release.waitFor(drain.release);
      return to<_Releasing>();
    });
  }
}

@model
final class _Detached extends _Selectable {}

@model
final class _Binding extends _Selectable {
  _Binding() {
    on<_BindingSettled>((event) {
      if (event.result is! RuntimeBound) return to<_Detached>();
      final ready = event.selection.ready;
      if (!event.selection.matches(previous)) output(ready);
      get<_Bound>().runtime = ready.runtime;
      return to<_Bound>();
    });
    onExit(() {
      target = null;
      previous = null;
    });
  }

  _Selection? target;
  AgentRuntime? previous;
}

@model
final class _Bound extends _Selectable {
  _Bound() {
    onExitWithNext((next) {
      if (next is _Binding) next.previous = runtime;
      runtime = null;
    });
  }

  AgentRuntime? runtime;
}

@model
final class _Releasing extends _Live {
  _Releasing() {
    on<_Selection>((selection) {
      _next = selection;
      return toSelf();
    });
    on<RuntimeRelease>((release) {
      _next = null;
      release.waitFor(drain.release);
      return toSelf();
    });
    on<_Drained>((event) {
      final selection = _next;
      if (selection == null || !selection.matches(event.current)) {
        return to<_Detached>();
      }
      return bind(selection);
    });
    onExit(() => _next = null);
  }

  late _Drain drain;
  _Selection? _next;
}

@model
final class _ShutDown extends _Connection {
  _ShutDown() {
    onEnterWithPrevious((previous) {
      if (previous is _Releasing) {
        _drain = previous.drain;
      } else {
        _drain = startDrain();
      }
    });
    on<RuntimeRelease>((release) {
      release.waitFor(_drain.release);
      return toSelf();
    });
  }

  late final _Drain _drain;
}
