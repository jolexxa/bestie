part of 'audio_loop.dart';

enum _CapturePhase {
  muted,
  listening,
  pending,
  awaitingResult,
  confirmed,
  recovering;

  bool get canBegin => this == listening || this == awaitingResult;

  bool get tracking => switch (this) {
    pending || awaitingResult || confirmed => true,
    muted || listening || recovering => false,
  };
}

final class _Capture {
  _Capture(
    SpeechConfiguration config,
    Arena arena,
    this._events,
    this._device,
    this._recognizer,
    this.echo, {
    required void Function() interrupt,
  }) : _interrupt = interrupt,
       _session = config.sessionId,
       _generation = config.generation,
       _phase = echo.startsMuted(config)
           ? _CapturePhase.muted
           : _CapturePhase.listening,
       _input = _RecognitionInput(arena),
       _render = arena<Float>(_frame);

  static final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);

  final EchoPolicy echo;
  final int _session;
  final IsolateEventSink _events;
  final DuplexEndpoint _device;
  final SpeechRecognizer _recognizer;
  final void Function() _interrupt;
  final _RecognitionInput _input;
  final Pointer<Float> _render;
  final _levels = _Levels();

  _CapturePhase _phase;
  int _generation;
  int _utterance = 0;
  int _lostFrames = 0;
  int _previousPending = 0;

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
    _input.clear();
    _recognizer.reset();
    _levels.reset();
    _phase = muted ? _CapturePhase.muted : _CapturePhase.listening;
  }

  void tick(bestie_ma_levels status, {required bool replying}) {
    if (status.lost_frames != _lostFrames) {
      _lostFrames = status.lost_frames;
      _device.discardCapture();
      echo.reset();
      _recover();
    }
    for (var i = 0; i < 8 && _device.read(_input.frame, _render, _frame); i++) {
      // The synchronized pair waited in the same queue. Their common wait
      // does not add to the acoustic delay between speaker and microphone.
      final probability = echo.process(_render, _input.frame, status.delay_ms);
      if (_phase != _CapturePhase.muted) {
        _listen(probability, replying: replying);
      }
    }
    if (_phase == _CapturePhase.recovering) return;
    for (var i = 0; i < 16 && _phase != _CapturePhase.muted; i++) {
      final result = _recognizer.next();
      if (result == null) break;
      _transcribe(result);
    }
  }

  void _listen(double probability, {required bool replying}) {
    final level = _levels.measure(_input.frame, _render, probability);
    if (level != null) {
      _events.emit(MicLevel(_session, _generation, level));
      if (_phase.tracking) _reportProgress();
    }
    if (_phase == _CapturePhase.recovering) {
      // Wait for a pause so the next phrase starts at a clean boundary.
      if (_levels.paused && _recognizer.pending == 0) {
        _phase = _CapturePhase.listening;
        _events.emit(CaptureResumed(_session, _generation));
      }
      return;
    }
    final mode = replying || _levels.audibleOutput
        ? _RecognitionMode.monitoring
        : _RecognitionMode.streaming;
    if (!_levels.digitalSilence &&
        !_input.send(_recognizer, mode, wake: _levels.wake)) {
      _recover();
      return;
    }
    if (_phase == _CapturePhase.pending && _levels.quiet) {
      // Keep the id for a delayed word, but allow a fresh onset after noise.
      _phase = _CapturePhase.awaitingResult;
    } else if (_phase.canBegin && _levels.onset) {
      _beginUtterance();
    }
  }

  void _reportProgress() {
    // Signal the start of a backlog once. Only actual progress can extend it.
    const lag = 100;
    final pending = _recognizer.pending;
    if (_previousPending < lag && pending >= lag) {
      _events.emit(SpeechDelayed(_session, _generation, _utterance));
    } else if (_previousPending >= lag && pending < _previousPending) {
      _events.emit(SpeechProgress(_session, _generation, _utterance));
    }
    _previousPending = pending;
  }

  void _recover() {
    _input.clear();
    _levels.reset();
    if (_phase == _CapturePhase.muted || _phase == _CapturePhase.recovering) {
      return;
    }
    _recognizer.reset();
    _phase = _CapturePhase.recovering;
    _events.emit(CaptureInterrupted(_session, _generation, _utterance));
  }

  void _beginUtterance() {
    _phase = _CapturePhase.pending;
    _previousPending = 0;
    _levels.resetActivity();
    _events.emit(SpeechOnset(_session, _generation, ++_utterance));
  }

  void _confirm() {
    if (_phase == _CapturePhase.confirmed) return;
    if (_phase == _CapturePhase.listening) _beginUtterance();
    _phase = _CapturePhase.confirmed;
    _events.emit(SpeechConfirmed(_session, _generation, _utterance));
    _interrupt();
  }

  void _transcribe(Recognition result) {
    final text = result.text.trim();
    final hasWords = _word.hasMatch(text);
    if (hasWords) {
      _confirm();
      _events.emit(
        result.complete
            ? SpeechFinal(_session, _generation, _utterance, text)
            : SpeechPartial(_session, _generation, _utterance, text),
      );
    }
    if (!result.complete) return;
    if (!echo.handsFree && hasWords) {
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
  int _silentFrames = _endpointTailFrames;
  int _voicedFrames = 0;
  double _renderEnvelope = 0;

  bool get audibleOutput => _renderEnvelope > 0.03;
  bool get _loud => _loudFrames >= (audibleOutput ? 5 : 3);
  bool get _voiced => _voicedFrames >= 3;
  // Either cue wakes recognition. Both are needed to signal possible speech.
  bool get wake => _loud || _voiced;
  bool get onset => _loud && _voiced;
  // After dropped audio, a short pause is enough to start a clean stream.
  bool get paused => _quietFrames >= 56;
  // Two seconds of consecutive 10 ms frames allow for normal speech pauses.
  bool get quiet => _quietFrames >= 200;
  // A fresh stream has no words to finalize. Even the quietest nonzero
  // sample starts recognition and earns a full tail of silence.
  bool get digitalSilence => _silentFrames > _endpointTailFrames;

  /// Report the loudest frame in each 100 ms window.
  double? measure(
    Pointer<Float> capture,
    Pointer<Float> render,
    double probability,
  ) {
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
    // Faint periodic interference can score highly on pitch alone. Require
    // 30 ms above -66 dBFS before waking recognition during playback.
    _voicedFrames = rms >= .0005 && probability >= .6 ? _voicedFrames + 1 : 0;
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
    _voicedFrames = 0;
  }

  void reset() {
    _peak = 0;
    _meterFrames = 0;
    _silentFrames = _endpointTailFrames;
    resetActivity();
  }
}
