part of 'agents_use_case.dart';

/// Each change owns its own request, even for consecutive calls.
@model
final class _Cue {
  _Cue(this.sound);

  final SoundEffect sound;
  final cancellation = CancellationTokenSource();
  SoundPlayback? playback;

  void stop(Duration fade) {
    cancellation.cancel();
    if (playback case final handle?) unawaited(handle.stop(fade: fade));
  }
}

/// One sequence per audio attempt. Device setup and teardown never wait
/// for a sound to be accepted or played.
@PartOf(AgentsUseCase)
final class _VoiceCues {
  _VoiceCues(this._effects);

  final SoundEffectsRepository _effects;
  _Cue? _current;

  void start() => _replace(_Cue(callStartSound), fade: Duration.zero);

  void ready() => _replace(_Cue(callReadySound));

  void end() {
    if (_current == null || _current?.sound == callEndSound) return;
    _replace(_Cue(callEndSound));
  }

  void shutdown() => _replace(null, fade: Duration.zero);

  void _replace(
    _Cue? next, {
    Duration fade = const Duration(milliseconds: 80),
  }) {
    final previous = _current;
    _current = next;
    previous?.stop(fade);
    if (next != null) unawaited(_play(next));
  }

  Future<void> _play(_Cue cue) async {
    final result = await _effects.playSound(
      cue.sound,
      loop: cue.sound == callRingSound,
      cancellation: cue.cancellation.token,
    );
    switch (result) {
      case SoundStarted(:final playback):
        if (_current != cue) {
          await playback.stop();
          return;
        }
        cue.playback = playback;
        final completion = await playback.done;
        cue.playback = null;
        if (completion != SoundCompletion.finished) return;
      case SoundSkipped(issue: SoundIssue.missing || SoundIssue.invalid):
        break;
      case SoundSkipped():
        return;
    }
    if (_current == cue && cue.sound == callStartSound) {
      _replace(_Cue(callRingSound));
    }
  }
}
