/// Independent sound effects for interactive Bestie sessions.
library;

import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:cancellation/cancellation.dart';
import 'package:intentions/intentions.dart';
import 'package:sound_effects_client/sound_effects_client.dart';

export 'package:audio_protocol/audio_protocol.dart'
    show
        PlayResult,
        PlaybackControlResult,
        SoundCompletion,
        SoundIssue,
        SoundPlayback,
        SoundSkipped,
        SoundStarted,
        SoundState;
export 'package:sound_effects_client/sound_effects_client.dart'
    show SoundEffect;

const SoundEffect callStartSound = SoundEffect.callStart;
const SoundEffect callRingSound = SoundEffect.callRing;
const SoundEffect callReadySound = SoundEffect.callReady;
const SoundEffect callEndSound = SoundEffect.callEnd;

@repository
class SoundEffectsRepository {
  SoundEffectsRepository(
    this._client, {
    required bool enabled,
    required Stream<bool> changes,
  }) : _state = _Dormant(enabled: enabled) {
    _changes = changes.listen(_update);
  }

  final SoundEffectsClient _client;
  late final StreamSubscription<bool> _changes;
  _EffectsState _state;
  final _pending = <Future<void>>{};

  /// Warm the enabled sounds once interactive startup begins.
  Future<void> prepare() => switch (_state) {
    _Dormant(:final enabled) => _configure(enabled),
    _Enabled(:final ready) => ready,
    _Disabled() || _Disposed() => Future.value(),
  };

  void _update(bool enabled) {
    switch (_state) {
      case _Dormant():
        _state = _Dormant(enabled: enabled);
      case _Disabled() when enabled:
      case _Enabled() when !enabled:
        unawaited(_configure(enabled));
      default:
        return;
    }
  }

  Future<void> _configure(bool enabled) {
    final previous = _state;
    if (enabled) {
      final ready = _track(_client.preload().then<void>((_) {}));
      _state = _Enabled(ready);
      return ready;
    }
    _state = const _Disabled();
    if (previous is _Enabled) return _track(previous.stop());
    return Future.value();
  }

  /// Returns once accepted. The caller can await the playback's completion.
  Future<PlayResult> playSound(
    SoundEffect sound, {
    bool loop = false,
    double volume = 1,
    CancellationToken cancellation = CancellationToken.none,
  }) {
    if (_state is _Dormant) unawaited(prepare());
    final current = _state;
    if (current is! _Enabled) {
      return Future.value(
        SoundSkipped(
          current is _Disposed ? SoundIssue.unavailable : SoundIssue.disabled,
        ),
      );
    }
    return _track(
      _play(
        current,
        sound,
        loop: loop,
        volume: volume,
        cancellation: _PendingSound(cancellation, current.lifetime.token),
      ),
    );
  }

  Future<PlayResult> _play(
    _Enabled owner,
    SoundEffect sound, {
    required bool loop,
    required double volume,
    required CancellationToken cancellation,
  }) async {
    await owner.ready;
    if (cancellation.isCancellationRequested) {
      return const SoundSkipped(SoundIssue.cancelled);
    }
    final result = await _client.play(
      sound,
      loop: loop,
      volume: volume,
      cancellation: cancellation,
    );
    if (result case SoundStarted(:final playback)) {
      if (cancellation.isCancellationRequested) {
        await playback.stop();
        return const SoundSkipped(SoundIssue.cancelled);
      }
      owner.retain(playback);
    }
    return result;
  }

  Future<T> _track<T>(Future<T> work) {
    _pending.add(work);
    return work.whenComplete(() => _pending.remove(work));
  }

  Future<void> dispose() {
    final previous = _state;
    if (previous is _Disposed) return previous.done;
    final disposed = _Disposed();
    _state = disposed;
    disposed.completion.complete(
      Future.wait<void>([
        _changes.cancel(),
        if (previous is _Enabled) previous.stop(),
        ..._pending,
      ]).then<void>((_) {}),
    );
    return disposed.done;
  }
}

@model
sealed class _EffectsState {
  const _EffectsState();
}

@model
final class _Dormant extends _EffectsState {
  const _Dormant({required this.enabled});
  final bool enabled;
}

@model
final class _Disabled extends _EffectsState {
  const _Disabled();
}

/// Each transition to enabled owns a fresh set of pending and playing sounds.
@model
final class _Enabled extends _EffectsState {
  _Enabled(this.ready);
  final Future<void> ready;
  final lifetime = CancellationTokenSource();
  final _playing = <SoundPlayback>{};

  void retain(SoundPlayback track) {
    _playing.add(track);
    unawaited(track.done.then<void>((_) => _playing.remove(track)));
  }

  Future<void> stop() async {
    lifetime.cancel();
    final retiring = _playing.toList();
    _playing.clear();
    await Future.wait([for (final track in retiring) track.stop()]);
  }
}

@model
final class _Disposed extends _EffectsState {
  final completion = Completer<void>();
  Future<void> get done => completion.future;
}

/// The caller can withdraw a request and the preference can revoke all plays.
@model
final class _PendingSound implements CancellationToken {
  const _PendingSound(this._caller, this._owner);
  final CancellationToken _caller;
  final CancellationToken _owner;

  @override
  bool get isCancellationRequested =>
      _caller.isCancellationRequested || _owner.isCancellationRequested;

  @override
  Future<void> get cancelled =>
      Future.any([_caller.cancelled, _owner.cancelled]);
}
