part of 'audio_loop.dart';

const _outputCapacity = 8192;

final class _Playback {
  _Playback(
    this._session,
    Arena arena,
    this._events,
    this._device,
    this._models,
  ) : _source = arena<Float>(SpeechModels.samplesPerChunk),
      _output = arena<Float>(_outputCapacity);

  final int _session;
  final IsolateEventSink _events;
  final DuplexDevice _device;
  final SpeechModels _models;
  final Pointer<Float> _source;
  final Pointer<Float> _output;
  _PlaybackState _state = const _Idle();

  bool get active => _state is _Reply;

  SpeakResult speak(Speak command) {
    if (command.text.trim().isEmpty) {
      return const SpeakFailed('No speech to play.');
    }
    stop();
    final converter = _device.converter(_models.rate);
    if (!_models.speak(command.text)) {
      converter.dispose();
      return const SpeakFailed('Speech synthesis queue full.');
    }
    _state = _Reply(command.replyId, converter);
    return const SpeechQueued();
  }

  void stop([int? id]) {
    final reply = _state;
    if (reply is! _Reply || (id != null && id != reply.id)) return;
    _state = const _Idle();
    _device.flush();
    _models.cancel();
    reply.converter.dispose();
    _events.emit(PlaybackInterrupted(_session, reply.id));
  }

  void tick(bestie_ma_levels status) {
    final reply = _state;
    if (reply is! _Reply) return;
    if (reply.advance(status.queued)) {
      _events.emit(PlaybackStarted(_session, reply.id));
    }
    if (reply.draining) {
      if (status.queued == 0) {
        _state = const _Idle();
        reply.converter.dispose();
        _events.emit(PlaybackFinished(_session, reply.id));
      }
      return;
    }
    for (var i = 0; i < 4; i++) {
      if (reply.remaining == 0) {
        final n = _models.read(_source);
        if (n == 0) return;
        if (n == -1) {
          reply.endInput();
          return;
        }
        reply.offset = 0;
        reply.remaining = reply.converter.convert(
          _source,
          n,
          _output,
          _outputCapacity,
        );
        if (reply.remaining < 0) throw StateError('Speech conversion failed.');
      }
      final written = _device.write(_output + reply.offset, reply.remaining);
      if (written == 0) return;
      reply.wrote(written);
      if (reply.remaining > 0) return;
    }
  }
}

sealed class _PlaybackState {
  const _PlaybackState();
}

final class _Idle extends _PlaybackState {
  const _Idle();
}

// A short reply can finish synthesis before the first device callback.
enum _ReplyPhase { synthesizing, queued, playing, queuedTail, draining }

final class _Reply extends _PlaybackState {
  _Reply(this.id, this.converter);
  final int id;
  final Resampler converter;
  int offset = 0;
  int remaining = 0;
  _ReplyPhase _phase = _ReplyPhase.synthesizing;
  int _written = 0;

  bool get draining =>
      _phase == _ReplyPhase.draining || _phase == _ReplyPhase.queuedTail;

  void wrote(int count) {
    if (_phase == _ReplyPhase.synthesizing) {
      _phase = _ReplyPhase.queued;
    }
    _written += count;
    offset += count;
    remaining -= count;
  }

  bool advance(int queued) {
    if (_phase != _ReplyPhase.queued && _phase != _ReplyPhase.queuedTail) {
      return false;
    }
    // This reply occupies the end of the queue. Silence and discarded
    // frames from an interrupted reply never count as progress.
    if (queued >= _written) return false;
    _phase = _phase == _ReplyPhase.queuedTail
        ? _ReplyPhase.draining
        : _ReplyPhase.playing;
    return true;
  }

  void endInput() {
    _phase = _phase == _ReplyPhase.queued
        ? _ReplyPhase.queuedTail
        : _ReplyPhase.draining;
  }
}
