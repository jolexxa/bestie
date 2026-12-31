part of 'agents_use_case.dart';

@model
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
  final result = Completer<VoiceOpenResult>();
}

@model
sealed class _Owned extends _Call {
  const _Owned(this.lease);
  final VoiceLease lease;
}

@model
final class _Opening extends _Owned {
  const _Opening(super.lease, this.result);
  final Completer<VoiceOpenResult> result;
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

@PartOf(AgentsUseCase)
final class VoiceCallCoordinator {
  VoiceCallCoordinator._(this._agents, this._providers, this._support);

  final AgentRepository _agents;
  final ProviderRepository _providers;
  final _InteractiveVoice _support;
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
    return _availability == SessionAvailability.available
        ? Future.value()
        : close();
  }

  void show() {
    if (_call case _Connected(:final id)) _navigation.add(ShowVoice(id));
  }

  Future<VoiceOpenResult> open([VoiceMode mode = VoiceMode.audio]) {
    if (_availability != SessionAvailability.available) {
      return Future.value(const VoiceRejected('The conversation is changing.'));
    }
    switch (_call) {
      case _Ending():
        return Future.value(const VoiceBusy());
      case _Checking(:final result) || _Opening(:final result):
        return result.future;
      case _Connected():
        show();
        return Future.value(const VoiceOpened());
      case _Idle():
        final check = _Checking();
        _call = check;
        check.result.complete(_prepare(check, mode));
        return check.result.future;
    }
  }

  Future<VoiceOpenResult> _prepare(_Checking check, VoiceMode mode) async {
    try {
      final pack = mode == VoiceMode.text
          ? null
          : (await downloads.refreshSpeechPack()).pack;
      if (_call != check) return const VoiceRejected('Call ended.');
      if (mode == VoiceMode.audio && pack == null) {
        return const VoiceSetupRequired();
      }
      final lease = _support.slot.acquire();
      if (lease == null) return const VoiceBusy();
      final opening = _Opening(lease, check.result);
      _call = opening;
      return await _start(opening, pack);
    } on Object catch (error) {
      return VoiceRejected('Could not check voice models: $error');
    } finally {
      if (_call == check) _call = const _Idle();
    }
  }

  Future<VoiceOpenResult> _start(
    _Opening opening,
    VerifiedSpeechPack? pack,
  ) async {
    const ended = VoiceRejected('Call ended.');
    try {
      final ready = _providers.status;
      if (ready is! ProviderStatusReady) {
        return const VoiceRejected('Select a chat model first.');
      }
      _state.add(const VoiceCallState(phase: VoicePhase.connecting));
      final started = await _agents.openVoice(
        systemPrompt: _support.prompt,
        tools: _support.tools,
        reasoningMode: ready.reasoningModes.contains('off') ? 'off' : 'auto',
      );
      if (_call != opening) return ended;
      if (started is SubagentRejected) return VoiceRejected(started.reason);
      final id = (started as SubagentStarted).id;
      final participant = _agents.sessionFor(id);
      if (participant == null) {
        return const VoiceRejected('VOICE disconnected.');
      }
      if (pack == null) {
        _state.add(VoiceCallState(phase: VoicePhase.textOnly, id: id));
      } else {
        await _connect(opening, id, participant, pack, muted: false);
      }
      if (_call != opening) return ended;
      _call = _Connected(opening.lease, id);
      if (pack == null) show();
      return const VoiceOpened();
    } on Object catch (error) {
      return VoiceRejected('Could not start VOICE: $error');
    } finally {
      if (_call == opening) await _finish(opening);
    }
  }

  Future<void> _connect(
    _Owned owner,
    AgentSessionId id,
    AgentSession participant,
    VerifiedSpeechPack pack, {
    required bool muted,
  }) async {
    final access = await downloads.acquireSpeechPack(pack);
    switch (access) {
      case SpeechPackRefused(:final reason):
        if (_call == owner) _textOnly(id, reason);
      case SpeechPackInUse():
        if (_call != owner) {
          await access.release();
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
              participant: participant,
              speech: session,
              access: access,
              states: _state.sink,
              muted: muted,
            );
            _audio = audio;
            await audio.connect(pack);
        }
    }
  }

  void _textOnly(AgentSessionId id, String reason) {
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
    final call = _call;
    if (call is! _Connected || state.phase != VoicePhase.textOnly) {
      return Future.value();
    }
    return _retry ??= _retryAudio(call).whenComplete(() => _retry = null);
  }

  Future<void> _retryAudio(_Connected call) async {
    try {
      final pack = (await downloads.refreshSpeechPack()).pack;
      if (_call != call) return;
      if (pack == null) {
        _state.add(state.update(message: 'Download voice models first.'));
        return;
      }
      final previous = _audio;
      final stopped = await previous?.close();
      if (_call != call) return;
      if (stopped case SpeechCloseFailed(:final reason)) {
        _state.add(state.update(message: reason));
        return;
      }
      final participant = _agents.sessionFor(call.id);
      if (participant == null) {
        _state.add(state.update(message: 'VOICE disconnected.'));
        return;
      }
      await _connect(
        call,
        call.id,
        participant,
        pack,
        muted: previous?.muted ?? false,
      );
    } on Object catch (error) {
      if (_call == call) {
        _state.add(
          state.update(message: 'Could not retry voice audio: $error'),
        );
      }
    }
  }

  Future<void> toggleMicrophone() async => _audio?.toggleMicrophone();
  Future<void> interrupt() async => _audio?.interrupt();

  Future<void> close() => switch (_call) {
    _Idle() => Future.value(),
    _Ending(:final done) => done.future,
    _Checking(:final result) => _cancelCheck(result.future),
    final _Opening call => _finish(call, opening: call.result.future),
    final _Connected call => _finish(call),
  };

  Future<void> _cancelCheck(Future<VoiceOpenResult> pending) {
    final ending = _Ending();
    _call = ending;
    ending.done.complete(pending.then<void>((_) => _call = const _Idle()));
    return ending.done.future;
  }

  Future<void> _finish(_Owned owned, {Future<void>? opening}) {
    final ending = _Ending();
    _call = ending;
    if (state.active) _state.add(state.update(phase: VoicePhase.ending));
    if (state.id case final id?) _navigation.add(VoiceEnding(id));
    ending.done.complete(_release(owned.lease, opening));
    return ending.done.future;
  }

  Future<void> _release(VoiceLease lease, Future<void>? opening) async {
    String? failure;
    try {
      await Future.wait<void>([
        ?opening,
        ?_retry,
        if (state.active) Future.sync(_agents.closeVoice),
        if (_audio case final audio?)
          audio.close().then((result) {
            if (result case SpeechCloseFailed(:final reason)) failure = reason;
          }),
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
    await _navigation.close();
    await _state.close();
  }
}
