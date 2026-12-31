part of 'audio_loop.dart';

/// Filter one paired frame in place and report whether it remains valid.
typedef ProcessEcho =
    bool Function(
      Pointer<Float> render,
      Pointer<Float> capture,
      int delayMs,
    );

/// An open microphone during playback requires active echo cancellation.
sealed class EchoPolicy {
  const EchoPolicy._();

  /// Monitor the microphone while playing a reply.
  const factory EchoPolicy.filteredHandsFree(ProcessEcho process) = _HandsFree;

  /// Clean the microphone signal during explicit Talk requests.
  const factory EchoPolicy.filteredTalk(ProcessEcho process) = _FilteredTalk;

  /// Allow explicit Talk only, with no simultaneous playback.
  const factory EchoPolicy.unfilteredTalk() = _UnfilteredTalk;

  /// Whether capture and playback can overlap.
  bool get handsFree;

  /// The device and the recognizer must start in the same capture state.
  bool startsMuted(SpeechConfiguration config) => config.muted || !handsFree;

  /// Prepare the microphone frame before metering or recognition.
  void process(Pointer<Float> render, Pointer<Float> capture, int delayMs);
}

sealed class _Filtered extends EchoPolicy {
  const _Filtered(this._filter) : super._();
  final ProcessEcho _filter;

  @override
  void process(Pointer<Float> render, Pointer<Float> capture, int delayMs) {
    if (!_filter(render, capture, delayMs)) {
      throw StateError('Echo cancellation failed.');
    }
  }
}

final class _HandsFree extends _Filtered {
  const _HandsFree(super._filter);

  @override
  bool get handsFree => true;
}

final class _FilteredTalk extends _Filtered {
  const _FilteredTalk(super._filter);

  @override
  bool get handsFree => false;
}

final class _UnfilteredTalk extends EchoPolicy {
  const _UnfilteredTalk() : super._();

  @override
  bool get handsFree => false;

  @override
  void process(Pointer<Float> render, Pointer<Float> capture, int delayMs) {}
}
