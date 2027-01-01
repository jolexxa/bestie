part of 'agents_use_case.dart';

@model
enum VoicePhase { idle, connecting, listening, muted, textOnly, ending }

@model
final class VoiceCallState {
  const VoiceCallState({
    this.phase = VoicePhase.idle,
    this.id,
    this.level = 0,
    this.previousLevel = 0,
    this.partial = '',
    this.message,
    this.speaking = false,
    this.handsFree = true,
  });

  final VoicePhase phase;
  final AgentSessionId? id;
  final double level;
  final double previousLevel;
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
    previousLevel: switch (level) {
      null => previousLevel,
      _ when phase == VoicePhase.muted => 0,
      _ => this.level,
    },
    partial: partial ?? this.partial,
    speaking: speaking ?? this.speaking,
    message: message,
    handsFree: handsFree,
  );
}

/// A call has two milestones. Admission reserves the slot after preflight.
/// Opening finishes once the participant and its audio or text mode settle.
@model
final class VoiceCallStart {
  VoiceCallStart._();

  VoiceCallStart._settled(VoiceOpenResult result) {
    _settle(result);
  }

  final _admitted = Completer<VoiceOpenResult>();
  final _opened = Completer<VoiceOpenResult>();

  Future<VoiceOpenResult> get admitted => _admitted.future;
  Future<VoiceOpenResult> get opened => _opened.future;

  void _admit() => _admitted.complete(const VoiceOpened());

  void _settle(VoiceOpenResult result) {
    if (!_admitted.isCompleted) _admitted.complete(result);
    _opened.complete(result);
  }
}

/// Each transition owns its completion so concurrent callers join the same
/// operation. A completed operation can only advance its own lifecycle.
@model
sealed class _Call {
  const _Call();
}

@model
final class _Idle extends _Call {
  const _Idle();
}

@model
final class _Checking extends _Call {
  final start = VoiceCallStart._();
}

@model
sealed class _Owned extends _Call {
  const _Owned(this.lease);
  final VoiceLease lease;
}

@model
final class _Opening extends _Owned {
  const _Opening(super.lease, this.start);
  final VoiceCallStart start;
}

@model
final class _Connected extends _Owned {
  const _Connected(super.lease, this.id);
  final AgentSessionId id;
}

@model
final class _Ending extends _Call {
  _Ending();
  final done = Completer<void>();
}

@model
final class VoiceNavigation {
  const VoiceNavigation.show(this.target) : _leaving = null;
  const VoiceNavigation.leave(AgentSessionId call)
    : target = primaryAgentSessionId,
      _leaving = call;

  final AgentSessionId target;
  final AgentSessionId? _leaving;

  bool appliesTo(AgentSessionId viewed) =>
      _leaving == null || _leaving == viewed;
}

@PartOf(AgentsUseCase)
final class VoiceCallCoordinator {
  VoiceCallCoordinator._(
    this._agents,
    this._providers,
    this._support,
    this._selection,
  ) {
    _revocations = _agents.revokedVoice.listen((id) {
      if (state.id != id || _call is! _Owned) return;
      unawaited(close());
      _navigation.add(VoiceNavigation.leave(id));
    });
  }

  late final StreamSubscription<AgentSessionId> _revocations;
  final AgentRepository _agents;
  final ProviderRepository _providers;
  final _InteractiveVoice _support;
  final VoiceSelection _selection;
  late final _VoiceCues _cues = _VoiceCues(_support.effects);
  final _state = BehaviorSubject<VoiceCallState>.seeded(const VoiceCallState());
  final _navigation = StreamController<VoiceNavigation>.broadcast(sync: true);

  VoiceCallState get state => _state.value;
  Stream<VoiceCallState> get changes => _state.stream;
  Stream<VoiceNavigation> get navigation => _navigation.stream;
  AssetDownloadRepository get downloads => _support.downloads;

  _Call _call = const _Idle();
  SessionAvailability _availability = SessionAvailability.available;
  _VoiceAudio? _audio;
  Future<void>? _retry;

  Future<void> sessionChanged(SessionAvailability next) {
    if (_availability != SessionAvailability.closing) _availability = next;
    if (_availability == SessionAvailability.closing) _cues.shutdown();
    return _availability == SessionAvailability.available
        ? Future.value()
        : close();
  }

