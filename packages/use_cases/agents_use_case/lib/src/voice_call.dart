part of 'agents_use_case.dart';

/// Held through startup and teardown, even when audio has degraded to text.
@model
final class VoiceCallSlot {
  Object? _owner;
  bool acquire(Object owner) {
    if (_owner != null) return false;
    _owner = owner;
    return true;
  }

  void release(Object owner) {
    if (identical(owner, _owner)) _owner = null;
  }
}

enum VoicePhase { idle, connecting, listening, muted, textOnly, ending }

@model
final class VoiceCallState {
  const VoiceCallState({
    this.phase = VoicePhase.idle,
    this.id,
    this.level = 0,
    this.partial = '',
    this.message,
    this.speaking = false,
    this.handsFree = true,
  });

  final VoicePhase phase;
  final AgentSessionId? id;
  final double level;
  final String partial;
  final String? message;
  final bool speaking;
  final bool handsFree;

  bool get active => phase != VoicePhase.idle;
  bool get canMute =>
      phase == VoicePhase.muted || phase == VoicePhase.listening;
  bool get muted => phase == VoicePhase.muted;

  VoiceCallState update({
    VoicePhase? phase,
    double? level,
    String? partial,
    bool? speaking,
    String? message,
  }) => VoiceCallState(
    id: id,
    phase: phase ?? this.phase,
    level: level ?? this.level,
    partial: partial ?? this.partial,
    speaking: speaking ?? this.speaking,
    message: message,
    handsFree: handsFree,
  );
}

@PartOf(AgentsUseCase)
final class VoiceCallCoordinator {
  VoiceCallCoordinator(
    this._agents,
    this._providers,
    this._canOpen,
    this._view,
    this._viewed,
    this._speech,
    this.downloads,
    this._slot,
    this._prompt,
    this._tools,
  );

  final AgentRepository _agents;
  final ProviderRepository _providers;
  final bool Function() _canOpen;
  final void Function(AgentSessionId) _view;
  final AgentSessionId Function() _viewed;
  final SpeechRepository _speech;
  final AssetDownloadRepository downloads;
  final VoiceCallSlot _slot;
  final String _prompt;
  final ToolDefinitions _tools;
  final Object _token = Object();
  final BehaviorSubject<VoiceCallState> _state = BehaviorSubject.seeded(
    const VoiceCallState(),
  );
  VoiceCallState get state => _state.value;
  Stream<VoiceCallState> get changes => _state.stream;
  Stream<String> get notices async* {
    var downloading = false;
    await for (final pack in downloads.speechPacks) {
      if (downloading && pack.status != SpeechPackStatus.active) {
        yield switch (pack.status) {
          SpeechPackStatus.ready => 'Voice is ready. Ctrl+P → Call VOICE',
          SpeechPackStatus.paused => 'Voice download paused.',
          _ => pack.reason ?? 'Check Download voice models for details.',
        };
      }
      downloading = pack.status == SpeechPackStatus.active;
    }
  }

  StreamSubscription<SpeechEvent>? _audio;
  StreamSubscription<TurnEvent>? _turn;
  Future<CommandResult>? _opening;
  Future<void>? _closing;
  Future<void>? _retrying;
  bool _muted = false;
  int _epoch = 0;
  int _nextReply = 0;
  int? _playing;
  final _replies = Queue<String>();
  final _text = StringBuffer();
  Timer? _silence;
  bool _userSpeaking = false;

  Future<CommandResult> open({bool textOnly = false}) {
    if (_opening case final pending?) return pending;
    if (!_canOpen() || _closing != null || state.active) {
      return Future.value(
        const CommandRejected('Call already active or ending.'),
      );
    }
    return _opening = _open(
      ++_epoch,
      textOnly: textOnly,
    ).whenComplete(() => _opening = null);
  }

