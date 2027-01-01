part of 'agents_use_case.dart';

@model
sealed class _MicrophoneState {
  const _MicrophoneState();

  bool get muted;
}

@model
final class _Muted extends _MicrophoneState {
  const _Muted();

  @override
  bool get muted => true;
}

@model
enum _Signal { live, detected, transcribing, confirmed, recovering, resumed }

@model
final class _Listening extends _MicrophoneState {
  _Listening([this.signal = _Signal.live]);

  final _Signal signal;
  int _silentReadings = 0;
  int _readings = 0;

  @override
  bool get muted => false;

  String? get hint => switch (signal) {
    _Signal.recovering => 'Missed audio. Pause to resume.',
    _Signal.transcribing => 'Transcribing…',
    _ when _silentReadings >= 30 =>
      'No mic signal. Check terminal or editor mic access and mute.',
    _Signal.resumed when _readings < 50 => 'Listening again. Please repeat.',
    _ => null,
  };

  VoiceCallState measure(VoiceCallState state, double level) {
    // Digital silence for three seconds can mean a hardware mute or
    // missing permission. Quiet speech still has a nonzero level.
    _silentReadings = level == 0 ? _silentReadings + 1 : 0;
    _readings++;
    return state.update(
      level: level,
      message: state.partial.isEmpty ? hint : null,
    );
  }
}

/// The intent changes immediately. Only a matching acknowledgement opens
/// capture or allows Talk mode to play the next reply.
@model
final class _SwitchingMicrophone extends _MicrophoneState {
  const _SwitchingMicrophone({required this.muted});

  @override
  final bool muted;
}

/// A single device connection. Each retry gets its own subscriptions, pending
/// controls and reply queue. Closing seals the connection before any await.
@PartOf(AgentsUseCase)
final class _VoiceAudio {
  _VoiceAudio({
    required AgentSessionId id,
    required AgentRepository agents,
    required VoiceTurnFeed feed,
    required SpeechSession speech,
    required _VoiceCues cues,
    required VoiceSelection selection,
    required SpeechPackInUse access,
    required Sink<VoiceCallState> states,
    required bool muted,
  }) : _agents = agents,
       _events = feed.events,
       _microphone = muted ? const _Muted() : _Listening(),
       _replies = _VoiceReplies(feed.sequence),
       _speech = speech,
       _cues = cues,
       _selection = selection,
       _access = access,
       _states = states,
       _id = id,
       state = VoiceCallState(phase: VoicePhase.connecting, id: id);

  final AgentRepository _agents;
  final Stream<SessionTurnEvent> _events;
  final SpeechSession _speech;
  final _VoiceCues _cues;
  final VoiceSelection _selection;
  final SpeechPackInUse _access;
  final AgentSessionId _id;
  final Sink<VoiceCallState> _states;
  VoiceCallState state;
  _MicrophoneState _microphone;
  StreamSubscription<SpeechEvent>? _audio;
  StreamSubscription<SessionTurnEvent>? _turn;
  Future<SpeechCloseResult>? _closing;
  final _VoiceReplies _replies;
  Timer? _silence;

  bool get muted => _microphone.muted;
  String get _voicePath => _selection.current.pathIn(_access.voices);

  void _publish(VoiceCallState next) {
    if (_closing != null) return;
    state = next;
    _states.add(next);
  }

  Future<void> connect(String title) async {
    _publish(state);
    try {
      _turn = _events.listen((item) {
        if (_closing != null || !state.canMute) return;
        _replies.add(item);
        _playNext();
      });
      _audio = _speech.events.listen((event) {
        if (_closing == null) _onAudio(event);
      });
      final result = await _speech.open(
        SpeechModels(
          asr: _access.asr,
          tts: _access.tts,
          voice: _voicePath,
        ),
        muted: muted,
      );
      if (_closing != null) return;
      final ready = await _agents.voiceReady(_id);
      if (_closing != null || !ready) return;
      switch (result) {
        case SpeechOpened(:final handsFree):
          if (!handsFree) _microphone = const _Muted();
          _cues.ready();
          final voice = _selection.current;
          _agents.addVoiceNotice(
            _id,
            ChatStrings.audioConnected(
              title,
              result,
              '${voice.label} (${voice.region})',
              muted: muted,
            ),
          );
          _publish(
            VoiceCallState(
              id: _id,
              handsFree: handsFree,
              phase: muted ? VoicePhase.muted : VoicePhase.listening,
            ),
          );
        case MicrophoneBlocked(:final reason):
          _degrade(reason, notice: ChatStrings.microphoneBlocked);
        case SpeechOpenFailed(:final reason):
          _degrade(reason);
      }
    } on Object catch (error) {
      _degrade('Could not connect audio: $error');
    }
  }

  void _degrade(String reason, {String notice = ChatStrings.audioUnavailable}) {
    if (_closing != null) return;
    _releaseUpdates();
    _agents.addVoiceNotice(_id, notice);
    _publish(
      VoiceCallState(phase: VoicePhase.textOnly, id: _id, message: reason),
    );
    unawaited(close());
    _cues.end();
  }

  void _playNext() {
    if (_closing != null || !state.canMute) return;
    if (_microphone case _Listening(signal: _Signal.confirmed)) return;
    if (!state.handsFree && _microphone is! _Muted) return;
    final reply = _replies.startNext();
    if (reply != null) unawaited(_speak(reply));
  }