  void show() {
    if (_call is! _Owned) return;
    if (state.id case final id? when _agents.voiceSessionId == id) {
      _navigation.add(VoiceNavigation.show(id));
    }
  }

  Future<VoiceOpenResult> open([VoiceMode mode = VoiceMode.audio]) =>
      start(mode).opened;

  VoiceCallStart start([VoiceMode mode = VoiceMode.audio]) {
    if (_availability != SessionAvailability.available) {
      return VoiceCallStart._settled(
        const VoiceRejected('The conversation is changing.'),
      );
    }
    switch (_call) {
      case _Ending():
        return VoiceCallStart._settled(const VoiceBusy());
      case _Checking(:final start) || _Opening(:final start):
        return start;
      case _Connected():
        show();
        return VoiceCallStart._settled(const VoiceOpened());
      case _Idle():
        final check = _Checking();
        _call = check;
        unawaited(_prepare(check, mode).then(check.start._settle));
        return check.start;
    }
  }

  Future<VoiceOpenResult> _prepare(_Checking check, VoiceMode mode) async {
    try {
      if (mode == VoiceMode.audio) {
        final installed = await downloads.hasSpeechPackFiles();
        if (_call != check) return const VoiceRejected('Call ended.');
        if (!installed) return const VoiceSetupRequired();
      }
      final ready = _providers.status;
      if (ready is! ProviderStatusReady) {
        return const VoiceRejected('Select a chat model first.');
      }
      final lease = _support.slot.acquire();
      if (lease == null) return const VoiceBusy();
      final opening = _Opening(lease, check.start);
      _call = opening;
      _state.add(const VoiceCallState(phase: VoicePhase.connecting));
      opening.start._admit();
      if (mode == VoiceMode.audio) _cues.start();
      return await _start(opening, ready, mode);
    } on Object catch (error) {
      return VoiceRejected('Could not check voice models: $error');
    } finally {
      if (_call == check) _call = const _Idle();
    }
  }

  Future<VoiceOpenResult> _start(
    _Opening opening,
    ProviderStatusReady ready,
    VoiceMode mode,
  ) async {
    const ended = VoiceRejected('Call ended.');
    try {
      final pending = _agents.openVoice(
        systemPrompt: _support.prompt,
        tools: _support.tools,
        reasoningMode: ready.reasoningModes.contains('off') ? 'off' : 'auto',
      );
      final reserved = _agents.voiceReservationId;
      _state.add(VoiceCallState(phase: VoicePhase.connecting, id: reserved));
      final started = await pending;
      if (_call != opening) return ended;
      if (started is SubagentRejected) {
        return await _reject(opening, started.reason);
      }
      final id = (started as SubagentStarted).id;
      if (reserved != id || !await _agents.voiceReady(id)) {
        return await _reject(opening, 'VOICE disconnected.');
      }
      if (_call != opening) return ended;
      _navigation.add(VoiceNavigation.show(id));
      if (_call != opening) return ended;
      if (mode == VoiceMode.text) {
        _agents.addVoiceNotice(id, ChatStrings.textCall);
        _state.add(VoiceCallState(phase: VoicePhase.textOnly, id: id));
      } else {
        await _connect(opening, id, muted: false);
      }
      if (_call != opening) return ended;
      _call = _Connected(opening.lease, id);
      return const VoiceOpened();
    } on Object catch (error) {
      return _reject(opening, 'Could not start VOICE: $error');
    }
  }

  Future<VoiceRejected> _reject(_Opening opening, String reason) async {
    if (_call == opening) await _finish(opening, failure: reason);
    return VoiceRejected(reason);
  }

  Future<void> _connect(
    _Owned owner,
    AgentSessionId id, {
    required bool muted,
  }) async {
    final access = await downloads.acquireSpeechPack();
    switch (access) {
      case SpeechPackRefused(:final reason):
        if (_call == owner) _textOnly(id, reason);
      case SpeechPackInUse():
        final ready = await _agents.voiceReady(id);
        final feed = ready ? _agents.voiceFeed(id) : null;
        if (_call != owner || feed == null) {
          await access.release();
          if (_call == owner) _textOnly(id, 'VOICE disconnected.');
          return;
        }
        switch (_support.speech.acquire()) {
          case SpeechRefused(:final reason):
            _textOnly(id, reason);
            await access.release();
          case SpeechAcquired(:final session):
            final audio = _VoiceAudio(
              id: id,
              agents: _agents,
              feed: feed,
              speech: session,
              cues: _cues,
              selection: _selection,
              access: access,
              states: _state.sink,
              muted: muted,
            );
            _audio = audio;
            await audio.connect(switch (owner) {
              _Opening() => 'Call started',
              _Connected() => 'Audio connected',
            });
        }
    }
  }

