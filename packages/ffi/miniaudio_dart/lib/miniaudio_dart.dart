/// Miniaudio's duplex callback queues and rate converter.
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/src/bindings.g.dart';

export 'src/bindings.g.dart';

part 'src/mixer.dart';

/// Stream access for one producer. Hardware lifetime stays with the mixer.
abstract interface class DuplexEndpoint {
  /// Refresh device status and report whether the stream is still live.
  bool refresh();

  /// Latest counters, read after [refresh].
  bestie_ma_levels get status;

  /// Disable or enable capture on the next callback boundary.
  void setMuted({required bool muted});

  /// Discard previously submitted stream output on the next callback.
  void flush();

  /// Discard buffered capture and its paired reference after a discontinuity.
  void discardCapture();

  /// Read a synchronized pair of buffers when a complete frame is available.
  bool read(Pointer<Float> capture, Pointer<Float> reference, int count);

  /// Return the number of frames accepted into the bounded queue.
  int write(Pointer<Float> samples, int count);

  /// Convert mono audio to the device rate.
  Resampler converter(int inputRate);
}

/// A mono 48 kHz duplex device owned by its caller's arena.
class DuplexDevice implements DuplexEndpoint {
  /// Allocate the callback queues without opening a microphone.
  DuplexDevice(this._api, Arena arena, {required bool muted})
    : _state = _api.bestie_ma_create(muted),
      _levels = arena<bestie_ma_levels>() {
    if (_state == nullptr) throw StateError('Audio mixer unavailable.');
    arena.onReleaseAll(() => _api.bestie_ma_close(_state));
  }

  /// Claim the stream endpoint in its producer isolate. The owner retains
  /// sole control of the hardware and can revoke the endpoint at any time.
  DuplexDevice.claim(this._api, Arena arena, {required int token})
    : _state = _api.bestie_ma_attach(token),
      _levels = arena<bestie_ma_levels>() {
    if (_state == nullptr) throw StateError('Audio connection expired.');
    arena.onReleaseAll(() => _api.bestie_ma_close(_state));
  }

  /// Open the same pinned library and attach to a reserved endpoint.
  // coverage:ignore-start
  factory DuplexDevice.attach(String path, Arena arena, {required int token}) {
    final library = DynamicLibrary.open(path);
    arena.onReleaseAll(library.close);
    return DuplexDevice.claim(MiniaudioBindings(library), arena, token: token);
  }
  // coverage:ignore-end

  /// Load the device library into the caller's arena.
  // coverage:ignore-start
  factory DuplexDevice.open(String path, Arena arena, {required bool muted}) {
    final library = DynamicLibrary.open(path);
    arena.onReleaseAll(library.close);
    return DuplexDevice(MiniaudioBindings(library), arena, muted: muted);
  }

  // coverage:ignore-end

  /// miniaudio's MA_ACCESS_DENIED device startup result.
  static const int accessDenied = -6;

  final MiniaudioBindings _api;
  final Pointer<Void> _state;
  final Pointer<bestie_ma_levels> _levels;

  /// True only when the host has explicitly restricted or denied capture.
  /// Reading the status never opens the microphone or requests permission.
  bool get microphoneBlocked => _api.bestie_ma_microphone_blocked();

  /// Start hardware I/O. Zero indicates success.
  int start() => _api.bestie_ma_start(_state);

  /// Capture device selected at startup, when identified by the backend.
  String? get inputName => _name(_api.bestie_ma_input_name);

  /// Playback device selected at startup, when identified by the backend.
  String? get outputName => _name(_api.bestie_ma_output_name);

  static final _controls = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]',
  );

  String? _name(Pointer<Char> Function(Pointer<Void>) read) {
    try {
      final pointer = read(_state);
      if (pointer == nullptr) return null;
      final name = pointer.cast<Utf8>().toDartString();
      if (_controls.hasMatch(name)) return null;
      final label = name.trim();
      return switch (label.toLowerCase()) {
        '' ||
        'unknown' ||
        'unknown device' ||
        'capture device' ||
        'playback device' ||
        'default capture device' ||
        'default playback device' => null,
        _ => label,
      };
    } on Object {
      // Missing symbols and invalid UTF-8 must never block audio.
      return null;
    }
  }

  /// Refresh device status and report whether the stream is still live.
  @override
  bool refresh() => _api.bestie_ma_status(_state, _levels);

  /// Latest counters, read after [refresh].
  @override
  bestie_ma_levels get status => _levels.ref;

  /// Disable or enable capture on the next callback boundary.
  @override
  void setMuted({required bool muted}) => _api.bestie_ma_mute(_state, muted);

  /// Discard previously submitted output on the next callback.
  @override
  void flush() => _api.bestie_ma_flush(_state);

  /// Discard buffered capture and its paired reference after a discontinuity.
  @override
  void discardCapture() => _api.bestie_ma_discard_capture(_state);

  /// Simulate one callback without a hardware device.
  bool transfer(Pointer<Float> input, Pointer<Float> output, int count) =>
      _api.bestie_ma_process(_state, input, output, count);

  /// Read a synchronized pair of buffers when a complete frame is available.
  @override
  bool read(Pointer<Float> capture, Pointer<Float> reference, int count) =>
      _api.bestie_ma_read(_state, capture, reference, count);

  /// Return the number of frames accepted into the bounded queue.
  @override
  int write(Pointer<Float> samples, int count) =>
      _api.bestie_ma_write(_state, samples, count);

  /// Convert mono audio to the device rate.
  @override
  Resampler converter(int inputRate) => Resampler._(_api, inputRate);
}

/// A stateful converter for one uninterrupted stream of speech.
class Resampler {
  Resampler._(this._api, int rate) : _handle = _api.bestie_ma_resampler(rate) {
    if (_handle == nullptr) throw StateError('Unsupported sample rate $rate');
  }

  final MiniaudioBindings _api;
  final Pointer<Void> _handle;

  /// Produce at most [capacity] samples. Negative indicates conversion failed.
  int convert(
    Pointer<Float> input,
    int count,
    Pointer<Float> output,
    int capacity,
  ) => _api.bestie_ma_convert(_handle, input, count, output, capacity);

  /// Release the resampler after the last frame.
  void dispose() => _api.bestie_ma_free_resampler(_handle);
}
