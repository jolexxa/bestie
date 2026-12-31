part of 'audio_loop.dart';

/// Filter one paired frame in place and report whether it remains valid.
typedef ProcessEcho =
    bool Function(
      Pointer<Float> render,
      Pointer<Float> capture,
      int delayMs,
    );

/// An arena-owned echo filter that can be reset between acoustic paths.
final class EchoFilter {
  /// Borrow the processor's operations for the life of the session.
  const EchoFilter(this.process, this.reset, this.voiceProbability);

  /// Clean a frame using the corresponding speaker waveform.
  final ProcessEcho process;

  /// Forget the previous acoustic path.
  final bool Function() reset;

  /// Speech probability of the most recent cleaned frame.
  final double Function() voiceProbability;
}

/// An open microphone during playback requires active echo cancellation.
sealed class EchoPolicy {
  const EchoPolicy._();

  /// Monitor the microphone while playing a reply.
  const factory EchoPolicy.filteredHandsFree(EchoFilter filter) = _HandsFree;

  /// Allow explicit Talk only, with no simultaneous playback.
  const factory EchoPolicy.unfilteredTalk() = _UnfilteredTalk;

  /// Whether capture and playback can overlap.
  bool get handsFree;

  /// The device and the recognizer must start in the same capture state.
  bool startsMuted(SpeechConfiguration config) => config.muted || !handsFree;

  /// Clean the microphone frame and return its speech probability.
  double process(Pointer<Float> render, Pointer<Float> capture, int delayMs);

  /// Start with a fresh acoustic path after losing a render reference.
  void reset();
}

final class _HandsFree extends EchoPolicy {
  const _HandsFree(this._filter) : super._();
  final EchoFilter _filter;

  @override
  bool get handsFree => true;

  @override
  double process(Pointer<Float> render, Pointer<Float> capture, int delayMs) {
    if (!_filter.process(render, capture, delayMs)) {
      throw StateError('Echo cancellation failed.');
    }
    return _filter.voiceProbability();
  }

  @override
  void reset() {
    if (!_filter.reset()) {
      throw StateError('Could not reset echo cancellation.');
    }
  }
}

final class _UnfilteredTalk extends EchoPolicy {
  const _UnfilteredTalk() : super._();

  @override
  bool get handsFree => false;

  @override
  double process(Pointer<Float> render, Pointer<Float> capture, int delayMs) =>
      1;

  @override
  void reset() {}
}
