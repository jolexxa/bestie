part of 'audio_loop.dart';

enum _CapturePhase { muted, listening, speaking, awaitingFinal, recovering }

final class _Capture {
  _Capture(
    SpeechConfiguration config,
    Arena arena,
    this._events,
    this._device,
    this._models,
    this.echo, {
    required void Function() interrupt,
  }) : _interrupt = interrupt,
       _session = config.sessionId,
       _generation = config.generation,
       _phase = echo.startsMuted(config)
           ? _CapturePhase.muted
           : _CapturePhase.listening,
       _capture = arena<Float>(_frame),
       _render = arena<Float>(_frame);

  final EchoPolicy echo;
  final int _session;
  final IsolateEventSink _events;
  final DuplexDevice _device;
  final SpeechModels _models;
  final void Function() _interrupt;
  final Pointer<Float> _capture;
  final Pointer<Float> _render;
  final _levels = _Levels();

  _CapturePhase _phase;
  int _generation;
  int _utterance = 0;
  int _lostFrames = 0;

  bool get allowsPlayback => echo.handsFree || _phase == _CapturePhase.muted;

  MuteResult mute(Mute command) {
    if (command.generation <= _generation) {
      return const MuteFailed('Stale capture generation.');
    }
    _generation = command.generation;
    if (!command.muted && !echo.handsFree) _interrupt();
    _setMuted(muted: command.muted);
    return const MuteApplied();
  }

  void _setMuted({required bool muted}) {
    _device.setMuted(muted: muted);
    _models.reset();
    _levels.reset();
    _phase = muted ? _CapturePhase.muted : _CapturePhase.listening;
  }

  void tick(bestie_ma_levels status) {
    if (status.lost_frames != _lostFrames) {
      _lostFrames = status.lost_frames;
      _device.discardCapture();
      echo.reset();
      _recover();
    }
    for (var i = 0; i < 8 && _device.read(_capture, _render, _frame); i++) {
      // The synchronized pair waited in the same queue. Their common wait
      // does not add to the acoustic delay between speaker and microphone.
      echo.process(_render, _capture, status.delay_ms);
      if (_phase != _CapturePhase.muted) _listen();
    }
    if (_phase == _CapturePhase.recovering) return;
    for (var i = 0; i < 16 && _phase != _CapturePhase.muted; i++) {
      final result = _models.next();
      if (result == null) break;
      _transcribe(result);
    }
  }

  void _listen() {
    final level = _levels.measure(_capture, _render);
    if (level != null) {
      _events.emit(MicLevel(_session, _generation, level));
    }
    if (_phase == _CapturePhase.recovering) {
      // A reset invalidates queued inputs immediately. The recognizer still
      // needs to drain them, and the speaker may be mid-sentence.
      if (_levels.paused && _models.pending == 0) {
        _phase = _CapturePhase.listening;
        _events.emit(CaptureResumed(_session, _generation));
      }
      return;
    }
    if (!_levels.digitalSilence && !_models.feed(_capture, _frame)) {
      _recover();
      return;
    }
    if (_phase == _CapturePhase.speaking) {
      // Noise may never yield a transcript. Rearm acoustic interruption
      // but retain the utterance id for a delayed recognition result.
      if (_levels.quiet) _phase = _CapturePhase.awaitingFinal;
    } else if (_levels.onset) {
      _beginUtterance();
    }
  }

  void _recover() {
    _levels.reset();
    if (_phase == _CapturePhase.muted || _phase == _CapturePhase.recovering) {
      return;
    }
    _models.reset();
    _phase = _CapturePhase.recovering;
    _events.emit(CaptureInterrupted(_session, _generation, _utterance));
  }

  void _beginUtterance() {
    _phase = _CapturePhase.speaking;
    _levels.resetActivity();
    _events.emit(SpeechOnset(_session, _generation, ++_utterance));
    _interrupt();
  }

  void _transcribe(Recognition result) {
    final text = result.text.trim();
    if (text.isNotEmpty) {
      if (_phase == _CapturePhase.listening) _beginUtterance();
      _events.emit(
        result.complete
            ? SpeechFinal(_session, _generation, _utterance, text)
            : SpeechPartial(_session, _generation, _utterance, text),
      );
    }
    if (!result.complete) return;
    if (!echo.handsFree && text.isNotEmpty) {
      _setMuted(muted: true);
    } else {
      _phase = _CapturePhase.listening;
      _levels.resetActivity();
    }
  }
}

final class _Levels {
  int _meterFrames = 0;
  double _peak = 0;
  int _loudFrames = 0;
  int _quietFrames = 0;
  int _silentFrames = 0;
  double _renderEnvelope = 0;

  bool get onset => _loudFrames >= (_renderEnvelope > 0.03 ? 5 : 3);
  // Match the recognizer's 560 ms end-of-utterance pause.
  bool get paused => _quietFrames >= 56;
  // Two seconds of consecutive 10 ms frames allow for normal speech pauses.
  bool get quiet => _quietFrames >= 200;
  // Feed trailing silence for endpointing. Even the quietest nonzero
  // sample resumes recognition immediately.
  bool get digitalSilence => _silentFrames > 200;

  /// Report the loudest frame in each 100 ms window.
  double? measure(Pointer<Float> capture, Pointer<Float> render) {
    var energy = 0.0;
    var renderEnergy = 0.0;
    for (var i = 0; i < _frame; i++) {
      final sample = capture[i];
      final reference = render[i];
      energy += sample * sample;
      renderEnergy += reference * reference;
    }
    // A slowly decaying speaker envelope covers the return path while the
    // echo filter adapts to a new device or a burst after an underrun.
    _renderEnvelope = max(sqrt(renderEnergy / _frame), _renderEnvelope * 0.95);
    final rms = sqrt(energy / _frame);
    _silentFrames = energy == 0 ? _silentFrames + 1 : 0;
    final threshold = max(0.012, _renderEnvelope * 0.35);
    if (rms >= threshold) {
      _loudFrames++;
      _quietFrames = 0;
    } else {
      _loudFrames = 0;
      _quietFrames++;
    }
    _peak = max(_peak, rms);
    if (++_meterFrames < 10) return null;
    final level = _peak.clamp(0.0, 1.0);
    _peak = 0;
    _meterFrames = 0;
    return level;
  }

  void resetActivity() {
    _loudFrames = 0;
    _quietFrames = 0;
  }

  void reset() {
    _peak = 0;
    _meterFrames = 0;
    _silentFrames = 0;
    resetActivity();
  }
}