  Future<CommandResult> _open(int epoch, {required bool textOnly}) async {
    final pack = textOnly ? null : (await downloads.refreshSpeechPack()).pack;
    if (epoch != _epoch) return const CommandRejected('Call ended.');
    if (!textOnly && pack == null) return CommandShowPane(_VoiceSetup(this));
    final ready = _providers.status;
    if (ready is! ProviderStatusReady) {
      return const CommandRejected('Select a chat model first.');
    }
    if (!_canOpen()) {
      return const CommandRejected('The conversation is changing.');
    }
    if (!_slot.acquire(_token)) {
      return const CommandRejected('Another session is using VOICE.');
    }
    _muted = false;
    _state.add(const VoiceCallState(phase: VoicePhase.connecting));
    try {
      final started = await _agents.openVoice(
        systemPrompt: _prompt,
        tools: _tools,
        reasoningMode: ready.reasoningModes.contains('off') ? 'off' : 'auto',
      );
      if (epoch != _epoch) return const CommandRejected('Call ended.');
      if (started is SubagentRejected) return await _rejected(started.reason);
      final id = (started as SubagentStarted).id;
      final session = _agents.sessionFor(id);
      if (session == null) return await _rejected('VOICE disconnected.');
      _turn = session.turnEvents.listen((event) {
        if (epoch == _epoch) _onTurn(event);
      });
      if (pack == null) {
        _state.add(VoiceCallState(phase: VoicePhase.textOnly, id: id));
        _view(id);
      } else {
        await _connect(epoch, id, pack);
      }
      return epoch == _epoch
          ? const CommandRan()
          : const CommandRejected('Call ended.');
    } on Object catch (error) {
      if (epoch != _epoch) return const CommandRejected('Call ended.');
      return _rejected('Could not start VOICE: $error');
    }
  }

  Future<CommandResult> _rejected(String reason) async {
    await _release();
    return CommandRejected(reason);
  }

  Future<void> _connect(
    int epoch,
    AgentSessionId id,
    VerifiedSpeechPack pack,
  ) async {
    _state.add(VoiceCallState(phase: VoicePhase.connecting, id: id));
    _audio = _speech.events.listen((event) {
      if (epoch == _epoch && state.phase != VoicePhase.textOnly) {
        _onAudio(id, event);
      }
    });
    final result = await _speech.open(
      SpeechModels(
        asr: pack.asr,
        tts: pack.tts,
        codec: pack.codec,
        tokenizer: pack.tokenizer,
      ),
      muted: _muted,
    );
    if (epoch != _epoch || state.phase != VoicePhase.connecting) return;
    switch (result) {
      case SpeechOpened(:final handsFree):
        _state.add(
          VoiceCallState(
            id: id,
            handsFree: handsFree,
            phase: handsFree && !_muted
                ? VoicePhase.listening
                : VoicePhase.muted,
          ),
        );
      case SpeechOpenFailed(:final reason):
        _degrade(reason);
    }
  }

  Future<void> retryAudio() =>
      _retrying ??= _retryAudio().whenComplete(() => _retrying = null);

  Future<void> _retryAudio() async {
    if (state.phase != VoicePhase.textOnly || _opening != null) return;
    final epoch = _epoch;
    final id = state.id!;
    final pack = (await downloads.refreshSpeechPack()).pack;
    if (_epoch != epoch || state.phase != VoicePhase.textOnly) return;
    if (pack == null) {
      _state.add(state.update(message: 'Download voice models first.'));
      return;
    }
    await _audio?.cancel();
    await _speech.close();
    if (_epoch != epoch) return;
    await _connect(epoch, id, pack);
  }

  void _degrade(String reason) {
    _replies.clear();
    _playing = null;
    _releaseUpdates();
    _state.add(
      VoiceCallState(
        phase: VoicePhase.textOnly,
        id: state.id,
        message: reason,
      ),
    );
    unawaited(_speech.close());
  }

