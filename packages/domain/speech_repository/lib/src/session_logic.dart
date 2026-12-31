part of '../speech_repository.dart';

@model
enum SpeechSessionState {
  reserved,
  opening,
  listening,
  muted,
  changingMicrophone,
  unavailable,
  closing,
  closed,
}

@model
sealed class _Input {
  const _Input();
}

@model
final class _Open extends _Input {
  const _Open();
}

@model
final class _ChangeMicrophone extends _Input {
  const _ChangeMicrophone();
}

@model
final class _Ready extends _Input {
  const _Ready({required this.muted});
  final bool muted;
}

@model
final class _Lost extends _Input {
  const _Lost();
}

@model
final class _Close extends _Input {
  const _Close();
}

@model
sealed class _State extends StateLogic<_State> {
  _State(this.phase);
  final SpeechSessionState phase;
}

@model
sealed class _Owned extends _State {
  _Owned(super.phase) {
    on<_Close>((_) => to<_Closing>());
  }
}

@model
final class _Reserved extends _Owned {
  _Reserved() : super(SpeechSessionState.reserved) {
    on<_Open>((_) => to<_Opening>());
  }
}

@model
sealed class _Attached extends _Owned {
  _Attached(super.phase) {
    on<_Lost>((_) => to<_Unavailable>());
  }

  Transition ready(_Ready result) =>
      result.muted ? to<_Muted>() : to<_Listening>();
}

@model
final class _Opening extends _Attached {
  _Opening() : super(SpeechSessionState.opening) {
    on<_Ready>(ready);
  }

  final result = Completer<SpeechOpenResult>();
}

@model
sealed class _Online extends _Attached {
  _Online(super.phase) {
    on<_ChangeMicrophone>((_) => to<_Changing>());
  }
}

@model
final class _Changing extends _Online {
  _Changing() : super(SpeechSessionState.changingMicrophone) {
    on<_Ready>(ready);
  }
}

@model
final class _Muted extends _Online {
  _Muted() : super(SpeechSessionState.muted);
}

@model
final class _Listening extends _Online {
  _Listening() : super(SpeechSessionState.listening) {
    onEnter(() => _closedThrough = -1);
  }

  int _closedThrough = -1;

  bool accepts(CaptureEvent event) {
    if (event is CaptureInterrupted) {
      if (event.throughUtterance < _closedThrough) return false;
      _closedThrough = event.throughUtterance;
      return true;
    }
    if (event is! UtteranceEvent) return true;
    if (event.utteranceId <= _closedThrough) return false;
    if (event is! SpeechFinal) return true;
    _closedThrough = event.utteranceId;
    return event.text.trim().isNotEmpty;
  }
}

@model
final class _Unavailable extends _Owned {
  _Unavailable() : super(SpeechSessionState.unavailable);
}

@model
final class _Closing extends _State {
  _Closing() : super(SpeechSessionState.closing);
  final result = Completer<SpeechCloseResult>();
}

@model
final class _SessionLogic extends LogicBlock<_State> {
  _SessionLogic() {
    set(_Reserved());
    set(opening);
    set(_Muted());
    set(_Listening());
    set(_Changing());
    set(_Unavailable());
    set(closing);
  }

  final opening = _Opening();
  final closing = _Closing();

  @override
  Transition getInitialState() => to<_Reserved>();
}