  void _textOnly(AgentSessionId id, String reason) {
    _cues.end();
    _agents.addVoiceNotice(id, ChatStrings.audioUnavailable);
    _state.add(
      VoiceCallState(phase: VoicePhase.textOnly, id: id, message: reason),
    );
  }

  Future<SpeechPackState> removePack() async {
    const busy = SpeechPackState(
      status: SpeechPackStatus.busy,
      reason: 'Hang up first.',
    );
    if (_availability != SessionAvailability.available || _call is! _Idle) {
      return busy;
    }
    final lease = _support.slot.acquire();
    if (lease == null) return busy;
    try {
      return await downloads.removeSpeechPack();
    } finally {
      lease.release();
    }
  }

  Future<void> retryAudio() {
    if (_retry case final pending?) return pending;
    final call = _call;
    if (call is! _Connected || state.phase != VoicePhase.textOnly) {
      return Future.value();
    }
    _state.add(VoiceCallState(phase: VoicePhase.connecting, id: call.id));
    return _retry = _retryAudio(call).whenComplete(() => _retry = null);
  }

  Future<void> _retryAudio(_Connected call) async {
    try {
      final installed = await downloads.hasSpeechPackFiles();
      if (_call != call) return;
      if (!installed) {
        _textOnly(call.id, 'Download voice models first.');
        return;
      }
      _cues.start();
      final previous = _audio;
      final stopped = await previous?.close();
      if (_call != call) return;
      if (stopped case SpeechCloseFailed(:final reason)) {
        _textOnly(call.id, reason);
        return;
      }
      await _connect(call, call.id, muted: previous?.muted ?? false);
    } on Object catch (error) {
      if (_call == call) {
        _textOnly(call.id, 'Could not retry voice audio: $error');
      }
    }
  }

  Future<void> toggleMicrophone() async => _audio?.toggleMicrophone();
  Future<void> interrupt() async => _audio?.interrupt();

  Future<void> close() => switch (_call) {
    _Idle() => Future.value(),
    _Ending(:final done) => done.future,
    _Checking(:final start) => _cancelCheck(start.opened),
    final _Opening call => _finish(call, opening: call.start.opened),
    final _Connected call => _finish(call),
  };

  Future<void> _cancelCheck(Future<VoiceOpenResult> pending) {
    final ending = _Ending();
    _call = ending;
    ending.done.complete(pending.then<void>((_) => _call = const _Idle()));
    return ending.done.future;
  }

  Future<void> _finish(
    _Owned owned, {
    Future<void>? opening,
    String? failure,
  }) {
    final ending = _Ending();
    _call = ending;
    if (state.active) _state.add(state.update(phase: VoicePhase.ending));
    ending.done.complete(_release(owned.lease, opening, failure));
    return ending.done.future;
  }

  Future<void> _release(
    VoiceLease lease,
    Future<void>? opening,
    String? startupFailure,
  ) async {
    var failure = startupFailure;
    try {
      final audio = _audio?.close().then<void>((result) {
        if (result case SpeechCloseFailed(:final reason)) failure = reason;
      });
      _cues.end();
      final releasing = Future.wait<void>([?opening, ?_retry, ?audio]);
      await Future.wait<void>([
        releasing,
        if (state.active)
          Future.sync(() => _agents.closeVoice(releasing: releasing)),
      ]);
    } on Object catch (error) {
      failure = 'Could not close VOICE: $error';
    } finally {
      _audio = null;
      _state.add(VoiceCallState(message: failure));
      _call = const _Idle();
      lease.release();
    }
  }

  Future<void> dispose() async {
    await sessionChanged(SessionAvailability.closing);
    await _revocations.cancel();
    await _navigation.close();
    await _state.close();
  }
}