  void _onTurn(TurnEvent event) {
    switch (event) {
      case TurnText(:final text):
        _text.write(text);
      case TurnCall():
        _text.clear();
      case TurnEnded():
        final text = _text.toString().trim();
        _text.clear();
        if (event is TurnFinished && text.isNotEmpty && state.canMute) {
          _replies.add(text);
          _playNext();
        }
      default:
        break;
    }
  }

  void _playNext() {
    if ((!state.handsFree && !state.muted) ||
        _playing != null ||
        _userSpeaking ||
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

  void _onAudio(AgentSessionId id, SpeechEvent event) {
    switch (event) {
      case MicLevel(:final level):
        if (!state.muted) _state.add(state.update(level: level));
      case SpeechOnset():
        _userSpeaking = true;
        _agents.holdVoiceUpdates(id, hold: true);
        _armSilence();
        unawaited(interrupt());
      case SpeechPartial(:final text):
        _armSilence();
        _state.add(state.update(partial: text));
      case SpeechFinal(:final text):
        final accepted = _agents.submitTo(id, text.trim());
        _state.add(
          state.update(
            partial: accepted ? '' : text,
            message: accepted ? null : 'VOICE could not accept this message.',
          ),
        );
        _releaseUpdates();
        if (!state.handsFree && !state.muted) unawaited(toggleMicrophone());
        _playNext();
      case PlaybackStarted(:final replyId):
        if (_playing == replyId) _state.add(state.update(speaking: true));
      case PlaybackFinished(:final replyId) ||
          PlaybackInterrupted(:final replyId):
        if (_playing != replyId) return;
        _playing = null;
        _state.add(state.update(speaking: false));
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
    _silence?.cancel();
    if (!_userSpeaking) return;
    _userSpeaking = false;
    if (state.id case final id?) _agents.holdVoiceUpdates(id, hold: false);
  }

  Future<void> interrupt() async {
    final id = state.id;
    if (id == null || !state.canMute) return;
    final playing = _playing;
    _playing = null;
    _replies.clear();
    _state.add(state.update(speaking: false));
    if (playing != null) {
      final epoch = _epoch;
      final stopped = await _speech.interrupt(playing);
      if (stopped is InterruptFailed && epoch == _epoch) {
        _degrade(stopped.reason);
      }
    } else if (_text.isNotEmpty) {
      _agents.cancelTurn(id);
    }
  }

  Future<void> toggleMicrophone() async {
    if (!state.canMute) return;
    final epoch = _epoch;
    final mute = !state.muted;
    _muted = mute;
    if (mute) _releaseUpdates();
    if (!state.handsFree && !mute) await interrupt();
    if (_epoch != epoch || !state.canMute) return;
    _state.add(
      state.update(
        phase: mute ? VoicePhase.muted : VoicePhase.listening,
        partial: '',
        level: 0,
      ),
    );
    final result = await _speech.setMuted(muted: mute);
    if (epoch != _epoch || mute != _muted) return;
    if (result is MuteFailed) {
      _degrade(result.reason);
    } else if (mute) {
      _playNext();
    }
  }

  Future<void> close() {
    if (_opening == null && !state.active) return Future.value();
    return _closing ??= _end().whenComplete(() => _closing = null);
  }

  Future<void> _end() async {
    _epoch++;
    final opening = _opening;
    if (state.active) _state.add(state.update(phase: VoicePhase.ending));
    await opening;
    await _retrying;
    if (state.active) await _release();
  }

  Future<void> _release() async {
    _silence?.cancel();
    _userSpeaking = false;
    _replies.clear();
    _text.clear();
    _playing = null;
    if (state.id != null && _viewed() == state.id) {
      _view(primaryAgentSessionId);
    }
    await _audio?.cancel();
    _audio = null;
    await _turn?.cancel();
    _turn = null;
    try {
      await Future.wait([
        _speech.close().then<void>((_) {}),
        _agents.closeVoice(),
      ]);
    } finally {
      _slot.release(_token);
      _state.add(const VoiceCallState());
    }
  }

  Future<void> dispose() async {
    await close();
    await _state.close();
  }
}
