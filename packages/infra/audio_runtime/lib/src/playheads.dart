import 'package:audio_protocol/audio_protocol.dart';
import 'package:audio_runtime/src/commands.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';

const _sampleRate = 48000;
const PlaybackControlResult _bad = PlaybackControlResult.invalid;

Duration _time(int frames) => Duration(
  microseconds: (frames * Duration.microsecondsPerSecond / _sampleRate).round(),
);

int? _frame(Duration duration) {
  if (duration.isNegative || duration > _time(0xffffffff)) return null;
  return (duration.inMicroseconds *
          _sampleRate /
          Duration.microsecondsPerSecond)
      .round();
}

final class _Playhead {
  _Playhead(this.id);
  final int id;
  SoundState state = SoundState.playing;
  int position = 0;
}

/// Mirrors native transport changes, emitting a single final event per track.
final class Playheads {
  /// Events identify the playhead, never the asset.
  Playheads(this._mixer, this._events);

  final NativeMixer _mixer;
  final IsolateEventSink _events;
  final _active = <int, _Playhead>{};

  /// A paused playhead needs no physical device.
  bool get audible =>
      _active.values.any((track) => track.state != SoundState.paused);

  /// Allocate one independent voice in the native graph.
  PlayReceipt play(NativeClip clip, Play request) {
    if (_mixer.suppressed) return const Rejected(SoundIssue.suppressed);
    final id = _mixer.play(clip, volume: request.volume, loop: request.loop);
    if (id == 0) return const Rejected(SoundIssue.full);
    final info = _mixer.track(id);
    if (info == null) {
      _mixer.retire(id);
      return request.failure;
    }
    _active[id] = _Playhead(id);
    return Accepted(id, _time(info.length));
  }

  /// Validate durations before passing them to unsigned native parameters.
  PlaybackControlResult control(Control command) {
    final track = _active[command.id];
    if (track == null || !_refresh(track)) return PlaybackControlResult.ended;
    final id = track.id;
    switch (command) {
      case Pause():
        if (!_mixer.pause(id)) return _bad;
      case Resume():
        if (_mixer.suppressed || !_mixer.resume(id)) return _bad;
      case Seek(:final position):
        final frame = _frame(position);
        if (frame == null || !_mixer.seek(id, frame)) return _bad;
      case Gain(:final volume, :final duration):
        final frames = _frame(duration);
        if (frames == null || !_mixer.gain(id, volume, frames)) return _bad;
      case Stop(:final fade):
        final frames = _frame(fade);
        if (frames == null || !_mixer.stop(id, frames)) return _bad;
        if (frames == 0 || track.state != SoundState.playing) {
          _finish(track, SoundCompletion.stopped);
          return PlaybackControlResult.applied;
        }
    }
    _refresh(track, stopping: command is Stop);
    return PlaybackControlResult.applied;
  }

  /// Sample the transport off the realtime callback.
  void poll() {
    _active.values.toList().forEach(_refresh);
  }

  bool _refresh(_Playhead track, {bool stopping = false}) {
    final info = _mixer.track(track.id);
    if (info == null) {
      _finish(track, SoundCompletion.failed);
      return false;
    }
    final state = switch (info.state) {
      0 => SoundState.playing,
      1 => SoundState.paused,
      2 => SoundState.stopping,
      3 => SoundState.ended,
      _ => null,
    };
    if (state == null) {
      _finish(track, SoundCompletion.failed);
      return false;
    }
    final position = info.position;
    if (state == SoundState.ended) {
      track.position = position;
      _finish(
        track,
        stopping || track.state == SoundState.stopping
            ? SoundCompletion.stopped
            : SoundCompletion.finished,
      );
      return false;
    }
    if (position != track.position || state != track.state) {
      track
        ..position = position
        ..state = state;
      _events.emit(Progress(track.id, _time(position), state));
    }
    return true;
  }

  void _finish(_Playhead track, SoundCompletion completion) {
    _active.remove(track.id);
    _mixer.retire(track.id);
    _events.emit(Finished(track.id, _time(track.position), completion));
  }

  /// Complete every outstanding handle on device loss or shutdown.
  void finishAll(SoundCompletion completion) {
    for (final track in _active.values.toList()) {
      _finish(track, completion);
    }
  }
}
