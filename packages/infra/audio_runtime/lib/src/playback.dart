part of 'local_audio_runtime.dart';

final class _Playback implements SoundPlayback {
  _Playback(this._connection, this._id, this.duration);

  final _Connection _connection;
  final int _id;
  final _done = Completer<SoundCompletion>();
  SoundState _state = SoundState.playing;
  Duration _position = Duration.zero;

  @override
  final Duration duration;

  @override
  Duration get position => _position;

  @override
  SoundState get state => _state;

  @override
  Future<SoundCompletion> get done => _done.future;

  void _update(TrackEvent event) {
    _position = event.position;
    switch (event) {
      case Progress(:final state):
        _state = state;
      case Finished(:final completion):
        _finish(completion);
    }
  }

  void _finish(SoundCompletion result) {
    _state = SoundState.ended;
    _done.complete(result);
  }

  Future<PlaybackControlResult> _send(Control control) {
    if (_done.isCompleted) return Future.value(PlaybackControlResult.ended);
    return _connection.send(control);
  }

  @override
  Future<PlaybackControlResult> pause() => _send(Pause(_id));

  @override
  Future<PlaybackControlResult> resume() => _send(Resume(_id));

  @override
  Future<PlaybackControlResult> seek(Duration position) =>
      _send(Seek(_id, position));

  @override
  Future<PlaybackControlResult> setVolume(
    double volume, {
    Duration duration = Duration.zero,
  }) => _send(Gain(_id, volume, duration));

  @override
  Future<PlaybackControlResult> stop({Duration fade = Duration.zero}) =>
      _send(Stop(_id, fade));
}
