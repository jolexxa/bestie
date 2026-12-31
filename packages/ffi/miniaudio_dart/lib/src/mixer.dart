part of '../miniaudio_dart.dart';

/// Immutable, shared PCM storage for an arbitrary number of playheads.
class NativeClip {
  const NativeClip._(this._handle);
  final Pointer<Void> _handle;

  /// Convert one mono 48 kHz PCM WAV off the callback thread.
  static NativeClip? load(
    MiniaudioBindings bindings,
    Arena arena,
    Uint8List wav,
  ) {
    if (wav.isEmpty) return null;
    final handle = using((temporary) {
      final bytes = temporary<Uint8>(wav.length);
      bytes.asTypedList(wav.length).setAll(0, wav);
      return bindings.bestie_ma_clip(bytes, wav.length);
    });
    if (handle == nullptr) return null;
    arena.onReleaseAll(() => bindings.bestie_ma_free_clip(handle));
    return NativeClip._(handle);
  }
}

/// A device-independent engine and its hardware owner.
class NativeMixer {
  /// Construct without acquiring any devices.
  NativeMixer(this._api, Arena arena)
    : device = DuplexDevice(_api, arena, muted: true),
      _info = arena<bestie_ma_track_info>();

  /// Check the live adapter before any device is acquired. Function addresses
  /// would otherwise be resolved lazily, including during shutdown.
  static bool supportedBy(bool Function(String) providesSymbol) {
    const required = [
      'bestie_ma_create',
      'bestie_ma_microphone_blocked',
      'bestie_ma_start',
      'bestie_ma_input_name',
      'bestie_ma_output_name',
      'bestie_ma_status',
      'bestie_ma_close',
      'bestie_ma_mute',
      'bestie_ma_flush',
      'bestie_ma_discard_capture',
      'bestie_ma_read',
      'bestie_ma_write',
      'bestie_ma_resampler',
      'bestie_ma_convert',
      'bestie_ma_free_resampler',
      'bestie_ma_output_only',
      'bestie_ma_idle',
      'bestie_ma_share',
      'bestie_ma_attach',
      'bestie_ma_suppressed',
      'bestie_ma_clip',
      'bestie_ma_free_clip',
      'bestie_ma_play',
      'bestie_ma_track',
      'bestie_ma_pause',
      'bestie_ma_resume',
      'bestie_ma_seek',
      'bestie_ma_gain',
      'bestie_ma_stop',
      'bestie_ma_retire',
    ];
    return required.every(providesSymbol);
  }

  final MiniaudioBindings _api;
  final Pointer<bestie_ma_track_info> _info;

  /// Hardware and the stream associated with the current connection.
  final DuplexDevice device;

  Pointer<Void> get _state => device._state;

  /// Open only the current speaker endpoint.
  int outputOnly() => _api.bestie_ma_output_only(_state);

  /// A connection can be attached exactly once.
  int share({required bool handsFree}) =>
      _api.bestie_ma_share(_state, handsFree);

  /// Release hardware and invalidate stream endpoints. Clips stay loaded.
  void idle() => _api.bestie_ma_idle(_state);

  /// An open, unfiltered microphone temporarily excludes playback.
  bool get suppressed => _api.bestie_ma_suppressed(_state);

  /// Start a track. Zero indicates rejection.
  int play(NativeClip clip, {required double volume, required bool loop}) =>
      _api.bestie_ma_play(_state, clip._handle, volume, loop);

  /// Borrowed until the next call to [track].
  bestie_ma_track_info? track(int id) =>
      _api.bestie_ma_track(_state, id, _info) ? _info.ref : null;

  /// Pause a clip without discarding its position.
  bool pause(int id) => _api.bestie_ma_pause(_state, id);

  /// Resume a paused clip.
  bool resume(int id) => _api.bestie_ma_resume(_state, id);

  /// Seek within one pass, in device frames.
  bool seek(int id, int frame) => _api.bestie_ma_seek(_state, id, frame);

  /// Ramp to a linear gain over the specified number of frames.
  bool gain(int id, double value, int frames) =>
      _api.bestie_ma_gain(_state, id, value, frames);

  /// Stop at the end of a fade or immediately for zero frames.
  bool stop(int id, int frames) => _api.bestie_ma_stop(_state, id, frames);

  /// Release a finished track while leaving other playheads intact.
  void retire(int id) => _api.bestie_ma_retire(_state, id);
}