  Future<void> _speak(_SpokenReply reply) async {
    final result = await _speech.speak(
      reply.id,
      reply.text,
      output: SpeechOutput(voice: _voicePath, speed: _selection.speed),
    );
    if (!_replies.isCurrent(reply.id)) return;
    if (result is SpeakFailed) _degrade(result.reason);
  }

  void _onAudio(SpeechEvent event) {
    switch (event) {
      case CaptureEvent():
        final microphone = _microphone;
        if (microphone is _Listening && state.canMute) {
          _onCapture(microphone, event);
        }
      case PlaybackStarted(:final replyId):
        if (_replies.isCurrent(replyId)) _publish(state.update(speaking: true));
      case PlaybackFinished(:final replyId) ||
          PlaybackInterrupted(:final replyId):
        if (!_replies.finish(replyId)) return;
        _publish(state.update(speaking: false));
        _playNext();
      case SpeechUnavailable(:final reason):
        _degrade(reason);
    }
  }

  void _onCapture(_Listening microphone, CaptureEvent event) {
    switch (event) {
      case MicLevel(:final level):
        _publish(microphone.measure(state, level));
      case CaptureInterrupted():
        _releaseUpdates();
        _signal(_Signal.recovering);
        _playNext();
      case CaptureResumed():
        _signal(_Signal.resumed);
      case SpeechOnset():
        _signal(_Signal.detected);
        _holdUpdates();
      case SpeechDelayed():
        if (microphone.signal != _Signal.detected) return;
        _signal(_Signal.transcribing);
        _armSilence();
      case SpeechConfirmed():
        _microphone = _Listening(_Signal.confirmed);
        _holdUpdates();
        unawaited(interrupt());
      case SpeechProgress():
        if (_silence != null) _armSilence();
      case SpeechPartial(:final text):
        if (_silence != null) _armSilence();
        _publish(state.update(partial: text));
      case SpeechFinal(:final text):
        _microphone = _Listening();
        final accepted = _agents.submitTo(
          _id,
          text.trim(),
          origin: MessageOrigin.spoken,
        );
        _publish(
          state.update(
            partial: accepted ? '' : text,
            message: accepted ? null : 'VOICE could not accept this message.',
          ),
        );
        _releaseUpdates();
        if (!state.handsFree && !state.muted) unawaited(toggleMicrophone());
        _playNext();
    }
  }

  void _signal(_Signal signal) {
    final microphone = _Listening(signal);
    _microphone = microphone;
    _publish(state.update(partial: '', message: microphone.hint));
  }

  void _holdUpdates() {
    if (_silence == null) _agents.holdVoiceUpdates(_id, hold: true);
    _armSilence();
  }

  void _armSilence() {
    _silence?.cancel();
    // Give a likely speaker priority over watch updates for one short pause.
    // Allow extra time only for recognized speech or a measured backlog.
    final timeout = switch (_microphone) {
      _Listening(signal: _Signal.detected) => const Duration(seconds: 2),
      _ => const Duration(seconds: 8),
    };
    _silence = Timer(timeout, () {
      if (_closing != null) return;
      _signal(_Signal.live);
      _releaseUpdates();
      _playNext();
    });
  }

  void _releaseUpdates() {
    if (_silence == null) return;
    _silence?.cancel();
    _silence = null;
    _agents.holdVoiceUpdates(_id, hold: false);
  }

  Future<void> interrupt() async {
    if (_closing != null || !state.canMute) return;
    final feed = _agents.voiceFeed(_id);
    if (feed == null) return;
    final playing = _replies.interruptThrough(feed.sequence);
    _publish(state.update(speaking: false));
    if (playing == null) {
      if (feed.inTurn) {
        _agents.cancelTurn(_id);
      }
      return;
    }
    final stopped = await _speech.interrupt(playing.id);
    if (stopped is InterruptFailed) _degrade(stopped.reason);
  }

  Future<void> toggleMicrophone() async {
    if (_closing != null || !state.canMute) return;
    final request = _SwitchingMicrophone(muted: !muted);
    _microphone = request;
    if (request.muted) {
      _releaseUpdates();
    } else if (!state.handsFree) {
      await interrupt();
      if (_closing != null || _microphone != request) return;
    }

    _publish(state.update(phase: VoicePhase.muted, partial: '', level: 0));
    final result = await _speech.setMuted(muted: request.muted);
    if (_closing != null || _microphone != request) return;
    switch (result) {
      case MuteFailed(:final reason):
        _degrade(reason);
      case MuteApplied():
        if (request.muted) {
          _microphone = const _Muted();
          _playNext();
        } else {
          _microphone = _Listening();
          _publish(state.update(phase: VoicePhase.listening));
        }
    }
  }

  Future<SpeechCloseResult> close() {
    if (_closing case final pending?) return pending;
    final closing = Completer<SpeechCloseResult>();
    _closing = closing.future;
    closing.complete(_stop());
    return closing.future;
  }

  Future<SpeechCloseResult> _closeDevice() async {
    try {
      return await _speech.close();
    } finally {
      await _access.release();
    }
  }

  Future<SpeechCloseResult> _stop() async {
    _silence?.cancel();
    _silence = null;
    _replies.clear();
    try {
      late SpeechCloseResult stopped;
      await Future.wait<void>([
        Future.sync(() => _audio?.cancel()),
        Future.sync(() => _turn?.cancel()),
        _closeDevice().then<void>((result) => stopped = result),
      ]);
      return stopped;
    } on Object catch (error) {
      return SpeechCloseFailed(error.toString());
    }
  }
}
