import 'dart:ffi';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:speech_protocol/speech_protocol.dart' hide SpeechModels;
import 'package:speech_runtime/src/requests.dart';

part 'capture.dart';
part 'playback.dart';

const _frame = 480;

/// Filter one paired frame in place and report whether it remains valid.
typedef ProcessEcho =
    bool Function(
      Pointer<Float> render,
      Pointer<Float> capture,
      int delayMs,
    );

/// Capture and playback advance independently on the same device clock.
class AudioLoop {
  /// Allocate all transfer buffers before the first hardware callback.
  AudioLoop(
    SpeechConfiguration config,
    Arena arena,
    IsolateEventSink events,
    DuplexDevice device,
    SpeechModels models,
    ProcessEcho? processEcho, {
    required bool allowHandsFree,
    required Stopwatch watchdog,
  }) : _monitor = _DeviceMonitor(device, watchdog),
       _playback = _Playback(config.sessionId, arena, events, device, models) {
    _capture = _Capture(
      config,
      arena,
      events,
      device,
      models,
      processEcho,
      handsFree: allowHandsFree && processEcho != null,
      interrupt: _playback.stop,
    );
  }

  final _DeviceMonitor _monitor;
  final _Playback _playback;
  late final _Capture _capture;

  /// Automatic capture is safe only with a working echo filter.
  bool get handsFree => _capture.handsFree;

  /// Invalidate prior capture, including pending recognizer results.
  MuteResult mute(Mute command) => _capture.mute(command);

  /// Replace any prior output with a new, independently cancellable reply.
  SpeakResult speak(Speak command) {
    if (!_capture.allowsPlayback) {
      return const SpeakFailed('Finish talking before playback.');
    }
    return _playback.speak(command);
  }

  /// Stop playback only if the requested reply is still active.
  InterruptResult interrupt(int id) {
    _playback.stop(id);
    return const PlaybackStopped();
  }

  /// Release any pending reply before the device and models close.
  void dispose() {
    _playback.stop();
    _monitor.dispose();
  }

  /// Drain bounded batches, leaving time for incoming worker commands.
  void tick() {
    final status = _monitor.refresh();
    _capture.tick(status.delay_ms);
    _playback.tick(status);
  }
}

final class _DeviceMonitor {
  _DeviceMonitor(this._device, this._watchdog) {
    _watchdog.start();
  }

  final DuplexDevice _device;
  final Stopwatch _watchdog;
  int? _lastTimestamp;

  bestie_ma_levels refresh() {
    if (!_device.refresh()) throw StateError('Audio device disconnected.');
    final status = _device.status;
    if (status.lost_frames != 0) {
      throw StateError('Audio overrun. Reconnect to restore synchronization.');
    }
    if (_lastTimestamp != status.timestamp_ns) {
      _lastTimestamp = status.timestamp_ns;
      _watchdog.reset();
    } else if (_watchdog.elapsed > const Duration(seconds: 2)) {
      throw StateError('Audio device stopped responding.');
    }
    return status;
  }

  void dispose() => _watchdog.stop();
}
