part of 'audio_loop.dart';

const _outputCapacity = 8192;
// 320 ms, enough to bridge a burst between codec chunks and still fit
// in the device queue. A short answer is released as soon as it is complete.
const int _reserve = 32 * _frame;

final class _Playback {
  _Playback(
    this._session,
    Arena arena,
    this._events,
    this._device,
    this._models,
  ) : _source = arena<Float>(SpeechModels.samplesPerChunk),
      _output = arena<Float>(_reserve + _outputCapacity);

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
      if (!reply.ready) {
        final n = _models.read(_source);
        if (n == 0) return;
        if (n == -1) {
          reply.endInput();
          if (reply.draining) return;
        } else {
          reply.append(
            reply.converter.convert(
              _source,
              n,
              _output + reply.remaining,
              _outputCapacity,
            ),
          );
          if (!reply.ready) continue;
        }
      }
      final written = _device.write(_output + reply.offset, reply.remaining);
      if (written == 0) return;
      reply.wrote(written);
      if (reply.remaining > 0 || reply.draining) return;
    }
  }
}

sealed class _PlaybackState {
  const _PlaybackState();
}

final class _Idle extends _PlaybackState {
  const _Idle();
}

enum _BufferPhase { buffering, streaming, finished }

enum _Delivery { waiting, audible }

final class _Reply extends _PlaybackState {
  _Reply(this.id, this.converter);
  final int id;
  final Resampler converter;
  int offset = 0;
  int remaining = 0;
  _BufferPhase _phase = _BufferPhase.buffering;
  _Delivery _delivery = _Delivery.waiting;
  int _written = 0;

  bool get ready => _phase != _BufferPhase.buffering && remaining > 0;
  bool get draining => _phase == _BufferPhase.finished && remaining == 0;

  void append(int count) {
    if (count < 0) throw StateError('Speech conversion failed.');
    remaining += count;
    if (remaining >= _reserve) _phase = _BufferPhase.streaming;
  }

  void endInput() => _phase = _BufferPhase.finished;

  void wrote(int count) {
    _written += count;
    remaining -= count;
    offset = remaining == 0 ? 0 : offset + count;
  }

  bool advance(int queued) {
    if (_phase == _BufferPhase.streaming && remaining == 0 && queued == 0) {
      _phase = _BufferPhase.buffering;
    }
    // This reply occupies the end of the queue. Silence and discarded
    // frames from an interrupted reply never count as progress.
    if (_delivery == _Delivery.audible || queued >= _written) return false;
    _delivery = _Delivery.audible;
    return true;
  }
}
