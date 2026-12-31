part of 'audio_loop.dart';

const _outputCapacity = 8192;
const int _reserve = 32 * _frame;
const int _sentenceCapacity = 1000 * _frame;

final class _Playback {
  _Playback(
    this._session,
    Arena arena,
    this._events,
    this._device,
    this._synthesizer,
  ) : _source = arena<Float>(SpeechSynthesizer.samplesPerChunk),
      _buffers = [
        arena<Float>(_sentenceCapacity + _outputCapacity),
        arena<Float>(_sentenceCapacity + _outputCapacity),
      ];

  final int _session;
  final IsolateEventSink _events;
  final DuplexEndpoint _device;
  final SpeechSynthesizer _synthesizer;
  final Pointer<Float> _source;
  final List<Pointer<Float>> _buffers;
  _PlaybackState _state = const _Idle();

  bool get active => _state is _Reply;

  SpeakResult speak(Speak command) {
    final script = synthesisScript(command.text).iterator;
    if (!script.moveNext()) {
      return const SpeakFailed('No speech to play.');
    }
    stop();
    final converter = _device.converter(_synthesizer.rate);
    final reply = _Reply(
      command.replyId,
      command.output,
      converter,
      script,
      _buffers,
    );
    if (!reply.submit(_synthesizer)) {
      converter.dispose();
      return const SpeakFailed('Speech synthesis queue full.');
    }
    _state = reply;
    return const SpeechQueued();
  }

  void stop([int? id]) {
    final reply = _state;
    if (reply is! _Reply || (id != null && id != reply.id)) return;
    _state = const _Idle();
    _device.flush();
    _synthesizer.cancel();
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

    // Refill independently of speaker backpressure, one sentence ahead.
    for (var i = 0; i < 4; i++) {
      if (reply.canSubmit && !reply.submit(_synthesizer)) {
        stop();
        return;
      }
      final sentence = reply.rendering;
      if (sentence == null) break;
      final count = _synthesizer.read(_source);
      if (count == 0) break;
      if (count == -1) {
        sentence.finish();
      } else {
        sentence.append(reply.converter, _source, count, status.position);
      }
    }
    reply.write(_device);
  }
}

sealed class _PlaybackState {
  const _PlaybackState();
}

final class _Idle extends _PlaybackState {
  const _Idle();
}

enum _Delivery { waiting, audible }

final class _Reply extends _PlaybackState {
  _Reply(
    this.id,
    this.output,
    this.converter,
    this._script,
    List<Pointer<Float>> buffers,
  ) : _free = Queue.of(buffers),
      _next = _script.current;

  final int id;
  final SpeechOutput output;
  final Resampler converter;
  final Iterator<String> _script;
  final Queue<Pointer<Float>> _free;
  final _sentences = Queue<_Sentence>();
  String? _next;
  _Delivery _delivery = _Delivery.waiting;
  int _written = 0;

  bool get draining => _next == null && _sentences.isEmpty;

  bool get canSubmit =>
      _next != null &&
      _free.isNotEmpty &&
      (_sentences.isEmpty || _sentences.last.finished);

  bool submit(SpeechSynthesizer synthesizer) {
    final accepted = synthesizer.speak(
      _next!,
      voice: output.voice,
      speed: output.speed,
    );
    if (!accepted) return false;
    _sentences.add(_Sentence(_free.removeFirst()));
    _next = _script.moveNext() ? _script.current : null;
    return true;
  }

  _Sentence? get rendering {
    final last = _sentences.lastOrNull;
    return last != null && last.accepting ? last : null;
  }

  void write(DuplexEndpoint device) {
    while (_sentences.isNotEmpty) {
      final first = _sentences.first;
      _written += first.write(device);
      if (!first.drained) return;
      _sentences.removeFirst();
      _free.add(first.samples);
    }
  }

  bool advance(int queued) {
    if (queued == 0) _sentences.firstOrNull?.starved();
    // This reply occupies the end of the queue. Silence and discarded
    // frames from an interrupted reply never count as progress.
    if (_delivery == _Delivery.audible || queued >= _written) return false;
    _delivery = _Delivery.audible;
    return true;
  }
}

enum _BufferPhase { buffering, streaming, renderingToEnd, finished }

final class _Sentence {
  _Sentence(this.samples);

  final Pointer<Float> samples;
  _BufferPhase _phase = _BufferPhase.buffering;
  int? _firstChunkAt;
  int _start = 0;
  int _end = 0;

  bool get finished => _phase == _BufferPhase.finished;
  bool get accepting => !finished && _end < _sentenceCapacity;
  bool get drained => finished && _start == _end;

  void append(
    Resampler converter,
    Pointer<Float> source,
    int count,
    int position,
  ) {
    final added = converter.convert(
      source,
      count,
      samples + _end,
      _outputCapacity,
    );
    if (added < 0) throw StateError('Speech conversion failed.');
    _end += added;
    _firstChunkAt ??= position;
    // At the memory limit, stream even an unusually long sentence in parts.
    if (_end >= _sentenceCapacity) {
      _phase = _BufferPhase.streaming;
    } else if (_phase == _BufferPhase.buffering && _end >= _reserve) {
      // Start streaming when the reserve filled at twice playback speed.
      // On slower machines, hold this sentence until it finishes rendering.
      final elapsed = position - _firstChunkAt!;
      _phase = elapsed * 2 <= _end
          ? _BufferPhase.streaming
          : _BufferPhase.renderingToEnd;
    }
  }

  void starved() {
    if (_phase == _BufferPhase.streaming && _start == _end) {
      _phase = _BufferPhase.renderingToEnd;
    }
  }

  void finish() => _phase = _BufferPhase.finished;

  int write(DuplexEndpoint device) {
    if (_start == _end || !finished && _phase != _BufferPhase.streaming) {
      return 0;
    }
    final written = device.write(samples + _start, _end - _start);
    _start += written;
    if (_start == _end) {
      _start = 0;
      _end = 0;
    }
    return written;
  }
}
