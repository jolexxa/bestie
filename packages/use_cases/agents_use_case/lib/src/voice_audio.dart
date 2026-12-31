part of 'agents_use_case.dart';

/// A single device connection. Each retry gets its own subscriptions, pending
/// controls and reply queue. Closing seals the connection before any await.
@PartOf(AgentsUseCase)
final class _VoiceAudio {
  _VoiceAudio({
    required AgentSessionId id,
    required AgentRepository agents,
    required SpeechRepository speech,
    required Sink<VoiceCallState> states,
    required this.muted,
  }) : _agents = agents,
       _speech = speech,
       _states = states,
       _id = id,
       state = VoiceCallState(phase: VoicePhase.connecting, id: id);

  final AgentRepository _agents;
  final SpeechRepository _speech;
  final AgentSessionId _id;
  final Sink<VoiceCallState> _states;
  VoiceCallState state;
  bool muted;
  StreamSubscription<SpeechEvent>? _audio;
  StreamSubscription<TurnEvent>? _turn;
  Future<SpeechCloseResult>? _closing;
  int _control = 0;
  int _nextReply = 0;
  int? _playing;
  final _replies = Queue<String>();
  StringBuffer? _text = StringBuffer();
  Timer? _silence;

  void _publish(VoiceCallState next) {
    if (_closing != null) return;
    state = next;
    _states.add(next);
  }

  Future<void> connect(Stream<TurnEvent> turns, VerifiedSpeechPack pack) async {
    _publish(state);
    try {
      _turn = turns.listen((event) {
        if (_closing == null) _onTurn(event);
      });
      _audio = _speech.events.listen((event) {
        if (_closing == null) _onAudio(event);
      });
      final result = await _speech.open(
        SpeechModels(
          asr: pack.asr,
          tts: pack.tts,
          codec: pack.codec,
          tokenizer: pack.tokenizer,
        ),
        muted: muted,
      );
      if (_closing != null) return;
      switch (result) {
        case SpeechOpened(:final handsFree):
          muted = muted || !handsFree;
          _publish(
            VoiceCallState(
              id: _id,
              handsFree: handsFree,
              phase: muted ? VoicePhase.muted : VoicePhase.listening,
            ),
          );
        case SpeechOpenFailed(:final reason):
          _degrade(reason);
      }
    } on Object catch (error) {
      _degrade('Could not connect audio: $error');
    }
  }

  void _degrade(String reason) {
    if (_closing != null) return;
    _releaseUpdates();
    _publish(
      VoiceCallState(phase: VoicePhase.textOnly, id: _id, message: reason),
    );
    unawaited(close());
  }

  void _onTurn(TurnEvent event) {
    switch (event) {
      case TurnText(:final text):
        _text?.write(text);
      case TurnCall():
        _text?.clear();
      case TurnEnded():
        final text = _text?.toString().trim() ?? '';
        _text = StringBuffer();
        if (event is TurnFinished && text.isNotEmpty && state.canMute) {
          _replies.add(text);
          _playNext();
        }
      default:
        break;
    }
  }

  void _playNext() {
    if (_closing != null ||
        (!state.handsFree && !state.muted) ||
        _playing != null ||
        _silence != null ||
        _replies.isEmpty ||
        !state.canMute) {
      return;
    }
    final id = ++_nextReply;
    _playing = id;
    unawaited(
      _speech.speak(id, _replies.removeFirst()).then((result) {
        if (id == _playing && result is SpeakFailed) _degrade(result.reason);
      }),
    );
  }

  void _onAudio(SpeechEvent event) {
    if (event is CaptureEvent && (muted || !state.canMute)) return;
    switch (event) {
      case MicLevel(:final level):
        _publish(state.update(level: level));
      case SpeechOnset():
        if (_silence == null) _agents.holdVoiceUpdates(_id, hold: true);
        _armSilence();
        unawaited(interrupt());
      case SpeechPartial(:final text):
        if (_silence != null) _armSilence();
        _publish(state.update(partial: text));
      case SpeechFinal(:final text):
        final accepted = _agents.submitTo(_id, text.trim());
        _publish(
          state.update(
            partial: accepted ? '' : text,
            message: accepted ? null : 'VOICE could not accept this message.',
          ),
        );
        _releaseUpdates();
        if (!state.handsFree && !state.muted) unawaited(toggleMicrophone());
        _playNext();
      case PlaybackStarted(:final replyId):
        if (_playing == replyId) _publish(state.update(speaking: true));
      case PlaybackFinished(:final replyId) ||
          PlaybackInterrupted(:final replyId):
        if (_playing != replyId) return;
        _playing = null;
        _publish(state.update(speaking: false));
        _playNext();
      case SpeechUnavailable(:final reason):
        _degrade(reason);
    }
  }

  void _armSilence() {
    _silence?.cancel();
    _silence = Timer(const Duration(seconds: 8), () {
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
    final playing = _playing;
    _playing = null;
    _replies.clear();
    _publish(state.update(speaking: false));
    if (_text?.isNotEmpty ?? false) {
      _text = null;
      if (playing == null) _agents.cancelTurn(_id);
    }
    if (playing != null) {
      final stopped = await _speech.interrupt(playing);
      if (stopped is InterruptFailed) {
        _degrade(stopped.reason);
      }
    }
  }

  Future<void> toggleMicrophone() async {
    if (_closing != null || !state.canMute) return;
    final control = ++_control;
    final mute = muted = !muted;
    if (mute) _releaseUpdates();
    if (!state.handsFree && !mute) await interrupt();
    if (_closing != null || control != _control) return;
    _publish(
      state.update(
        phase: mute ? VoicePhase.muted : VoicePhase.listening,
        partial: '',
        level: 0,
      ),
    );
    final result = await _speech.setMuted(muted: mute);
    if (_closing != null || control != _control) return;
    if (result is MuteFailed) {
      _degrade(result.reason);
    } else if (mute) {
      _playNext();
    }
  }

  Future<SpeechCloseResult> close() => _closing ??= _stop();

  Future<SpeechCloseResult> _stop() async {
    _silence?.cancel();
    _silence = null;
    _replies.clear();
    _text?.clear();
    _playing = null;
    try {
      late SpeechCloseResult stopped;
      await Future.wait<void>([
        Future.sync(() => _audio?.cancel()),
        Future.sync(() => _turn?.cancel()),
        Future.sync(_speech.close).then<void>((result) => stopped = result),
      ]);
      return stopped;
    } on Object catch (error) {
      return SpeechCloseFailed(error.toString());
    }
  }
}
